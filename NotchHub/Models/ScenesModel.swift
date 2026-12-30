import AppKit
import ApplicationServices
import Observation

struct SceneWindow: Hashable {
    var app: String
    var bundleID: String
    var frame: CGRect       // parts of the screen from 0 to 1, measured from the top left
}

enum WorkScene: String, CaseIterable, Hashable {
    case study, code, unwind

    var name: String { rawValue.capitalized }
    var startsTimer: Bool { self == .study }

    var detail: String {
        switch self {
        case .study: "Notes, Safari, timer"
        case .code: "Xcode and 2 more"
        case .unwind: "Music, Messages"
        }
    }

    var windows: [SceneWindow] {
        switch self {
        case .study: [
            SceneWindow(app: "Notes", bundleID: "com.apple.Notes", frame: CGRect(x: 0, y: 0, width: 0.5, height: 1)),
            SceneWindow(app: "Safari", bundleID: "com.apple.Safari", frame: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))]
        case .code: [
            SceneWindow(app: "Safari", bundleID: "com.apple.Safari", frame: CGRect(x: 0.66, y: 0, width: 0.34, height: 0.5)),
            SceneWindow(app: "Terminal", bundleID: "com.apple.Terminal", frame: CGRect(x: 0.66, y: 0.5, width: 0.34, height: 0.5)),
            SceneWindow(app: "Xcode", bundleID: "com.apple.dt.Xcode", frame: CGRect(x: 0, y: 0, width: 0.66, height: 1))]
        case .unwind: [
            SceneWindow(app: "Music", bundleID: "com.apple.Music", frame: CGRect(x: 0.08, y: 0.1, width: 0.5, height: 0.68)),
            SceneWindow(app: "Messages", bundleID: "com.apple.MobileSMS", frame: CGRect(x: 0.42, y: 0.28, width: 0.5, height: 0.64))]
        }
    }
}

@Observable
final class ScenesModel {
    enum Outcome { case arranged, openedOnly, failed }

    private(set) var active: WorkScene?
    private(set) var opening: WorkScene?
    private(set) var needsAccess = false
    @ObservationIgnored private let system: SystemControl

    init(system: SystemControl) { self.system = system }

    func refresh() { if AXIsProcessTrusted() { needsAccess = false } }

    func status(_ scene: WorkScene) -> String {
        if opening == scene { return "Opening…" }
        return active == scene ? "On" : scene.detail
    }

    /// Clicking a scene that is already on tidies its windows again.
    func start(_ scene: WorkScene) {
        guard opening == nil else { return }
        opening = scene
        let area = NSScreen.main?.visibleFrame ?? .zero
        Task {
            let outcome = await system.open(scene: scene, in: area)
            opening = nil
            active = outcome == .failed ? nil : scene
            needsAccess = outcome == .openedOnly
        }
    }
}

/// Opens apps, then moves their windows with the Accessibility API.
enum SceneRunner {
    static func run(_ scene: WorkScene, in area: NSRect) async -> ScenesModel.Outcome {
        // Moving other apps' windows needs your OK. macOS shows its own prompt, once.
        let trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? area.maxY
        var opened = 0
        for window in scene.windows {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: window.bundleID),
                  let app = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init()) else { continue }
            opened += 1
            guard trusted else { continue }
            await place(app.processIdentifier, frame(window.frame, in: area, primaryHeight: primaryHeight))
        }
        return opened == 0 ? .failed : trusted ? .arranged : .openedOnly
    }

    /// Accessibility measures from the top left of the main screen. AppKit measures from the bottom left.
    static func frame(_ part: CGRect, in area: NSRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: area.minX + part.minX * area.width,
               y: primaryHeight - area.maxY + part.minY * area.height,
               width: part.width * area.width, height: part.height * area.height).integral
    }

    nonisolated private static func place(_ pid: pid_t, _ frame: CGRect) async {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        // A freshly opened app takes a moment to show a window. Give up after 8 seconds.
        for _ in 0..<40 {
            if let window = mainWindow(app) {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                var origin = frame.origin, size = frame.size
                // Size, move, size: some apps limit the size to what fits at the old position.
                for _ in 0..<2 {
                    if let value = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) }
                    if let value = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) }
                }
                return
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    nonisolated private static func mainWindow(_ app: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        for name in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            if AXUIElementCopyAttributeValue(app, name as CFString, &value) == .success, let value,
               CFGetTypeID(value) == AXUIElementGetTypeID() { return (value as! AXUIElement) }
        }
        return nil
    }
}
