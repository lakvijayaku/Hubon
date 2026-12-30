import AppKit
import Observation

enum QuickAction: String, CaseIterable {
    case keepAwake, darkMode, hideIcons, muteMic, screenshot, pickColor, newNote, downloads, emptyTrash, lockScreen, wifi

    static let standard: [QuickAction] = [.keepAwake, .darkMode, .hideIcons, .muteMic, .screenshot, .pickColor, .newNote]

    var isSwitch: Bool { [.keepAwake, .darkMode, .hideIcons, .muteMic, .wifi].contains(self) }

    var name: String {
        switch self {
        case .keepAwake: "Keep awake"
        case .darkMode: "Dark mode"
        case .hideIcons: "Hide desktop icons"
        case .muteMic: "Mute microphone"
        case .screenshot: "Screenshot"
        case .pickColor: "Pick a color"
        case .downloads: "Open Downloads"
        case .newNote: "New note"
        case .emptyTrash: "Empty Trash"
        case .lockScreen: "Lock screen"
        case .wifi: "Wi-Fi"
        }
    }

    /// Under the name on the big button.
    var hint: String {
        switch self {
        case .keepAwake: "Stops the screen from sleeping"
        case .darkMode: "Changes your whole Mac"
        case .hideIcons: "Gives you a clean desktop"
        case .muteMic: "Works in every app"
        case .screenshot: "Opens Apple’s screenshot tool"
        case .pickColor: "Copies the color you click"
        case .downloads: "Shows the folder in Finder"
        case .newNote: "Type it here, find it in Notes"
        case .emptyTrash: "Deletes what’s in it for good"
        case .lockScreen: "You’ll need your password"
        case .wifi: "Turns it on or off"
        }
    }

    /// What you see when you type a command.
    var command: String {
        switch self {
        case .keepAwake, .muteMic, .wifi: "Turn \(self == .muteMic ? "the microphone" : self == .wifi ? name : "keep awake") on or off"
        case .darkMode: "Turn dark mode on or off"
        case .hideIcons: "Show or hide desktop icons"
        case .screenshot: "Take a screenshot"
        case .newNote: "Write a new note"
        case .lockScreen: "Lock the screen"
        case .emptyTrash: "Empty the Trash"
        case .pickColor, .downloads: name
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
        case .emptyTrash: "trash"
        case .lockScreen: "lock"
        case .wifi: "wifi"
        }
    }
}

enum TrashResult { case emptied, alreadyEmpty, notAllowed, failed }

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

    /// Reads the real state each time, because you can also change these outside Hubon.
    func refresh() {
        var now: Set<QuickAction> = []
        if system.isAwake { now.insert(.keepAwake) }
        if system.isDark { now.insert(.darkMode) }
        if system.iconsHidden { now.insert(.hideIcons) }
        if system.micMuted == true { now.insert(.muteMic) }
        let wifi = system.wifiOn
        if wifi == true { now.insert(.wifi) }
        unavailable = Set((system.micMuted == nil ? [.muteMic] : []) + (wifi == nil ? [.wifi] : []))
        if !system.isAwake { awakeSince = nil } else if awakeSince == nil { awakeSince = .now }
        on = now
    }

    func status(_ action: QuickAction) -> String {
        if needsAccess.contains(action) { return "Allow" }
        guard action.isSwitch else { return "" }
        if unavailable.contains(action) { return action == .wifi ? "No Wi-Fi" : "No mic" }
        return on.contains(action) ? "On" : "Off"
    }

    func toggle(_ action: QuickAction) {
        let turnOn = !on.contains(action)
        switch action {
        case .keepAwake: _ = system.setAwake(turnOn)
        case .hideIcons: system.setIconsHidden(turnOn)
        case .muteMic: _ = system.setMicMuted(turnOn)
        case .wifi: _ = system.setWifi(turnOn)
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

    /// Tells you in a word what happened. The first time, macOS asks whether Hubon may control Finder.
    func emptyTrash(_ done: @escaping (_ icon: String, _ text: String) -> Void) {
        let wasBlocked = needsAccess.contains(.emptyTrash)
        Task {
            let result = await system.emptyTrash()
            if result == .notAllowed {
                needsAccess.insert(.emptyTrash)
                if wasBlocked { SystemSettings.open(.automation) }
            } else { needsAccess.remove(.emptyTrash) }
            switch result {
            case .emptied: done("trash", "Done")
            case .alreadyEmpty: done("trash", "Empty")
            case .notAllowed: done("hand.raised", "Allow")
            case .failed: done("xmark", "Failed")
            }
        }
    }

    func lockScreen() { system.lockScreen() }
    func releaseAll() { _ = system.setAwake(false) }
    func takeScreenshot() { system.openScreenshot() }
    func openDownloads() { system.openDownloads() }
    func pickColor(_ done: @escaping (String) -> Void) { system.pickColor { if let hex = $0 { done(hex) } } }

    func saveNote(_ text: String, done: @escaping (Bool) -> Void) {
        noteMessage = "Saving…"
        Task { done(await system.saveNote(text)) }
    }
}
