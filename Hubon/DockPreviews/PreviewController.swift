import OSLog
import SwiftUI

/// Never becomes the active app, so looking at previews never takes the keyboard from you.
final class PreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class PreviewHostingView: NSHostingView<PreviewView> {
    var clicked: (CGPoint) -> Void = { _ in }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        clicked(CGPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y))
    }
}

/// Owns the box. Turns mouse movement over the Dock into previews.
final class PreviewController {
    /// The windows and pictures of one app, fetched while the hover delay is still running.
    private final class Load {
        let icon: DockIcon
        var canOpenNew = false
        var windows: [WindowInfo] = []
        var isReady = false
        var task: Task<Void, Never>?
        init(icon: DockIcon) { self.icon = icon }
    }

    static let menuCheck = 0.2      // how often an open box looks for a Dock menu
    static let captureWait = 0.25   // after this, icons stand in for pictures that are still coming

    let model = PreviewModel()
    let settings: DockPreviewSettings
    let panel: PreviewPanel
    private(set) var hover = DockHoverMachine()
    private(set) var peek = PeekMachine()
    private(set) var isVisible = false
    private(set) var boxFrame = CGRect.zero     // the box without its pointer

    /// Tests replace all of these, so they never touch the real mouse, Dock or windows.
    var mouseLocation: () -> CGPoint = { NSEvent.mouseLocation }
    var pressedButtons: () -> Int = { NSEvent.pressedMouseButtons }
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var dockSettings: () -> DockSettings = { .current() }
    var screens: () -> [CGRect] = { NSScreen.screens.map(\.frame) }
    var iconAt: (CGPoint, DockEdge) -> DockIcon?
    var isMenuOpen: () -> Bool
    var loadWindows: (pid_t) async -> [WindowInfo] = { await PreviewController.windowsOfEveryCopy($0) }
    var capture: ([WindowInfo], CGSize, @escaping @MainActor (CGWindowID, CGImage) -> Void) async -> Void = {
        await WindowService.capture($0, fit: $1, each: $2)
    }
    /// Starts live video and returns the way to stop it.
    var goLive: ([WindowInfo], CGSize, @escaping @MainActor (CGWindowID, LiveFrame) -> Void) -> () -> Void = {
        let feed = LiveFeed($0, fit: $1, each: $2)
        return { feed.stop() }
    }
    var focus: (WindowInfo) -> Void = { window in Task { await WindowService.focus(window) } }
    var canOpenNew: (pid_t) async -> Bool = { await WindowService.canOpenNew($0) }
    var openNew: (pid_t) -> Void = { pid in Task { await WindowService.openNew(pid) } }
    /// The same as clicking the Dock icon: an app without windows opens one.
    var reopen: (pid_t) -> Void = { pid in
        guard let url = NSRunningApplication(processIdentifier: pid)?.bundleURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
    var tile: (WindowInfo, Bool, CGRect) -> Void = { window, left, area in Task { await WindowService.tile(window, left: left, in: area) } }
    var close: (WindowInfo) async -> Bool = { await WindowService.close($0) }
    var turnOnRecording: () -> Void = {}
    /// Shows a window at full size, or stops with nil. The number is how long to wait first.
    var showPeek: (WindowInfo?, Double) -> Void = { _, _ in }
    var usableArea: (CGRect) -> CGRect = { screen in
        DockReader.flip(NSScreen.screens.first { $0.frame == screen }?.visibleFrame ?? screen)
    }
    var canCapture: () -> Bool = { CGPreflightScreenCaptureAccess() }

    /// True in Mission Control and while you swipe between desktops.
    var isAway = false {
        didSet { if isAway, !oldValue { dismiss() } }
    }

    private let log = Logger(subsystem: "com.macbests.notchhub", category: "dock")
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var ticker: Timer?
    private var load: Load?
    private var stopLive: (() -> Void)?
    private var shownIcon: DockIcon?
    private var geometry: DockGeometry?
    private var dock = DockSettings()
    private var settingsReadAt = -Double.infinity
    private var lastMove = -Double.infinity
    private var menuCheckedAt = -Double.infinity
    private var isMouseOnBox = false
    private var holdFrame: CGRect?      // after closing a window the box shrinks, and must not slip out from under the mouse
    private var changes: [CGWindowID: [TimeInterval]] = [:]
    let peekPanel = PeekPanel()
    private var images: [CGWindowID: CGImage] = [:]     // last known pictures, for minimized windows

    init(settings: DockPreviewSettings, live: Bool = true) {
        self.settings = settings
        let reader = DockReader()
        iconAt = { reader.icon(at: $0, edge: $1) }
        isMenuOpen = { reader.isMenuOpen() }
        panel = PreviewPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)      // above the Dock, but never over a menu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        panel.appearance = NSAppearance(named: .darkAqua)
        let view = PreviewHostingView(rootView: PreviewView(model: model))
        view.sizingOptions = []
        view.clicked = { [weak self] in self?.clicked(at: $0) }
        panel.contentView = view
        showPeek = { [weak self] window, delay in
            guard let self else { return }
            guard let window, let screen = self.geometry?.screen else { return self.peekPanel.hide(after: delay) }
            self.peekPanel.show(window, picture: self.model.surfaces[window.id]?.layer?.contents ?? self.images[window.id],
                                on: screen, live: self.settings.playsLive)
        }
        model.act = { [weak self] in self?.act($0) }
        if live { listen() }
    }

