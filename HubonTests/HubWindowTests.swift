import XCTest
import SwiftUI
@testable import Hubon

/// The real Hubon window with real clicks, kept off the screen so it never gets in your way.
final class HubWindowTests: XCTestCase {
    var rig: Rig!
    var hub: HubWindowController!
    var model: HubModel { rig.model }
    var settings: HubSettings { rig.model.settings }
    var state: WindowState { hub.state }

    override func setUp() async throws {
        Font.registerOutfit()
        rig = Rig()
        hub = HubWindowController(model: rig.model, live: false)
        hub.open(.notch)
        hub.window!.setFrameOrigin(NSPoint(x: -4000, y: 200))
        settle(0.5)
    }
    override func tearDown() async throws { hub.window?.close(); settle(0.1); rig.tearDown(); hub = nil; rig = nil }

    private func settle(_ seconds: Double = 0.05) { rig.settle(seconds) }

    private func send(_ type: NSEvent.EventType, _ point: CGPoint) {
        let window = hub.window!
        window.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x, y: window.contentView!.bounds.height - point.y), modifierFlags: [],
                                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }

    private func click(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        settle()
        guard let frame = HitTargets.frames["w." + name] else {
            return XCTFail("No control called \(name). Have: \(HitTargets.frames.keys.filter { $0.hasPrefix("w.") }.sorted())", file: file, line: line)
        }
        XCTAssertTrue(hub.window!.contentView!.bounds.contains(frame), "\(name) is outside the window", file: file, line: line)
        send(.leftMouseDown, CGPoint(x: frame.midX, y: frame.midY)); send(.leftMouseUp, CGPoint(x: frame.midX, y: frame.midY))
        settle()
    }

    private func go(_ page: HubPage) { click("page.\(page.rawValue)"); XCTAssertEqual(state.page, page); settle(0.4) }

    // MARK: Every choice

    func testNotchPage() {
        for item in SideItem.allCases {
            click("left.\(item)"); XCTAssertEqual(settings.left, item)
            click("right.\(item)"); XCTAssertEqual(settings.right, item)
        }
        click("preview.open"); XCTAssertTrue(state.showsOpenNotch); click("left.player"); XCTAssertFalse(state.showsOpenNotch, "shows what you are changing")
        click("hover.false"); XCTAssertFalse(settings.opensOnHover); click("hover.true"); XCTAssertTrue(settings.opensOnHover)
    }

    func testToolsPage() {
        go(.tools)
        for tool in HubTab.tools { click("tool.\(tool.rawValue)"); XCTAssertEqual(state.tool, tool); settle(0.1) }
        click("sceneTimers"); XCTAssertFalse(settings.showsSceneTimers)
        click("up.scenes"); XCTAssertEqual(settings.toolOrder, [.home, .shelf, .clips, .scenes, .actions]); settle(0.4)
        click("tool.shelf"); click("keepFiles"); XCTAssertFalse(settings.keepsFiles); XCTAssertFalse(model.shelf.keepsFiles)
        click("catchFiles"); XCTAssertFalse(settings.catchesFiles)
        click("tool.clips"); click("forget"); XCTAssertTrue(settings.forgetsDaily)
        click("tool.actions"); click("ask"); XCTAssertFalse(settings.asksFirst)
        click("tool.home"); click("home.player"); click("home.event"); click("home.timer"); XCTAssertEqual(settings.homeParts, [.timer], "one part stays")
        for tool in HubTab.tools { click("toggle.\(tool.rawValue)"); settle(0.1) }
        XCTAssertEqual(settings.tools.count, 1, "one tool stays")
        click("tool.actions"); click("goActions"); XCTAssertEqual(state.page, .actions)
    }

    func testActionsPage() {
        go(.actions)
        click("add.wifi"); XCTAssertEqual(settings.actions.count, 7, "seven fit")
        click("remove.keepAwake"); XCTAssertEqual(settings.actions.first, .darkMode); settle(0.4)
        click("add.lockScreen"); XCTAssertEqual(settings.actions.last, .lockScreen); settle(0.4)
        click("big.lockScreen"); XCTAssertEqual(settings.actions.first, .lockScreen); settle(0.4)
        for action in settings.actions { click("remove.\(action.rawValue)"); settle(0.35) }
        XCTAssertTrue(settings.actions.isEmpty)
        for action in QuickAction.allCases.prefix(7) { click("add.\(action.rawValue)"); settle(0.35) }
        XCTAssertEqual(settings.actions, Array(QuickAction.allCases.prefix(7)))
    }

    func testScenesPage() {
        go(.scenes)
        for scene in WorkScene.allCases { click("scene.\(scene)"); XCTAssertEqual(state.scene, scene); settle(0.3) }
        click("scene.study"); settle(0.3)
        for layout in SceneLayout.allCases { click("layout.\(layout)"); XCTAssertEqual(model.scenes[.study].layout, layout); settle(0.3) }
        click("layout.halves"); settle(0.3); click("spot.1"); XCTAssertEqual(state.spot, 1)
        click("app.Notes"); XCTAssertEqual(model.scenes[.study].apps, [.safari, .notes]); settle(0.3)
        click("scene.add"); XCTAssertEqual(model.scenes[.study].apps.count, 3); XCTAssertEqual(state.spot, 2); settle(0.4)
        click("scene.remove"); XCTAssertEqual(model.scenes[.study].apps, [.safari, .notes]); settle(0.4)
        click("scene.remove"); settle(0.4); XCTAssertEqual(model.scenes[.study].apps, [.notes]); XCTAssertNil(HitTargets.frames["w.scene.remove"], "a scene keeps one app")
        click("scene.timer"); XCTAssertFalse(model.scenes[.study].startsTimer); click("scene.icons"); XCTAssertTrue(model.scenes[.study].hidesIcons)
        click("scene.start"); settle(0.2); XCTAssertEqual(model.scenes.active, .study); XCTAssertTrue(rig.system.iconsHidden); XCTAssertFalse(model.timer.isRunning)
        click("scene.start"); XCTAssertNil(model.scenes.active); XCTAssertFalse(rig.system.iconsHidden)
    }

    func testDockPage() {
        go(.dock); let dock = model.dock.settings
        click("dock.live"); XCTAssertFalse(dock.playsLive); click("dock.peek"); XCTAssertFalse(dock.peeks)
        for size in DockPreviewSettings.Size.allCases { click("dock.size.\(size)"); XCTAssertEqual(dock.size, size) }
        click("dock.on"); XCTAssertFalse(dock.isOn); click("dock.live"); XCTAssertFalse(dock.playsLive, "nothing to choose while previews are off")
        click("dock.on"); XCTAssertTrue(dock.isOn)
        let saved = DockPreviewSettings(store: UserDefaults(suiteName: rig.suite)!)
        XCTAssertEqual([saved.isOn, saved.playsLive, saved.peeks], [true, false, false]); XCTAssertEqual(saved.size, .large)
    }

    func testPermissionsUpdateWhileTheWindowIsOpen() {
        rig.canSeeDock = false; rig.canSeeWindows = false; go(.general); settle(1.2)
        click("allow.accessibility"); XCTAssertEqual(rig.system.log.last, "ask accessibility")
        rig.canSeeDock = true; settle(1.5); XCTAssertNil(HitTargets.frames["w.allow.accessibility"], "allowed in System Settings, so the button goes away")
        click("allow.recording"); XCTAssertEqual(rig.system.log.last, "ask screenRecording")
        rig.canSeeWindows = true; settle(1.5); XCTAssertNil(HitTargets.frames["w.allow.recording"])
        for look in Look.allCases { click("look.\(look)"); XCTAssertEqual(settings.look, look) }
        click("look.night"); XCTAssertEqual(hub.window?.appearance?.name, .darkAqua); click("look.auto"); XCTAssertNil(hub.window?.appearance)
        click("menuBar"); XCTAssertFalse(settings.showsMenuBarIcon)
    }

    // MARK: Shortcut

    func testRecordingAShortcut() {
        go(.commands)
        for index in Example.commands.indices { click("example.\(index)"); XCTAssertEqual(state.example, index) }
        var log: [String] = [], isFree = true
        state.pauseShortcut = { log.append("pause") }; state.resumeShortcut = { log.append("resume") }
        state.useShortcut = { [settings] in if isFree { settings.shortcut = $0 }; return isFree }
        func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags) -> Bool {
            state.record(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                          characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
        }
        XCTAssertFalse(press(45, .option), "keys do nothing until you ask")
        click("record"); XCTAssertTrue(press(0, [])); XCTAssertTrue(state.isRecording, "a plain letter is refused"); XCTAssertNotNil(state.recordNote)
        XCTAssertTrue(press(49, [.control, .option])); XCTAssertEqual(settings.shortcut.label, "⌃⌥Space"); XCTAssertFalse(state.isRecording)
        isFree = false; click("record"); XCTAssertTrue(press(0, .command)); XCTAssertEqual(settings.shortcut.label, "⌃⌥Space"); XCTAssertNotNil(state.recordNote)
        click("record"); XCTAssertTrue(press(53, [])); XCTAssertFalse(state.isRecording)
        click("record"); go(.dock); XCTAssertFalse(state.isRecording, "leaving stops it")
        go(.commands); click("record"); hub.window!.close(); XCTAssertFalse(state.isRecording, "closing the window stops it")
        XCTAssertEqual(log, ["pause", "pause", "resume", "pause", "resume", "pause", "resume", "pause", "resume"])
    }

    func testARefusedShortcutKeepsTheOldOne() {
        let controller = rig.controller, taken = Shortcut(key: 111, modifiers: [.control, .option, .shift, .command])
        let other = HotKey(taken) {}; defer { other.remove() }
        XCTAssertTrue(controller.use(Shortcut(key: 109, modifiers: [.control, .option, .shift, .command]))); XCTAssertTrue(model.hotKeyWorks)
        let before = settings.shortcut
        if !controller.use(taken) { XCTAssertEqual(settings.shortcut, before); XCTAssertTrue(model.hotKeyWorks) }
    }

    // MARK: The example

    func testTheExampleNeverTouchesAnythingReal() {
        let example = Example.model(like: model)
        XCTAssertTrue(example.settings === settings); XCTAssertTrue(model.shelf.items.isEmpty); XCTAssertFalse(rig.system.isAwake)
        XCTAssertNotNil(example.ear); settings.left = .nothing; settings.right = .nothing; XCTAssertNil(example.ear, "it follows your settings at once")
        settings.width = 700; XCTAssertEqual(example.geometry.openSize.width, 700); XCTAssertEqual(rig.controller.geometry?.openSize.width, 700, "and so does the real notch")
        example.query = "physics"; XCTAssertEqual(example.results.map(\.title), ["Go to Physics lab"])
        for command in Example.commands { example.query = command.typed; XCTAssertFalse(example.results.isEmpty, command.typed) }
    }

    func testClosingAndOpeningAgainKeepsThePage() {
        go(.scenes); hub.window!.close(); settle(0.2); XCTAssertNil(hub.window)
        hub.open(); hub.window!.setFrameOrigin(NSPoint(x: -4000, y: 200)); settle(0.4); XCTAssertEqual(state.page, .scenes); XCTAssertNotNil(HitTargets.frames["w.scene.start"])
        hub.open(.general); XCTAssertEqual(state.page, .general)
        XCTAssertTrue(hub.window!.firstResponder === hub.window, "no blue ring until you press Tab")
    }

    /// Every closed window must really go away, or Hubon would grow each time you open it.
    func testClosedWindowsAreFreed() {
        final class Watched { weak var window: NSWindow?; init(_ window: NSWindow?) { self.window = window } }
        var old: [Watched] = []
        for page in HubPage.allCases {
            autoreleasepool {
                hub.open(page); hub.window!.setFrameOrigin(NSPoint(x: -4000, y: 200)); settle(0.3)
                old.append(Watched(hub.window)); hub.window!.close()
            }
        }
        settle(1.5)
        XCTAssertLessThanOrEqual(old.filter { $0.window != nil }.count, 1, "AppKit may hold on to the last one")
    }

    // MARK: Layout

    /// On every page, at the smallest and normal size, no two buttons may overlap and none may stick out sideways.
    func testNothingOverlapsAtAnySize() {
        rig.canSeeDock = false; rig.canSeeWindows = false
        for size in [HubWindowController.size, HubWindowController.smallest, CGSize(width: 1700, height: 1000)] {
            hub.window!.setContentSize(size); settle(0.3)
            for page in HubPage.allCases {
                state.page = page; settle(1.2)
                let frames = HitTargets.frames.filter { $0.key.hasPrefix("w.") && !$0.key.hasPrefix("w.spot") }.sorted { $0.key < $1.key }
                XCTAssertGreaterThan(frames.count, 8, "\(page)")
                for (index, one) in frames.enumerated() {
                    XCTAssertGreaterThanOrEqual(one.value.minX, 0, one.key); XCTAssertLessThanOrEqual(one.value.maxX, size.width, "\(one.key) at \(size)")
                    XCTAssertGreaterThanOrEqual(min(one.value.width, one.value.height), 28, "\(one.key) is too small to click")
                    for two in frames.dropFirst(index + 1) {
                        XCTAssertFalse(one.value.insetBy(dx: 1, dy: 1).intersects(two.value.insetBy(dx: 1, dy: 1)), "\(one.key) and \(two.key) overlap at \(size)")
                    }
                }
            }
        }
    }

    /// The menu bar icon must be one flat shape with a clear gap between the sun and the sea, on any background.
    func testMenuBarIcon() throws {
        XCTAssertTrue(MainMenu.sun.isTemplate)
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 180, pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        NSColor.white.set(); NSRect(x: 0, y: 0, width: 180, height: 180).fill()
        MainMenu.sun.draw(in: NSRect(x: 0, y: 0, width: 180, height: 180)); NSGraphicsContext.restoreGraphicsState()
        func isBlack(_ x: Int, _ y: Int) -> Bool { image.colorAt(x: x, y: y)!.brightnessComponent < 0.5 }
        XCTAssertTrue(isBlack(90, 50), "sun"); XCTAssertTrue(isBlack(90, 112), "first wave"); XCTAssertTrue(isBlack(90, 148), "second wave")
        XCTAssertFalse(isBlack(90, 97), "gap"); XCTAssertFalse(isBlack(90, 130), "gap"); XCTAssertFalse(isBlack(8, 8))
        XCTAssertGreaterThan(image.colorAt(x: 90, y: 97)!.alphaComponent, 0.99, "never cuts a hole in the menu bar")
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Caches/HubonPictures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "menu-bar.png"))
    }

    func testPictures() throws {
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Caches/HubonPictures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func save(_ name: String) throws {
            settle(0.7); let view = hub.window!.contentView!.superview!, image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: image)
            try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name + ".png"))
        }
        for look in [Look.day, .night] {
            settings.look = look
            for page in HubPage.allCases { state.page = page; try save("w-\(look)-\(page)") }
        }
        state.page = .notch; state.showsOpenNotch = true; settings.look = .day; try save("w-open")
        for (width, corners) in [(620.0, 48.0), (800, 14)] { settings.width = width; settings.corners = corners; try save("w-open-\(Int(width))") }
        settings.width = 680; settings.corners = 34
        state.page = .tools; for tool in HubTab.tools { state.tool = tool; try save("w-tools-\(tool)") }
        state.page = .scenes; for scene in WorkScene.allCases { state.scene = scene; try save("w-scenes-\(scene)") }
        hub.window!.setContentSize(HubWindowController.smallest)
        for page in HubPage.allCases { state.page = page; try save("w-small-\(page)") }
    }
}
