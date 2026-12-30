import Foundation
import Observation
import ServiceManagement

@Observable
final class HubSettings {
    enum Key: String, CaseIterable {
        case openOnHover, openAtLogin, showMusic, showTimer, showEvent, rememberCopies

        var name: String {
            switch self {
            case .openOnHover: "Open when I hover"
            case .openAtLogin: "Open at login"
            case .showMusic: "Show player when closed"
            case .showTimer: "Show timer when closed"
            case .showEvent: "Show events when closed"
            case .rememberCopies: "Remember copied items"
            }
        }
    }

    private var values: [Key: Bool] = [:]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        for key in Key.allCases where key != .openAtLogin {
            values[key] = defaults.object(forKey: key.rawValue) as? Bool ?? true
        }
    }

    subscript(key: Key) -> Bool { values[key] ?? false }
    var openOnHover: Bool { self[.openOnHover] }
    var showMusic: Bool { self[.showMusic] }
    var showTimer: Bool { self[.showTimer] }
    var showEvent: Bool { self[.showEvent] }
    var rememberCopies: Bool { self[.rememberCopies] }

    /// If you move the app, this points "Open at login" at its new place.
    func repairLogin() { if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.register() } }

    /// macOS owns the login setting, so read the real answer instead of remembering our own.
    func refresh() { values[.openAtLogin] = SMAppService.mainApp.status == .enabled }

    func toggle(_ key: Key) {
        if key == .openAtLogin {
            if SMAppService.mainApp.status == .enabled {
                try? SMAppService.mainApp.unregister()
            } else {
                try? SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
            return refresh()
        }
        values[key] = !self[key]
        defaults.set(self[key], forKey: key.rawValue)
    }
}
