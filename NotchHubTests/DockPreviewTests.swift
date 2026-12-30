import SwiftUI
import XCTest
@testable import NotchHub

final class DockHoverTests: XCTestCase {
    func testOpensAfterDelayOnly() {
        var m = DockHoverMachine()
        XCTAssertNil(m.step(icon: 1, inside: false, now: 0))
        XCTAssertNil(m.step(icon: 1, inside: false, now: 0.17))
        XCTAssertEqual(m.step(icon: 1, inside: false, now: 0.19), .show(1))
    }
    func testSweepingAcrossTheDockNeverOpens() {
        var m = DockHoverMachine()
        for i in 0..<100 { XCTAssertNil(m.step(icon: pid_t(i), inside: false, now: Double(i) * 0.1)) }
        XCTAssertNil(m.step(icon: nil, inside: false, now: 10))
        XCTAssertTrue(m.isIdle)
    }
    func testSwapsFastOnceOpen() {
        var m = open(1)
        XCTAssertNil(m.step(icon: 2, inside: false, now: 1))
        XCTAssertEqual(m.step(icon: 2, inside: false, now: 1.09), .show(2))
    }
    func testCuttingACornerDoesNotSwap() {
        var m = open(1)
        XCTAssertNil(m.step(icon: 2, inside: false, now: 1))
        XCTAssertNil(m.step(icon: nil, inside: true, now: 1.05))
        XCTAssertNil(m.step(icon: nil, inside: true, now: 5))
        XCTAssertEqual(m.shown, 1)
    }
    func testLeavingClosesAfterGrace() {
        var m = open(1)
        XCTAssertNil(m.step(icon: nil, inside: false, now: 1))
        XCTAssertNil(m.step(icon: nil, inside: true, now: 1.2))     // slipped off and came back
        XCTAssertNil(m.step(icon: nil, inside: false, now: 2))
        XCTAssertEqual(m.step(icon: nil, inside: false, now: 2.3), .hide)
        XCTAssertTrue(m.isIdle)
    }
    func testClickedIconStaysQuietUntilTheMouseLeavesIt() {
        var m = open(1)
        m.dismiss(on: 1)
        XCTAssertNil(m.step(icon: 1, inside: false, now: 1))
        XCTAssertNil(m.step(icon: 1, inside: false, now: 9))
        XCTAssertTrue(m.isIdle)
        _ = m.step(icon: nil, inside: false, now: 10)
        _ = m.step(icon: 1, inside: false, now: 11)
        XCTAssertEqual(m.step(icon: 1, inside: false, now: 11.2), .show(1))
    }
    private func open(_ pid: pid_t) -> DockHoverMachine {
        var m = DockHoverMachine()
        _ = m.step(icon: pid, inside: false, now: 0)
        _ = m.step(icon: pid, inside: false, now: 0.2)
        return m
    }
}

