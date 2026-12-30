import Foundation
import Observation
import ServiceManagement

/// What one side of the closed notch shows.
enum SideItem: String, CaseIterable {
    case player, timer, event, nothing

    var name: String { rawValue.capitalized }
}

enum Look: String, CaseIterable {
    case day, night, auto

    var name: String { self == .auto ? "Match Mac" : rawValue.capitalized }
}

/// Every choice you can make in the Hubon window. Each one is saved as soon as it changes, and the notch reads
/// it from here, so the two can never disagree.
@Observable
final class HubSettings {
    static let widths = 620.0...800.0
    static let corners = 14.0...48.0
    static let waits = 0.0...0.6
    static let mostActions = 7

    // The closed notch
    var left: SideItem { didSet { save(left.rawValue, "left") } }
    var right: SideItem { didSet { save(right.rawValue, "right") } }
    // The open notch
    var opensOnHover: Bool { didSet { save(opensOnHover, "openOnHover") } }
    var wait: Double { didSet { save(wait, "wait") } }
    var width: Double { didSet { save(width, "width") } }
    var corners: Double { didSet { save(corners, "corners") } }
    // Tools
    private(set) var toolOrder: [HubTab] { didSet { save(toolOrder.map(\.rawValue), "toolOrder"); toolsChanged() } }
    private(set) var hiddenTools: Set<HubTab> { didSet { save(hiddenTools.map(\.rawValue).sorted(), "hiddenTools"); toolsChanged() } }
    var homePlayer: Bool { didSet { save(homePlayer, "homePlayer") } }
    var homeEvent: Bool { didSet { save(homeEvent, "homeEvent") } }
    var homeTimer: Bool { didSet { save(homeTimer, "homeTimer") } }
    var keepsFiles: Bool { didSet { save(keepsFiles, "keepFiles"); shelfChanged() } }
    var catchesFiles: Bool { didSet { save(catchesFiles, "catchFiles") } }
    var forgetsDaily: Bool { didSet { save(forgetsDaily, "forgetDaily") } }
    var asksFirst: Bool { didSet { save(asksFirst, "askFirst") } }
    var showsSceneTimers: Bool { didSet { save(showsSceneTimers, "sceneTimers") } }
    /// The first one is the big button.
    private(set) var actions: [QuickAction] { didSet { save(actions.map(\.rawValue), "actions") } }
    // General
    var look: Look { didSet { save(look.rawValue, "look"); lookChanged() } }
    var showsMenuBarIcon: Bool { didSet { save(showsMenuBarIcon, "menuBarIcon"); menuBarChanged() } }
    private(set) var opensAtLogin = false
    var shortcut: Shortcut { didSet { save(shortcut.stored, "shortcut") } }

    @ObservationIgnored var toolsChanged: () -> Void = {}
    @ObservationIgnored var shelfChanged: () -> Void = {}
    @ObservationIgnored var lookChanged: () -> Void = {}
    @ObservationIgnored var menuBarChanged: () -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        func flag(_ key: String, _ fallback: Bool = true) -> Bool { defaults.object(forKey: key) as? Bool ?? fallback }
        func number(_ key: String, _ fallback: Double, _ range: ClosedRange<Double>) -> Double {
            let value = defaults.object(forKey: key) as? Double ?? fallback
            return value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
        }
        func item(_ key: String) -> SideItem? { defaults.string(forKey: key).flatMap(SideItem.init) }

        // Versions before 3 had one switch for each thing, instead of a choice for each side.
        left = item("left") ?? (flag("showMusic") ? .player : flag("showEvent") ? .event : .nothing)
        right = item("right") ?? (flag("showTimer") ? .timer : .nothing)
        opensOnHover = flag("openOnHover")
        wait = number("wait", 0.1, Self.waits)
        width = number("width", 680, Self.widths)
        corners = number("corners", 34, Self.corners)

