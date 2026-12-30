import AppKit
import Observation

enum QuickAction: String, CaseIterable {
    case keepAwake, darkMode, hideIcons, muteMic, screenshot, pickColor, downloads, newNote

    var isSwitch: Bool { [.keepAwake, .darkMode, .hideIcons, .muteMic].contains(self) }

    var name: String {
        switch self {
        case .keepAwake: "Keep awake"
        case .darkMode: "Dark mode"
        case .hideIcons: "Hide desktop icons"
        case .muteMic: "Mute microphone"
        case .screenshot: "Screenshot"
        case .pickColor: "Pick a color"
        case .downloads: "Downloads"
        case .newNote: "New note"
        }
    }

    var icon: String {
        switch self {
        case .keepAwake: "cup.and.saucer"
        case .darkMode: "moon"
        case .hideIcons: "eye.slash"
        case .muteMic: "mic.slash"
        case .screenshot: "camera.viewfinder"
        case .pickColor: "eyedropper"
        case .downloads: "folder"
        case .newNote: "square.and.pencil"
        }
    }
}

@Observable
final class ActionsModel {
    private(set) var on: Set<QuickAction> = []
    private(set) var needsAccess: Set<QuickAction> = []
    private(set) var awakeSince: Date?
    private(set) var unavailable: Set<QuickAction> = []
    var noteMessage: String?
    @ObservationIgnored private let system: SystemControl
    @ObservationIgnored private var isSwitchingDark = false

    init(system: SystemControl) { self.system = system }

    /// Reads the real state each time, because you can also change these outside Notch Hub.
    func refresh() {
        var now: Set<QuickAction> = []
        if system.isAwake { now.insert(.keepAwake) }
        if system.isDark { now.insert(.darkMode) }
        if system.iconsHidden { now.insert(.hideIcons) }
        if system.micMuted == true { now.insert(.muteMic) }
        unavailable = system.micMuted == nil ? [.muteMic] : []
        if !system.isAwake { awakeSince = nil } else if awakeSince == nil { awakeSince = .now }
        on = now
    }

    func status(_ action: QuickAction) -> String {
        guard action.isSwitch else { return "" }
        if needsAccess.contains(action) { return "Allow" }
        if unavailable.contains(action) { return "No mic" }
        return on.contains(action) ? "On" : "Off"
    }

    func toggle(_ action: QuickAction) {
        let turnOn = !on.contains(action)
        switch action {
        case .keepAwake: _ = system.setAwake(turnOn)
        case .hideIcons: system.setIconsHidden(turnOn)
        case .muteMic: _ = system.setMicMuted(turnOn)
        case .darkMode: return switchDark(turnOn)
        default: return
        }
        refresh()
    }

    private func switchDark(_ turnOn: Bool) {
        guard !isSwitchingDark else { return }
        isSwitchingDark = true
        let wasBlocked = needsAccess.contains(.darkMode)
        Task {
            let worked = await system.setDark(turnOn)
            isSwitchingDark = false
            if worked {
                needsAccess.remove(.darkMode)
                if turnOn { on.insert(.darkMode) } else { on.remove(.darkMode) }
            } else {
                needsAccess.insert(.darkMode)
                if wasBlocked { SystemSettings.open(.automation) }
            }
        }
    }

    func releaseAll() { _ = system.setAwake(false) }
    func takeScreenshot() { system.openScreenshot() }
    func openDownloads() { system.openDownloads() }
    func pickColor(_ done: @escaping (String) -> Void) { system.pickColor { if let hex = $0 { done(hex) } } }

    func saveNote(_ text: String, done: @escaping (Bool) -> Void) {
        noteMessage = "Saving…"
        Task { done(await system.saveNote(text)) }
    }
}
