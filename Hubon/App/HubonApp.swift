import SwiftUI

@main
enum HubonApp {
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private(set) var controller: NotchController?
    private(set) var window: HubWindowController?
    private var model: HubModel?
    private let spaces = SpaceWatcher()
    private var menuBarItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Font.registerOutfit()
        // The tests create their own controller.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        if let index = CommandLine.arguments.firstIndex(of: "--check"), CommandLine.arguments.count > index + 1 {
            return SelfCheck.run(writingTo: CommandLine.arguments[index + 1])
        }
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--drive-spaces"), CommandLine.arguments.count > index + 1 {
            return Drive.spaces(file: CommandLine.arguments[index + 1], swipes: CommandLine.arguments.count > index + 2 ? Int(CommandLine.arguments[index + 2]) ?? 8 : 8)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--drive-menu"), CommandLine.arguments.count > index + 2 {
            return Drive.menu(bundleID: CommandLine.arguments[index + 1], file: CommandLine.arguments[index + 2])
        }
        if let index = CommandLine.arguments.firstIndex(of: "--drive"), CommandLine.arguments.count > index + 2 {
            return Drive.run(bundleID: CommandLine.arguments[index + 1], folder: CommandLine.arguments[index + 2])
        }
        #endif
        // Two copies would draw over each other, so a second one quits.
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if copies.contains(where: { $0 != .current && !$0.isTerminated }) { return NSApp.terminate(nil) }

        NSApp.mainMenu = MainMenu.make(target: self)
        let model = HubModel()
        self.model = model
        let controller = NotchController(model: model)
        let window = HubWindowController(model: model)
        self.controller = controller
        self.window = window
        window.state.pauseShortcut = { controller.pauseShortcut() }
        window.state.resumeShortcut = { controller.listenForShortcut() }
        window.state.useShortcut = { controller.use($0) }
        window.mouseMoved = { [weak model] in
            controller.mouseMoved()
            model?.dock.controller?.mouseMoved()
        }
        window.clicked = { controller.clickedElsewhere() }
        model.requestWindow = { [weak window] in window?.open($0) }
        model.settings.menuBarChanged = { [weak self] in self?.updateMenuBar() }
        updateMenuBar()
        spaces.changed = { [weak model] away in
            controller.setAway(away)
            model?.dock.isAway = away
        }
        model.dock.accessibilityChanged = { [weak self] in self?.spaces.listenForGestures() }
        spaces.start()
        model.startServices()
        if !Self.openedAtLogin { window.open() }
        Task {
            try? await Task.sleep(for: .seconds(1))
            await WarmUp.run(model)
        }
    }

    /// Starting with your Mac should be silent. Opening Hubon yourself shows the window.
    private static var openedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window?.open()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        spaces.stop()
        model?.stopServices()
        controller?.shutDown()
    }

    // MARK: Menu bar

    private func updateMenuBar() {
        let isWanted = model?.settings.showsMenuBarIcon ?? true
        if isWanted, menuBarItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = MainMenu.sun
            item.button?.toolTip = "Hubon"
            item.button?.setAccessibilityLabel("Hubon")
            item.button?.target = self
            item.button?.action = #selector(menuBarClicked)
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            menuBarItem = item
        } else if !isWanted, let item = menuBarItem {
            NSStatusBar.system.removeStatusItem(item)
            menuBarItem = nil
        }
    }

    /// A click opens the window. A right-click, or a Control-click, shows a small menu.
    @objc private func menuBarClicked() {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else { return openWindow() }
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Hubon", action: #selector(openWindow), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Hubon", action: #selector(NSApplication.terminate), keyEquivalent: "")
        menu.delegate = self
        menuBarItem?.menu = menu
        menuBarItem?.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) { menuBarItem?.menu = nil }       // so the next plain click opens the window again

    @objc func openWindow() { window?.open() }
    @objc func openGeneral() { window?.open(.general) }
}

/// The menus at the top of the screen while the Hubon window is in front.
enum MainMenu {
    static func make(target: AppDelegate) -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title), holder = NSMenuItem()
            menu.items = items
            holder.submenu = menu
            main.addItem(holder)
            return menu
        }
        func item(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }
        _ = add("Hubon", [item("About Hubon", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), .separator(),
                          item("Settings…", #selector(AppDelegate.openGeneral), ",", target: target), .separator(),
                          item("Hide Hubon", #selector(NSApplication.hide), "h"),
                          item("Hide Others", #selector(NSApplication.hideOtherApplications), "h", [.command, .option]), .separator(),
                          item("Quit Hubon", #selector(NSApplication.terminate), "q")])
        _ = add("File", [item("Close Window", #selector(NSWindow.performClose), "w")])
        _ = add("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
                         item("Cut", #selector(NSText.cut), "x"), item("Copy", #selector(NSText.copy), "c"),
                         item("Paste", #selector(NSText.paste), "v"), item("Select All", #selector(NSText.selectAll), "a")])
        NSApp.windowsMenu = add("Window", [item("Minimize", #selector(NSWindow.performMiniaturize), "m"), item("Zoom", #selector(NSWindow.performZoom))])
        return main
    }

    /// The app icon as one flat shape: the sun setting into the sea, with an even gap along the wave.
    static let sun: NSImage = {
        func wave(_ y: CGFloat) -> NSBezierPath {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 1.2, y: y))
            path.curve(to: NSPoint(x: 9, y: y), controlPoint1: NSPoint(x: 4.3, y: y - 2), controlPoint2: NSPoint(x: 5.9, y: y - 2))
            path.curve(to: NSPoint(x: 16.8, y: y), controlPoint1: NSPoint(x: 12.1, y: y + 2), controlPoint2: NSPoint(x: 13.7, y: y + 2))
            path.lineCapStyle = .round
            path.lineWidth = 1.6
            return path
        }
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            NSColor.black.set()
            context.beginTransparencyLayer(auxiliaryInfo: nil)      // so the gap is cut out of the sun only, not the menu bar
            NSBezierPath(ovalIn: NSRect(x: 3.3, y: 2, width: 11.4, height: 11.4)).fill()
            context.setBlendMode(.destinationOut)
            let water = wave(11.2)
            water.lineWidth = 4.4
            water.stroke()
            water.line(to: NSPoint(x: 16.8, y: 18))
            water.line(to: NSPoint(x: 1.2, y: 18))
            water.fill()
            context.setBlendMode(.normal)
            wave(11.2).stroke()
            wave(14.8).stroke()
            context.endTransparencyLayer()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