    /// Two copies of one app (a second Chrome, say) look the same to the Dock, so their windows are shown together.
    private static func windowsOfEveryCopy(_ pid: pid_t) async -> [WindowInfo] {
        let url = NSRunningApplication(processIdentifier: pid)?.bundleURL
        let copies = NSWorkspace.shared.runningApplications
            .filter { url != nil && $0.bundleURL == url && $0.processIdentifier != pid && $0.activationPolicy == .regular }
        var result: [WindowInfo] = []
        for id in [pid] + copies.map(\.processIdentifier) { result += await WindowService.windows(of: id) }
        return result
    }

    private func listen() {
        // Mouse monitoring only reads the position. It never moves the cursor.
        func global(_ mask: NSEvent.EventTypeMask, _ run: @escaping (PreviewController) -> Void) {
            if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
                MainActor.assumeIsolated { if let self { run(self) } }
            }) { monitors.append(monitor) }
        }
        global([.mouseMoved]) { $0.mouseMoved() }
        global([.leftMouseDown, .rightMouseDown, .otherMouseDown]) { $0.clickedElsewhere() }
        func observe(_ center: NotificationCenter, _ name: Notification.Name) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss() }
            })
        }
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
    }

    func shutDown() {
        monitors.forEach(NSEvent.removeMonitor)
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        ticker?.invalidate()
        load?.task?.cancel()
        endLive()
        peekPanel.hide()
        panel.orderOut(nil)
    }

    // MARK: Mouse

    func mouseMoved() {
        lastMove = clock()
        step()
    }

    private func isOnBox(_ mouse: CGPoint) -> Bool { isVisible && boxFrame.contains(mouse) }

    func step() {
        guard settings.isOn, !isAway else { return updateTicker(near: false) }
        let mouse = mouseLocation(), now = clock()
        if hover.isIdle, !isVisible {
            guard let screen = screens().first(where: { $0.insetBy(dx: -1, dy: -1).contains(mouse) }) else { return updateTicker(near: false) }
            if now - settingsReadAt > 1 {
                dock = dockSettings()
                settingsReadAt = now
            }
            geometry = DockGeometry(settings: dock, screen: screen)
        }
        guard let geometry else { return }
        let near = geometry.strip.insetBy(dx: -1, dy: -1).contains(mouse)
        let onBox = isOnBox(mouse)
        let held = pressedButtons() != 0
        let icon = near && !onBox && !held ? iconAt(mouse, geometry.settings.edge) : nil
        if let icon, icon.pid == shownIcon?.pid { shownIcon = icon }      // it moves while the Dock magnifies
        let onBridge = icon == nil && isVisible && (geometry.landing(box: boxFrame).contains(mouse)
            || shownIcon.map { geometry.bridge(icon: $0.frame, box: boxFrame).contains(mouse) } ?? false)
        if isVisible, !onBox, now - menuCheckedAt >= Self.menuCheck {
            menuCheckedAt = now
            if isMenuOpen() { return dismiss() }
        }
        if onBox || holdFrame?.contains(mouse) == false { holdFrame = nil }

        let action = hover.step(icon: icon?.pid, inside: onBox || onBridge || holdFrame != nil || (held && isVisible), now: now)
        if let icon, icon.pid == hover.wanted, icon.pid != shownIcon?.pid { prepare(icon) }
        switch action {
        case .show: presentIfReady()
        case .hide: hide()
        case nil: break
        }
        if hover.isIdle, !isVisible { cancelLoad() }
        updateHighlight(mouse)
        updatePeek(now)
        updatePlaying(now)
        updateTicker(near: near)
    }

    private func updateHighlight(_ mouse: CGPoint) {
        let onBox = isOnBox(mouse)
        let part = onBox ? part(at: CGPoint(x: mouse.x - boxFrame.minX, y: boxFrame.maxY - mouse.y)) : nil
        if model.hovered != part { model.hovered = part }
        if onBox, !isMouseOnBox { NSCursor.arrow.set() }    // clears a text cursor left over from the app below, once
        isMouseOnBox = onBox
    }

    private func part(at point: CGPoint) -> BoxPart? {
        let part = model.layout.part(at: point) { model.windows.indices.contains($0) && model.windows[$0].canClose }
        return part == .newWindow && (!model.canOpenNew || model.windows.isEmpty) ? nil : part
    }

    private func updatePeek(_ now: TimeInterval) {
        let index = isVisible && settings.peeks && model.canCapture ? model.hovered?.window : nil
        let window = index.flatMap { model.windows.indices.contains($0) ? model.windows[$0] : nil }
        // Without a picture there is nothing to show at full size.
        let id = window.flatMap { model.images[$0.id] != nil || model.surfaces[$0.id] != nil ? $0.id : nil }
        switch peek.step(on: id, now: now) {
        case .show: showPeek(window, 0)
        case .hide: showPeek(nil, 0)
        case nil: break
        }
    }

    private func endPeek(after delay: Double = 0) {
        guard peek.shown != nil else { return peek.reset() }
        peek.reset()
        showPeek(nil, delay)
    }

    /// Ten changes a second is video. A blinking text cursor makes two.
    private func updatePlaying(_ now: TimeInterval) {
        guard isVisible, !changes.isEmpty else { return }
        var playing: Set<CGWindowID> = []
        for (id, times) in changes {
            let recent = times.filter { now - $0 < 1 }
            changes[id] = recent
            if recent.count >= (model.playing.contains(id) ? 5 : 10) { playing.insert(id) }
        }
        if playing != model.playing { model.playing = playing }
    }

    /// Runs only near the Dock or while the box is open. The rest of the time the app does nothing.
    private func updateTicker(near: Bool) {
        let needed = !hover.isIdle || isVisible || (near && clock() - lastMove < 2)
        if needed, ticker == nil {
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.step() }
            }
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        } else if !needed {
            ticker?.invalidate()
            ticker = nil
        }
    }

    var isTicking: Bool { ticker != nil }

    // MARK: Loading

    private func cancelLoad() {
        load?.task?.cancel()
        load = nil
    }

    private func prepare(_ icon: DockIcon) {
        guard load?.icon.pid != icon.pid else { return }
        cancelLoad()
        let load = Load(icon: icon)
        self.load = load
        Task { [weak self] in
            let can = await self?.canOpenNew(icon.pid) ?? false
            load.canOpenNew = can
            if let self, self.load === load, self.isVisible, self.shownIcon?.pid == icon.pid { self.model.canOpenNew = can }
        }
        load.task = Task { [weak self] in
            guard let windows = await self?.loadWindows(icon.pid), let self, self.load === load else { return }
            load.windows = windows
            if windows.isEmpty || !self.canCapture() {
                load.isReady = true
                return self.presentIfReady()
            }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.captureWait))
                guard let self, self.load === load, !load.isReady else { return }
                load.isReady = true
                self.presentIfReady()
            }
            await self.capture(windows, self.thumbFit) { [weak self] id, image in
                guard let self else { return }
                self.images[id] = image
                if self.isVisible, self.model.windows.contains(where: { $0.id == id }) { self.model.images[id] = image }
            }
            guard self.load === load, !load.isReady else { return }
            load.isReady = true
            self.presentIfReady()
        }
    }

    // MARK: Showing and hiding

    private func presentIfReady() {
        guard !isAway, let load, load.isReady, hover.shown == load.icon.pid, var geometry else { return }
        if isVisible, let shownIcon {
            if shownIcon.pid == load.icon.pid { return }
            // The mouse reached the old box before the new one was ready, so leave it alone.
            if isOnBox(mouseLocation()) { return hover.keep(shownIcon.pid) }
        }

        // You right-clicked an icon, so the menu is what you want to see.
        if isMenuOpen() { return dismiss() }

        // The Dock may still have been sliding or magnifying when the load began, so ask where the icon is now.
        let fresh = iconAt(mouseLocation(), geometry.settings.edge)
        let icon = fresh?.pid == load.icon.pid ? fresh! : load.icon
        geometry.nameWidth = DockGeometry.width(ofName: icon.name)
        self.geometry = geometry
        endLive()
        shownIcon = icon
        model.appName = icon.name
        model.appIcon = NSRunningApplication(processIdentifier: icon.pid)?.icon ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()
        model.canCapture = canCapture()
        model.windows = load.windows
        model.images = images.filter { entry in load.windows.contains { $0.id == entry.key } }
        model.canOpenNew = load.canOpenNew
        endPeek()
        holdFrame = nil
        arrange(around: icon, geometry)
        panel.ignoresMouseEvents = false
        if images.count > 80 { images = model.images }
        if !isVisible {
            isVisible = true
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            fade(to: 1, seconds: 0.1)
        }
        startLive()
        log.notice("shown with \(load.windows.count) windows")
        updateHighlight(mouseLocation())
    }

    private var thumbFit: CGSize { CGSize(width: settings.size.thumbHeight * 1.8, height: settings.size.thumbHeight) }

    private func arrange(around icon: DockIcon, _ geometry: DockGeometry) {
        model.layout = BoxLayout(windows: model.windows.map(\.size), limit: geometry.maxBoxSize,
                                 thumbHeight: settings.size.thumbHeight, isLocked: !model.canCapture)
        boxFrame = geometry.boxFrame(size: model.layout.size, icon: icon.frame)
        model.edge = geometry.settings.edge
        model.tail = geometry.tailPosition(box: boxFrame, icon: icon.frame)
        panel.setFrame(geometry.panelFrame(box: boxFrame), display: true)
        // The shadow follows the drawn shape, which is ready one turn later.
        DispatchQueue.main.async { [weak self] in self?.panel.invalidateShadow() }
    }

    private func startLive() {
        guard model.canCapture, settings.playsLive, !model.windows.isEmpty else { return }
        stopLive = goLive(Array(model.windows.prefix(model.layout.cards.count)), thumbFit) { [weak self] id, frame in
            guard let self, self.isVisible else { return }
            if frame.isNew { self.changes[id, default: []].append(self.clock()) }
            // The still picture stays until the first frame is here, so there is no flash in between.
            if let surface = self.model.surfaces[id] { return surface.show(frame) }
            let surface = LiveSurface()
            surface.show(frame)
            self.model.surfaces[id] = surface
        }
    }

    private func endLive() {
        stopLive?()
        stopLive = nil
        changes = [:]
        if !model.playing.isEmpty { model.playing = [] }
        if !model.surfaces.isEmpty { model.surfaces = [:] }
    }

    private func fade(to alpha: CGFloat, seconds: Double, then done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = seconds
            panel.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { done?() } })
    }

    private func hide(peekDelay: Double = 0) {
        cancelLoad()
        endPeek(after: peekDelay)
        holdFrame = nil
        shownIcon = nil
        stopLive?()      // the last frame stays up while the box fades
        stopLive = nil
        guard isVisible else { return }
        isVisible = false
        model.hovered = nil
        isMouseOnBox = false
        panel.ignoresMouseEvents = true     // a fading box must not catch a click
        fade(to: 0, seconds: 0.1) { [weak self] in
            guard let self, !self.isVisible else { return }
            self.panel.orderOut(nil)
            self.model.images = [:]
            self.model.surfaces = [:]
            self.model.playing = []
            self.changes = [:]
        }
    }

    func dismiss(peekDelay: Double = 0) {
        let icon = geometry.flatMap { $0.strip.contains(mouseLocation()) ? iconAt(mouseLocation(), $0.settings.edge)?.pid : nil }
        hover.dismiss(on: icon)
        hide(peekDelay: peekDelay)
        updateTicker(near: false)
    }

    /// Clicking a Dock icon, or anywhere else, does its normal job. The box just gets out of the way.
    func clickedElsewhere() {
        guard !hover.isIdle || isVisible || geometry?.strip.contains(mouseLocation()) == true, !isOnBox(mouseLocation()) else { return }
        dismiss()
    }

    /// `point` is measured from the top left of the window, pointer included.
    private func clicked(at point: CGPoint) {
        guard isVisible else { return }
        let inBox = CGPoint(x: point.x - (model.edge == .left ? DockGeometry.tail : 0), y: point.y)
        if let part = part(at: inBox) { act(part) }
    }

    func act(_ part: BoxPart) {
        guard isVisible, let pid = shownIcon?.pid else { return }
        if let index = part.window, !model.windows.indices.contains(index) { return }
        switch part {
        case .card(let i):
            let window = model.windows[i]
            dismiss(peekDelay: 0.25)
            focus(window)
        case .left(let i), .right(let i):
            let window = model.windows[i]
            let area = usableArea(geometry?.screen ?? .zero)
            dismiss()
            tile(window, part == .left(i), area)
        case .close(let i):
            closeWindow(model.windows[i])
        case .newWindow:
            dismiss()
            openNew(pid)
        case .openOne:
            dismiss()
            reopen(pid)
        case .turnOn:
            dismiss()
            turnOnRecording()
        }
    }

    /// The preview goes at once and the box stays, so you can close several in a row.
    private func closeWindow(_ window: WindowInfo) {
        guard window.canClose, let icon = shownIcon, let geometry else { return }
        endPeek()
        holdFrame = boxFrame
        model.windows.removeAll { $0.id == window.id }
        load?.windows.removeAll { $0.id == window.id }
        model.surfaces[window.id] = nil
        changes[window.id] = nil
        arrange(around: icon, geometry)
        updateHighlight(mouseLocation())
        Task { [weak self] in
            guard let self, await !self.close(window) else { return }
            // It is still there, probably asking whether to save. Take the person to the question.
            if self.isVisible { self.dismiss() }
            self.focus(window)
        }
    }
}
