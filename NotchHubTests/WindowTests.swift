import XCTest
@testable import NotchHub

/// Uses the real window and views with a pretend mouse.
final class WindowTests: XCTestCase {
    var rig: Rig!
    var model: HubModel { rig.model }
    var state: Presentation { rig.model.presentation }

    override func setUp() async throws { rig = Rig() }
    override func tearDown() async throws { rig.tearDown(); rig = nil }

    // MARK: Hover

    func testHoverOpensAndLeavingCloses() {
        rig.hoverOpen()
        XCTAssertEqual(state, .open)
        rig.move(rig.away); rig.wait(0.2)
        XCTAssertEqual(state, .open)
        rig.wait(0.2)
        XCTAssertEqual(state, .closed)
        XCTAssertFalse(rig.controller.isTicking, "must be fully idle when closed")
        XCTAssertTrue(rig.controller.panel.ignoresMouseEvents)
    }

    func testRapidMovementNeverFlickers() {
        var changes = 0
        let old = model.presentationChanged
        model.presentationChanged = { changes += 1; old() }
        // Shaking the mouse across the notch: no single visit is long enough to open it.
        for _ in 0..<300 { rig.move(rig.notchPoint); rig.time += 0.03; rig.move(rig.away); rig.time += 0.03 }
        XCTAssertEqual(changes, 0)
        // Resting opens once. Shaking around the edge of the open panel never closes it.
        rig.hoverOpen()
        let edge = NSPoint(x: rig.screen.midX, y: rig.screen.maxY - 251)
        for _ in 0..<300 { rig.move(NSPoint(x: edge.x, y: edge.y - 6)); rig.wait(0.1); rig.move(NSPoint(x: edge.x, y: edge.y + 6)); rig.wait(0.05) }
        XCTAssertEqual(changes, 1)
    }

    func testEveryPointOfTheNotchOpensIncludingTheVeryTopEdge() {
        let notch = rig.controller.geometry!.notch
        for x in stride(from: -notch.width / 2 + 1, through: notch.width / 2 - 1, by: 8) {
            for y in [0.0, 1, 15, notch.height - 1] {
                rig.move(rig.away); rig.wait(0.5)
                rig.move(NSPoint(x: rig.screen.midX + x, y: rig.screen.maxY - y)); rig.wait(0.2)
                XCTAssertEqual(state, .open, "x \(x) y \(y)")
            }
        }
    }

    func testNothingOpensWhileAButtonIsHeld() {
        rig.buttons = 1
        rig.move(rig.notchPoint); rig.wait(1)
        XCTAssertEqual(state, .closed)
    }

    func testMessageUnderAStillMouseDoesNotOpen() {
        let besideNotch = NSPoint(x: rig.screen.midX - 130, y: rig.screen.maxY - 12)
        rig.move(besideNotch); rig.wait(1)
        model.show(flash: "checkmark", "Copied")
        rig.wait(1)
        rig.play("A", artist: "B", duration: 100, playing: true, position: 0)
        rig.wait(1)
        XCTAssertEqual(state, .closed)
    }

    func testClicksPassThroughEverywhereElse() {
        let panel = rig.controller.panel
        func blocks(_ x: CGFloat, _ y: CGFloat) -> Bool { rig.move(NSPoint(x: rig.screen.midX + x, y: rig.screen.maxY - y)); return !panel.ignoresMouseEvents }
        XCTAssertFalse(blocks(-130, 10), "menu bar beside the notch")
        XCTAssertFalse(blocks(0, 60), "just below the notch")
        XCTAssertFalse(blocks(300, 200), "inside the window, outside the shape")
        rig.move(rig.away); rig.wait(0.1); rig.hoverOpen()
        XCTAssertTrue(blocks(330, 240))
        XCTAssertFalse(blocks(350, 100), "the shadow must not eat clicks")
        XCTAssertFalse(blocks(0, 262))
    }

    func testTurningHoverOff() {
        model.toggleSetting(.openOnHover)
        rig.move(rig.notchPoint); rig.wait(1)
        XCTAssertEqual(state, .closed)
        rig.controller.hotKeyPressed()
        XCTAssertEqual(state, .open)
    }

    func testReturnsToTheSameViewOnlyForTenSeconds() {
        rig.hoverOpen(); model.show(.shelf)
        rig.move(rig.away); rig.wait(1); rig.hoverOpen()
        XCTAssertEqual(model.tab, .shelf)
        rig.move(rig.away); rig.wait(12); rig.hoverOpen()
        XCTAssertEqual(model.tab, .home)
    }

    // MARK: Keyboard

