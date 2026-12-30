import SwiftUI

/// One black shape that changes size, with different content inside it.
struct HubView: View {
    let model: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = model.presentation
        let ear = model.ear
        let isClosed = state == .closed
        let shape = NotchShape(size: model.geometry.size(state, ear: ear), radius: isClosed ? 10 : state == .open ? 34 : 30, shoulder: isClosed ? 6 : 12)
        let motion: Animation? = reduceMotion ? nil : isClosed ? Motion.close : Motion.open
        let arrive = Motion.arrive(reduceMotion: reduceMotion)

        ZStack(alignment: .top) {
            shape.fill(.black).shadow(color: .black.opacity(isClosed ? 0 : 0.35), radius: 18, y: 10)
            ZStack(alignment: .top) {
                switch state {
                case .closed: if let ear { ClosedView(model: model, ear: ear).transition(arrive) }
                case .open: OpenView(model: model).transition(arrive)
                case .drop: DropView().transition(arrive)
                case .done: DoneView(model: model).transition(arrive)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipShape(shape)
        }
        // Without a real notch there is nothing to blend into, so hide completely when closed.
        .opacity(isClosed && !model.geometry.isReal ? 0 : 1)
        .animation(motion, value: state)
        .animation(motion, value: ear?.width)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .font(.system(size: 14))
        .environment(\.colorScheme, .dark)
    }
}

struct ClosedView: View {
    let model: HubModel
    let ear: Ear

    var body: some View {
        Button { model.requestOpen(.home) } label: {
            HStack(spacing: 0) {
                leading.frame(width: ear.width - 11, alignment: .leading)
                Spacer(minLength: 0)
                trailing.frame(width: ear.width - 11, alignment: .trailing)
            }
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(Theme.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .frame(width: model.geometry.notch.width + ear.width * 2, height: model.geometry.notch.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .hitTarget("Ears")
    }

    @ViewBuilder private var leading: some View {
        switch ear {
        case .flash(let icon, _): Image(systemName: icon)
        case .event: Image(systemName: "calendar")
        case .activity(let playing, _):
            if playing {
                PlayerThumbnail(player: model.player)
            } else {
                ZStack {
                    Circle().stroke(Theme.control, lineWidth: 3)
                    Circle().trim(from: 0, to: model.timer.fraction)
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 15, height: 15)
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        switch ear {
        case .flash(_, let text), .event(let text): Text(text)
        case .activity(_, let timer?): Text(timer)
        case .activity: Bars()
        }
    }

    private var label: String {
        switch ear {
        case .flash(_, let text): text
        case .event(let text): "Next event: \(text). Open Notch Hub"
        case .activity(let playing, let timer):
            [playing ? "Playing: \(model.player.media?.title ?? "")" : nil, timer.map { "Timer: \($0) left" }, "Open Notch Hub"].compactMap { $0 }.joined(separator: ". ")
        }
    }
}

/// The moving sound bars. Core Animation runs them, so the app itself stays asleep.
struct Bars: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 21, height: 16))
        view.wantsLayer = true
        for (index, height) in [8.0, 15, 11, 6].enumerated() {
            let bar = CALayer()
            bar.backgroundColor = NSColor(Theme.accent).cgColor
            bar.cornerRadius = 1.5
            bar.bounds = CGRect(x: 0, y: 0, width: 3, height: height)
            bar.position = CGPoint(x: 1.5 + Double(index) * 6, y: 8)
            if !reduceMotion {
                let move = CABasicAnimation(keyPath: "transform.scale.y")
                move.fromValue = 0.45
                move.toValue = 1
                move.duration = 0.45
                move.autoreverses = true
                move.repeatCount = .infinity
                move.isRemovedOnCompletion = false
                move.timeOffset = [0, 0.3, 0.6, 0.15][index]
                move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                move.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
                bar.add(move, forKey: "move")
            }
            view.layer?.addSublayer(bar)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? { CGSize(width: 21, height: 16) }
}

struct DropView: View {
    var body: some View {
        VStack(spacing: 1) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.accent).padding(.bottom, 2)
            Text("Drop to keep on the shelf").font(.system(size: 15, weight: .semibold))
            Text("Drag it out again anywhere").font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }
        .frame(width: 352, height: 96)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
        .padding(.top, 42)
    }
}

struct DoneView: View {
    let model: HubModel

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Time’s up").font(.system(size: 20, weight: .semibold))
                Text("\(model.timer.total / 60) \(model.timer.total == 60 ? "minute" : "minutes") finished")
                    .font(.system(size: 13)).foregroundStyle(Theme.quiet)
            }
            Spacer()
            Pill(title: "5 more", look: .raised) {
                model.timer.addFive()
                model.presentation = .closed
            }
            Pill(title: "Done", look: .bright) {
                model.timer.dismissDone()
                model.presentation = .closed
            }
        }
        .padding(.horizontal, 20)
        .frame(width: NotchGeometry.doneSize.width, height: 60)
        .padding(.top, 40)
    }
}

