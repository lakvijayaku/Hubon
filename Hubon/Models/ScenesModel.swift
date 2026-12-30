import AppKit
import ApplicationServices
import Observation

struct SceneApp: Hashable, Codable, Identifiable {
    var name: String
    var bundleID: String
    var id: String { bundleID }

    static let notes = SceneApp(name: "Notes", bundleID: "com.apple.Notes")
    static let safari = SceneApp(name: "Safari", bundleID: "com.apple.Safari")
    static let xcode = SceneApp(name: "Xcode", bundleID: "com.apple.dt.Xcode")
    static let terminal = SceneApp(name: "Terminal", bundleID: "com.apple.Terminal")
    static let music = SceneApp(name: "Music", bundleID: "com.apple.Music")
    static let messages = SceneApp(name: "Messages", bundleID: "com.apple.MobileSMS")
    static let suggestions = [notes, safari, xcode, terminal, music, messages]

    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    var isInstalled: Bool { url != nil }

    init(name: String, bundleID: String) {
        self.name = name
        self.bundleID = bundleID
    }

    /// An app you picked in the Applications folder.
    init?(url: URL) {
        guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        self.init(name: FileManager.default.displayName(atPath: url.path).replacing(#/\.app$/#, with: ""), bundleID: id)
    }
}

enum SceneLayout: String, CaseIterable, Codable {
    case halves, bigAndSmall, overlap

    var name: String {
        switch self {
        case .halves: "Halves"
        case .bigAndSmall: "Big and small"
        case .overlap: "Overlap"
        }
    }

    /// Parts of the screen from 0 to 1, measured from the top left. A third app shares the right side.
    func frames(_ count: Int) -> [CGRect] {
        let split = self == .halves ? 0.5 : 0.66
        switch (self, count) {
        case (_, ...0): return []
        case (.overlap, 1): return [CGRect(x: 0.15, y: 0.1, width: 0.7, height: 0.8)]
        case (_, 1): return [CGRect(x: 0, y: 0, width: 1, height: 1)]
        case (.overlap, 2): return [CGRect(x: 0.08, y: 0.1, width: 0.5, height: 0.68), CGRect(x: 0.42, y: 0.28, width: 0.5, height: 0.64)]
        case (.overlap, _): return [CGRect(x: 0.04, y: 0.05, width: 0.5, height: 0.64), CGRect(x: 0.25, y: 0.18, width: 0.5, height: 0.64),
                                    CGRect(x: 0.46, y: 0.31, width: 0.5, height: 0.64)]
        case (_, 2): return [CGRect(x: 0, y: 0, width: split, height: 1), CGRect(x: split, y: 0, width: 1 - split, height: 1)]
        default: return [CGRect(x: 0, y: 0, width: split, height: 1), CGRect(x: split, y: 0, width: 1 - split, height: 0.5),
                         CGRect(x: split, y: 0.5, width: 1 - split, height: 0.5)]
        }
    }

    /// Finishes the sentence "What opens in …".
    func place(_ index: Int, of count: Int) -> String {
        if count == 1 { return self == .overlap ? "the middle" : "the whole screen" }
        switch (self, index) {
        case (.overlap, 0): return "the back"
        case (.overlap, 1) where count == 3: return "the middle"
        case (.overlap, _): return "the front"
        case (.halves, 0): return "the left half"
        case (_, 0): return "the big left side"
        case (.halves, 1) where count == 2: return "the right half"
        case (_, 1) where count == 2: return "the small right side"
        case (_, 1): return "the top right"
        default: return "the bottom right"
        }
    }
}

/// What a scene does. You change it in the Hubon window.
struct SceneSetup: Equatable, Codable {
    static let mostApps = 3
    var apps: [SceneApp]
    var layout: SceneLayout
    var startsTimer = false
    var hidesIcons = false

    var windows: [SceneWindow] {
        zip(apps, layout.frames(apps.count)).map { SceneWindow(app: $0, frame: $1) }
    }

    /// Picking an app that is already in another spot swaps the two, so no app is ever in two places.
    mutating func put(_ app: SceneApp, at index: Int) {
        guard apps.indices.contains(index) else { return }
        if let other = apps.firstIndex(where: { $0.bundleID == app.bundleID }) { apps[other] = apps[index] }
        apps[index] = app
    }
}

struct SceneWindow: Hashable {
    var app: SceneApp
    var frame: CGRect
}

enum WorkScene: String, CaseIterable, Hashable {
    case study, code, unwind

    var name: String { rawValue.capitalized }

    var standard: SceneSetup {
        switch self {
        case .study: SceneSetup(apps: [.notes, .safari], layout: .halves, startsTimer: true)
        case .code: SceneSetup(apps: [.xcode, .safari, .terminal], layout: .bigAndSmall)
        case .unwind: SceneSetup(apps: [.music, .messages], layout: .overlap)
        }
    }
}

@Observable
final class ScenesModel {
    enum Outcome { case arranged, openedOnly, failed }

    private(set) var setups: [WorkScene: SceneSetup] = [:]
    private(set) var active: WorkScene?
    private(set) var opening: WorkScene?
    private(set) var failed: WorkScene?
    private(set) var needsAccess = false
    @ObservationIgnored private var hidIcons = false        // only put back what the scene changed
    @ObservationIgnored private let system: SystemControl
    @ObservationIgnored private let defaults: UserDefaults

    init(system: SystemControl, defaults: UserDefaults) {
        self.system = system
        self.defaults = defaults
        for scene in WorkScene.allCases {
            let saved = defaults.data(forKey: "scene." + scene.rawValue).flatMap { try? JSONDecoder().decode(SceneSetup.self, from: $0) }
            setups[scene] = saved.flatMap { (1...SceneSetup.mostApps).contains($0.apps.count) ? $0 : nil } ?? scene.standard
        }
    }

    subscript(scene: WorkScene) -> SceneSetup {
        get { setups[scene] ?? scene.standard }
        set {
            setups[scene] = newValue
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "scene." + scene.rawValue)
        }
    }

    func refresh() { if AXIsProcessTrusted() { needsAccess = false } }

    func detail(_ scene: WorkScene, timers: Bool) -> String {
        let setup = self[scene]
        return (setup.apps.map(\.name) + (timers && setup.startsTimer ? ["25 min timer"] : [])).joined(separator: ", ")
    }

    func start(_ scene: WorkScene) {
        guard opening == nil else { return }
        if active != nil, active != scene { end() }
        opening = scene
        failed = nil
        let setup = self[scene], area = NSScreen.main?.visibleFrame ?? .zero
        if setup.hidesIcons, !system.iconsHidden {
            system.setIconsHidden(true)
            hidIcons = true
        }
        Task {
            let outcome = await system.open(setup.windows, in: area)
            opening = nil
            active = outcome == .failed ? nil : scene
            failed = outcome == .failed ? scene : nil
            needsAccess = outcome == .openedOnly
            if outcome == .failed { showIconsAgain() }
        }
    }

    /// Your windows stay where they are. Only the desktop icons come back.
    func end() {
        active = nil
        showIconsAgain()
    }

    private func showIconsAgain() {
        if hidIcons { system.setIconsHidden(false) }
        hidIcons = false
    }
}

/// Opens apps, then moves their windows with the Accessibility API.
enum SceneRunner {
    static func run(_ windows: [SceneWindow], in area: NSRect) async -> ScenesModel.Outcome {
        // Moving other apps' windows needs your OK. macOS shows its own prompt, once.
        let trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? area.maxY
        var opened = 0
        // The last one opened ends up in front. That is the front window when they overlap, and otherwise the main one.
        let overlaps = windows.indices.contains { $0 > 0 && windows[$0].frame.intersects(windows[$0 - 1].frame) }
        for window in overlaps ? windows : windows.reversed() {
            guard let url = window.app.url,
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