    func testShortcuts() {
        rig.controller.hotKeyPressed()
        XCTAssertEqual(model.tab, .command)
        XCTAssertFalse(rig.key("3"), "numbers must reach the text field")
        XCTAssertTrue(rig.key("", code: 125)); XCTAssertEqual(model.selection, 1)
        XCTAssertTrue(rig.key("", code: 126)); XCTAssertTrue(rig.key("", code: 126)); XCTAssertEqual(model.selection, 2)
        XCTAssertTrue(rig.key("2", modifiers: .command)); XCTAssertEqual(model.tab, .shelf)
        for (index, tab) in HubTab.main.enumerated() { XCTAssertTrue(rig.key("\(index + 1)")); XCTAssertEqual(model.tab, tab) }
        XCTAssertFalse(rig.key("9"))
        XCTAssertTrue(rig.key("\u{1B}", code: 53)); XCTAssertEqual(state, .closed)
        rig.controller.hotKeyPressed(); rig.controller.hotKeyPressed(); XCTAssertEqual(state, .closed)
        rig.controller.hotKeyPressed()
        XCTAssertTrue(rig.key("q", modifiers: .command), "Command-Q closes the panel, not the app"); XCTAssertEqual(state, .closed)
    }

    func testClickingElsewhereCloses() {
        rig.controller.hotKeyPressed(); rig.wait(5)
        XCTAssertEqual(state, .open)
        rig.controller.clickedElsewhere()
        XCTAssertEqual(state, .closed)
    }

    func testHalfTypedCommandIsNotLostBySlippingOff() {
        rig.hoverOpen(); model.show(.command); model.query = "note buy"
        rig.move(rig.away); rig.wait(3)
        XCTAssertEqual(state, .open)
        _ = rig.key("\u{1B}", code: 53)
        XCTAssertEqual(state, .closed); XCTAssertEqual(model.query, "")
    }

    func testHalfTypedCommandDoesNotKeepOtherViewsOpen() {
        rig.hoverOpen(); model.show(.command); model.query = "abc"; rig.click("tab.home")
        XCTAssertEqual(model.query, "")
        rig.move(rig.away); rig.wait(1)
        XCTAssertEqual(state, .closed)
    }

