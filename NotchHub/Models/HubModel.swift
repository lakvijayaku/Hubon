import SwiftUI
import Observation

enum HubTab: String, CaseIterable {
    case home, shelf, clips, actions, scenes, dock, command, settings

    static let main: [HubTab] = [.home, .shelf, .clips, .actions, .scenes, .dock]

    init?(shortcut: Int) {
        guard Self.main.indices.contains(shortcut - 1) else { return nil }
        self = Self.main[shortcut - 1]
    }

    var name: String {
        switch self {
        case .home: "Home"
        case .shelf: "Shelf"
        case .clips: "Copied items"
        case .actions: "Quick actions"
        case .scenes: "Scenes"
        case .dock: "Dock previews"
        case .command: "Type a command"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .shelf: "tray"
        case .clips: "doc.on.clipboard"
        case .actions: "bolt"
        case .scenes: "rectangle.split.2x1"
        case .dock: "dock.rectangle"
        case .command: "text.cursor"
        case .settings: "gearshape"
        }
    }
}

/// What shows beside the notch while it is closed.
enum Ear: Equatable {
    case flash(icon: String, text: String)
    case event(String)
    case activity(player: Bool, timer: String?)

    /// Room on each side of the notch. Kept small, because menu bar icons start close to it.
    var width: CGFloat {
        if case .activity(player: true, timer: nil) = self { 38 } else { 50 }
    }

    /// Short messages appear by themselves, so they never react to the mouse resting there.
    var opensOnHover: Bool {
        if case .flash = self { false } else { true }
    }
}

/// Everything the panel shows, plus the pieces that do the work.
@Observable
final class HubModel {
    var presentation = Presentation.closed {
        didSet { if oldValue != presentation { presentationChanged() } }
    }
    var tab = HubTab.home {
        didSet {
            guard oldValue != tab else { return }
            let all = HubTab.allCases
            tabDirection = all.firstIndex(of: tab)! > all.firstIndex(of: oldValue)! ? 1 : -1
            if let index = HubTab.main.firstIndex(of: tab) { lastMainTab = index }
        }
    }
    @ObservationIgnored private(set) var tabDirection: CGFloat = 1     // which side the new view comes from
    @ObservationIgnored private(set) var lastMainTab = 0
    var query = "" { didSet { if oldValue != query { selection = 0 } } }
    var selection = 0
    var focusCount = 0
    var geometry = NotchGeometry(screen: .zero, notch: CGSize(width: 185, height: 33.5), isReal: true)
    var hotKeyWorks = true
    private(set) var flash: (icon: String, text: String)?
    private(set) var now = Date.now

    let settings: HubSettings
    let timer: TimerModel
    let player: PlayerModel
    let calendar: CalendarModel
    let shelf: ShelfModel
    let clipboard: ClipboardModel
    let actions: ActionsModel
    let scenes: ScenesModel
    let dock: DockModel
    let power = PowerWatcher()

    @ObservationIgnored var requestOpen: (HubTab) -> Void = { _ in }
    /// Opens without taking the keyboard, for things the notch shows by itself.
    @ObservationIgnored var requestShow: (HubTab) -> Void = { _ in }
    @ObservationIgnored var requestClose: () -> Void = {}
    @ObservationIgnored var requestKeyboard: () -> Void = {}
    @ObservationIgnored var presentationChanged: () -> Void = {}
    @ObservationIgnored var isDraggingOut = false
    @ObservationIgnored private var flashTask: Task<Void, Never>?
    @ObservationIgnored private var heartbeat: Timer?

    init(defaults: UserDefaults = .standard, system: SystemControl = MacSystem(),
         pasteboard: NSPasteboard = .general) {
        settings = HubSettings(defaults: defaults)
        timer = TimerModel(defaults: defaults)
        player = PlayerModel()
        calendar = CalendarModel()
        shelf = ShelfModel(defaults: defaults)
        clipboard = ClipboardModel(pasteboard: pasteboard)
        actions = ActionsModel(system: system)
        scenes = ScenesModel(system: system)
        dock = DockModel(defaults: defaults)

        timer.onFinish = { [weak self] in
            guard let self else { return }
            system.playDoneSound()
            if self.presentation != .open { self.presentation = .done }
        }
        clipboard.onCopy = { [weak self] in self?.show(flash: "checkmark", "Copied") }
        power.onPluggedIn = { [weak self] in self?.show(flash: "bolt.fill", "\($0)%") }
    }

    /// The other parts are sub-apps. The notch is where they report, and where they are controlled.

    func connectDock() {
        dock.requestScreen = { [weak self] in self?.requestShow(.dock) }
        dock.onPermission = { [weak self] isReady in
            guard let self else { return }
            self.scenes.refresh()       // Scenes uses the same Accessibility switch
            if isReady { self.requestShow(.dock) } else { self.show(flash: "checkmark", "On") }
        }
        dock.start()
    }