        var order: [HubTab] = []
        for tab in (defaults.stringArray(forKey: "toolOrder") ?? []).compactMap(HubTab.init) + HubTab.tools
        where HubTab.tools.contains(tab) && !order.contains(tab) { order.append(tab) }
        toolOrder = order
        var hidden = Set((defaults.stringArray(forKey: "hiddenTools") ?? (flag("rememberCopies") ? [] : ["clips"])).compactMap(HubTab.init))
            .intersection(HubTab.tools)
        if hidden.count == HubTab.tools.count { hidden = [] }
        hiddenTools = hidden

        homePlayer = flag("homePlayer")
        homeEvent = flag("homeEvent")
        homeTimer = flag("homeTimer")
        keepsFiles = flag("keepFiles")
        catchesFiles = flag("catchFiles")
        forgetsDaily = flag("forgetDaily", false)
        asksFirst = flag("askFirst")
        showsSceneTimers = flag("sceneTimers")
        var chosen: [QuickAction] = []
        for action in defaults.stringArray(forKey: "actions")?.compactMap(QuickAction.init) ?? QuickAction.standard where !chosen.contains(action) {
            chosen.append(action)
        }
        actions = Array(chosen.prefix(Self.mostActions))
        look = defaults.string(forKey: "look").flatMap(Look.init) ?? .auto
        showsMenuBarIcon = flag("menuBarIcon")
        shortcut = (defaults.array(forKey: "shortcut") as? [Int]).flatMap(Shortcut.init(stored:)) ?? .standard
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    // MARK: Tools

    /// The tools you can see, in your order. Never empty.
    var tools: [HubTab] { toolOrder.filter { !hiddenTools.contains($0) } }
    var firstTool: HubTab { tools.first ?? .home }
    func isOn(_ tool: HubTab) -> Bool { !hiddenTools.contains(tool) }
    /// The last tool stays, because an empty notch would be no use.
    func canTurnOff(_ tool: HubTab) -> Bool { tools != [tool] }

    func toggle(_ tool: HubTab) {
        guard HubTab.tools.contains(tool) else { return }
        if hiddenTools.contains(tool) { hiddenTools.remove(tool) } else if canTurnOff(tool) { hiddenTools.insert(tool) }
    }

    func moveUp(_ tool: HubTab) {
        guard let index = toolOrder.firstIndex(of: tool), index > 0 else { return }
        var order = toolOrder
        order.swapAt(index, index - 1)
        toolOrder = order
    }

    enum HomePart: CaseIterable { case player, event, timer }
    var homeParts: [HomePart] {
        HomePart.allCases.filter { $0 == .player ? homePlayer : $0 == .event ? homeEvent : homeTimer }
    }
    func canTurnOff(_ part: HomePart) -> Bool { homeParts != [part] }
    func toggle(_ part: HomePart) {
        if homeParts.contains(part), !canTurnOff(part) { return }
        switch part {
        case .player: homePlayer.toggle()
        case .event: homeEvent.toggle()
        case .timer: homeTimer.toggle()
        }
    }

    // MARK: Actions

    var unusedActions: [QuickAction] { QuickAction.allCases.filter { !actions.contains($0) } }
    var roomForActions: Int { Self.mostActions - actions.count }
    func add(_ action: QuickAction) { if roomForActions > 0, !actions.contains(action) { actions.append(action) } }
    func remove(_ action: QuickAction) { actions.removeAll { $0 == action } }
    func makeBig(_ action: QuickAction) { if actions.contains(action) { actions = [action] + actions.filter { $0 != action } } }

    // MARK: Login

    /// If you move the app, this points "Open at login" at its new place.
    func repairLogin() { if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.register() } }

    /// macOS owns the login setting, so read the real answer instead of remembering our own.
    func refreshLogin() {
        let isOn = SMAppService.mainApp.status == .enabled
        if isOn != opensAtLogin { opensAtLogin = isOn }
    }

    func toggleLogin() {
        if SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.unregister()
        } else {
            try? SMAppService.mainApp.register()
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        }
        refreshLogin()
    }
}