    /// The one test that briefly takes the real keyboard focus.
    func testTypingARealCommand() {
        rig.controller.takesKeyboard = true
        rig.controller.hotKeyPressed(); rig.settle(0.3)
        XCTAssertTrue(rig.controller.panel.isKeyWindow)
        XCTAssertTrue(rig.controller.panel.firstResponder is NSTextView, "the field should be ready for typing")
        for (text, code) in [("4", UInt16(21)), ("0", 29), ("\r", 36)] {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                rig.controller.panel.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: rig.controller.panel.windowNumber,
                                                                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
            }
            rig.settle()
            if text == "0" { XCTAssertEqual(model.query, "40") }
        }
        XCTAssertEqual(model.timer.total, 2400)
        XCTAssertEqual(model.tab, .home)
        rig.controller.close(); rig.settle(0.2)
        XCTAssertFalse(rig.controller.panel.isKeyWindow, "the keyboard must go back to your app")
        XCTAssertTrue(rig.controller.panel.isVisible)
    }

    // MARK: Every control

    func testTabsAndTimer() {
        rig.hoverOpen()
        for tab in HubTab.allCases { rig.click("tab.\(tab.rawValue)"); XCTAssertEqual(model.tab, tab) }
        rig.click("tab.home")
        for minutes in [5, 15, 25] {
            rig.click("\(minutes) min"); XCTAssertEqual(model.timer.total, minutes * 60)
            rig.click("+5"); XCTAssertEqual(model.timer.total, minutes * 60 + 300)
            rig.click("Stop"); XCTAssertFalse(model.timer.isRunning)
        }
    }

    func testPlayerControls() {
        var sent: [PlayerModel.Command] = [], seeks: [Double] = []
        model.player.sendCommand = { sent.append($0) }; model.player.sendPosition = { seeks.append($0) }
        rig.play("Video", artist: "Channel", app: "com.google.Chrome", duration: 1000, playing: true, position: 100)
        rig.hoverOpen()
        rig.click("player.toggle"); XCTAssertFalse(model.player.isPlaying)
        rig.click("player.previous"); rig.click("player.next")
        rig.click("player.back"); rig.click("player.forward"); rig.click("player.bar")
        XCTAssertEqual(sent, [.toggle, .previous, .next])
        XCTAssertEqual(seeks.count, 3)
        XCTAssertEqual(seeks[0], 90, accuracy: 1); XCTAssertEqual(seeks[1], 100, accuracy: 1)
        XCTAssertEqual(seeks[2], 500, accuracy: 8, "clicking the middle goes to the middle")
        rig.play("Live", artist: "", app: "com.apple.Safari", duration: 0, commands: [2]); rig.settle(0.8)
        XCTAssertNil(HitTargets.frames["player.next"]); XCTAssertNil(HitTargets.frames["player.forward"])
        rig.click("player.bar"); XCTAssertEqual(seeks.count, 3, "a live stream has nowhere to go")
    }

    func testQuickActions() {
        rig.hoverOpen(); rig.click("tab.actions")
        rig.click("action.keepAwake"); XCTAssertTrue(rig.system.isAwake); XCTAssertEqual(model.actions.status(.keepAwake), "On")
        rig.click("action.keepAwake"); XCTAssertFalse(rig.system.isAwake)
        rig.click("action.hideIcons"); XCTAssertTrue(rig.system.iconsHidden)
        rig.click("action.muteMic"); XCTAssertEqual(rig.system.micMuted, true)
        rig.click("action.darkMode"); rig.settle(0.1); XCTAssertTrue(rig.system.isDark); XCTAssertEqual(model.actions.status(.darkMode), "On")
        rig.click("action.newNote"); XCTAssertEqual(model.tab, .command); XCTAssertEqual(model.query, "note ")
        rig.click("tab.actions"); rig.click("action.screenshot")
        XCTAssertEqual(state, .closed, "must not be in the picture"); XCTAssertEqual(rig.system.log.last, "screenshot")
        rig.move(rig.away); rig.wait(1); rig.hoverOpen(); rig.click("action.pickColor")
        XCTAssertEqual(rig.pasteboard.string(forType: .string), "#8FD3E0")
        rig.move(rig.away); rig.wait(1); rig.hoverOpen(); rig.click("action.downloads"); XCTAssertEqual(rig.system.log.last, "downloads")
    }

    func testBlockedActionsSayWhatToDo() {
        rig.system.allowDark = false; rig.system.micMuted = nil
        rig.hoverOpen(); rig.click("tab.actions"); rig.click("action.darkMode"); rig.settle(0.1)
        XCTAssertEqual(model.actions.status(.darkMode), "Allow")
        XCTAssertEqual(model.actions.status(.muteMic), "No mic")
    }

    // MARK: Dock previews inside the notch

    func testEveryDockChoiceIsInTheNotch() {
        let settings = model.dock.settings
        rig.hoverOpen(); rig.click("tab.dock")
        rig.click("dock.live"); XCTAssertFalse(settings.playsLive)
        rig.click("dock.peek"); XCTAssertFalse(settings.peeks)
        for size in DockPreviewSettings.Size.allCases { rig.click("dock.size.\(size.rawValue)"); XCTAssertEqual(settings.size, size) }
        rig.click("dock.on"); XCTAssertFalse(settings.isOn)
        let saved = DockPreviewSettings(store: UserDefaults(suiteName: rig.suite)!)
        XCTAssertEqual([saved.isOn, saved.playsLive, saved.peeks], [false, false, false]); XCTAssertEqual(saved.size, .large)
        rig.click("dock.live"); XCTAssertFalse(settings.playsLive, "nothing to choose while previews are off")
        rig.click("dock.on"); XCTAssertTrue(settings.isOn)
    }

    func testPreviewsRunOnlyWhenOnAndAllowed() {
        let dock = model.dock
        dock.start(); XCTAssertTrue(dock.isRunning); XCTAssertNotNil(dock.controller)
        dock.settings.isOn = false; XCTAssertFalse(dock.isRunning); XCTAssertNil(dock.controller)
        dock.settings.isOn = true; XCTAssertTrue(dock.isRunning)
        rig.canSeeWindows = false; dock.refresh(); XCTAssertTrue(dock.isRunning, "without pictures it still switches windows")
        rig.canSeeDock = false; dock.refresh(); XCTAssertFalse(dock.isRunning)
    }

    func testSetupHappensInTheNotch() {
        rig.canSeeDock = false; rig.canSeeWindows = false; model.connectDock()
        rig.hoverOpen(); rig.click("tab.dock"); rig.settle(0.6)
        XCTAssertNil(HitTargets.frames["dock.on"])
        rig.click("dock.turnOn.Accessibility"); XCTAssertEqual(rig.system.log, ["ask accessibility"])
        rig.controller.close()
        rig.canSeeDock = true; model.dock.checkSwitches()
        XCTAssertEqual(model.ear, .flash(icon: "checkmark", text: "On")); XCTAssertEqual(state, .closed)
        rig.move(rig.away); rig.wait(1); rig.hoverOpen(); rig.settle(0.6)
        rig.click("dock.turnOn.Screen Recording"); XCTAssertEqual(rig.system.log.last, "ask screenRecording"); rig.settle(0.3)
        XCTAssertNotNil(HitTargets.frames["Reopen"], "macOS needs a restart for this one")
        rig.controller.close()
        rig.canSeeWindows = true; model.dock.checkSwitches()
        XCTAssertEqual(state, .open); XCTAssertEqual(model.tab, .dock); rig.settle(0.6)
        XCTAssertNotNil(HitTargets.frames["dock.on"]); XCTAssertTrue(model.dock.isRunning)
    }

    func testSetupContinuesOnceAfterMacOSRestartsTheApp() {
        let store = UserDefaults(suiteName: rig.suite)!
        store.set(true, forKey: "dock.isSettingUp"); model.connectDock()
        XCTAssertEqual(state, .open); XCTAssertEqual(model.tab, .dock)
        XCTAssertFalse(store.bool(forKey: "dock.isSettingUp"))
        rig.controller.close(); model.dock.stop(); model.dock.start()
        XCTAssertEqual(state, .closed, "only once")
    }

    func testOpeningTheNotchPutsTheBoxAway() async {
        let dock = model.dock; dock.start()
        let box = dock.controller!, icon = DockIcon(pid: 7, name: "App", frame: CGRect(x: 400, y: 8, width: 128, height: 128))
        var now = 1.0, mouse = CGPoint(x: 460, y: 60)
        box.mouseLocation = { mouse }; box.pressedButtons = { 0 }; box.clock = { now }; box.canCapture = { false }; box.canOpenNew = { _ in false }
        box.screens = { [CGRect(x: 0, y: 0, width: 1710, height: 1107)] }; box.dockSettings = { DockSettings(edge: .bottom, iconSize: 128) }
        box.iconAt = { _, _ in mouse.y < 200 ? icon : nil }; box.loadWindows = { _ in [] }
        for _ in 0..<20 { now += 0.02; box.mouseMoved(); try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(box.isVisible)
        mouse = CGPoint(x: 800, y: 700)
        rig.controller.hotKeyPressed()
        XCTAssertFalse(box.isVisible); XCTAssertEqual(state, .open)
    }

    func testTheBoxCanSendYouToSetup() {
        model.connectDock(); model.dock.controller!.turnOnRecording()
        XCTAssertEqual(state, .open); XCTAssertEqual(model.tab, .dock)
    }

    func testJumpingToAWindowByName() async {
        rig.controller.hotKeyPressed(); try? await Task.sleep(for: .milliseconds(100))
        model.query = "biology"; XCTAssertEqual(model.results.map(\.title), ["Go to Biology notes"]); XCTAssertEqual(model.results[0].detail, "Google Chrome")
        model.query = "chrome you"; XCTAssertEqual(model.results.map(\.title), ["Go to YouTube"])
        model.query = "messages"; XCTAssertEqual(model.results.map(\.title), ["Go to Messages"])
        model.query = "study"; XCTAssertEqual(model.results, [.scene(.study), .window(OpenWindow(id: 4, app: "Terminal", title: "study plan"))], "commands come first")
        model.query = "25"; XCTAssertEqual(model.results, [.timer(25)])
        model.query = "note biology"; XCTAssertEqual(model.results, [.note("biology")])
        model.query = "youtube"; model.runSelected()
        XCTAssertEqual(rig.system.log, ["focus 2"]); XCTAssertEqual(state, .closed); XCTAssertEqual(model.query, "")
        rig.controller.hotKeyPressed(); model.query = "dock previews on"; model.runSelected()
        XCTAssertFalse(model.dock.settings.isOn); XCTAssertEqual(model.tab, .dock)
    }

    func testDockPictures() throws {
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Caches/NotchHubPictures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func save(_ name: String) throws { rig.settle(0.7); try rig.image().representation(using: .png, properties: [:])!.write(to: folder.appending(path: name + ".png")) }
        rig.hoverOpen(); model.show(.dock); try save("30-dock")
        model.dock.settings.size = .large; model.dock.settings.peeks = false; model.dock.settings.playsLive = false; try save("31-dock-large")
        model.dock.settings.isOn = false; try save("32-dock-off")
        rig.canSeeDock = false; rig.canSeeWindows = false; model.dock.start(); try save("33-dock-setup")
        rig.canSeeDock = true; model.dock.refresh(); model.dock.turnOn(.screenRecording); try save("34-dock-reopen")
        model.show(.command); rig.settle(0.2); model.query = "study"; try save("35-command-window")
    }

    func testNotes() {
        rig.controller.hotKeyPressed(); model.query = "note buy milk"
        rig.click("result.0"); rig.settle(0.1)
        XCTAssertEqual(rig.system.log.last, "note:buy milk"); XCTAssertEqual(model.query, ""); XCTAssertEqual(model.actions.noteMessage, "Saved in Notes")
        rig.system.allowNotes = false; model.query = "note keep me"
        rig.click("result.0"); rig.settle(0.1)
        XCTAssertEqual(model.query, "note keep me", "a note that failed to save must not be lost")
    }

    func testScenes() {
        rig.hoverOpen(); rig.click("tab.scenes")
        for scene in WorkScene.allCases { rig.click("scene.\(scene.rawValue)"); rig.settle(0.1); XCTAssertEqual(model.scenes.active, scene) }
        XCTAssertTrue(model.timer.isRunning, "Study starts a timer")
        rig.system.outcome = .openedOnly; rig.click("scene.code"); rig.settle(0.1); XCTAssertTrue(model.scenes.needsAccess)
    }

    func testSettingsAreSaved() {
        rig.hoverOpen(); rig.click("tab.settings")
        for key in HubSettings.Key.allCases where key != .openAtLogin {
            rig.click("setting.\(key.rawValue)")
            XCTAssertFalse(HubSettings(defaults: UserDefaults(suiteName: rig.suite)!)[key], key.rawValue)
            rig.click("setting.\(key.rawValue)"); XCTAssertTrue(model.settings[key])
        }
    }

    func testClipsAndShelfControls() throws {
        model.clipboard.isOn = true
        for text in ["one", "two"] { rig.pasteboard.clearContents(); rig.pasteboard.setString(text, forType: .string); model.clipboard.check() }
        rig.hoverOpen(); rig.click("tab.clips"); rig.click("clip.one")
        XCTAssertEqual(rig.pasteboard.string(forType: .string), "one")
        let files = try sampleFiles(3)
        model.shelf.add(files); rig.click("tab.shelf")
        rig.click("remove.\(files[1].lastPathComponent)"); XCTAssertEqual(model.shelf.items.count, 2)
        rig.click("Undo"); XCTAssertEqual(model.shelf.items.count, 3)
        rig.click("Clear"); XCTAssertEqual(model.shelf.items.count, 0)
        rig.click("Undo"); XCTAssertEqual(model.shelf.items.count, 3)
    }

    private func sampleFiles(_ count: Int) throws -> [URL] {
        let names = ["Bio lab report.pdf", "Screenshot 6.14 PM.png", "Essay sources.zip", "A really long file name that goes on and on forever.txt", "e.txt", "f.txt", "g.txt"]
        let folder = FileManager.default.temporaryDirectory.appending(path: "NotchHubTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return try names.prefix(count).map { let url = folder.appending(path: $0); try Data("x".utf8).write(to: url); return url }
    }

    // MARK: Nothing may cover a button

    /// Presses five spots on every button of the screen that is showing, and checks that the right button gets
    /// each press. It lets go somewhere else, so nothing is ever run.
    private func pressEverything(_ screen: String, _ count: inout Int, file: StaticString = #filePath, line: UInt = #line) {
        let panel = rig.controller.panel, height = panel.contentView!.bounds.height
        func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x, y: height - point.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        for (name, frame) in HitTargets.frames.sorted(by: { $0.key < $1.key })
        where name != "command.field" && name != "player.bar" && !name.hasPrefix("file.") {
            let inside = frame.insetBy(dx: frame.width * 0.2, dy: frame.height * 0.2)
            for point in [CGPoint(x: frame.midX, y: frame.midY), CGPoint(x: inside.minX, y: inside.minY), CGPoint(x: inside.maxX, y: inside.minY),
                          CGPoint(x: inside.minX, y: inside.maxY), CGPoint(x: inside.maxX, y: inside.maxY)] {
                rig.move(panel.convertPoint(toScreen: NSPoint(x: point.x, y: height - point.y)))
                XCTAssertFalse(panel.ignoresMouseEvents, "\(screen): clicks fall through \(name)", file: file, line: line)
                // SwiftUI doesn't always report a press that is cancelled right away, though real clicks always count
                // (see the fast click tests). A covered button fails every time, so only that is a failure.
                var got: CGRect?
                for _ in 0..<6 where got == nil {
                    HitTargets.pressed = nil
                    send(.leftMouseDown, point)
                    for _ in 0..<20 where HitTargets.pressed == nil { rig.settle(0.004) }
                    got = HitTargets.pressed
                    send(.leftMouseDragged, CGPoint(x: 10, y: 290)); send(.leftMouseUp, CGPoint(x: 10, y: 290)); rig.settle(0.004)
                    for _ in 0..<50 where HitTargets.isDown { rig.settle(0.004) }
                }
                guard let got, abs(got.midX - frame.midX) < 4, abs(got.midY - frame.midY) < 4 else {
                    XCTFail("\(screen): \(name) is blocked at \(Int(point.x)),\(Int(point.y)), got \(got.map { "\($0)" } ?? "nothing")", file: file, line: line)
                    break
                }
                count += 1
            }
        }
    }

    private func check(_ name: String, _ count: inout Int) { rig.settle(0.6); pressEverything(name, &count) }

    func testEveryButtonCanBePressedOnEmptyScreens() {
        var count = 0
        rig.hoverOpen()
        for tab in HubTab.allCases { model.show(tab); check("empty \(tab)", &count) }
        print("PRESSED \(count) spots"); XCTAssertGreaterThan(count, 200)
    }

    func testEveryButtonCanBePressedOnFullScreens() throws {
        var count = 0
        rig.hoverOpen()
        model.shelf.add(try sampleFiles(4)); model.clipboard.isOn = true
        for text in ["one", "two", "three", "four"] { rig.pasteboard.clearContents(); rig.pasteboard.setString(text, forType: .string); model.clipboard.check() }
        rig.play("Movie", artist: "Studio", app: "com.google.Chrome", duration: 1200, position: 100, wideArt: true)
        model.timer.start(minutes: 25)
        model.calendar.preview(.granted, NextEvent(title: "Study group", start: .now + 770, end: .now + 4000, link: URL(string: "https://zoom.us/j/1")))
        for tab in HubTab.allCases { model.show(tab); check("full \(tab)", &count) }
        print("PRESSED \(count) spots"); XCTAssertGreaterThan(count, 200)
    }

    func testEveryButtonCanBePressedInEveryDockState() {
        var count = 0
        let settings = model.dock.settings
        rig.hoverOpen(); model.show(.dock)
        settings.size = .large; check("dock, large", &count)
        settings.peeks = false; settings.playsLive = false; check("dock, no peek", &count)
        settings.isOn = false; rig.settle(0.6)
        for name in ["dock.live", "dock.peek", "dock.size.S", "dock.size.M", "dock.size.L"] { HitTargets.frames[name] = nil }     // switched off on purpose
        check("dock, off", &count); settings.isOn = true
        rig.canSeeWindows = false; model.dock.refresh(); check("dock, one switch", &count)
        rig.canSeeDock = false; model.dock.refresh(); check("dock, two switches", &count)
        model.clipboard.isOn = false; model.show(.clips); check("clips, off", &count)
        rig.system.outcome = .openedOnly; model.show(.scenes); model.start(.code); rig.settle(0.2); check("scenes, needs access", &count)
        print("PRESSED \(count) spots"); XCTAssertGreaterThan(count, 200)
    }

    /// Real clicks, as fast as they can come. Every single one has to count.
    func testNoFastClickGetsLost() {
        rig.hoverOpen(); rig.click("tab.dock"); rig.settle(0.5)
        for turn in 1...30 {
            rig.click("dock.live"); XCTAssertEqual(model.dock.settings.playsLive, turn % 2 == 0, "click \(turn)")
        }
        for _ in 1...10 { for tab in HubTab.main { rig.click("tab.\(tab.rawValue)"); XCTAssertEqual(model.tab, tab) } }
    }

    /// You press, change your mind and slide off. Nothing may run, and the very next click has to count.
    func testSlidingOffAButtonNeverSwallowsTheNextClick() {
        rig.hoverOpen(); rig.click("tab.dock"); rig.settle(0.5)
        let panel = rig.controller.panel, height = panel.contentView!.bounds.height, settings = model.dock.settings
        func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x, y: height - point.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        var lost: [String] = []
        for (label, off) in [("inside the panel", CGPoint(x: 300, y: 232)), ("outside the panel", CGPoint(x: 10, y: 290))] {
            for turn in 0..<30 {
                let frame = HitTargets.frames["dock.live"]!, point = CGPoint(x: frame.midX, y: frame.midY)
                let before = settings.playsLive
                send(.leftMouseDown, point); rig.settle(turn % 2 == 0 ? 0.004 : 0.08)
                send(.leftMouseDragged, off); send(.leftMouseUp, off)
                rig.settle([0.004, 0.05, 0.2][turn % 3])
                XCTAssertEqual(settings.playsLive, before, "sliding off must not run it")
                rig.click("dock.live")
                if settings.playsLive == before { lost.append("\(label) \(turn)") }
            }
        }
        XCTAssertEqual(lost, [])
    }

    /// The way you use it: from every screen, click to every other screen.
    func testEveryTabWorksFromEveryScreen() {
        rig.hoverOpen()
        for from in HubTab.allCases {
            for to in HubTab.allCases where to != from {
                model.show(from); rig.settle(0.35)
                rig.click("tab.\(to.rawValue)")
                XCTAssertEqual(model.tab, to, "from \(from) to \(to)")
            }
        }
    }

    // MARK: Highlights

    /// Average brightness of a control, from the pixels really drawn.
    private func brightness(_ frame: CGRect) -> Double {
        let image = rig.image(), scale = Double(image.pixelsWide) / NotchGeometry.windowSize.width
        var total = 0.0, count = 0.0
        for x in stride(from: frame.minX + 1, to: frame.maxX - 1, by: 1.5) {
            for y in stride(from: frame.minY + 1, to: frame.maxY - 1, by: 1.5) {
                if let color = image.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) {
                    total += color.redComponent + color.greenComponent + color.blueComponent; count += 3
                }
            }
        }
        return total / max(count, 1)
    }

    private func point(at frame: CGRect) -> NSPoint {
        let window = rig.controller.panel.frame
        return NSPoint(x: window.minX + frame.midX, y: window.maxY - frame.midY)
    }

    func testEveryControlLightsUpAtOnceAndGoesDarkAgain() throws {
        model.shelf.add(try sampleFiles(3)); model.clipboard.isOn = true
        for text in ["one", "two", "three"] { rig.pasteboard.clearContents(); rig.pasteboard.setString(text, forType: .string); model.clipboard.check() }
        rig.play("A", artist: "B", duration: 200, playing: false, position: 10)
        rig.system.isAwake = true
        rig.hoverOpen()
        let blank = NSPoint(x: rig.screen.midX, y: rig.screen.maxY - 40)
        var checked = 0
        for tab in HubTab.allCases {
            rig.move(blank); model.show(tab); rig.settle(0.5)
            for (name, frame) in HitTargets.frames where name != "command.field" && name != "player.bar" {
                let before = brightness(frame)
                rig.move(point(at: frame))          // one movement, with no waiting for a timer
                rig.settle(0.02)
                XCTAssertGreaterThan(abs(brightness(frame) - before), 0.015, "\(name) in \(tab) did not light up")
                rig.move(blank); rig.settle(0.2)
                XCTAssertEqual(brightness(frame), before, accuracy: 0.004, "\(name) in \(tab) stayed lit")
                checked += 1
            }
        }
        print("HIGHLIGHTS checked \(checked) controls")
        XCTAssertGreaterThan(checked, 60)
    }

    func testBoxesThatAppearUnderAStillMouseLightUp() {
        rig.hoverOpen(); model.show(.settings); rig.settle(0.5)
        let target = HitTargets.frames["setting.showMusic"]!
        model.show(.home); rig.settle(0.3)
        rig.move(point(at: target)); model.show(.settings); rig.settle(0.5)
        let lit = brightness(HitTargets.frames["setting.showMusic"]!)
        rig.move(NSPoint(x: rig.screen.midX, y: rig.screen.maxY - 40)); rig.settle(0.25)
        XCTAssertGreaterThan(lit - brightness(HitTargets.frames["setting.showMusic"]!), 0.015)
    }

    func testRowsScrolledOutOfSightStayDark() {
        let target = HoverTarget()
        target.frame = CGRect(x: 0, y: 200, width: 100, height: 46)
        target.visibleArea = CGRect(x: 0, y: 50, width: 100, height: 160)
        target.update(CGPoint(x: 50, y: 205)); XCTAssertTrue(target.isHovering)
        target.update(CGPoint(x: 50, y: 230)); XCTAssertFalse(target.isHovering)
    }

    // MARK: Drag and drop

    func testDraggingAFileIn() throws {
        rig.buttons = 1
        rig.mouse = rig.away; rig.controller.followDrag(); XCTAssertEqual(state, .closed)
        rig.mouse = NSPoint(x: rig.screen.midX + 60, y: rig.screen.maxY - 50); rig.controller.followDrag(); XCTAssertEqual(state, .drop)
        XCTAssertFalse(rig.controller.panel.ignoresMouseEvents)
        rig.mouse = rig.away; rig.wait(0.1); XCTAssertEqual(state, .closed)
        rig.mouse = rig.notchPoint; rig.controller.followDrag()
        XCTAssertTrue(rig.controller.dropped(try sampleFiles(2)))
        XCTAssertEqual(state, .open); XCTAssertEqual(model.tab, .shelf); XCTAssertEqual(model.shelf.items.count, 2)
    }

    func testLettingGoOutsideTheTargetResets() {
        rig.buttons = 1; rig.mouse = rig.notchPoint; rig.controller.followDrag()
        rig.buttons = 0; rig.controller.dragEnded(); rig.settle(0.4)
        XCTAssertEqual(state, .closed)
    }

    // MARK: Timer finishing

    func testFinishedTimer() {
        var now = Date.now
        model.timer.clock = { now }
        model.timer.start(minutes: 25); now += 1501; model.timer.tick()
        XCTAssertEqual(state, .done); XCTAssertEqual(rig.system.log, ["sound"])
        rig.click("5 more"); XCTAssertEqual(state, .closed); XCTAssertTrue(model.timer.isRunning)
        now += 400; model.timer.tick(); rig.click("Done"); XCTAssertEqual(state, .closed); XCTAssertFalse(model.timer.isDone)
        // If you are using the panel, it waits until you are finished.
        rig.move(rig.away); rig.wait(1); rig.hoverOpen(); model.timer.start(minutes: 1); now += 61; model.timer.tick()
        XCTAssertEqual(state, .open)
        rig.move(rig.away); rig.wait(1); XCTAssertEqual(state, .done)
    }

    // MARK: Layout, pictures and endurance

    func testNothingIsCutOffOrHiddenBehindTheNotch() throws {
        model.shelf.add(try sampleFiles(4)); model.clipboard.isOn = true
        rig.pasteboard.clearContents(); rig.pasteboard.setString("x", forType: .string); model.clipboard.check()
        rig.play("A very long song title that will never fit in here", artist: "Someone", duration: 200, playing: true, position: 10)
        rig.hoverOpen()
        let width = NotchGeometry.windowSize.width, notch = rig.controller.geometry!.notch
        let shape = CGRect(x: (width - 680) / 2, y: 0, width: 680, height: 252)
        let hidden = CGRect(x: (width - notch.width) / 2, y: 0, width: notch.width, height: notch.height)
        for tab in HubTab.allCases {
            model.show(tab); rig.settle(0.5)
            XCTAssertGreaterThan(HitTargets.frames.count, 7, tab.rawValue)
            for (name, frame) in HitTargets.frames {
                XCTAssertTrue(shape.insetBy(dx: -0.5, dy: -0.5).contains(frame), "\(name) \(frame) sticks out in \(tab)")
                XCTAssertFalse(hidden.insetBy(dx: 1, dy: 1).intersects(frame), "\(name) is behind the notch")
                XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), name == "player.bar" ? 15.9 : 27.9, "\(name) is too small to click")
            }
        }
    }

    func testPictures() throws {
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Caches/NotchHubPictures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func save(_ name: String) throws { rig.settle(0.6); try rig.image().representation(using: .png, properties: [:])!.write(to: folder.appending(path: name + ".png")) }
        try save("01-closed")
        rig.hoverOpen(); try save("02-home-empty")
        rig.play("Slow Tide", artist: "Marlow Kay", duration: 222, playing: true, position: 84)
        model.timer.start(minutes: 25); try save("03-home")
        model.show(.shelf); try save("04-shelf-empty")
        model.shelf.add(try sampleFiles(4)); try save("05-shelf")
        model.show(.clips); try save("06-clips-empty")
        model.clipboard.isOn = true
        for text in ["Meet at the library at 6:55", "xcodebuild -scheme NotchHub", "#2C7F8C", "https://developer.apple.com/documentation", "Mitochondria turn glucose into ATP"] {
            rig.pasteboard.clearContents(); rig.pasteboard.setString(text, forType: .string); model.clipboard.check()
        }
        try save("07-clips")
        model.show(.actions); model.actions.toggle(.keepAwake); try save("08-actions")
        model.show(.scenes); try save("09-scenes")
        model.show(.command); try save("10-command")
        model.query = "note buy milk"; try save("11-command-note")
        model.query = "zzz"; try save("12-command-none")
        model.show(.settings); model.query = ""; try save("13-settings")
        rig.move(rig.away); rig.wait(1); rig.settle(1.7); try save("14-ears-both")
        model.timer.stop(); try save("15-ears-music")
        rig.play("Movie", app: "com.google.Chrome", wideArt: true); rig.settle(0.5); try save("24-ears-movie")
        model.timer.start(minutes: 599); rig.settle(0.5); try save("25-ears-long-timer"); model.timer.stop()
        model.show(flash: "checkmark", "Copied"); rig.settle(0.5); try save("26-ears-copied"); rig.settle(1.6)
        rig.play(nil)
        model.timer.start(minutes: 25); try save("16-ears-timer")
        rig.buttons = 1; rig.mouse = rig.notchPoint; rig.controller.followDrag(); try save("17-drop"); rig.buttons = 0
        var now = Date.now; model.timer.clock = { now }; model.presentation = .closed; now += 1600; model.timer.tick(); try save("18-done")
    }

    /// Film strips of the real motion, for checking by eye.
    func testFilmStrips() throws {
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Caches/NotchHubPictures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        rig.play("Slow Tide", artist: "Marlow Kay", duration: 222, playing: true, position: 84); rig.settle(0.6)
        func film(_ name: String, _ change: () -> Void) throws {
            var frames: [(Double, NSBitmapImageRep)] = []
            let start = CACurrentMediaTime(); change()
            while CACurrentMediaTime() - start < 0.55 { rig.settle(0.012); frames.append((CACurrentMediaTime() - start, rig.image())) }
            for (index, moment) in [0.04, 0.1, 0.16, 0.24, 0.34, 0.5].enumerated() {
                let nearest = frames.min { abs($0.0 - moment) < abs($1.0 - moment) }!
                try nearest.1.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "film-\(name)-\(index).png"))
            }
        }
        try film("open") { rig.controller.open() }
        try film("tab") { model.show(.actions) }
        try film("close") { rig.controller.close() }
        XCTAssertEqual(state, .closed)
    }

    func testPermissionPictures() throws {
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Caches/NotchHubPictures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func save(_ name: String) throws { rig.settle(0.6); try rig.image().representation(using: .png, properties: [:])!.write(to: folder.appending(path: name + ".png")) }
        rig.hoverOpen(); rig.settle(0.6)
        let event = NextEvent(title: "Chemistry study group with everyone", start: .now + 770, end: .now + 4000, link: URL(string: "https://zoom.us/j/1"))
        rig.play("Lofi radio", artist: "", app: "com.apple.Safari", duration: 0, commands: [2]); model.calendar.preview(.denied, nil); try save("20-live-no-cover")
        rig.play("How notches are made, the full documentary", artist: "Some Channel", app: "com.google.Chrome", duration: 1260, position: 400, commands: [2, 24], wideArt: true); model.calendar.preview(.granted, event); try save("21-video-event")
        rig.play("A very long song title that never fits", artist: "An artist with a long name too", duration: 4000, position: 3700); model.timer.start(minutes: 600); model.calendar.preview(.granted, event); try save("22-long-everything")
        rig.play(nil); model.calendar.preview(.granted, nil); try save("23-nothing")
        model.timer.stop(); model.show(.clips); model.clipboard.preview(.notAsked); try save("24-clips-ask")
        model.clipboard.preview(.needsAllow); try save("25-clips-allow")
        rig.system.outcome = .openedOnly; model.show(.scenes); rig.click("scene.code"); try save("26-scenes-allow")
        model.show(.command); model.moveSelection(1); try save("27-command-second")
    }

    func testFiveHundredOpensDoNotLeak() {
        func memory() -> Double {
            var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
            return Double(info.phys_footprint) / 1_048_576
        }
        func cycle(_ index: Int) {
            autoreleasepool {
                rig.hoverOpen(); model.show(HubTab.allCases[index % HubTab.allCases.count]); rig.settle(0.012)
                rig.move(rig.away); rig.wait(0.5); rig.settle(0.012)
                XCTAssertEqual(state, .closed)
            }
        }
        for index in 0..<100 { cycle(index) }
        rig.settle(1); let start = memory()
        for index in 0..<500 { cycle(index) }
        rig.settle(1); let grown = memory() - start
        print("MEMORY start \(Int(start)) MB, grew \(String(format: "%.1f", grown)) MB over 500 opens")
        XCTAssertLessThan(grown, 15)
    }
}