    func startServices() {
        connectDock()
        timer.restore()
        player.start()
        calendar.start()
        clipboard.isOn = settings.rememberCopies
        power.start()
        actions.refresh()
        settings.repairLogin()
        settings.refresh()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.beat() }
        }
        heartbeat?.tolerance = 2
    }

    func stopServices() {
        heartbeat?.invalidate()
        clipboard.isOn = false
        actions.releaseAll()
        player.stop()
        dock.stop()
    }

    private func beat() {
        now = .now
        calendar.dropFinished(now: now)
    }

    // MARK: Closed state

    var ear: Ear? {
        guard geometry.isReal else { return nil }
        if let flash { return .flash(icon: flash.icon, text: flash.text) }
        if settings.showEvent, let text = calendar.earText(now: now) { return .event(text) }
        let playing = settings.showMusic && player.isPlaying
        let time = settings.showTimer && timer.isRunning ? timer.shortLabel : nil
        return playing || time != nil ? .activity(player: playing, timer: time) : nil
    }

    func show(flash icon: String, _ text: String) {
        flash = (icon, text)
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            self?.flash = nil
        }
    }

    // MARK: Open state

    func show(_ tab: HubTab) {
        self.tab = tab
        if tab != .command { query = "" }
        refresh(tab)
        requestKeyboard()
    }

    func didOpen() {
        dock.stepAside()
        now = .now
        refresh(tab)
        if tab != .dock { afterMoving { $0.dock.refresh() } }
    }

    func didClose() {
        query = ""
    }

    /// Asking macOS about these can take a few milliseconds, so let the panel finish moving first.
    private func afterMoving(_ run: @escaping (HubModel) -> Void) {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            if let self, self.presentation == .open { run(self) }
        }
    }

    private func refresh(_ tab: HubTab) {
        switch tab {
        case .home: afterMoving { $0.calendar.refresh() }
        case .shelf: shelf.refresh()
        case .clips: clipboard.checkAccess()
        case .actions: actions.refresh()
        case .scenes: scenes.refresh()
        case .settings: afterMoving { $0.settings.refresh() }
        case .dock: afterMoving { $0.dock.refresh() }
        case .command: dock.loadWindows()
        }
    }

    func toggleSetting(_ key: HubSettings.Key) {
        settings.toggle(key)
        if key == .rememberCopies { clipboard.isOn = settings.rememberCopies }
    }

    // MARK: Actions

    func run(_ action: QuickAction) {
        switch action {
        case .keepAwake, .darkMode, .hideIcons, .muteMic:
            actions.toggle(action)
        case .screenshot:
            requestClose()
            actions.takeScreenshot()
        case .pickColor:
            requestClose()
            actions.pickColor { [weak self] hex in
                guard let self else { return }
                self.clipboard.copy(text: hex)
                self.show(flash: "checkmark", "Copied")
            }
        case .downloads:
            requestClose()
            actions.openDownloads()
        case .newNote:
            show(.command)
            query = "note "
        }
    }

    // MARK: Commands

    var results: [Command] {
        let commands = Command.matches(for: query)
        switch commands.first {
        case .note: return commands
        case .timer where !query.isEmpty: return commands       // you clearly mean the command
        default: break
        }
        return Array((commands + dock.matches(for: query).map(Command.window)).prefix(3))
    }

    func moveSelection(_ step: Int) {
        guard !results.isEmpty else { return }
        selection = (selection + step + results.count) % results.count
    }

    func runSelected() {
        guard results.indices.contains(selection) else { return }
        run(results[selection])
    }

    func run(_ command: Command) {
        switch command {
        case .timer(let minutes):
            timer.start(minutes: minutes)
            show(.home)
        case .note(let text):
            // Keep what was typed until it is really saved.
            actions.saveNote(text) { [weak self] saved in
                guard let self else { return }
                if saved, self.query.trimmingCharacters(in: .whitespaces) == "note " + text { self.query = "" }
                self.actions.noteMessage = saved ? "Saved in Notes" : "Allow Notch Hub to use Notes, then press Return again"
                if saved { self.show(flash: "checkmark", "Saved") }
            }
            return
        case .scene(let scene):
            start(scene)
            show(.scenes)
        case .keepAwake:
            actions.toggle(.keepAwake)
            show(.actions)
        case .open(let tab):
            show(tab)
        case .dockPreviews:
            dock.settings.isOn.toggle()
            show(.dock)
        case .window(let window):
            requestClose()
            dock.go(to: window)
        }
        query = ""
    }

    func start(_ scene: WorkScene) {
        scenes.start(scene)
        if scene.startsTimer, !timer.isRunning { timer.start(minutes: 25) }
    }
}
