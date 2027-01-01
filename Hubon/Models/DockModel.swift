import AppKit
import Observation

/// A window you can jump to by typing its name.
struct OpenWindow: Hashable {
    var id: CGWindowID
    var app: String
    var title: String
}

/// The Dock previews sub-app: its choices, its permissions, and whether it is running.
@Observable
final class DockModel {
    enum Permission { case accessibility, screenRecording }

    let settings: DockPreviewSettings
    private(set) var canSeeDock = false         // Accessibility
    private(set) var canSeeWindows = false      // Screen Recording
    private(set) var asked: Set<Permission> = []
    private(set) var isRunning = false
    private(set) var windows: [OpenWindow] = []

    var isReady: Bool { canSeeDock && canSeeWindows }

    @ObservationIgnored private(set) var controller: PreviewController?
    @ObservationIgnored private var known: [CGWindowID: WindowInfo] = [:]
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private let defaults: UserDefaults

    /// Told when a switch was turned on, and whether that was the last one.
    @ObservationIgnored var onPermission: (_ isReady: Bool) -> Void = { _ in }
    @ObservationIgnored var accessibilityChanged: () -> Void = {}
    /// Told to open the Dock page of the Hubon window, for example from the box's own "Turn on" button.
    @ObservationIgnored var requestScreen: () -> Void = {}

    // Tests replace all of these, so they never touch real permissions, windows or apps.
    @ObservationIgnored var checkAccessibility: () -> Bool = { AXIsProcessTrusted() }
    @ObservationIgnored var checkRecording: () -> Bool = { CGPreflightScreenCaptureAccess() }
    @ObservationIgnored var ask: (Permission) -> Void = DockModel.askMacOS
    @ObservationIgnored var makeController: (DockPreviewSettings) -> PreviewController = { PreviewController(settings: $0) }
    @ObservationIgnored var listWindows: () async -> [(String, WindowInfo)] = DockModel.everyWindow
    @ObservationIgnored var focus: (WindowInfo) -> Void = { window in Task { await WindowService.focus(window) } }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        settings = DockPreviewSettings(store: defaults)
        settings.changed = { [weak self] in self?.update() }
    }

    // MARK: Running

    func start() {
        isStarted = true
        refresh()
        // macOS restarts an app to hand over Screen Recording, so carry on with the setup where you left it.
        if defaults.bool(forKey: "dock.isSettingUp") {
            defaults.removeObject(forKey: "dock.isSettingUp")       // only once, not at every launch
            if !isReady { waitForSwitches() }
            requestScreen()
        }
    }

    func stop() {
        isStarted = false
        watch?.cancel()
        controller?.shutDown()
        controller = nil
        isRunning = false
    }

    /// Reads both switches again, because you can also change them in System Settings.
    func refresh() {
        let dock = checkAccessibility(), windows = checkRecording()
        if dock != canSeeDock { canSeeDock = dock; accessibilityChanged() }
        if windows != canSeeWindows { canSeeWindows = windows }
        update()
    }

    /// Starts or stops the previews.
    private func update() {
        guard isStarted else { return }
        let shouldRun = settings.isOn && canSeeDock
        if shouldRun, controller == nil {
            let controller = makeController(settings)
            controller.turnOnRecording = { [weak self] in self?.requestScreen() }
            controller.isAway = isAway
            self.controller = controller
        } else if !shouldRun, controller != nil {
            controller?.shutDown()
            controller = nil
        }
        if isRunning != shouldRun { isRunning = shouldRun }
    }

    /// In Mission Control and while you swipe between desktops, no box may open.
    @ObservationIgnored var isAway = false {
        didSet { controller?.isAway = isAway }
    }

    /// The notch and a preview box never compete for the same moment.
    func stepAside() { controller?.dismiss() }

    // MARK: Permissions

    func turnOn(_ permission: Permission) {
        asked.insert(permission)
        defaults.set(true, forKey: "dock.isSettingUp")
        ask(permission)
        waitForSwitches()
    }

    /// Checks once a second while you are in System Settings, for at most ten minutes. Never otherwise.
    private func waitForSwitches() {
        watch?.cancel()
        watch = Task { [weak self] in
            for _ in 0..<600 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.checkSwitches()
                if self.isReady { return }
            }
        }
    }

    func checkSwitches() {
        let before = (canSeeDock, canSeeWindows)
        refresh()
        guard (canSeeDock && !before.0) || (canSeeWindows && !before.1) else { return }
        if isReady { defaults.removeObject(forKey: "dock.isSettingUp") }
        onPermission(isReady)
    }

    private static func askMacOS(_ permission: Permission) {
        switch permission {
        case .accessibility:
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            SystemSettings.open(.accessibility)
        case .screenRecording:
            CGRequestScreenCaptureAccess()
            SystemSettings.open(.screenRecording)
        }
    }

    /// macOS only hands over Screen Recording when an app starts.
    static func relaunch() {
        let task = Process()
        task.executableURL = URL(filePath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.7; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }

    // MARK: Jumping to a window by name

    /// Examples for the Hubon window.
    func pose(_ windows: [OpenWindow]) {
        canSeeDock = true
        canSeeWindows = true
        self.windows = windows
    }

    func loadWindows() {
        guard canSeeDock else { return }
        Task { [weak self] in
            guard let list = await self?.listWindows(), let self else { return }
            self.known = Dictionary(list.map { ($0.1.id, $0.1) }, uniquingKeysWith: { first, _ in first })
            let new = list.map { OpenWindow(id: $0.1.id, app: $0.0, title: $0.1.title) }
            if new != self.windows { self.windows = new }
        }
    }

    /// Every word must be in the window's title or its app's name.
    func matches(for query: String) -> [OpenWindow] {
        let words = query.lowercased().split(separator: " ")
        guard query.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        return windows.filter { window in
            let text = (window.app + " " + window.title).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    func go(to window: OpenWindow) { if let info = known[window.id] { focus(info) } }

    private static func everyWindow() async -> [(String, WindowInfo)] {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            .map { ($0.processIdentifier, $0.localizedName ?? "") }
        return await withTaskGroup(of: (Int, [(String, WindowInfo)]).self) { group in
            for (index, app) in apps.enumerated() {
                group.addTask { (index, await WindowService.windows(of: app.0).map { (app.1, $0) }) }
            }
            var found: [Int: [(String, WindowInfo)]] = [:]
            for await (index, windows) in group { found[index] = windows }
            return apps.indices.flatMap { found[$0] ?? [] }
        }
    }
}
