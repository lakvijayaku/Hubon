import OSLog
import SwiftUI

/// Never becomes the active app, but can take the keyboard while you type a command.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Hosts the SwiftUI view, lets the first click work, and receives dropped files.
final class HubHostingView: NSHostingView<HubView> {
    var onDropFiles: ([URL]) -> Bool = { _ in false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func files(_ sender: NSDraggingInfo) -> [URL] {
        NotchController.fileURLs(on: sender.draggingPasteboard)
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        files(sender).isEmpty || sender.draggingSource is ShelfDragSource ? [] : .copy
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { onDropFiles(files(sender)) }
}

/// Owns the window. Turns mouse movement, drags and keys into changes on the model.
final class NotchController {
    let model: HubModel
    let panel: NotchPanel
    var geometry: NotchGeometry? { hasScreen ? model.geometry : nil }
    private var hasScreen = false
    private(set) var isAway = false
    private(set) var hover = HoverMachine()

    /// Tests replace these three, so they never touch the real mouse.
    var mouseLocation: () -> NSPoint = { NSEvent.mouseLocation }
    var pressedButtons: () -> Int = { NSEvent.pressedMouseButtons }
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// Most tests turn this off, so they don't take the keyboard from whatever you are typing in.
    var takesKeyboard = true

    private let log = Logger(subsystem: "com.macbests.notchhub", category: "panel")
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var ticker: Timer?
    private var hotKey: HotKey?
    private var dragCount = NSPasteboard(name: .drag).changeCount
    private var closedAt = -Double.infinity

    init(model: HubModel, live: Bool = true) {
        self.model = model
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.canHide = false       // Command-H hides the Hubon window, never the notch
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let view = HubHostingView(rootView: HubView(model: model))
        view.sizingOptions = []
        view.registerForDraggedTypes([.fileURL])
        view.onDropFiles = { [weak self] in self?.dropped($0) ?? false }
        panel.contentView = view

        model.requestShow = { [weak self] tab in self?.open(tab: tab) }
        model.requestClose = { [weak self] in self?.close() }
        model.requestKeyboard = { [weak self] in self?.takeKeyboard() }
        model.presentationChanged = { [weak self] in self?.updateTicker() }

        place()
        if live { listen() }
    }

    // MARK: Window

    func place() {
        guard let geometry = NotchGeometry.current() else {
            hasScreen = false
            return panel.orderOut(nil)
        }
        hasScreen = true
        model.place = geometry
        panel.setFrame(geometry.windowFrame, display: true)
        panel.orderFrontRegardless()
    }

    private func listen() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close(); self?.place() }
        })
        observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification,
                                            object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lostKeyboard() }
        })

        // Mouse monitoring needs no permission. It only reads the position and never moves the cursor.
        func global(_ mask: NSEvent.EventTypeMask, _ run: @escaping (NotchController) -> Void) {
            let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                MainActor.assumeIsolated { if let self { run(self) } }
            }
            if let monitor { monitors.append(monitor) }
        }
        global(.mouseMoved) { $0.mouseMoved() }
        global(.leftMouseDown) {
            $0.dragCount = NSPasteboard(name: .drag).changeCount
            $0.clickedElsewhere()
        }
        global(.rightMouseDown) { $0.clickedElsewhere() }
        global(.leftMouseDragged) { $0.dragged() }
        global(.leftMouseUp) { $0.dragEnded() }

        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            nonisolated(unsafe) let key = event     // this always runs on the main thread
            let used = MainActor.assumeIsolated {
                guard let self, key.window === self.panel else { return false }
                return self.handleKey(key)
            }
            return used ? nil : event
        }) { monitors.append(monitor) }

        // Movement over our own panel arrives here, not in the global monitor.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .scrollWheel], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updateHighlight() }
            return event
        }) { monitors.append(monitor) }

        listenForShortcut()
    }

    // MARK: Standing aside

    /// In Mission Control and while you swipe between desktops, the notch is gone and nothing can open it.
    func setAway(_ away: Bool) {
        guard away != isAway else { return }
        isAway = away
        log.notice("\(away ? "stepped aside" : "came back", privacy: .public)")
        if away {
            // A file on its way out of the shelf has to survive the swipe, so then the panel is only hidden.
            if !model.isDraggingOut { close() }
            if model.presentation == .drop { model.presentation = .closed }
        }
        // The mouse may have ended up on the notch by chance, so it must leave before hover works again.
        if model.presentation != .open { hover.didClose(mouseInside: isOverShape) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = away ? 0 : 0.18
            panel.animator().alphaValue = away ? 0 : 1
        }
        updateClickThrough()
        updateTicker()
        updateHighlight()
    }

    // MARK: Shortcut

    func listenForShortcut() {
        hotKey?.remove()
        hotKey = HotKey(model.settings.shortcut) { [weak self] in self?.hotKeyPressed() }
        model.hotKeyWorks = hotKey?.isRegistered ?? false
    }

    /// While you record new keys, the old ones must reach the window instead of opening the notch.
    func pauseShortcut() {
        hotKey?.remove()
        hotKey = nil
    }

    /// Keeps the old keys when macOS refuses the new ones.
    func use(_ shortcut: Shortcut) -> Bool {
        pauseShortcut()
        let new = HotKey(shortcut) { [weak self] in self?.hotKeyPressed() }
        guard new.isRegistered else {
            new.remove()
            listenForShortcut()
            return false
        }
        hotKey = new
        model.settings.shortcut = shortcut
        model.hotKeyWorks = true
        return true
    }

    func shutDown() {
        monitors.forEach(NSEvent.removeMonitor)
        observers.forEach(NotificationCenter.default.removeObserver)
        hotKey?.remove()
        ticker?.invalidate()
        panel.orderOut(nil)
    }

    // MARK: Mouse

    private func contains(_ size: CGSize, shift: CGFloat = 0) -> Bool {
        geometry?.hitRect(size, shift: shift).contains(mouseLocation()) ?? false
    }

    private var isOverShape: Bool {
        guard let geometry else { return false }
        if model.presentation == .closed && !geometry.isReal { return false }
        let ear = model.ear
        return contains(geometry.size(model.presentation, ear: ear), shift: geometry.shift(model.presentation, ear: ear))
    }

    private var zone: HoverMachine.Zone {
        guard let geometry, geometry.isReal else { return .outside }
        if contains(geometry.notch) { return .notch }
        return model.ear?.isMessage == false && isOverShape ? .ears : .outside
    }

    func mouseMoved() { step(moved: true) }

    func step(moved: Bool = false) {
        guard !isAway else { return updateTicker() }
        let now = clock()
        let inside = isOverShape
        switch model.presentation {
        case .open:
            let hold = pressedButtons() != 0 || (model.tab == .command && !model.query.isEmpty) || model.isDraggingOut
            if hover.whileOpen(inside: inside, hold: hold, now: now) == .close { close() }
        case .closed:
            let allowed = model.settings.opensOnHover && pressedButtons() == 0
            hover.notchDelay = model.settings.wait
            if hover.whileClosed(zone: zone, moved: moved, allowed: allowed, now: now) == .open { open() }
        case .drop:
            if pressedButtons() == 0 { model.presentation = .closed } else { followDrag() }
        case .done:
            break
        }
        updateClickThrough()
        updateTicker()
        updateHighlight()
    }

    /// Tells the control under the mouse to light up.
    private func updateHighlight() {
        guard model.presentation != .closed, !isAway, isOverShape else {
            if HoverTracker.shared.point != nil { HoverTracker.shared.move(to: nil) }
            return
        }
        let mouse = mouseLocation()
        let point = CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
        if point != HoverTracker.shared.point { HoverTracker.shared.move(to: point) }
    }

    /// Clicks pass through to whatever is below, except exactly on the black shape.
    private func updateClickThrough() {
        let shouldIgnore = isAway || !isOverShape
        guard panel.ignoresMouseEvents != shouldIgnore else { return }
        panel.ignoresMouseEvents = shouldIgnore
        // Clears a text cursor left over from the app underneath, once, on the way in.
        if !shouldIgnore { NSCursor.arrow.set() }
    }

    /// Runs only while it is needed, so the app uses no power when idle.
    private func updateTicker() {
        let needed = !isAway && (model.presentation == .open || model.presentation == .drop || hover.isPending
            || !panel.ignoresMouseEvents)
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

    func clickedElsewhere() {
        if model.presentation == .open, !isOverShape { close() }
    }

    // MARK: Open and close

    func open(tab: HubTab? = nil, keyboard: Bool = false) {
        guard geometry != nil, !isAway else { return }
        if let tab {
            model.tab = tab
        } else if clock() - closedAt > 10 {
            model.tab = model.settings.firstTool    // back within 10 seconds: same view, otherwise your first tool
        }
        model.leaveHiddenTool()
        let wasOpen = model.presentation == .open
        model.presentation = .open
        if !wasOpen {
            hover.didOpen(mouseInside: isOverShape)
            log.notice("opened by \(keyboard ? "keyboard" : "mouse", privacy: .public)")
            model.didOpen()
        }
        if keyboard || model.tab == .command { takeKeyboard() }
        updateClickThrough()
        updateTicker()
        updateHighlight()
    }

    func close() {
        guard model.presentation == .open else { return }
        closedAt = clock()
        log.notice("closed")
        model.didClose()
        model.presentation = model.timer.isDone ? .done : .closed
        hover.didClose(mouseInside: isOverShape)
        returnKeyboard()
        updateClickThrough()
        updateTicker()
        updateHighlight()
    }

    func hotKeyPressed() {
        if model.presentation == .open, model.tab == .command { close() } else { open(tab: .command, keyboard: true) }
    }

    // MARK: Keyboard

    func takeKeyboard() {
        guard takesKeyboard else { return }
        if !panel.isKeyWindow { panel.makeKey() }
        model.focusCount += 1
    }

    /// Reordering the window hands the keyboard back to the app you were in.
    private func returnKeyboard() {
        guard panel.isKeyWindow else { return }
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    private func lostKeyboard() {
        if model.presentation == .open, !isOverShape { close() }
    }

    /// Returns true when the key was used.
    func handleKey(_ event: NSEvent) -> Bool {
        guard model.presentation == .open else { return false }
        let command = event.modifierFlags.contains(.command)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if model.asking != nil, !command {
            if event.keyCode == 53 { model.asking = nil; return true }                          // Esc
            if event.keyCode == 36 || event.keyCode == 76 { return true }                       // Return never says yes
        }
        if event.keyCode == 53 { close(); return true }     // Esc
        if command {
            // This app has no Edit menu, so the usual text shortcuts are sent by hand.
            let edits: [String: Selector] = ["x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)),
                                             "v": #selector(NSText.paste(_:)), "a": #selector(NSText.selectAll(_:)),
                                             "z": Selector(("undo:"))]
            if let edit = edits[key] {
                NSApp.sendAction(edit, to: nil, from: nil)
            } else if let number = Int(key), let tab = model.tool(number) {
                model.show(tab)
            } else if key == "w" || key == "q" {
                close()     // never quit Hubon by accident
            }
            return true
        }
        if model.tab == .command {
            if event.keyCode == 125 { model.moveSelection(1); return true }
            if event.keyCode == 126 { model.moveSelection(-1); return true }
            return false
        }
        if event.modifierFlags.isDisjoint(with: [.option, .control]), let number = Int(key), let tab = model.tool(number) {
            model.show(tab)
            return true
        }
        return false
    }

    // MARK: Dragging files in

    static func fileURLs(on pasteboard: NSPasteboard) -> [URL] {
        pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    private func dragged() {
        // A changed drag pasteboard means something is really being dragged, not just a held button.
        let pasteboard = NSPasteboard(name: .drag)
        guard pasteboard.changeCount != dragCount, !model.isDraggingOut,
              pasteboard.types?.contains(.fileURL) == true else { return }
        followDrag()
    }

    /// Grows into a drop target as a dragged file comes close, and shrinks when it moves away.
    func followDrag() {
        guard !isAway, let geometry, geometry.isReal, !model.isDraggingOut, model.settings.catchesFiles, model.settings.isOn(.shelf) else { return }
        let size = NotchGeometry.dropSize
        if model.presentation == .closed {
            if contains(CGSize(width: size.width, height: geometry.notch.height + 40)) { model.presentation = .drop }
        } else if model.presentation == .drop {
            if !contains(CGSize(width: size.width + 50, height: size.height + 30)) { model.presentation = .closed }
        }
        updateClickThrough()
        updateTicker()
    }

    func dragEnded() {
        dragCount = NSPasteboard(name: .drag).changeCount
        // The drop itself arrives just after the button is released, so wait for it.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, self.model.presentation == .drop else { return }
            self.model.presentation = .closed
            self.step()
        }
    }

    func dropped(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty, !model.isDraggingOut, model.settings.isOn(.shelf) else { return false }
        model.shelf.add(urls)
        open(tab: .shelf)
        return true
    }
}