final class DockGeometryTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)

    func testBoxIsAlwaysOnScreenAndNeverCoversIcons() {
        for screen in [screen, CGRect(x: -1920, y: 200, width: 1920, height: 1080)] {
            for edge in [DockEdge.bottom, .left, .right] {
                let g = DockGeometry(settings: .init(edge: edge, iconSize: 128), screen: screen)
                for count in [1, 2, 5, 12, 40] {
                    let layout = BoxLayout(windows: Array(repeating: CGSize(width: 1400, height: 900), count: count), limit: g.maxBoxSize)
                    for part in stride(from: 0.0, through: 1, by: 0.1) {
                        let icon = edge == .bottom ? CGRect(x: screen.minX + screen.width * part - 64, y: screen.minY + 8, width: 128, height: 128)
                            : CGRect(x: edge == .left ? screen.minX + 8 : screen.maxX - 136, y: screen.minY + screen.height * part - 64, width: 128, height: 128)
                        let box = g.panelFrame(box: g.boxFrame(size: layout.size, icon: icon))
                        XCTAssertTrue(screen.contains(box), "\(edge) \(count) \(box)")
                        XCTAssertFalse(box.intersects(icon), "\(edge) \(count)")
                    }
                }
            }
        }
    }
    func testLayoutFitsAndCardsNeverOverlap() {
        let limit = CGSize(width: 1694, height: 770)
        for count in 1...60 {
            let sizes = (0..<count).map { CGSize(width: 300 + ($0 * 337) % 1500, height: 300 + ($0 * 211) % 900) }
            let l = BoxLayout(windows: sizes, limit: limit)
            XCTAssertLessThanOrEqual(l.size.width, limit.width)
            XCTAssertLessThanOrEqual(l.size.height, limit.height)
            XCTAssertEqual(l.cards.count + l.hiddenCount, count)
            for (i, a) in l.cards.enumerated() {
                XCTAssertTrue(CGRect(origin: .zero, size: l.size).contains(a))
                for b in l.cards.dropFirst(i + 1) { XCTAssertFalse(a.intersects(b)) }
            }
        }
    }
    /// Measured on a real Dock with 128 pt icons: the name bubble starts 5 pt above the icons' space and is about 30 pt tall.
    func testBoxLeavesRoomForTheName() {
        let size = CGSize(width: 260, height: 245)
        for iconSize in [CGFloat(32), 64, 128] {
            for name in ["TV", "Google Chrome", "A very long app name that goes on and on"] {
                let width = DockGeometry.width(ofName: name) + 30, start = iconSize + DockGeometry.margin + 5
                for edge in [DockEdge.bottom, .left, .right] {
                    var g = DockGeometry(settings: .init(edge: edge, iconSize: iconSize), screen: screen)
                    g.nameWidth = DockGeometry.width(ofName: name)
                    let icon = edge == .bottom ? CGRect(x: 800, y: 8, width: iconSize, height: iconSize)
                        : CGRect(x: edge == .left ? 8 : screen.maxX - 8 - iconSize, y: 500, width: iconSize, height: iconSize)
                    let label = switch edge {
                    case .bottom: CGRect(x: icon.midX - width / 2, y: start, width: width, height: 30)
                    case .left: CGRect(x: start, y: icon.midY - 15, width: width, height: 30)
                    case .right: CGRect(x: screen.maxX - start - width, y: icon.midY - 15, width: width, height: 30)
                    }
                    let box = g.boxFrame(size: size, icon: icon)
                    XCTAssertFalse(g.panelFrame(box: box).intersects(label), "\(edge) \(iconSize) \(name)")
                    XCTAssertTrue(screen.contains(box))
                    XCTAssertTrue(g.landing(box: box).intersects(label), "crossing the name keeps the box open")
                }
            }
        }
    }
    func testReadsTheRealDockSettings() { XCTAssertGreaterThan(DockSettings.current().iconSize, 15) }
}

final class DockPeekTests: XCTestCase {
    func testRestThenInstantThenGone() {
        var p = PeekMachine()
        XCTAssertNil(p.step(on: 1, now: 0)); XCTAssertNil(p.step(on: 1, now: 0.3))
        XCTAssertEqual(p.step(on: 1, now: 0.36), .show(1))
        XCTAssertNil(p.step(on: nil, now: 0.4))     // the gap between two previews
        XCTAssertEqual(p.step(on: 2, now: 0.45), .show(2))
        XCTAssertNil(p.step(on: nil, now: 1)); XCTAssertEqual(p.step(on: nil, now: 1.13), .hide)
        XCTAssertNil(p.step(on: 2, now: 1.2))
    }
    func testPlaceIsTheRealPlaceOrTheMiddle() {
        let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)
        let real = CGRect(x: 100, y: 100, width: 800, height: 600)
        XCTAssertEqual(PeekPanel.place(real, on: screen), real)
        let far = PeekPanel.place(CGRect(x: 5000, y: 0, width: 3000, height: 2000), on: screen)
        XCTAssertTrue(screen.contains(far)); XCTAssertEqual(far.midX, screen.midX, accuracy: 1)
        XCTAssertEqual(far.width / far.height, 1.5, accuracy: 0.01)
    }
}

