import XCTest
@testable import Hubon

/// Mission Control and swipes between desktops. The windows are the ones a real Mac showed during each.
final class SpaceTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)
    private let wallpaper = SpaceState.Window(owner: "WindowManager", layer: -2_147_483_624, frame: CGRect(x: 0, y: 0, width: 1710, height: 1107))
    private func full(_ owner: String, _ layer: Int, x: CGFloat = 0) -> SpaceState.Window {
        .init(owner: owner, layer: layer, frame: CGRect(x: x, y: 0, width: 1710, height: 1107))
    }
    private func state(_ windows: [SpaceState.Window]) -> SpaceState { SpaceState.read(windows, screens: [screen]) }

    func testReadingTheScreen() {
        XCTAssertEqual(state([wallpaper]), .still)
        XCTAssertEqual(state([]), .still)
        XCTAssertEqual(state([wallpaper, full("Dock", 20)]), .still, "the Dock itself covers the screen whenever it shows")
        XCTAssertEqual(state([wallpaper, full("WindowManager", 19), full("Dock", 20)]), .missionControl)
        XCTAssertEqual(state([wallpaper, full("Dock", 18)]), .missionControl, "older macOS")
        XCTAssertEqual(state([1790, 16, -1758].map { full("WindowManager", -2_147_483_624, x: $0) }), .swiping)
        XCTAssertEqual(state([wallpaper, full("Safari", 0, x: 300)]), .still, "a big window you moved aside is not a swipe")
    }

    func testASecondDisplayIsNotASwipe() {
        let second = CGRect(x: 1710, y: -200, width: 1920, height: 1080)
        let other = SpaceState.Window(owner: "WindowManager", layer: -2_147_483_624, frame: second)
        XCTAssertEqual(SpaceState.read([wallpaper, other], screens: [screen, second]), .still)
    }

    private func watcher(_ states: @escaping () -> SpaceState, _ time: @escaping () -> TimeInterval) -> SpaceWatcher {
        let watcher = SpaceWatcher()
        watcher.read = states
        watcher.clock = time
        return watcher
    }

    func testAwayFromTheFirstHintUntilTheScreenIsStill() {
        var screen = SpaceState.still, time = 10.0, changes: [Bool] = []
        let watcher = watcher({ screen }, { time })
        watcher.changed = { changes.append($0) }
        watcher.hint()
        XCTAssertFalse(watcher.isAway, "a hint alone hides nothing")
        XCTAssertTrue(watcher.isLooking)
        time += 0.1; screen = .missionControl; watcher.look()
        XCTAssertTrue(watcher.isAway)
        time += 60; watcher.look()
        XCTAssertTrue(watcher.isAway, "stays away as long as Mission Control is open")
        time += 0.1; screen = .still; watcher.look()
        XCTAssertFalse(watcher.isAway)
        XCTAssertFalse(watcher.isLooking, "must be fully idle afterwards")
        XCTAssertEqual(changes, [true, false])
    }

    func testASwipeHidesAtOnceAndACancelledOneComesBack() {
        var time = 10.0
        let watcher = watcher({ .still }, { time })
        watcher.swipe()
        XCTAssertTrue(watcher.isAway, "before anything has moved")
        time += 0.2; watcher.look()
        XCTAssertTrue(watcher.isAway)
        time += 0.2; watcher.look()
        XCTAssertFalse(watcher.isAway)
        XCTAssertFalse(watcher.isLooking)
    }

    func testComesBackPromptlyEvenWhileStillLooking() {
        var screen = SpaceState.still, time = 10.0
        let watcher = watcher({ screen }, { time })
        watcher.controlKey(true)
        screen = .swiping; watcher.look()
        XCTAssertTrue(watcher.isAway)
        time += 0.5; watcher.look()
        time += 0.06; screen = .still; watcher.hint()
        XCTAssertFalse(watcher.isAway, "the desktop change itself must not keep it hidden")
        XCTAssertTrue(watcher.isLooking, "Control is still held, so another switch may follow")
        time += 2.1; watcher.look()
        XCTAssertFalse(watcher.isLooking)
    }

    func testAHintThatLeadsNowhereStopsLooking() {
        var time = 10.0
        let watcher = watcher({ .still }, { time })
        watcher.hint(); time += 0.4; watcher.look()
        XCTAssertFalse(watcher.isLooking)
    }
}

/// The real notch window while it is away.
final class AwayTests: XCTestCase {
    var rig: Rig!
    var state: Presentation { rig.model.presentation }
    override func setUp() async throws { rig = Rig() }
    override func tearDown() async throws { rig.tearDown(); rig = nil }

    func testNothingOpensItWhileAway() {
        rig.controller.setAway(true)
        rig.hoverOpen(); rig.wait(1)
        XCTAssertEqual(state, .closed, "hover")
        rig.controller.hotKeyPressed()
        XCTAssertEqual(state, .closed, "shortcut")
        rig.controller.followDrag()
        XCTAssertEqual(state, .closed, "a dragged file")
        XCTAssertEqual(rig.controller.panel.alphaValue, 0)
        XCTAssertTrue(rig.controller.panel.ignoresMouseEvents)
        XCTAssertFalse(rig.controller.isTicking)
    }

    func testAnOpenPanelCloses() {
        rig.hoverOpen()
        XCTAssertEqual(state, .open)
        rig.controller.setAway(true)
        XCTAssertEqual(state, .closed)
        XCTAssertTrue(rig.controller.panel.ignoresMouseEvents)
    }

    func testComingBackWithTheMouseOnTheNotchDoesNotOpen() {
        rig.controller.setAway(true)
        rig.move(rig.notchPoint)
        rig.controller.setAway(false)
        rig.settle(0.4)
        XCTAssertEqual(rig.controller.panel.alphaValue, 1)
        rig.move(NSPoint(x: rig.notchPoint.x + 3, y: rig.notchPoint.y)); rig.wait(1)
        XCTAssertEqual(state, .closed, "it has to leave first")
        rig.move(rig.away); rig.wait(0.1)
        rig.hoverOpen()
        XCTAssertEqual(state, .open)
    }

    func testAFileBeingDraggedOutSurvivesASwipe() {
        rig.hoverOpen()
        rig.model.isDraggingOut = true
        rig.controller.setAway(true)
        XCTAssertEqual(state, .open)
        XCTAssertEqual(rig.controller.panel.alphaValue, 0)
        rig.controller.setAway(false)
        XCTAssertEqual(state, .open)
        rig.model.isDraggingOut = false
    }

    func testDockPreviewsStandAsideToo() {
        let dock = PreviewController(settings: DockPreviewSettings(store: nil), live: false)
        dock.isAway = true
        dock.mouseMoved()
        XCTAssertFalse(dock.isTicking)
        XCTAssertFalse(dock.isVisible)
        dock.shutDown()
    }
}
