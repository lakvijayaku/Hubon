import SwiftUI

/// What you can change on the Dock screen. Remembered between launches.
@Observable
final class DockPreviewSettings {
    enum Size: String, CaseIterable {
        case small = "S", medium = "M", large = "L"
        var thumbHeight: CGFloat { self == .small ? 104 : self == .medium ? 140 : 180 }
        var name: String { self == .small ? "Small" : self == .medium ? "Medium" : "Large" }
    }

    var isOn: Bool { didSet { store?.set(isOn, forKey: "dock.previews"); changed() } }
    var playsLive: Bool { didSet { store?.set(playsLive, forKey: "dock.live") } }
    var peeks: Bool { didSet { store?.set(peeks, forKey: "dock.peek") } }
    var size: Size { didSet { store?.set(size.rawValue, forKey: "dock.size") } }
    @ObservationIgnored var changed: () -> Void = {}
    @ObservationIgnored private let store: UserDefaults?

    init(store: UserDefaults?) {
        self.store = store
        func value(_ key: String) -> Any? { store?.object(forKey: "dock." + key) }
        isOn = value("previews") as? Bool ?? true
        playsLive = value("live") as? Bool ?? true
        peeks = value("peek") as? Bool ?? true
        size = (value("size") as? String).flatMap(Size.init) ?? .medium
    }
}