/// The real controller, panel and views, with a pretend mouse, Dock, clock and windows.
final class DockControllerTests: XCTestCase {
    var c: PreviewController!
    var mouse = CGPoint(x: 800, y: 600)
    var now = 100.0
    var buttons = 0, menuOpen = false
    var windows: [pid_t: [WindowInfo]] = [:]
    var loads: [pid_t] = []
    var loadDelay = 0.0, captureDelay = 0.0
    var focused: [CGWindowID] = []
    var done: [String] = [], peeks: [CGWindowID] = [], closes = true
    var liveNow: [[CGWindowID]] = [], liveStarts = 0
    var send: ((CGWindowID, LiveFrame) -> Void)?
    let away = CGPoint(x: 800, y: 700)

    // Three icons: A at 400, B at 540, C (no windows) at 680. Each is 128 wide.
    func iconFrame(_ pid: pid_t) -> CGRect { CGRect(x: 260 + CGFloat(pid) * 140, y: 8, width: 128, height: 128) }
    func on(_ pid: pid_t) -> CGPoint { CGPoint(x: iconFrame(pid).midX, y: 60) }

    override func setUp() async throws {
        c = PreviewController(settings: DockPreviewSettings(store: nil), live: false)
        windows = [1: [window(11, 1, "Notes"), window(12, 1, "Shopping list")], 2: [window(21, 2, "Inbox")], 3: []]
        c.mouseLocation = { self.mouse }
        c.pressedButtons = { self.buttons }
        c.clock = { self.now }
        c.screens = { [CGRect(x: 0, y: 0, width: 1710, height: 1107)] }
        c.dockSettings = { DockSettings(edge: .bottom, iconSize: 128) }
        c.canCapture = { true }
        c.isMenuOpen = { self.menuOpen }
        c.iconAt = { point, _ in
            for pid in pid_t(1)...3 where self.iconFrame(pid).contains(point) { return DockIcon(pid: pid, name: "App \(pid)", frame: self.iconFrame(pid)) }
            return nil
        }
        c.loadWindows = { pid in
            self.loads.append(pid)
            if self.loadDelay > 0 { try? await Task.sleep(for: .seconds(self.loadDelay)) }
            return self.windows[pid] ?? []
        }
        c.capture = { list, _, each in
            if self.captureDelay > 0 { try? await Task.sleep(for: .seconds(self.captureDelay)) }
            for w in list { each(w.id, Self.picture(w.size, hue: CGFloat(w.id % 10) / 10)) }
        }
        c.goLive = { list, _, each in
            let ids = list.map(\.id)
            self.liveNow.append(ids); self.liveStarts += 1; self.send = each
            return { self.liveNow.removeAll { $0 == ids } }
        }
        c.canOpenNew = { $0 != 2 }
        c.openNew = { self.done.append("new \($0)") }
        c.reopen = { self.done.append("reopen \($0)") }
        c.tile = { w, left, area in self.done.append("\(left ? "left" : "right") \(w.id) \(Int(area.width))") }
        c.close = { w in self.done.append("close \(w.id)"); return self.closes }
        c.turnOnRecording = { self.done.append("turn on") }
        c.usableArea = { $0 }
        c.showPeek = { w, _ in self.peeks.append(w?.id ?? 0) }
        c.focus = { self.focused.append($0.id) }
    }
    override func tearDown() async throws { c.shutDown(); c = nil }

