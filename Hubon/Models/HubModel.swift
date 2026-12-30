import SwiftUI
import Observation

enum HubTab: String, CaseIterable {
    case home, shelf, clips, actions, scenes, command

    /// The ones you can turn off and put in your own order. The command bar is always there.
    static let tools: [HubTab] = [.home, .shelf, .clips, .actions, .scenes]

    var name: String { self == .command ? "Type a command" : rawValue.capitalized }

    var icon: String {
        switch self {
        case .home: "house"
        case .shelf: "tray"
        case .clips: "doc.on.clipboard"
        case .actions: "bolt"
        case .scenes: "rectangle.split.2x1"
        case .command: "text.cursor"
        }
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
            asking = nil
            let all = settings.toolOrder + [.command]
            tabDirection = all.firstIndex(of: tab) ?? 0 > all.firstIndex(of: oldValue) ?? 0 ? 1 : -1
            if tab != .command { lastTool = tab }
        }
    }
    @ObservationIgnored private(set) var tabDirection: CGFloat = 1     // which side the new view comes from
    @ObservationIgnored private(set) var lastTool = HubTab.home
    /// An action that waits for your yes, such as emptying the Trash.
    var asking: QuickAction?
    var query = "" { didSet { if oldValue != query { selection = 0 } } }
    var selection = 0
    var focusCount = 0
    var place = NotchGeometry(screen: .zero, notch: CGSize(width: 185, height: 33.5), isReal: true)
    var geometry: NotchGeometry {
        var geometry = place
        geometry.openWidth = settings.width
        return geometry
    }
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

    /// Opens the Hubon window. Without a page, it stays on the one you were on.
    @ObservationIgnored var requestWindow: (HubPage?) -> Void = { _ in }
    /// Opens without taking the keyboard, for things the notch shows by itself.
    @ObservationIgnored var requestShow: (HubTab) -> Void = { _ in }
    @ObservationIgnored var requestClose: () -> Void = {}
    @ObservationIgnored var requestKeyboard: () -> Void = {}
    @ObservationIgnored var presentationChanged: () -> Void = {}
    @ObservationIgnored var isDraggingOut = false
    @ObservationIgnored private var flashTask: Task<Void, Never>?
    @ObservationIgnored private var heartbeat: Timer?

    init(defaults: UserDefaults = .standard, settings shared: HubSettings? = nil, scenes sharedScenes: ScenesModel? = nil, system: SystemControl = MacSystem(),
         pasteboard: NSPasteboard = .general) {
        let settings = shared ?? HubSettings(defaults: defaults)
        self.settings = settings
        timer = TimerModel(defaults: defaults)
        player = PlayerModel()
        calendar = CalendarModel()
        shelf = ShelfModel(defaults: defaults, keepsFiles: settings.keepsFiles)
        clipboard = ClipboardModel(pasteboard: pasteboard)
        actions = ActionsModel(system: system)
        scenes = sharedScenes ?? ScenesModel(system: system, defaults: defaults)
        dock = DockModel(defaults: defaults)

        timer.onFinish = { [weak self] in
            guard let self else { return }
            system.playDoneSound()
            if self.presentation != .open { self.presentation = .done }
        }
        clipboard.onCopy = { [weak self] in self?.show(flash: "checkmark", "Copied") }
        if shared == nil {
            settings.toolsChanged = { [weak self] in self?.toolsChanged() }
            settings.shelfChanged = { [weak self] in
                guard let self else { return }
                self.shelf.keepsFiles = self.settings.keepsFiles
            }
        }
        tab = settings.firstTool
        lastTool = settings.firstTool
        power.onPluggedIn = { [weak self] in self?.show(flash: "bolt.fill", "\($0)%") }
    }

    /// The other parts are sub-apps. The notch is where they report, and where they are controlled.

    func connectDock() {
        dock.requestScreen = { [weak self] in self?.requestWindow(.dock) }
        dock.onPermission = { [weak self] isReady in
            guard let self else { return }
            self.scenes.refresh()       // Scenes uses the same Accessibility switch
            if isReady { self.requestWindow(nil) }
            self.show(flash: "checkmark", "On")
        }
        dock.start()
    }

    func startServices() {
        connectDock()
        timer.restore()
        player.start()
        calendar.start()
        clipboard.isOn = settings.isOn(.clips)
        power.start()
        actions.refresh()
        settings.repairLogin()
        settings.refreshLogin()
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
        if settings.forgetsDaily { clipboard.forget(before: Calendar.current.startOfDay(for: now)) }
    }

    private func toolsChanged() {
        clipboard.isOn = settings.isOn(.clips)
        leaveHiddenTool()
    }

    /// If you turn off the tool that is showing, the notch goes to your first one.
    func leaveHiddenTool() { if tab != .command, !settings.isOn(tab) { tab = settings.firstTool } }

    func tool(_ number: Int) -> HubTab? {
        let tools = settings.tools
        return tools.indices.contains(number - 1) ? tools[number - 1] : nil
    }

    // MARK: Closed state

    var ear: Ear? {
        guard geometry.isReal else { return nil }
        if let flash { return .message(flash.icon, flash.text) }
        let left = content(settings.left), right = content(settings.right)
        // The same thing on both sides is split over them: the cover here, its moving bars there.
        if settings.left == settings.right, left != nil {
            switch settings.left {
            case .player: return Ear(left: .art, right: .bars)
            case .timer: return Ear(left: .ring, right: right)
            case .event: return Ear(left: .calendar, right: right)
            case .nothing: break
            }
        }
        return Ear(left: left, right: right)
    }

    /// nil while there is nothing to show.
    private func content(_ item: SideItem) -> Ear.Side? {
        switch item {
        case .player: player.isPlaying ? .art : nil
        case .timer: timer.isRunning ? .time(timer.shortLabel) : nil
        case .event: calendar.earText(now: now).map(Ear.Side.event)
        case .nothing: nil
        }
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
        afterMoving { $0.dock.refresh() }
    }

    func didClose() {
        query = ""
        asking = nil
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
        case .command: dock.loadWindows()
        }
    }

    // MARK: Actions

    func run(_ action: QuickAction) {
        switch action {
        case .keepAwake, .darkMode, .hideIcons, .muteMic, .wifi:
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
        case .lockScreen:
            requestClose()
            actions.lockScreen()
        case .emptyTrash:
            if settings.asksFirst { asking = action } else { emptyTrash() }
        }
    }

    /// You said yes.
    func confirm() {
        guard asking == .emptyTrash else { return }
        asking = nil
        emptyTrash()
    }

    private func emptyTrash() {
        requestClose()
        actions.emptyTrash { [weak self] icon, text in self?.show(flash: icon, text) }
    }

    // MARK: Commands

    var results: [Command] {
        let commands = Command.matches(for: query, tools: settings.tools)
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
            if settings.homeTimer { finish(.home, "timer", "Started") } else {
                requestClose()
                show(flash: "timer", "Started")
            }
        case .note(let text):
            // Keep what was typed until it is really saved.
            actions.saveNote(text) { [weak self] saved in
                guard let self else { return }
                if saved, self.query.trimmingCharacters(in: .whitespaces) == "note " + text { self.query = "" }
                self.actions.noteMessage = saved ? "Saved in Notes" : "Allow Hubon to use Notes, then press Return again"
                if saved { self.show(flash: "checkmark", "Saved") }
            }
            return
        case .scene(let scene):
            start(scene)        // already on? Then this tidies its windows again
            finish(.scenes, HubTab.scenes.icon, scene.name)
        case .action(let action):
            run(action)
            if action == .newNote { return }        // the field now waits for your words
            if action.isSwitch { finish(.actions, action.icon, "Done") }
        case .open(let tab):
            show(tab)
        case .customize:
            requestClose()
            requestWindow(.notch)
        case .dockPreviews:
            dock.settings.isOn.toggle()
            requestClose()
            show(flash: "dock.rectangle", dock.settings.isOn ? "On" : "Off")
        case .window(let window):
            requestClose()
            dock.go(to: window)
        }
        query = ""
    }

    /// Shows the tool where you can see what happened. If you turned that tool off, a short message does it.
    private func finish(_ tool: HubTab, _ icon: String, _ text: String) {
        if settings.isOn(tool) { return show(tool) }
        requestClose()
        show(flash: icon, text)
    }

    func start(_ scene: WorkScene) {
        guard scenes.opening == nil else { return }
        scenes.start(scene)
        if scenes[scene].startsTimer, !timer.isRunning { timer.start(minutes: 25) }
    }

    func toggle(_ scene: WorkScene) {
        if scenes.active == scene { scenes.end() } else { start(scene) }
    }
}
