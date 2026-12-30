import SwiftUI

/// The sidebar and the page you picked.
struct HubWindowView: View {
    let model: HubModel
    @Bindable var state: WindowState
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                if state.page.hasStage { Stage(model: model, state: state).transition(.opacity) }
                GeometryReader { space in
                    ScrollView {
                        page.id(state.page).transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
                            .frame(maxWidth: 1080)
                            .frame(maxWidth: .infinity, minHeight: space.size.height, alignment: .top)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
            .background(palette.window)
            .animation(Motion.content, value: state.page)
        }
        .font(.system(size: 15))
        .foregroundStyle(palette.ink)
        .tint(palette.tide)
        .ignoresSafeArea()
        .task { await watchPermissions() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(HubPage.allCases, id: \.self) { page in
                if page == .general { Spacer(minLength: 0) }
                SidebarButton(page: page, isOn: state.page == page) { state.page = page }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 56)
        .padding(.bottom, 16)
        .frame(width: 212)
        .frame(maxHeight: .infinity)
        .background(palette.side)
    }

    @ViewBuilder private var page: some View {
        switch state.page {
        case .notch: NotchPage(settings: model.settings, state: state)
        case .tools: ToolsPage(model: model, state: state)
        case .actions: ActionsPage(settings: model.settings)
        case .scenes: ScenesPage(model: model, state: state)
        case .dock: DockPage(dock: model.dock)
        case .commands: CommandsPage(model: model, state: state)
        case .general: GeneralPage(model: model, state: state)
        }
    }

    /// While the window is open, a switch you flip in System Settings shows up here within a second.
    private func watchPermissions() async {
        model.settings.refreshLogin()
        while !Task.isCancelled {
            model.dock.refresh()
            model.scenes.refresh()
            model.calendar.checkAccess()
            model.clipboard.checkAccess()
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

private struct SidebarButton: View {
    let page: HubPage
    let isOn: Bool
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: page.icon).font(.system(size: 15, weight: .medium)).frame(width: 20)
                Text(page.name).font(.system(size: 15, weight: isOn ? .semibold : .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(isOn ? palette.ink : palette.quiet)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(isOn ? palette.picked : .clear, in: .rect(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(WindowButtonStyle(radius: 12, lights: !isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .hitTarget("w.page.\(page.rawValue)")
    }
}

/// Two columns, the way every page with a stage is laid out.
struct Columns<Left: View, Right: View>: View {
    var ratio: CGFloat = 1
    @ViewBuilder let left: Left
    @ViewBuilder let right: Right

    var body: some View {
        SplitLayout(ratio: ratio) {
            VStack(alignment: .leading, spacing: 0) { left }.frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 0) { right }.frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(EdgeInsets(top: 26, leading: 36, bottom: 28, trailing: 36))
    }
}

private struct SplitLayout: Layout {
    let ratio: CGFloat
    var gap: CGFloat = 48

    private func widths(_ width: CGFloat) -> (CGFloat, CGFloat) {
        let left = (width - gap) * ratio / (ratio + 1)
        return (left, width - gap - left)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 856, sizes = widths(width)
        let heights = [subviews[0].sizeThatFits(.init(width: sizes.0, height: nil)).height, subviews[1].sizeThatFits(.init(width: sizes.1, height: nil)).height]
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = widths(bounds.width)
        subviews[0].place(at: bounds.origin, proposal: .init(width: sizes.0, height: nil))
        subviews[1].place(at: CGPoint(x: bounds.minX + sizes.0 + gap, y: bounds.minY), proposal: .init(width: sizes.1, height: nil))
    }
}

/// Owns the window. It exists only while it is open, so a closed window costs nothing.
final class HubWindowController: NSObject, NSWindowDelegate {
    static let size = CGSize(width: 1140, height: 740)
    static let smallest = CGSize(width: 960, height: 560)

    let model: HubModel
    let state: WindowState
    private(set) var window: NSWindow?
    /// Called about 30 times a second while the mouse moves and Hubon is the app in front. macOS doesn't report the
    /// mouse to an app's own global monitors, so without this the notch and the Dock would ignore you.
    var mouseMoved: () -> Void = {}
    var clicked: () -> Void = {}
    private let isLive: Bool
    private var monitors: [Any] = []
    private var ticker: Timer?
    private var lastMouse = NSPoint.zero

    init(model: HubModel, state: WindowState = WindowState(), live: Bool = true) {
        self.model = model
        self.state = state
        isLive = live
        super.init()
        model.settings.lookChanged = { [weak self] in self?.applyLook() }
    }

    func open(_ page: HubPage? = nil) {
        if let page { state.page = page }
        let isNew = window == nil, window = window ?? make()
        self.window = window
        // With keyboard navigation on, macOS would draw a blue ring around the first button before you press Tab.
        if isNew { DispatchQueue.main.async { window.makeFirstResponder(nil) } }
        guard isLive else { return window.orderFrontRegardless() }
        // In the Dock and the app switcher only while the window is open.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        watch()
    }

    private func make() -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: Self.size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Hubon"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.acceptsMouseMovedEvents = true
        window.tabbingMode = .disallowed
        window.contentMinSize = Self.smallest
        window.delegate = self
        let view = NSHostingView(rootView: HubWindowView(model: model, state: state))
        view.sizingOptions = []
        window.contentView = view
        window.setContentSize(Self.size)
        if isLive {
            window.center()
            window.setFrameAutosaveName("HubonWindow")
            if let area = (window.screen ?? NSScreen.main)?.visibleFrame {     // for example, after you unplugged a big display
                var frame = window.frame
                frame.size.width = min(frame.width, area.width)
                frame.size.height = min(frame.height, area.height)
                frame.origin.x = min(max(frame.minX, area.minX), area.maxX - frame.width)
                frame.origin.y = min(max(frame.minY, area.minY), area.maxY - frame.height)
                window.setFrame(frame, display: false)
            }
        }
        self.window = window
        applyLook()
        return window
    }

    private func applyLook() {
        switch model.settings.look {
        case .day: window?.appearance = NSAppearance(named: .aqua)
        case .night: window?.appearance = NSAppearance(named: .darkAqua)
        case .auto: window?.appearance = nil
        }
        window?.backgroundColor = NSColor(name: nil) { look in
            NSColor((look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? Palette.night : .day).window)
        }
    }

    private func watch() {
        guard monitors.isEmpty else { return }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            nonisolated(unsafe) let key = event     // this always runs on the main thread
            return MainActor.assumeIsolated { self?.window?.isKeyWindow == true && self?.state.record(key) == true } ? nil : event
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            nonisolated(unsafe) let click = event
            MainActor.assumeIsolated { if click.window != nil, click.window === self?.window { self?.clicked() } }
            return event
        }) { monitors.append(monitor) }
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkMouse() }
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func checkMouse() {
        guard NSApp.isActive else { return }
        let mouse = NSEvent.mouseLocation
        guard mouse != lastMouse else { return }
        lastMouse = mouse
        mouseMoved()
    }

    func windowDidResignKey(_ notification: Notification) { state.stopRecording() }

    func windowWillClose(_ notification: Notification) {
        state.stopRecording()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        ticker?.invalidate()
        ticker = nil
        let closing = window
        window = nil
        // Letting go right here would pull the view out from under the click that closed it.
        DispatchQueue.main.async { [self] in
            closing?.contentView = nil
            if isLive, window == nil { NSApp.setActivationPolicy(.accessory) }
        }
    }
}