    func window(_ id: CGWindowID, _ pid: pid_t, _ title: String, minimized: Bool = false) -> WindowInfo {
        WindowInfo(id: id, pid: pid, title: title, frame: CGRect(x: 100, y: 60, width: 1200, height: 800), isMinimized: minimized, element: AXUIElementCreateApplication(0))
    }
    static func picture(_ size: CGSize, hue: CGFloat) -> CGImage {
        NSImage(size: CGSize(width: size.width / 4, height: size.height / 4), flipped: false) { r in
            NSColor(hue: hue, saturation: 0.35, brightness: 0.95, alpha: 1).setFill(); r.fill()
            NSColor.white.setFill(); NSRect(x: 0, y: r.maxY - 16, width: r.width, height: 16).fill()
            NSColor.black.withAlphaComponent(0.25).setFill()
            for i in 0..<6 { NSRect(x: 70, y: r.maxY - 40 - CGFloat(i) * 18, width: r.width * 0.6 - CGFloat(i * 13), height: 7).fill() }
            return true
        }.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    }
    func move(_ p: CGPoint) { mouse = p; c.mouseMoved() }
    /// Moves the pretend clock and lets real async work finish.
    func wait(_ seconds: Double) async {
        for _ in 0..<max(1, Int(seconds / 0.02)) { now += 0.02; c.step(); await Task.yield() }
        try? await Task.sleep(for: .milliseconds(15))
        c.step()
    }
    func open(_ pid: pid_t) async { move(on(pid)); await wait(0.24) }
    var card: (Int) -> CGPoint { { i in
        let r = self.c.model.layout.cards[i]
        return CGPoint(x: self.c.boxFrame.minX + r.midX, y: self.c.boxFrame.maxY - r.midY - 20)
    } }
    func spot(_ part: BoxPart) -> CGPoint {
        let r = c.model.layout.frame(of: part)
        return CGPoint(x: c.boxFrame.minX + r.midX, y: c.boxFrame.maxY - r.midY)
    }
    /// A real mouse click, sent through the real window.
    func click(_ p: CGPoint) {
        move(p)
        let local = c.panel.convertPoint(fromScreen: p)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            c.panel.sendEvent(NSEvent.mouseEvent(with: type, location: local, modifierFlags: [], timestamp: 0, windowNumber: c.panel.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
    }

    func testHoverShowsThatAppsWindows() async {
        await open(1)
        XCTAssertTrue(c.isVisible)
        XCTAssertEqual(c.model.windows.map(\.id), [11, 12])
        XCTAssertEqual(c.model.images.count, 2, "pictures are there from the first frame")
        XCTAssertEqual(c.panel.frame.midX, iconFrame(1).midX, accuracy: 1)
    }
    func testLeavingHidesAndTheAppGoesFullyIdle() async {
        await open(1)
        move(away); await wait(0.4)
        XCTAssertFalse(c.isVisible)
        XCTAssertTrue(c.panel.ignoresMouseEvents)
        XCTAssertFalse(c.isTicking)
    }
    func testTravellingUpToTheBoxKeepsItOpen() async {
        await open(1)
        for y in stride(from: 60.0, through: 250, by: 5) { move(CGPoint(x: iconFrame(1).midX, y: y)); await wait(0.1); XCTAssertTrue(c.isVisible, "y \(y)") }
        XCTAssertEqual(c.model.windows.count, 2)
    }
    func testHighlightIsInstantAndFollowsTheMouse() async {
        await open(1)
        move(card(0)); XCTAssertEqual(c.model.hovered, .card(0))
        move(card(1)); XCTAssertEqual(c.model.hovered, .card(1))
        move(on(1)); XCTAssertNil(c.model.hovered)
    }
    func testRealClickSwitchesToThatWindowAndCloses() async {
        await open(1)
        let p = card(1); move(p)
        let local = c.panel.convertPoint(fromScreen: p)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            c.panel.sendEvent(NSEvent.mouseEvent(with: type, location: local, modifierFlags: [], timestamp: 0, windowNumber: c.panel.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        XCTAssertEqual(focused, [12])
        XCTAssertFalse(c.isVisible)
        XCTAssertFalse(c.panel.isKeyWindow)
    }
    func testMovingAlongTheDockSwaps() async {
        await open(1)
        move(on(2)); await wait(0.12)
        XCTAssertEqual(c.model.windows.map(\.id), [21])
        XCTAssertTrue(c.isVisible)
        move(on(1)); await wait(0.12)
        XCTAssertEqual(c.model.windows.map(\.id), [11, 12])
    }
    func testAppWithoutWindowsOffersToOpenOneAndIsAskedOnce() async {
        move(on(3)); await wait(2)
        XCTAssertTrue(c.isVisible)
        XCTAssertTrue(c.model.windows.isEmpty)
        XCTAssertEqual(loads, [3])
        XCTAssertEqual(liveStarts, 0)
        click(spot(.openOne))
        XCTAssertEqual(done, ["reopen 3"])
        XCTAssertFalse(c.isVisible)
    }
    func testTheButtonsOnAPreview() async {
        await open(1); click(spot(.left(0)))
        XCTAssertEqual(done, ["left 11 1710"]); XCTAssertFalse(c.isVisible)
        move(away); await wait(0.1); await open(1); click(spot(.right(1)))
        XCTAssertEqual(done.last, "right 12 1710")
        move(away); await wait(0.1); await open(1); click(spot(.newWindow))
        XCTAssertEqual(done.last, "new 1")
        XCTAssertEqual(focused, [], "a button must not also switch to the window")
    }
    func testNewWindowButtonOnlyWhereTheAppHasOne() async {
        await open(2); click(spot(.newWindow))
        XCTAssertEqual(done, []); XCTAssertTrue(c.isVisible)
    }
    func testClosingKeepsTheBoxUnderTheMouse() async {
        await open(1); click(spot(.close(0)))
        XCTAssertEqual(c.model.windows.map(\.id), [12])
        await wait(3)       // the box is smaller now, and the mouse has not moved
        XCTAssertTrue(c.isVisible)
        XCTAssertEqual(done, ["close 11"])
        click(spot(.close(0))); await wait(1)
        XCTAssertTrue(c.model.windows.isEmpty); XCTAssertTrue(c.isVisible)
        move(away); await wait(0.4)
        XCTAssertFalse(c.isVisible); XCTAssertFalse(c.isTicking)
    }
    func testAWindowThatAsksToSaveIsBroughtForward() async {
        closes = false
        await open(1); click(spot(.close(1))); await wait(0.1)
        XCTAssertEqual(focused, [12]); XCTAssertFalse(c.isVisible)
    }
    func testNoCloseButtonWhereItCannotWork() async {
        windows[1]![0].element = nil
        await open(1); click(spot(.close(0)))
        XCTAssertEqual(done, []); XCTAssertEqual(focused, [11], "the click lands on the preview instead")
    }
    func testPeek() async {
        await open(1)
        move(card(0)); await wait(0.2); XCTAssertEqual(peeks, [], "passing over must not peek")
        await wait(0.3); XCTAssertEqual(peeks, [11])
        move(card(1)); await wait(0.04); XCTAssertEqual(peeks, [11, 12], "after the first, instant")
        move(on(1)); await wait(0.2); XCTAssertEqual(peeks, [11, 12, 0])
        move(card(1)); await wait(0.5); click(card(1))
        XCTAssertEqual(peeks, [11, 12, 0, 12, 0]); XCTAssertEqual(focused, [12])
    }
    func testPeekCanBeTurnedOff() async {
        c.settings.peeks = false
        await open(1); move(card(0)); await wait(1)
        XCTAssertEqual(peeks, [])
    }
    func testLiveVideoCanBeTurnedOff() async {
        c.settings.playsLive = false
        await open(1)
        XCTAssertEqual(liveStarts, 0); XCTAssertEqual(c.model.images.count, 2)
    }
    func testBarsShowOnlyForMovingWindows() async {
        await open(1)
        for i in 0..<30 {
            var still = Self.frame(); still.isNew = i % 15 == 0
            send?(11, Self.frame()); send?(12, still); now += 1 / 30; c.step()
        }
        XCTAssertEqual(c.model.playing, [11])
        for _ in 0..<40 { var f = Self.frame(); f.isNew = false; send?(11, f); now += 1 / 30; c.step() }
        XCTAssertEqual(c.model.playing, [])
    }
    func testWithoutScreenRecordingWindowsStillWork() async {
        c.canCapture = { false }
        await open(1)
        XCTAssertTrue(c.model.layout.isLocked); XCTAssertEqual(liveStarts, 0)
        move(card(0)); await wait(1); XCTAssertEqual(peeks, [])
        click(card(0)); XCTAssertEqual(focused, [11])
        move(away); await wait(0.1); await open(1); click(spot(.turnOn))
        XCTAssertEqual(done, ["turn on"])
    }
    func testSizes() async {
        var widths: [CGFloat] = []
        for size in DockPreviewSettings.Size.allCases {
            c.settings.size = size
            await open(1); widths.append(c.boxFrame.width); move(away); await wait(0.5)
        }
        XCTAssertEqual(widths, widths.sorted()); XCTAssertEqual(Set(widths).count, 3)
    }
    func testClickingTheDockIconClosesAndStaysClosed() async {
        await open(1)
        c.clickedElsewhere(); await wait(1)
        XCTAssertFalse(c.isVisible)
        XCTAssertEqual(loads, [1])
        move(away); await wait(0.1); await open(1)
        XCTAssertTrue(c.isVisible)
    }
    func testNothingOpensWhileDragging() async {
        buttons = 1
        move(on(1)); await wait(1)
        XCTAssertFalse(c.isVisible)
    }
    func testRightClickMenuIsNeverCovered() async {
        XCTAssertLessThan(c.panel.level.rawValue, NSWindow.Level.popUpMenu.rawValue)
        await open(1)
        menuOpen = true; c.clickedElsewhere()
        XCTAssertFalse(c.isVisible)
        for pid in [pid_t(1), 2, 3, 1] {        // moving over other icons on the way to the menu
            move(on(pid)); await wait(0.6)
            XCTAssertFalse(c.isVisible, "icon \(pid)")
        }
        XCTAssertNotEqual(c.hover.shown, 1)
        menuOpen = false
        move(away); await wait(0.1); await open(1)
        XCTAssertTrue(c.isVisible, "previews come back once the menu is gone")
    }
    func testAMenuOpenedWithoutAClickClosesTheBox() async {
        await open(1)
        menuOpen = true; await wait(0.3)
        XCTAssertFalse(c.isVisible)
        XCTAssertEqual(liveNow, [])
    }
    func testAMenuThatOpensWhileWindowsLoadStopsTheBox() async {
        loadDelay = 0.1
        move(on(1)); await wait(0.24); menuOpen = true
        try? await Task.sleep(for: .milliseconds(250)); await wait(0.1)
        XCTAssertFalse(c.isVisible)
    }
    func testCrossingTheNameAtASlantKeepsTheBoxOpen() async {
        await open(1)
        let target = card(1)
        XCTAssertGreaterThan(target.x, iconFrame(1).maxX + 12, "outside the straight way up")
        for y in stride(from: DockGeometry(settings: .init(edge: .bottom, iconSize: 128), screen: .zero).strip.height - 14, through: target.y, by: 6) {
            move(CGPoint(x: target.x, y: y)); await wait(0.4)
            XCTAssertTrue(c.isVisible, "y \(y)")
        }
        XCTAssertEqual(c.model.hovered, .card(1))
    }
    func testTheWayUpFollowsTheIconAsItMoves() async {
        await open(2)
        let moved = iconFrame(2).offsetBy(dx: -60, dy: 0), old = c.iconAt
        c.iconAt = { p, e in moved.contains(p) ? DockIcon(pid: 2, name: "App 2", frame: moved) : old(p, e).flatMap { $0.pid == 2 ? nil : $0 } }
        move(CGPoint(x: moved.minX + 2, y: 60)); await wait(0.1)
        XCTAssertEqual(c.model.windows.map(\.id), [21])
        move(CGPoint(x: moved.minX + 2, y: 139)); await wait(0.6)
        XCTAssertTrue(c.isVisible)
    }
    func testSlowAppOpensLateButNeverAfterLeaving() async {
        loadDelay = 0.2
        move(on(1)); await wait(0.3)
        XCTAssertFalse(c.isVisible)
        move(away); await wait(0.4)
        try? await Task.sleep(for: .milliseconds(350)); await wait(0.1)
        XCTAssertFalse(c.isVisible)
        await open(1)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(c.isVisible)
    }
    func testSlowPicturesFallBackToTheIconThenFillIn() async {
        captureDelay = 0.5
        await open(1)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(c.isVisible)
        XCTAssertTrue(c.model.images.isEmpty)
        try? await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(c.model.images.count, 2)
    }
    func testReachingTheBoxBeforeASlowSwapKeepsIt() async {
        await open(1)
        loadDelay = 0.15
        move(on(2)); await wait(0.1)
        move(card(0)); await wait(0.1)
        try? await Task.sleep(for: .milliseconds(250)); await wait(0.5)
        XCTAssertEqual(c.model.windows.map(\.id), [11, 12])
        XCTAssertTrue(c.isVisible)
        XCTAssertEqual(c.model.hovered, .card(0))
    }
    func testShakingTheMouseNeverFlickers() async {
        await open(1)
        for i in 0..<200 {
            move(i % 2 == 0 ? on(1) : CGPoint(x: iconFrame(1).midX, y: 141)); now += 0.05; c.step()
            XCTAssertTrue(c.isVisible)
        }
    }
    func testPausedDoesNothing() async {
        c.settings.isOn = false
        move(on(1)); await wait(1)
        XCTAssertFalse(c.isVisible)
        XCTAssertTrue(loads.isEmpty)
    }
    func testFarFromTheDockCostsNothing() async {
        var asked = 0
        c.iconAt = { _, _ in asked += 1; return nil }
        for x in 0..<200 { move(CGPoint(x: CGFloat(x) * 8, y: 500)) }
        XCTAssertEqual(asked, 0)
        XCTAssertFalse(c.isTicking)
    }

    static func frame() -> LiveFrame {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 420, 280, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        return LiveFrame(buffer: buffer!)
    }

    func testLiveVideoPlaysOnlyWhileTheBoxIsOpen() async {
        move(on(1)); await wait(0.1)
        XCTAssertEqual(liveStarts, 0, "sweeping past an icon must not start video")
        await wait(0.2)
        XCTAssertEqual(liveNow, [[11, 12]])
        XCTAssertNotNil(c.model.images[11]); XCTAssertNil(c.model.surfaces[11], "the still shows until the first frame")
        for _ in 0..<30 { send?(11, Self.frame()) }
        XCTAssertEqual(c.model.surfaces[11]?.frameCount, 30)
        XCTAssertNil(c.model.surfaces[12])
        move(away); await wait(0.4)
        XCTAssertEqual(liveNow, [])
        send?(11, Self.frame())     // one that was already on its way
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(c.model.surfaces.isEmpty)
        XCTAssertEqual(liveStarts, 1)
    }
    func testSwappingAppsSwapsTheVideo() async {
        await open(1); send?(11, Self.frame())
        move(on(2)); await wait(0.12)
        XCTAssertEqual(liveNow, [[21]])
        XCTAssertNil(c.model.surfaces[11])
        move(on(3)); await wait(0.3)
        XCTAssertEqual(liveNow, [])
    }
    func testClickingAPlayingPreviewStillWorks() async {
        await open(1); send?(12, Self.frame())
        await wait(0.1)
        c.panel.contentView?.layoutSubtreeIfNeeded()
        let p = card(1); move(p)
        let local = c.panel.convertPoint(fromScreen: p)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            c.panel.sendEvent(NSEvent.mouseEvent(with: type, location: local, modifierFlags: [], timestamp: 0, windowNumber: c.panel.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        XCTAssertEqual(focused, [12])
        XCTAssertEqual(liveNow, [])
    }

    func testPictures() async throws {
        func shot(_ name: String) throws {
            let view = c.panel.contentView!
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: NSHomeDirectory()).appending(path: "Library/Caches/NotchHubPictures/dockbox-\(name).png"))
        }
        windows[1] = [window(11, 1, "Trip notes"), window(12, 1, "A very long window title that has to be cut short somewhere", minimized: true), window(13, 1, "")]
        windows[1]![2].place = "Desktop 2"
        await open(1); move(spot(.right(0)))
        try? await Task.sleep(for: .milliseconds(150)); try shot("box")
        move(away); await wait(0.5); await open(3); try? await Task.sleep(for: .milliseconds(150)); try shot("empty")
        move(away); await wait(0.5); c.canCapture = { false }; await open(2); try? await Task.sleep(for: .milliseconds(150)); try shot("locked")
    }
}
