import AVFoundation
import MediaPlayer
import XCTest
@testable import NotchHub

/// Plays near-silence, shares it with macOS the way every media app does, then checks that Notch Hub
/// shows and controls it through the real system service.
final class RealPlayerTests: XCTestCase {
    func testSeesAndControlsRealPlayback() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: file) }
        try autoreleasepool {
            let format = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!
            let audio = try AVAudioFile(forWriting: file, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 22050 * 60)!
            buffer.frameLength = buffer.frameCapacity
            for index in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][index] = 0.0002 * sin(Float(index) * 0.05) }
            try audio.write(from: buffer)
        }
        let source = AVPlayer(url: file), info = MPNowPlayingInfoCenter.default(), remote = MPRemoteCommandCenter.shared()
        let picture = NSImage(size: NSSize(width: 320, height: 180), flipped: false) { rect in NSColor.orange.setFill(); rect.fill(); return true }
        var title = "Real test 1", received: [String] = []
        func publish() {
            info.nowPlayingInfo = [MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: "Channel", MPMediaItemPropertyPlaybackDuration: 60.0,
                                   MPNowPlayingInfoPropertyElapsedPlaybackTime: source.currentTime().seconds, MPNowPlayingInfoPropertyPlaybackRate: Double(source.rate),
                                   MPMediaItemPropertyArtwork: MPMediaItemArtwork(boundsSize: picture.size) { _ in picture }]
            info.playbackState = source.rate > 0 ? .playing : .paused
        }
        remote.togglePlayPauseCommand.addTarget { _ in
            MainActor.assumeIsolated { if source.rate > 0 { source.pause() } else { source.play() }; received.append("toggle"); publish() }; return .success
        }
        remote.nextTrackCommand.addTarget { _ in MainActor.assumeIsolated { title = "Real test 2"; received.append("next"); publish() }; return .success }
        remote.changePlaybackPositionCommand.addTarget { event in
            let time = (event as! MPChangePlaybackPositionCommandEvent).positionTime
            MainActor.assumeIsolated { received.append("seek \(Int(time.rounded()))") }
            source.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { _ in Task { @MainActor in publish() } }
            return .success
        }
        source.play(); publish()

        let player = PlayerModel()
        // Only ever control this test's own sound, never something you are watching.
        let send = player.sendCommand, seek = player.sendPosition
        player.sendCommand = { [weak player] in if player?.media?.app == Bundle.main.bundleIdentifier { send($0) } }
        player.sendPosition = { [weak player] in if player?.media?.app == Bundle.main.bundleIdentifier { seek($0) } }
        player.start()
        defer {
            player.stop(); source.pause(); info.nowPlayingInfo = nil; info.playbackState = .stopped
            for command in [remote.togglePlayPauseCommand, remote.nextTrackCommand, remote.changePlaybackPositionCommand] { command.removeTarget(nil) }
        }
        func until(_ what: String, _ done: () -> Bool) async throws {
            for _ in 0..<80 where !done() { try await Task.sleep(for: .milliseconds(100)) }
            guard done() else { XCTFail("Never happened: \(what). Media: \(String(describing: player.media))"); throw XCTSkip() }
        }
        try await until("shows up") { player.media?.title == "Real test 1" && player.isPlaying && player.can(.next) && player.can(.seek) }
        // Never press buttons on something you are really watching.
        XCTAssertEqual(player.media?.app, Bundle.main.bundleIdentifier)
        try await until("cover") { player.art != nil }
        XCTAssertEqual(player.art!.size.width / player.art!.size.height, 16.0 / 9, accuracy: 0.05)
        XCTAssertEqual(player.currentPosition(), source.currentTime().seconds, accuracy: 1)

        player.toggle(); try await until("pause") { source.rate == 0 && player.media?.playing == false }
        player.toggle(); try await until("play") { source.rate > 0 && player.media?.playing == true }
        player.seek(to: 40); try await until("seek") { abs(source.currentTime().seconds - 40) < 3 }
        try await Task.sleep(for: .seconds(1)); XCTAssertEqual(player.currentPosition(), source.currentTime().seconds, accuracy: 1)
        player.skip(.next); try await until("next") { player.media?.title == "Real test 2" }
        XCTAssertEqual(received, ["toggle", "toggle", "seek 40", "next"])
    }
}