/// The top row plus the chosen view. Its size is fixed, so nothing shifts while the shape grows.
struct OpenView: View {
    let model: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let slide = Motion.slide(model.tabDirection, reduceMotion: reduceMotion)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(HubTab.main, id: \.self) { tab in
                        TabButton(tab: tab, isOn: model.tab == tab, shortcut: HubTab.main.firstIndex(of: tab)! + 1) { model.show(tab) }
                    }
                }
                .background(alignment: .leading) { tabPill }
                .overlay(alignment: .leading) {
                    // The same icons in black, visible only where the pill is, so they change color as it passes.
                    HStack(spacing: 0) {
                        ForEach(HubTab.main, id: \.self) { tab in
                            Image(systemName: tab.icon).font(.system(size: 14, weight: .medium)).foregroundStyle(.black).frame(width: TabButton.width, height: 38)
                        }
                    }
                    .mask(alignment: .leading) { tabPill }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                Spacer()
                Button { model.show(.command) } label: {
                    HStack(spacing: 14) {
                        Text("Type a command")
                        if model.hotKeyWorks { Text("⌥N").opacity(0.8) }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(model.tab == .command ? .black : Color(white: 0.84))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(LitFill(color: model.tab == .command ? .white : Theme.raised, shape: .capsule))
                    .contentShape(.capsule)
                }
                .buttonStyle(HubButtonStyle())
                .accessibilityAddTraits(model.tab == .command ? .isSelected : [])
                .hitTarget("tab.command")
                TabButton(tab: .settings, isOn: model.tab == .settings, shortcut: nil) { model.show(.settings) }
            }
            .frame(height: 38)
            .padding(.horizontal, -8)

            ZStack(alignment: .top) {
                TabContent(model: model, tab: model.tab).id(model.tab).transition(slide)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(Motion.content, value: model.tab)
            .padding(.top, 12)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .frame(width: NotchGeometry.openSize.width, height: NotchGeometry.openSize.height)
    }
}

extension OpenView {
    /// One white pill that glides to the tab you pick.
    private var tabPill: some View {
        Capsule().fill(.white).frame(width: 34, height: 28)
            .offset(x: CGFloat(model.lastMainTab) * TabButton.width + 2)
            .opacity(HubTab.main.contains(model.tab) ? 1 : 0)
            .animation(reduceMotion ? nil : Motion.glide, value: model.tab)
    }
}

struct TabContent: View {
    let model: HubModel
    let tab: HubTab

    var body: some View {
        switch tab {
        case .home: HomeView(model: model)
        case .shelf: ShelfView(model: model)
        case .clips: ClipsView(model: model)
        case .actions: ActionsView(model: model)
        case .scenes: ScenesView(model: model)
        case .dock: DockView(dock: model.dock)
        case .command: CommandView(model: model)
        case .settings: SettingsView(model: model)
        }
    }
}

/// The first look at a screen is slow, because its icons and fonts load then. This prepares every screen
/// once, out of sight, right after launch, so your first visit is as smooth as the rest.
enum WarmUp {
    static func run(_ model: HubModel) async {
        for tab in HubTab.allCases {
            let view = TabContent(model: model, tab: tab).frame(width: 640, height: 182).foregroundStyle(.white).environment(\.colorScheme, .dark)
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(x: 0, y: 0, width: 640, height: 182)
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(60))     // leaves room for everything else
        }
    }
}

struct TabButton: View {
    static let width: CGFloat = 38      // six of these fit beside the notch
    let tab: HubTab
    let isOn: Bool
    let shortcut: Int?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isOn && tab == .settings ? .black : Theme.icon)
                .frame(width: 34, height: 28)
                .animation(Motion.quick, value: isOn)
                .background { HoverPatch(onWhite: isOn) }
                .background { if tab == .settings { Capsule().fill(.white).opacity(isOn ? 1 : 0).animation(Motion.quick, value: isOn) } }
                .frame(width: Self.width, height: 38)
                .contentShape(.rect)
        }
        .buttonStyle(HubButtonStyle())
        .help(shortcut.map { "\(tab.name) (\($0))" } ?? tab.name)
        .accessibilityLabel(tab.name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .hitTarget("tab.\(tab.rawValue)")
    }
}
