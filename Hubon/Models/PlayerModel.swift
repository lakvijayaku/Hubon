import AppKit
import Observation

/// Whatever is playing: a song, a YouTube video, a movie, a podcast.
struct Media: Equatable, Decodable {
    var app = ""            // the bundle ID of the app that is playing
    var title = ""
    var artist = ""
    var album = ""
    var duration = 0.0      // 0 for live streams
    var playing = false
    var rate = 1.0
    var commands: [Int] = []
    var position = 0.0
    var art: String?        // missing: the same cover as before. Empty: no cover.
}

@Observable
final class PlayerModel {
    /// The numbers macOS uses for each control.
    enum Command: Int { case toggle = 2, next = 4, previous = 5, seek = 24 }

    private(set) var media: Media?
    private(set) var isPlaying = false
    private(set) var art: NSImage?
    private(set) var appName = ""
    private(set) var appIcon: NSImage?
    private(set) var isUnavailable = false
    private var position = 0.0
    private var positionDate = Date.now
    @ObservationIgnored private var reply: Task<Void, Never>?
    @ObservationIgnored private var before: (position: Double, playing: Bool, date: Date)?

    /// Tests replace these two, so they never control what you are really playing.
    @ObservationIgnored var sendCommand: (Command) -> Void = { MediaRemote.send($0.rawValue) }
    @ObservationIgnored var sendPosition: (Double) -> Void = { MediaRemote.seek(to: $0) }
    @ObservationIgnored private lazy var reader = PlayerReader { [weak self] in self?.received($0) }

    func start() { reader.start() }
    func stop() { reader.stop() }

    // MARK: Updates

    func received(_ line: Data) {
        struct Status: Decodable { var none: Bool?; var unavailable: Bool? }
        if let status = try? JSONDecoder().decode(Status.self, from: line), status.none == true || status.unavailable == true {
            isUnavailable = status.unavailable == true
            return show(nil)
        }
        guard let new = try? JSONDecoder().decode(Media.self, from: line), !new.title.isEmpty else { return }
        isUnavailable = false
        show(new)
    }

    private func show(_ new: Media?) {
        reply?.cancel()
        before = nil
        guard let new else {
            media = nil
            isPlaying = false
            art = nil
            return
        }
        if new.app != media?.app || appName.isEmpty {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: new.app)
            appName = url.map { FileManager.default.displayName(atPath: $0.path).replacing(#/\.app$/#, with: "") } ?? "Another app"
            appIcon = url.map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
        if let encoded = new.art { art = Data(base64Encoded: encoded).flatMap(NSImage.init(data:)) }
        var kept = new
        kept.art = nil          // the picture is stored above, so don't keep a second copy
        media = kept
        isPlaying = new.playing
        setPosition(new.position)
    }

    /// A song that stands still, for the example in the Hubon window.
    func pose(_ media: Media, art: NSImage) {
        show(media)
        self.art = art
    }

    // MARK: Position

    private func setPosition(_ seconds: Double) {
        position = max(0, seconds)
        positionDate = .now
    }

    func currentPosition(now: Date = .now) -> Double {
        guard let media else { return 0 }
        let moved = isPlaying ? max(0, now.timeIntervalSince(positionDate)) * media.rate : 0
        return media.duration > 0 ? min(position + moved, media.duration) : position + moved
    }

    // MARK: Controls

    var subtitle: String {
        guard let media else { return "" }
        return media.artist.isEmpty ? appName : media.artist
    }

    func can(_ command: Command) -> Bool {
        guard let media else { return false }
        if command == .toggle { return media.commands.isEmpty || !Set(media.commands).isDisjoint(with: [0, 1, 2]) }
        if command == .seek { return media.commands.contains(command.rawValue) && media.duration > 0 }
        return media.commands.contains(command.rawValue)
    }

    /// Jumping 10 seconds helps in videos and podcasts. For songs, the bar is enough.
    var showsJumps: Bool {
        guard let media, can(.seek) else { return false }
        return !["com.apple.Music", "com.spotify.client"].contains(media.app) || media.duration >= 900
    }

    func toggle() {
        guard can(.toggle) else { return }
        expectReply()
        setPosition(currentPosition())
        isPlaying.toggle()      // react at once. The real state follows in a moment.
        sendCommand(.toggle)
    }

    func skip(_ command: Command) {
        if can(command) { sendCommand(command) }
    }

    func seek(to seconds: Double) {
        guard let media, can(.seek) else { return }
        let target = min(max(0, seconds), media.duration)
        expectReply()
        setPosition(target)
        sendPosition(target)
    }

    /// If the app ignores a button, go back to what is really happening.
    private func expectReply() {
        if before == nil { before = (currentPosition(), isPlaying, .now) }
        reply?.cancel()
        reply = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, let self, let before = self.before else { return }
            self.before = nil
            self.isPlaying = before.playing
            self.setPosition(before.position + (before.playing ? Date.now.timeIntervalSince(before.date) * (self.media?.rate ?? 1) : 0))
        }
    }

    func jump(_ seconds: Double) { seek(to: currentPosition() + seconds) }

    func openApp() {
        guard let id = media?.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}

/// Sends controls to whichever app is playing, like the media keys on the keyboard.
/// Apple doesn't document this for other developers, so a macOS update could change it.
enum MediaRemote {
    private static let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)

    static func send(_ command: Int) {
        guard let symbol = dlsym(library, "MRMediaRemoteSendCommand") else { return }
        _ = unsafeBitCast(symbol, to: (@convention(c) (Int32, NSDictionary?) -> Bool).self)(Int32(command), nil)
    }

    static func seek(to seconds: Double) {
        guard let symbol = dlsym(library, "MRMediaRemoteSetElapsedTime") else { return }
        unsafeBitCast(symbol, to: (@convention(c) (Double) -> Void).self)(seconds)
    }
}

/// Keeps player.js running and hands over each line it prints.
final class PlayerReader {
    private let onLine: (Data) -> Void
    private var process: Process?
    private var buffer = Data()
    private var failures = 0
    private var restart: Task<Void, Never>?
    private(set) var isStopped = true

    init(onLine: @escaping (Data) -> Void) { self.onLine = onLine }

    var processID: Int32? { process?.processIdentifier }

    func start() {
        isStopped = false
        guard process == nil, let script = Bundle.main.url(forResource: "player", withExtension: "js") else { return }
        buffer = Data()
        let process = Process(), pipe = Pipe(), started = Date.now
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", script.path]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.read(data) } }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(after: Date.now.timeIntervalSince(started)) } }
        }
        do {
            try process.run()
            self.process = process
        } catch { ended(after: 0) }
    }

    func stop() {
        isStopped = true
        restart?.cancel()
        process?.terminate()
        process = nil
    }

    private func read(_ data: Data) {
        guard !isStopped else { return }
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer.removeSubrange(buffer.startIndex...end)
            onLine(line)
        }
        if buffer.count > 20_000_000 { buffer = Data() }
    }

    /// Restarts at once after a normal run. If it keeps failing, waits longer each time, up to a minute.
    private func ended(after seconds: TimeInterval) {
        process = nil
        guard !isStopped else { return }
        failures = seconds > 60 ? 0 : failures + 1
        let wait = failures == 0 ? 0.1 : min(60, pow(2, Double(failures)))
        restart = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { self?.start() }
        }
    }
}
