import XCTest
import AppKit
@testable import Hubon

/// Pretends to be the Mac, so tests never change real settings.
final class FakeSystem: SystemControl {
    var isAwake = false, isDark = false, iconsHidden = false
    var micMuted: Bool? = false
    var allowDark = true, allowNotes = true
    var hex: String? = "#8FD3E0"
    var outcome = ScenesModel.Outcome.arranged
    var log: [String] = []

    func setAwake(_ on: Bool) -> Bool { isAwake = on; return true }
    func setDark(_ on: Bool) async -> Bool { if allowDark { isDark = on }; return allowDark }
    func setIconsHidden(_ on: Bool) { iconsHidden = on }
    func setMicMuted(_ on: Bool) -> Bool { micMuted = on; return true }
    var wifiOn: Bool? = true
    var trash = TrashResult.emptied
    func setWifi(_ on: Bool) -> Bool { wifiOn = on; return true }
    func emptyTrash() async -> TrashResult { log.append("trash"); return trash }
    func lockScreen() { log.append("lock") }
    func openScreenshot() { log.append("screenshot") }
    func openDownloads() { log.append("downloads") }
    func pickColor(_ done: @escaping (String?) -> Void) { log.append("color"); done(hex) }
    func saveNote(_ text: String) async -> Bool { log.append("note:" + text); return allowNotes }
    func open(_ windows: [SceneWindow], in area: NSRect) async -> ScenesModel.Outcome { log.append("scene:" + windows.map(\.app.name).joined(separator: "+")); return outcome }
    func playDoneSound() { log.append("sound") }
}

/// The real window and views, driven by a pretend mouse. The real cursor never moves.
final class Rig {
    let system = FakeSystem()
    let suite = "notchhub.tests." + UUID().uuidString
    let pasteboard = NSPasteboard.withUniqueName()
    let model: HubModel
    let controller: NotchController
    var mouse = NSPoint(x: 5, y: 5)
    var buttons = 0
    var canSeeDock = true, canSeeWindows = true
    var time = 1000.0
    var pages: [HubPage?] = []      // what the notch asked the window to show

    init() {
        HitTargets.isRecording = true
        HitTargets.frames = [:]
        model = HubModel(defaults: UserDefaults(suiteName: suite)!, system: system, pasteboard: pasteboard)
        controller = NotchController(model: model, live: false)
        // Pretend permissions, windows and apps, so tests never ask macOS for anything.
        model.dock.checkAccessibility = { [weak self] in self?.canSeeDock ?? false }
        model.dock.checkRecording = { [weak self] in self?.canSeeWindows ?? false }
        model.dock.ask = { [weak self] in self?.system.log.append("ask \($0)") }
        model.dock.makeController = { PreviewController(settings: $0, live: false) }
        model.dock.focus = { [weak self] in self?.system.log.append("focus \($0.id)") }
        model.dock.listWindows = {
            func window(_ id: CGWindowID, _ title: String) -> WindowInfo { WindowInfo(id: id, pid: 1, title: title, frame: CGRect(x: 0, y: 0, width: 800, height: 600)) }
            return [("Google Chrome", window(1, "Biology notes")), ("Google Chrome", window(2, "YouTube")), ("Messages", window(3, "")), ("Terminal", window(4, "study plan"))]
        }
        model.dock.refresh()
        controller.takesKeyboard = false
        model.requestWindow = { [weak self] in self?.pages.append($0) }
        model.player.sendCommand = { _ in }
        model.player.sendPosition = { _ in }
        controller.mouseLocation = { [unowned self] in mouse }
        controller.pressedButtons = { [unowned self] in buttons }
        controller.clock = { [unowned self] in time }
    }

    func tearDown() {
        model.player.sendCommand = { _ in }
        model.stopServices()
        model.timer.stop()
        controller.shutDown()
        UserDefaults.standard.removePersistentDomain(forName: suite)
        pasteboard.releaseGlobally()
    }

    var screen: NSRect { controller.geometry!.screen }
    var notchPoint: NSPoint { NSPoint(x: screen.midX, y: screen.maxY - 10) }
    var away: NSPoint { NSPoint(x: screen.midX, y: screen.midY) }

    func move(_ point: NSPoint) { mouse = point; controller.mouseMoved() }
    func wait(_ seconds: Double) {
        let end = time + seconds
        while time < end { time += 1.0 / 30; controller.step() }
    }
    func hoverOpen() { move(notchPoint); wait(0.2) }

    /// Lets SwiftUI draw.
    func settle(_ seconds: Double = 0.05) { RunLoop.main.run(until: .now + seconds) }

    /// Sends a real click event into the window at the middle of a control.
    @discardableResult func click(_ name: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        settle()
        guard let frame = HitTargets.frames[name], frame.width > 0 else {
            XCTFail("No control called \(name). Have: \(HitTargets.frames.keys.sorted())", file: file, line: line)
            return false
        }
        let height = controller.panel.contentView!.bounds.height
        let point = NSPoint(x: frame.midX, y: height - frame.midY)
        mouse = controller.panel.convertPoint(toScreen: point)
        controller.mouseMoved()
        XCTAssertFalse(controller.panel.ignoresMouseEvents, "\(name) can't receive clicks", file: file, line: line)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: controller.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            controller.panel.sendEvent(event)
        }
        settle()
        return true
    }

    func key(_ characters: String, code: UInt16 = 0, modifiers: NSEvent.ModifierFlags = []) -> Bool {
        controller.handleKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                              windowNumber: controller.panel.windowNumber, context: nil, characters: characters,
                                              charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
    }

    /// Pretends that something is playing.
    func play(_ title: String?, artist: String = "", app: String = "com.apple.Music", duration: Double = 200, playing: Bool = true,
              position: Double = 0, commands: [Int] = [0, 1, 2, 4, 5, 24], wideArt: Bool = false) {
        guard let title else { return model.player.received(Data(#"{"none":true}"#.utf8)) }
        var art = ""
        if wideArt {
            let image = NSImage(size: NSSize(width: 320, height: 180), flipped: false) { rect in
                NSGradient(starting: .systemOrange, ending: .systemPink)!.draw(in: rect, angle: 45); return true
            }
            art = image.tiffRepresentation!.base64EncodedString()
        }
        let json: [String: Any] = ["app": app, "title": title, "artist": artist, "album": "", "duration": duration, "playing": playing,
                                   "rate": 1, "commands": commands, "position": position, "art": art]
        model.player.received(try! JSONSerialization.data(withJSONObject: json))
    }

    func image() -> NSBitmapImageRep {
        let view = controller.panel.contentView!
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }
}
