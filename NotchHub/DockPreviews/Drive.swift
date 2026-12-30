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
        c.shutDown()
    }
}
#endif
