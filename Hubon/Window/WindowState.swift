import AppKit
import Observation

enum HubPage: String, CaseIterable {
    case notch, tools, actions, scenes, dock, commands, general

    var name: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .notch: "macbook"
        case .tools: "slider.horizontal.2.square"
        case .actions: "bolt"
        case .scenes: "rectangle.split.2x1"
        case .dock: "dock.rectangle"
        case .commands: "text.cursor"
        case .general: "gearshape"
        }
    }

    /// Scenes and General need the room for themselves.
    var hasStage: Bool { self != .scenes && self != .general }
}

/// What the Hubon window is showing. The choices themselves live in `HubSettings`.
@Observable
final class WindowState {
    var page = HubPage.notch { didSet { if page != oldValue { stopRecording() } } }
    var showsOpenNotch = false
    var tool = HubTab.home
    var scene = WorkScene.study { didSet { if scene != oldValue { spot = 0 } } }
    var spot = 0
    var example = 0
    private(set) var isRecording = false
    private(set) var recordNote: String?
    var automation = Automation.unknown

    @ObservationIgnored var pauseShortcut: () -> Void = {}
    @ObservationIgnored var resumeShortcut: () -> Void = {}
    /// Returns false when macOS refuses the keys.
    @ObservationIgnored var useShortcut: (Shortcut) -> Bool = { _ in false }

    // MARK: Recording a shortcut

    func startRecording() {
        guard !isRecording else { return stopRecording() }
        isRecording = true
        recordNote = nil
        pauseShortcut()
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        resumeShortcut()
    }

    /// Returns true when the key was used.
    func record(_ event: NSEvent) -> Bool {
        guard isRecording else { return false }
        let shortcut = Shortcut(key: Int(event.keyCode), modifiers: event.modifierFlags)
        if event.keyCode == 53, shortcut.modifiers.isEmpty {        // Esc
            stopRecording()
            return true
        }
        guard shortcut.isUsable else {
            recordNote = "Hold ⌘, ⌥ or ⌃ too, so you can still type that key."
            return true
        }
        if useShortcut(shortcut) {
            isRecording = false
            recordNote = nil
        } else {
            stopRecording()
            recordNote = "Your Mac or another app already uses \(shortcut.label), so nothing changed."
        }
        return true
    }
}

/// Whether Hubon may ask System Events to switch dark mode.
enum Automation {
    case unknown, allowed, denied, notAsked

    private static let target = "com.apple.systemevents"

    /// macOS can only answer while System Events runs. It is a small helper with no window, and it quits by itself.
    static func check() async -> Automation {
        if NSRunningApplication.runningApplications(withBundleIdentifier: target).isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target) {
            let quietly = NSWorkspace.OpenConfiguration()
            quietly.activates = false
            quietly.addsToRecentItems = false
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: quietly)
        }
        return await read(asking: false)
    }

    static func ask() async -> Automation {
        _ = await check()
        return await read(asking: true)
    }

    @concurrent nonisolated private static func read(asking: Bool) async -> Automation {
        let descriptor = NSAppleEventDescriptor(bundleIdentifier: "com.apple.systemevents")
        switch AEDeterminePermissionToAutomateTarget(descriptor.aeDesc, typeWildCard, typeWildCard, asking) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(-1744): return .notAsked
        default: return .unknown
        }
    }
}
