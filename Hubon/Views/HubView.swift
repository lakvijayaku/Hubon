import SwiftUI

/// One black shape that changes size, with different content inside it.
struct HubView: View {
    let model: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = model.presentation
        let ear = model.ear
        let isClosed = state == .closed
        let geometry = model.geometry, corners = model.settings.corners
        let shape = NotchShape(size: geometry.size(state, ear: ear), radius: isClosed ? 10 : state == .open ? corners : 30, shoulder: isClosed ? 6 : 12,
                               shift: geometry.shift(state, ear: ear))
        let motion: Animation? = reduceMotion ? nil : isClosed ? Motion.close : Motion.open
        let arrive = Motion.arrive(reduceMotion: reduceMotion)

        ZStack(alignment: .top) {
            shape.fill(.black).shadow(color: .black.opacity(isClosed ? 0 : 0.35), radius: 18, y: 10)
            ZStack(alignment: .top) {
                switch state {
                case .closed: ClosedView(model: model, ear: ear).transition(arrive)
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
        .animation(motion, value: ear?.leftWidth)
        .animation(motion, value: ear?.rightWidth)
        .environment(\.hubWidth, geometry.openWidth - 40)
        .environment(\.hubCorner, min(max(corners - 14, 12), 24))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .font(.system(size: 14))
        .environment(\.colorScheme, .dark)
    }
}

/// The whole closed notch is one button, so a click opens it too.
struct ClosedView: View {
    let model: HubModel
    let ear: Ear?

    var body: some View {
        let left = ear?.leftWidth ?? 0, right = ear?.rightWidth ?? 0, notch = model.geometry.notch
        Button { model.requestShow(model.settings.firstTool) } label: {
            HStack(spacing: 0) {
                side(ear?.left).frame(width: max(0, left - 11), alignment: .leading).padding(.leading, left > 0 ? 8 : 0)
                Spacer(minLength: 0)
                side(ear?.right).frame(width: max(0, right - 11), alignment: .trailing).padding(.trailing, right > 0 ? 8 : 0)
            }
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: notch.width + left + right, height: notch.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .offset(x: (right - left) / 2)
        .accessibilityLabel(label)
        .hitTarget("Ears")
    }

    @ViewBuilder private func side(_ side: Ear.Side?) -> some View {
        switch side {
        case .art: PlayerThumbnail(player: model.player).foregroundStyle(Theme.sun)
        case .bars: Bars()
        case .time(let text): Text(text).foregroundStyle(Theme.sun)
        case .event(let text), .message(let text): Text(text).foregroundStyle(Theme.accent)
        case .calendar: Image(systemName: "calendar").foregroundStyle(Theme.accent)
        case .icon(let name): Image(systemName: name).foregroundStyle(Theme.accent)
        case .ring:
            ZStack {
                Circle().stroke(Theme.control, lineWidth: 3)
                Circle().trim(from: 0, to: model.timer.fraction)
                    .stroke(Theme.sun, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 15, height: 15)
        case nil: EmptyView()
        }
    }

    private var label: String {
        let parts = [ear?.left, ear?.right].compactMap { side -> String? in
            switch side {
            case .art: "Playing: \(model.player.media?.title ?? "")"
            case .time(let text): "Timer: \(text) left"
            case .event(let text): "Next event: \(text)"
            case .message(let text): text
            default: nil
            }
        }
        return (parts + ["Open Hubon"]).joined(separator: ". ")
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
            bar.backgroundColor = NSColor(Theme.sun).cgColor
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

/// The top row plus the chosen view. Its size only changes when you choose another width, so nothing shifts
/// while the shape grows.
struct OpenView: View {
    let model: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tools: [HubTab] { model.settings.tools }

    var body: some View {
        let slide = Motion.slide(model.tabDirection, reduceMotion: reduceMotion), size = model.geometry.openSize
        // Neither half of the top row may reach behind the real notch.
        let half = (size.width - model.geometry.notch.width) / 2 - 14
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                tabs.frame(width: half, alignment: .leading)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        if model.hotKeyWorks { commandButton("Type a command", keys: model.settings.shortcut.label) }
                        commandButton("Type a command", keys: nil)
                    }
                    GearButton { model.requestClose(); model.requestWindow(.notch) }
                }
                .frame(width: half, alignment: .trailing)
            }
            .frame(height: 38)
            .padding(.horizontal, -8)

            ZStack(alignment: .top) {
                if model.asking != nil {
                    AskView(model: model).transition(slide)
                } else {
                    TabContent(model: model, tab: model.tab).id(model.tab).transition(slide)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(Motion.content, value: model.tab)
            .animation(Motion.content, value: model.asking)
            .padding(.top, 12)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .frame(width: size.width, height: size.height)
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(tools, id: \.self) { tab in
                TabButton(tab: tab, isOn: model.tab == tab, shortcut: (tools.firstIndex(of: tab) ?? 0) + 1) { model.show(tab) }
            }
        }
        .background(alignment: .leading) { tabPill }
        .overlay(alignment: .leading) {
            // The same icons in black, visible only where the pill is, so they change color as it passes.
            HStack(spacing: 0) {
                ForEach(tools, id: \.self) { tab in
                    Image(systemName: tab.icon).font(.system(size: 14, weight: .medium)).foregroundStyle(.black).frame(width: TabButton.width, height: 38)
                }
            }
            .mask(alignment: .leading) { tabPill }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// One white pill that glides to the tab you pick.
    private var tabPill: some View {
        Capsule().fill(.white).frame(width: 34, height: 28)
            .offset(x: CGFloat(tools.firstIndex(of: model.lastTool) ?? 0) * TabButton.width + 2)
            .opacity(tools.contains(model.tab) ? 1 : 0)
            .animation(reduceMotion ? nil : Motion.glide, value: model.tab)
    }

    private func commandButton(_ title: String, keys: String?) -> some View {
        let isOn = model.tab == .command
        return Button { model.show(.command) } label: {
            HStack(spacing: 12) {
                Text(title)
                if let keys { Text(keys).opacity(0.8) }
            }
            .font(.system(size: 13))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(isOn ? .black : Theme.title)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(LitFill(color: isOn ? .white : Theme.raised, shape: .capsule))
            .contentShape(.capsule)
        }
        .buttonStyle(HubButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .hitTarget("tab.command")
    }
}

/// Shown before something that can't be undone.
struct AskView: View {
    let model: HubModel

    var body: some View {
        VStack(spacing: 6) {
            Text("Empty the Trash?").font(.system(size: 20, weight: .semibold))
            Text("Everything in it is deleted for good.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
            HStack(spacing: 10) {
                Pill(title: "Cancel") { model.asking = nil }
                Pill(title: "Empty Trash", look: .bright) { model.confirm() }
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        case .command: CommandView(model: model)
        }
    }
}

/// The first look at a screen is slow, because its icons and fonts load then. This prepares every screen
/// once, out of sight, right after launch, so your first visit is as smooth as the rest.
enum WarmUp {
    static func run(_ model: HubModel) async {
        for tab in HubTab.allCases {
            let view = TabContent(model: model, tab: tab).frame(width: 640, height: 182).foregroundStyle(.white)
                .environment(\.colorScheme, .dark).environment(\.isExample, true)
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(x: 0, y: 0, width: 640, height: 182)
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(60))     // leaves room for everything else
        }
    }
}

struct TabButton: View {
    static let width: CGFloat = 38      // five of these fit beside the notch, even at the smallest width
    let tab: HubTab
    let isOn: Bool
    let shortcut: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.icon)
                .frame(width: 34, height: 28)
                .background { HoverPatch(onWhite: isOn) }
                .frame(width: Self.width, height: 38)
                .contentShape(.rect)
        }
        .buttonStyle(HubButtonStyle())
        .help("\(tab.name) (\(shortcut))")
        .accessibilityLabel(tab.name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .hitTarget("tab.\(tab.rawValue)")
    }
}

/// Opens the Hubon window.
private struct GearButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.icon)
                .frame(width: 34, height: 28)
                .background { HoverPatch() }
                .frame(width: TabButton.width, height: 38)
                .contentShape(.rect)
        }
        .buttonStyle(HubButtonStyle())
        .help("Customize Hubon")
        .accessibilityLabel("Customize Hubon")
        .hitTarget("gear")
    }
}
