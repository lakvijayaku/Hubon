import XCTest
@testable import Hubon

final class LogicTests: XCTestCase {
    var defaults: UserDefaults!
    var suite = ""

    override func setUp() async throws {
        suite = "notchhub.logic." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)
    }
    override func tearDown() async throws { UserDefaults.standard.removePersistentDomain(forName: suite) }

    // MARK: Hover

    func testSweepingPastNeverOpens() {
        var hover = HoverMachine()
        XCTAssertNil(hover.whileClosed(zone: .notch, moved: true, allowed: true, now: 0))
        XCTAssertNil(hover.whileClosed(zone: .notch, moved: true, allowed: true, now: 0.05))
        XCTAssertNil(hover.whileClosed(zone: .outside, moved: true, allowed: true, now: 0.09))
        XCTAssertNil(hover.whileClosed(zone: .outside, moved: false, allowed: true, now: 5))
    }

    func testRestingOpensAndEarsAreSlower() {
        var hover = HoverMachine()
        _ = hover.whileClosed(zone: .notch, moved: true, allowed: true, now: 0)
        XCTAssertEqual(hover.whileClosed(zone: .notch, moved: false, allowed: true, now: 0.11), .open)
        var ears = HoverMachine()
        _ = ears.whileClosed(zone: .ears, moved: true, allowed: true, now: 0)
        XCTAssertNil(ears.whileClosed(zone: .ears, moved: false, allowed: true, now: 0.2))
        XCTAssertEqual(ears.whileClosed(zone: .ears, moved: false, allowed: true, now: 0.31), .open)
    }

    func testNotchGrowingUnderAStillMouseNeverOpens() {
        var hover = HoverMachine()
        for time in stride(from: 0.0, to: 5, by: 0.03) {
            XCTAssertNil(hover.whileClosed(zone: .ears, moved: false, allowed: true, now: time))
        }
    }

    func testSlippingOffTheEdgeIsForgiven() {
        var hover = HoverMachine()
        hover.didOpen(mouseInside: true)
        XCTAssertNil(hover.whileOpen(inside: false, hold: false, now: 0))
        XCTAssertNil(hover.whileOpen(inside: false, hold: false, now: 0.2))
        XCTAssertNil(hover.whileOpen(inside: true, hold: false, now: 0.25))
        XCTAssertNil(hover.whileOpen(inside: false, hold: false, now: 0.3))
        XCTAssertEqual(hover.whileOpen(inside: false, hold: false, now: 0.6), .close)
    }

    func testKeyboardOpenWaitsForTheMouse() {
        var hover = HoverMachine()
        hover.didOpen(mouseInside: false)
        XCTAssertNil(hover.whileOpen(inside: false, hold: false, now: 0))
        XCTAssertNil(hover.whileOpen(inside: false, hold: false, now: 100))
        XCTAssertNil(hover.whileOpen(inside: true, hold: false, now: 101))
        XCTAssertNil(hover.whileOpen(inside: false, hold: false, now: 102))
        XCTAssertEqual(hover.whileOpen(inside: false, hold: false, now: 102.3), .close)
    }

    func testEscDoesNotReopenUntilTheMouseLeaves() {
        var hover = HoverMachine()
        hover.didOpen(mouseInside: true)
        hover.didClose(mouseInside: true)
        for time in stride(from: 0.0, to: 3, by: 0.05) { XCTAssertNil(hover.whileClosed(zone: .notch, moved: true, allowed: true, now: time)) }
        _ = hover.whileClosed(zone: .outside, moved: true, allowed: true, now: 4)
        _ = hover.whileClosed(zone: .notch, moved: true, allowed: true, now: 5)
        XCTAssertEqual(hover.whileClosed(zone: .notch, moved: false, allowed: true, now: 5.2), .open)
    }

    // MARK: Commands

    func testMinutes() {
        for (text, minutes) in ["25": 25, "5m": 5, "25 min": 25, "25 Minutes": 25, "2h": 120, "1h 30m": 90, "1h30": 90,
                                "1:30": 90, "1 hour": 60, "600": 600] {
            XCTAssertEqual(Command.minutes(in: text), minutes, text)
        }
        for text in ["", "0", "601", "9999", "-5", "25 apples", "h", "1:3", "abc", "²"] { XCTAssertNil(Command.minutes(in: text), text) }
    }

    func testMatches() {
        XCTAssertEqual(Command.matches(for: " 40 "), [.timer(40)])
        XCTAssertEqual(Command.matches(for: "Note buy milk"), [.note("buy milk")])
        XCTAssertEqual(Command.matches(for: "study"), [.scene(.study)])
        XCTAssertEqual(Command.matches(for: "awake"), [.action(.keepAwake)])
        XCTAssertEqual(Command.matches(for: "dark"), [.action(.darkMode)])
        XCTAssertEqual(Command.matches(for: "settings"), [.customize])
        XCTAssertEqual(Command.matches(for: "shelf", tools: [.home]), [], "a tool you turned off is not offered")
        XCTAssertEqual(Command.matches(for: "").count, 3)
        XCTAssertEqual(Command.matches(for: "zzz"), [])
        for command in Command.suggestions where command != .action(.newNote) { XCTAssertTrue(Command.matches(for: command.title).contains(command), command.title) }
    }

    // MARK: Timer

    func testTimerCountsAddsAndFinishesOnce() {
        let timer = TimerModel(defaults: defaults)
        var now = Date(timeIntervalSince1970: 1000), finished = 0
        timer.clock = { now }
        timer.onFinish = { finished += 1 }
        timer.start(minutes: 25)
        XCTAssertEqual(timer.label, "25:00")
        now += 48; timer.tick()
        XCTAssertEqual(timer.label, "24:12")
        timer.addFive()
        XCTAssertEqual(timer.label, "29:12")
        now += 7200; timer.tick(); timer.tick()     // for example, the Mac was asleep
        XCTAssertEqual(finished, 1)
        XCTAssertTrue(timer.isDone)
        XCTAssertFalse(timer.isRunning)
        timer.addFive()
        XCTAssertEqual(timer.label, "5:00")
        XCTAssertFalse(timer.isDone)
        timer.stop()
        XCTAssertEqual(TimerModel.label(4800), "1:20:00")
    }

    func testTimerSurvivesQuitting() {
        let now = Date(timeIntervalSince1970: 1000)
        let first = TimerModel(defaults: defaults)
        first.clock = { now }
        first.start(minutes: 10)
        let second = TimerModel(defaults: defaults)
        second.clock = { now + 60 }
        second.restore()
        XCTAssertEqual(second.label, "9:00")
        XCTAssertEqual(second.fraction, 0.9, accuracy: 0.001)
        let late = TimerModel(defaults: defaults)
        late.clock = { now + 9000 }
        late.restore()
        XCTAssertFalse(late.isRunning)
        first.stop(); second.stop()
    }

    // MARK: Calendar

    func testCountdownWords() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_767_005_000 - 1_767_005_000.truncatingRemainder(dividingBy: 86400) + 36000)   // 10:00
        func words(_ minutes: Double) -> String { CalendarModel.countdown(to: now + minutes * 60, now: now, calendar: calendar) }
        XCTAssertEqual(words(13), "In 13 min")
        XCTAssertEqual(words(0.5), "In 1 min")
        XCTAssertEqual(words(-3), "Now")
        XCTAssertEqual(words(60), "In 1 hr")
        XCTAssertEqual(words(95), "In 1 hr 35 min")
        XCTAssertEqual(words(60 * 20), "Tomorrow")
    }

    func testNextEventPicking() {
        let now = Date(timeIntervalSince1970: 10_000)
        func event(_ name: String, _ start: Double, _ end: Double) -> NextEvent { NextEvent(title: name, start: now + start * 60, end: now + end * 60) }
        let events = [event("later", 90, 120), event("just began", -4, 30), event("long ago", -50, 30), event("over", -5, -1)]
        XCTAssertEqual(CalendarModel.pick(events, now: now)?.title, "just began")
        XCTAssertNil(CalendarModel.pick([], now: now))
        let model = CalendarModel()
        model.next = event("soon", 4.5, 60)
        XCTAssertEqual(model.earText(now: now), "5 min")
        model.next = event("not yet", 6, 60)
        XCTAssertNil(model.earText(now: now))
        model.next = event("now", 0, 60)
        XCTAssertEqual(model.earText(now: now), "Now")
    }

    func testMeetingLinks() {
        XCTAssertEqual(CalendarModel.meetingLink(in: [nil, "Join https://us02web.zoom.us/j/123?pwd=a now"])?.host(), "us02web.zoom.us")
        XCTAssertNotNil(CalendarModel.meetingLink(in: ["https://meet.google.com/abc-defg-hij"]))
        for bad in ["https://evilzoom.us/j/1", "https://zoom.us.evil.com/j/1", "http://zoom.us/j/1", "https://example.com", "no link"] {
            XCTAssertNil(CalendarModel.meetingLink(in: [bad]), bad)
        }
    }

    // MARK: Clipboard

    func testClipKinds() {
        XCTAssertEqual(ClipboardModel.kind(of: "#2C7F8C"), .color("#2C7F8C"))
        XCTAssertEqual(ClipboardModel.kind(of: " https://apple.com/mac "), .link("https://apple.com/mac"))
        XCTAssertEqual(ClipboardModel.kind(of: "see https://apple.com"), .text("see https://apple.com"))
        XCTAssertEqual(ClipboardModel.kind(of: "#1 fan"), .text("#1 fan"))
    }

    func testClipboardRemembersOrdersAndSkipsPasswords() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ClipboardModel(pasteboard: board)
        var copies = 0
        model.onCopy = { copies += 1 }
        model.isOn = true
        func copy(_ text: String, secret: Bool = false) {
            board.clearContents()
            board.setString(text, forType: .string)
            if secret { board.setString("", forType: .init(ClipboardModel.secret[0])) }
            model.check()
        }
        copy("one"); copy("two"); copy("one"); copy("hunter2", secret: true); copy("   ")
        XCTAssertEqual(model.clips.map(\.title), ["one", "two"])
        XCTAssertEqual(copies, 3)
        model.copy(model.clips[1])
        XCTAssertEqual(board.string(forType: .string), "two")
        model.check()
        XCTAssertEqual(copies, 3, "our own copy must not count as a new one")
        for number in 0..<50 { copy("item \(number)") }
        XCTAssertEqual(model.clips.count, ClipboardModel.limit)
        model.isOn = false
        XCTAssertTrue(model.clips.isEmpty)
    }

    func testClipboardKeepsExactText() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ClipboardModel(pasteboard: board)
        model.isOn = true
        let text = "  indented\n\tcode 👩‍💻\n"
        board.clearContents(); board.setString(text, forType: .string); model.check()
        model.copy(model.clips[0])
        XCTAssertEqual(board.string(forType: .string), text)
        model.isOn = false
    }

    // MARK: Shelf

    func testShelfFollowsFilesAndNeverTouchesThem() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try ["a.txt", "b.txt", "c.txt"].map { name in
            let url = folder.appending(path: name); try Data("hi".utf8).write(to: url); return url
        }
        let shelf = ShelfModel(defaults: defaults)
        shelf.add(files); shelf.add([files[0]])
        XCTAssertEqual(shelf.items.map(\.name), ["a.txt", "b.txt", "c.txt"])
        shelf.remove(shelf.items[1])
        XCTAssertEqual(shelf.items.count, 2)
        shelf.undo()
        XCTAssertEqual(shelf.items.map(\.name), ["a.txt", "b.txt", "c.txt"])
        shelf.clear(); shelf.undo()
        XCTAssertEqual(shelf.items.count, 3)
        XCTAssertTrue(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        try FileManager.default.removeItem(at: files[0])
        try FileManager.default.moveItem(at: files[1], to: folder.appending(path: "renamed.txt"))
        shelf.refresh()
        XCTAssertEqual(shelf.items.map(\.name).sorted(), ["c.txt", "renamed.txt"])
        XCTAssertEqual(ShelfModel(defaults: defaults).items.map(\.name).sorted(), ["c.txt", "renamed.txt"], "comes back after a restart")
    }

    func testClosedPlayerLeavesRoomForMenuBarIcons() {
        // Measured on a real MacBook Air: the first icon starts 61 points from the notch. The curved edge adds 6.
        let sides: [Ear.Side] = [.art, .bars, .ring, .time("24:51"), .calendar, .event("5 min"), .icon("checkmark"), .message("Copied")]
        for side in sides { XCTAssertLessThanOrEqual(side.width + 6, 57, "\(side)") }
        let timer = TimerModel(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        timer.start(minutes: 65); XCTAssertEqual(timer.shortLabel, "1h 5m"); timer.stop()
        timer.start(minutes: 25); XCTAssertEqual(timer.shortLabel, "25:00"); timer.stop()
    }

    // MARK: Player

    private func line(_ json: String) -> Data { Data(json.utf8) }

    func testPlayerFollowsUpdates() {
        let player = PlayerModel()
        player.received(line(#"{"app":"com.apple.Safari","title":"A “video” 🎬\\nline","artist":"","album":"","duration":600,"playing":true,"rate":2,"commands":[0,1,2,24],"position":60,"art":""}"#))
        XCTAssertEqual(player.appName, "Safari")
        XCTAssertEqual(player.subtitle, "Safari", "without an artist, show the app")
        XCTAssertEqual(player.currentPosition(now: .now + 10), 80, accuracy: 0.5, "double speed")
        XCTAssertEqual(player.currentPosition(now: .now + 9999), 600)
        XCTAssertTrue(player.can(.seek)); XCTAssertFalse(player.can(.next)); XCTAssertTrue(player.showsJumps)
        player.received(line("not json")); player.received(line("{}"))
        XCTAssertNotNil(player.media, "a bad line changes nothing")
        player.received(line(#"{"none":true}"#))
        XCTAssertNil(player.media); XCTAssertFalse(player.isPlaying); XCTAssertFalse(player.isUnavailable)
        player.received(line(#"{"unavailable":true}"#)); XCTAssertTrue(player.isUnavailable)
    }

    func testPlayerControls() {
        let player = PlayerModel()
        var sent: [PlayerModel.Command] = [], seeks: [Double] = []
        player.sendCommand = { sent.append($0) }; player.sendPosition = { seeks.append($0) }
        player.toggle(); player.jump(10)
        XCTAssertTrue(sent.isEmpty && seeks.isEmpty, "nothing playing, nothing to control")
        player.received(line(#"{"app":"x","title":"T","artist":"A","album":"","duration":100,"playing":false,"rate":1,"commands":[2,4,24],"position":95}"#))
        player.toggle(); XCTAssertTrue(player.isPlaying)
        player.skip(.next); player.skip(.previous)
        player.jump(10); player.jump(-500); player.seek(to: 50)
        XCTAssertEqual(sent, [.toggle, .next]); XCTAssertEqual(seeks, [100, 0, 50])
        XCTAssertEqual(player.currentPosition(), 50, accuracy: 0.2)
    }

    func testIgnoredButtonsGoBack() async throws {
        let player = PlayerModel()
        player.sendCommand = { _ in }; player.sendPosition = { _ in }
        let paused = #"{"app":"x","title":"T","artist":"","album":"","duration":100,"playing":false,"rate":1,"commands":[2,24],"position":30}"#
        player.received(line(paused))
        player.toggle(); player.seek(to: 80)
        XCTAssertTrue(player.isPlaying)
        try await Task.sleep(for: .seconds(3))
        XCTAssertFalse(player.isPlaying); XCTAssertEqual(player.currentPosition(), 30, accuracy: 0.1)
        player.seek(to: 60); player.received(line(paused.replacing("\"position\":30", with: "\"position\":60")))
        try await Task.sleep(for: .seconds(3))
        XCTAssertEqual(player.currentPosition(), 60, accuracy: 0.1, "a real answer is kept")
    }

    func testLiveStreamsCannotSeek() {
        let player = PlayerModel()
        player.received(line(#"{"app":"x","title":"Live","artist":"","album":"","duration":0,"playing":true,"rate":1,"commands":[2,24],"position":5000}"#))
        XCTAssertFalse(player.can(.seek)); XCTAssertFalse(player.showsJumps)
        XCTAssertEqual(player.currentPosition(now: .now + 5), 5005, accuracy: 0.5)
    }

    // MARK: Scenes, notes and colors

    func testSceneFramesFitTheScreen() {
        let area = NSRect(x: 0, y: 70, width: 1710, height: 1003)      // Dock below, menu bar above
        for layout in SceneLayout.allCases {
            for count in 1...SceneSetup.mostApps {
                let frames = layout.frames(count)
                XCTAssertEqual(frames.count, count)
                for part in frames {
                    let frame = SceneRunner.frame(part, in: area, primaryHeight: 1107)
                    XCTAssertGreaterThanOrEqual(frame.minY, 34, "under the menu bar"); XCTAssertLessThanOrEqual(frame.maxY, 1038, "under the Dock")
                    XCTAssertGreaterThanOrEqual(frame.minX, 0); XCTAssertLessThanOrEqual(frame.maxX, 1711)
                    XCTAssertGreaterThan(frame.width, 400)
                }
                XCTAssertEqual(Set((0..<count).map { layout.place($0, of: count) }).count, count, "every spot has its own name")
            }
        }
    }

    func testScenesAreSavedAndNeverHoldAnAppTwice() {
        let system = FakeSystem(), scenes = ScenesModel(system: system, defaults: defaults)
        XCTAssertEqual(scenes[.code].apps, [.xcode, .safari, .terminal], "the third app of Code stays")
        scenes[.study].put(.safari, at: 0)
        XCTAssertEqual(scenes[.study].apps, [.safari, .notes], "picking an app from another spot swaps them")
        scenes[.study].put(.music, at: 1); scenes[.study].layout = .overlap; scenes[.study].hidesIcons = true
        let again = ScenesModel(system: system, defaults: defaults)
        XCTAssertEqual(again[.study], scenes[.study]); XCTAssertEqual(again[.unwind], WorkScene.unwind.standard)
        defaults.set(Data("broken".utf8), forKey: "scene.study")
        XCTAssertEqual(ScenesModel(system: system, defaults: defaults)[.study], WorkScene.study.standard)
    }

    func testEndingASceneOnlyUndoesWhatItChanged() async throws {
        let system = FakeSystem(), scenes = ScenesModel(system: system, defaults: defaults)
        scenes[.study].hidesIcons = true
        scenes.start(.study); try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(system.iconsHidden); XCTAssertEqual(scenes.active, .study)
        scenes.start(.code); try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(system.iconsHidden, "Code doesn't hide them"); XCTAssertEqual(scenes.active, .code)
        scenes.end(); system.iconsHidden = true         // you hid them yourself
        scenes.start(.study); try await Task.sleep(for: .milliseconds(50)); scenes.end()
        XCTAssertTrue(system.iconsHidden, "yours stay hidden")
        system.iconsHidden = false; system.outcome = .failed
        scenes.start(.study); try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(system.iconsHidden); XCTAssertNil(scenes.active); XCTAssertEqual(scenes.failed, .study)
    }

    // MARK: Settings

    func testUpgradingKeepsYourChoices() {
        for (key, value) in ["showMusic": false, "showTimer": false, "showEvent": true, "rememberCopies": false, "openOnHover": false] { defaults.set(value, forKey: key) }
        let settings = HubSettings(defaults: defaults)
        XCTAssertEqual(settings.left, .event); XCTAssertEqual(settings.right, .nothing)
        XCTAssertFalse(settings.isOn(.clips)); XCTAssertFalse(settings.opensOnHover)
        let fresh = HubSettings(defaults: UserDefaults(suiteName: suite + ".fresh")!)
        XCTAssertEqual(fresh.left, .player); XCTAssertEqual(fresh.right, .timer); XCTAssertEqual(fresh.tools, HubTab.tools)
        XCTAssertEqual(fresh.actions, QuickAction.standard); XCTAssertEqual(fresh.shortcut, .standard)
    }

    func testEverySettingSurvivesARestart() {
        let one = HubSettings(defaults: defaults)
        one.left = .timer; one.right = .event; one.opensOnHover = false; one.wait = 0.35; one.width = 790; one.corners = 20
        one.toggle(.clips); one.moveUp(.scenes); one.toggle(.player); one.keepsFiles = false; one.catchesFiles = false; one.forgetsDaily = true
        one.asksFirst = false; one.showsSceneTimers = false; one.add(.wifi); one.remove(.keepAwake); one.add(.wifi); one.makeBig(.wifi)
        one.look = .night; one.showsMenuBarIcon = false; one.shortcut = Shortcut(key: 49, modifiers: [.control, .shift])
        let two = HubSettings(defaults: defaults)
        XCTAssertEqual(two.left, .timer); XCTAssertEqual(two.right, .event); XCTAssertFalse(two.opensOnHover); XCTAssertEqual(two.wait, 0.35)
        XCTAssertEqual(two.width, 790); XCTAssertEqual(two.corners, 20); XCTAssertEqual(two.toolOrder, [.home, .shelf, .clips, .scenes, .actions])
        XCTAssertEqual(two.tools, [.home, .shelf, .scenes, .actions]); XCTAssertEqual(two.homeParts, [.event, .timer])
        XCTAssertEqual([two.keepsFiles, two.catchesFiles, two.forgetsDaily, two.asksFirst, two.showsSceneTimers, two.showsMenuBarIcon], [false, false, true, false, false, false])
        XCTAssertEqual(two.actions, [.wifi] + QuickAction.standard.dropFirst()); XCTAssertEqual(two.look, .night)
        XCTAssertEqual(two.shortcut.label, "⌃⇧Space")
    }

    func testBrokenSettingsNeverBreakTheNotch() {
        for (key, value) in ["width": 9999.0, "corners": -5.0, "wait": Double.nan] { defaults.set(value, forKey: key) }
        defaults.set(["scenes", "nonsense", "scenes", "command"], forKey: "toolOrder"); defaults.set(HubTab.tools.map(\.rawValue), forKey: "hiddenTools")
        defaults.set(["nonsense", "wifi", "wifi"], forKey: "actions"); defaults.set([45, 0], forKey: "shortcut"); defaults.set("sideways", forKey: "left")
        let settings = HubSettings(defaults: defaults)
        XCTAssertEqual(settings.width, 800); XCTAssertEqual(settings.corners, 14); XCTAssertEqual(settings.wait, 0.1)
        XCTAssertEqual(settings.toolOrder, [.scenes, .home, .shelf, .clips, .actions]); XCTAssertEqual(settings.tools.count, 5, "never an empty notch")
        XCTAssertEqual(settings.actions, [.wifi]); XCTAssertEqual(settings.shortcut, .standard); XCTAssertEqual(settings.left, .player)
    }

    func testTheLastOneAlwaysStays() {
        let settings = HubSettings(defaults: defaults)
        for tool in HubTab.tools { settings.toggle(tool) }
        XCTAssertEqual(settings.tools, [.scenes])
        for part in HubSettings.HomePart.allCases { settings.toggle(part) }
        XCTAssertEqual(settings.homeParts, [.timer])
        for action in QuickAction.allCases { settings.add(action) }
        XCTAssertEqual(settings.actions.count, 7)
        for action in QuickAction.allCases { settings.remove(action) }
        XCTAssertTrue(settings.actions.isEmpty)
    }

    func testShortcuts() {
        XCTAssertEqual(Shortcut.standard.label, "⌥N"); XCTAssertEqual(Shortcut.standard.keys, ["⌥ option", "N"])
        XCTAssertFalse(Shortcut(key: 45, modifiers: []).isUsable); XCTAssertFalse(Shortcut(key: 45, modifiers: .shift).isUsable)
        XCTAssertTrue(Shortcut(key: 96, modifiers: []).isUsable, "F5 alone is fine")
        XCTAssertEqual(Shortcut(key: 96, modifiers: [.command, .option, .control, .shift, .function]).label, "⌃⌥⇧⌘F5")
    }

    func testForgettingAtTheEndOfTheDay() {
        let model = ClipboardModel(pasteboard: .withUniqueName()), today = Calendar.current.startOfDay(for: .now)
        model.pose([Clip(content: .text("new"), date: today + 1), Clip(content: .text("old"), date: today - 1)])
        model.forget(before: today); XCTAssertEqual(model.clips.map(\.title), ["new"])
    }

    func testAShelfThatForgets() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".txt"); try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let shelf = ShelfModel(defaults: defaults, keepsFiles: false)
        shelf.add([file]); shelf.refresh(); XCTAssertEqual(shelf.items.count, 1)
        XCTAssertTrue(ShelfModel(defaults: defaults, keepsFiles: true).items.isEmpty, "nothing was saved")
        shelf.keepsFiles = true; XCTAssertEqual(ShelfModel(defaults: defaults).items.count, 1)
        shelf.keepsFiles = false; XCTAssertTrue(ShelfModel(defaults: defaults).items.isEmpty)
    }

    func testNotesAndColors() {
        XCTAssertEqual(MacSystem.noteHTML("a < b & \"c\""), "a &lt; b &amp; \"c\"")
        XCTAssertEqual(MacSystem.hex(NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)), "#FF8000")
    }

    func testChargerShowsOnlyWhenPluggedIn() {
        let power = PowerWatcher()
        var shown: [Int] = []
        power.onPluggedIn = { shown.append($0) }
        for (plugged, percent) in [(true, 50), (false, 49), (false, 48), (true, 48), (true, 49), (true, 80)] { power.update(plugged: plugged, percent: percent) }
        XCTAssertEqual(shown, [48])
    }
}
