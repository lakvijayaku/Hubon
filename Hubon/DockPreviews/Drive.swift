#if DEBUG
import AppKit
import ScreenCaptureKit

/// Runs the real thing against a real app, with a pretend mouse. Only in debug builds.
enum Drive {
    static func run(bundleID: String, folder: String) {
        Task {
            var log: [String] = []
            func note(_ name: String, _ value: Any) { log.append("\(name): \(value)") }
            let before = NSWorkspace.shared.frontmostApplication
            await go(bundleID, folder, note)
            before?.activate()
            try? log.joined(separator: "\n").write(toFile: folder + "/drive.txt", atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    /// Waits for you to swipe between desktops, then opens and closes Mission Control. Notes whether the notch was ever visible meanwhile.
    static func spaces(file: String, swipes: Int = 8, swipeTime: Double = 240) {
        Task {
            var log: [String] = []
            let model = HubModel(), controller = NotchController(model: model), watcher = SpaceWatcher()
            let start = ProcessInfo.processInfo.systemUptime
            func note(_ text: String) { log.append(String(format: "%.3f ", ProcessInfo.processInfo.systemUptime - start) + text) }
            func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
            var times = 0
            watcher.changed = { controller.setAway($0); times += $0 ? 1 : 0; note("away \($0)") }
            watcher.start()
            var seen = SpaceState.still
            let sampler = Timer(timeInterval: 1 / 120, repeats: true) { _ in
                MainActor.assumeIsolated {
                    let state = SpaceState.now()
                    if state != seen { seen = state; note("screen \(state), notch alpha \(controller.panel.alphaValue)") }
                    if state != .still, controller.panel.alphaValue > 0.01 { note("VISIBLE during \(state)") }
                }
            }
            RunLoop.main.add(sampler, forMode: .common)
            note("gestures heard: \(AXIsProcessTrusted())")
            // macOS ignores swipes made by an app, so these have to come from a hand on the trackpad.
            let end = ProcessInfo.processInfo.systemUptime + swipeTime
            while times < swipes || watcher.isAway, ProcessInfo.processInfo.systemUptime < end { await pause(0.2) }
            await pause(1)
            // Control with the right arrow, then the left one, so it ends where it began.
            for arrow: CGKeyCode in [124, 123] {
                note("Control and arrow \(arrow)")
                for (key, isDown) in [(59, true), (arrow, true), (arrow, false), (59, false)] as [(CGKeyCode, Bool)] {
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: isDown)
                    event?.flags = key == 59 && !isDown ? [] : key == 59 ? .maskControl : [.maskControl, .maskSecondaryFn, .maskNumericPad]
                    event?.post(tap: .cghidEventTap)
                    await pause(0.03)
                }
                await pause(1.5)
            }
            for _ in 0..<2 {
                note("Mission Control key")
                NSWorkspace.shared.openApplication(at: URL(filePath: "/System/Applications/Mission Control.app"), configuration: .init(), completionHandler: nil)
                await pause(1.2)
                controller.open()
                note("settled: away \(watcher.isAway), alpha \(controller.panel.alphaValue), asked to open and got \(model.presentation)")
            }
            controller.close()
            sampler.invalidate()
            watcher.stop()
            controller.shutDown()
            try? log.joined(separator: "\n").write(toFile: file, atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    /// Opens the icon's real Dock menu, as a right-click does, and looks at what the box does. Changes nothing in the app.
    static func menu(bundleID: String, file: String) {
        Task {
            var log: [String] = []
            func note(_ name: String, _ value: Any) { log.append("\(name): \(value)") }
            let reader = DockReader()
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first, let icon = reader.icon(of: app.processIdentifier) {
                let c = PreviewController(settings: DockPreviewSettings(store: nil), live: false)
                let home = CGPoint(x: icon.frame.midX, y: 3)
                var mouse = home
                c.mouseLocation = { mouse }
                c.pressedButtons = { 0 }
                c.iconAt = { p, _ in p.y < 60 && abs(p.x - icon.frame.midX) < 40 ? icon : nil }
                await checkMenu(c, reader, app.processIdentifier, note) {
                    mouse = CGPoint(x: 800, y: 700); c.mouseMoved(); try? await Task.sleep(for: .seconds(0.4))
                    mouse = home; c.mouseMoved(); try? await Task.sleep(for: .seconds(0.7))
                }
                c.shutDown()
            } else { note("no dock icon", bundleID) }
            try? log.joined(separator: "\n").write(toFile: file, atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    private static func checkMenu(_ c: PreviewController, _ reader: DockReader, _ pid: pid_t, _ note: (String, Any) -> Void, _ open: () async -> Void) async {
        guard let item = reader.item(of: pid) else { return note("no dock item", pid) }
        await open()
        note("box before the menu", c.isVisible); note("menu seen", reader.isMenuOpen())
        note("box and pointer start this far up", c.panel.frame.minY); note("layer", c.panel.level.rawValue)
        let press = Task.detached { AXUIElementPerformAction(item, kAXShowMenuAction as CFString) }
        try? await Task.sleep(for: .seconds(0.6))
        note("menu open, seen", reader.isMenuOpen()); note("menu open, box", c.isVisible)
        await open()
        note("hovering again with the menu open, box", c.isVisible)
        if let menu: AXUIElement = item.value(kAXShownMenuUIElementAttribute) { AXUIElementPerformAction(menu, kAXCancelAction as CFString) }
        _ = await press.value
        try? await Task.sleep(for: .seconds(0.4))
        await open()
        note("menu closed, seen", reader.isMenuOpen()); note("menu closed, box", c.isVisible)
    }

    private static func go(_ bundleID: String, _ folder: String, _ note: (String, Any) -> Void) async {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return note("no app", bundleID) }
        let pid = app.processIdentifier, reader = DockReader()
        guard let icon = reader.icon(of: pid) else { return note("no dock icon", bundleID) }
        let c = PreviewController(settings: DockPreviewSettings(store: nil), live: false)
        let home = CGPoint(x: icon.frame.midX, y: 3)
        var mouse = home
        c.mouseLocation = { mouse }
        c.pressedButtons = { 0 }
        c.iconAt = { p, _ in p.y < 60 && abs(p.x - icon.frame.midX) < 40 ? icon : nil }
        func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func names() -> [String] { c.model.windows.map { "\($0.title)[\($0.tag ?? "")]" } }
        func open() async { mouse = CGPoint(x: 800, y: 700); c.mouseMoved(); await pause(0.4); mouse = home; c.mouseMoved(); await pause(0.7) }
        func point(_ part: BoxPart) -> CGPoint {
            let r = c.model.layout.frame(of: part)
            return CGPoint(x: c.boxFrame.minX + r.midX, y: c.boxFrame.maxY - r.midY)
        }
        func index(_ title: String) -> Int? { c.model.windows.firstIndex { $0.title == title } }
        func real() async -> String {
            await WindowService.windows(of: pid).map { "\($0.title) \(NSStringFromRect($0.frame)) \($0.tag ?? "")" }.joined(separator: " | ")
        }
        func shot(_ window: NSWindow, _ name: String) async {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let found = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return note("no shot", name) }
            let config = SCStreamConfiguration()
            config.width = Int(found.frame.width * 2); config.height = Int(found.frame.height * 2)
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: found), configuration: config) else { return note("no image", name) }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(filePath: "\(folder)/\(name).png"))
        }

        await open()
        note("shown", c.isVisible); note("windows", names()); note("can open new", c.model.canOpenNew)
        note("box", NSStringFromRect(c.boxFrame))
        await pause(1.2)
        note("streaming", c.model.surfaces.count); note("playing", c.model.windows.filter { c.model.playing.contains($0.id) }.map(\.title))
        if let i = index("Moving") {
            mouse = point(.card(i)); c.mouseMoved(); await pause(0.9)
            await shot(c.panel, "real-box")
            note("peeking", c.peekPanel.panel.isVisible); await shot(c.peekPanel.panel, "real-peek")
        }
        if let i = index("Minimized one") {
            c.act(.card(i)); await pause(1.3)
            note("after click, front app is it", NSWorkspace.shared.frontmostApplication?.processIdentifier == pid)
            note("box gone", !c.isVisible); note("peek gone", !c.peekPanel.panel.isVisible); note("real", await real())
        }
        await open()
        if let i = index("Still") { c.act(.left(i)); await pause(1.2) }
        await open()
        if let i = index("Moving") { c.act(.right(i)); await pause(1.2) }
        note("area", NSStringFromRect(c.usableArea(NSScreen.screens[0].frame))); note("after halves", await real())
        await open()
        if let i = index("Minimized one") { c.act(.close(i)); await pause(1); note("after close, box", names()); note("real", await real()) }
        c.act(.newWindow); await pause(1.2); note("after new", await real())
        await checkMenu(c, reader, pid, note, open)
        c.shutDown()
    }
}
#endif
