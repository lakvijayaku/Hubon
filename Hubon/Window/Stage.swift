import SwiftUI

/// The sea at the top of the window, with the real notch hanging into it. It is the same view the real notch uses,
/// with the same settings and pretend content, so it always shows exactly what you will get.
struct Stage: View {
    static let height: CGFloat = 344
    let model: HubModel
    @Bindable var state: WindowState
    @State private var example: HubModel
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: HubModel, state: WindowState) {
        self.model = model
        self.state = state
        _example = State(initialValue: Example.model(like: model))
    }

    var body: some View {
        GeometryReader { space in
            let scale = min(1, (space.size.width - 24) / (example.settings.width + 24))
            ZStack(alignment: .top) {
                Sea()
                if state.page == .dock {
                    DockStage(settings: model.dock.settings, isOn: model.dock.settings.isOn).transition(.opacity)
                } else {
                    HubView(model: example)
                        .frame(width: NotchGeometry.windowSize.width, height: NotchGeometry.windowSize.height)
                        .scaleEffect(scale, anchor: .top)
                        .frame(width: space.size.width, height: Self.height, alignment: .top)
                        .environment(\.isExample, true)
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Example of your notch")
                        .transition(.opacity)
                }
            }
            .frame(width: space.size.width, height: Self.height)
        }
        .frame(height: Self.height)
        .clipped()
        .overlay(alignment: .bottomTrailing) {
            if state.page == .notch { closedOrOpen.padding(.trailing, 24).padding(.bottom, 20).transition(.opacity) }
        }
        .onAppear(perform: follow)
        .onChange(of: state.page, follow)
        .onChange(of: state.tool, follow)
        .onChange(of: state.example, follow)
        .onChange(of: state.showsOpenNotch, follow)
        .onChange(of: model.hotKeyWorks) { example.hotKeyWorks = model.hotKeyWorks }
        .onChange(of: model.settings.toolOrder, follow)
        .onChange(of: model.settings.hiddenTools, follow)
    }

    private func follow() {
        example.hotKeyWorks = model.hotKeyWorks
        switch state.page {
        case .notch:
            example.tab = model.settings.firstTool
            example.presentation = state.showsOpenNotch ? .open : .closed
        case .tools:
            example.tab = state.tool
            example.presentation = .open
        case .actions:
            example.tab = .actions
            example.presentation = .open
        case .commands:
            example.tab = .command
            example.query = Example.commands[state.example].typed
            example.presentation = .open
        case .scenes, .dock, .general: break
        }
    }

    private var closedOrOpen: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { isOpen in
                let isOn = state.showsOpenNotch == isOpen
                Button { state.showsOpenNotch = isOpen } label: {
                    Text(isOpen ? "Open" : "Closed").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isOn ? Color(hex: 0x0A1A1E) : .white)
                        .padding(.horizontal, 18).frame(height: 36)
                        .background { if isOn { Capsule().fill(.white) } }
                }
                .buttonStyle(WindowButtonStyle(radius: 18, lights: !isOn))
                .accessibilityLabel(isOpen ? "Show the open notch" : "Show the closed notch")
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .hitTarget("w.preview.\(isOpen ? "open" : "closed")")
            }
        }
        .padding(4)
        .background(Color(hex: 0x001A1D).opacity(0.62), in: .capsule)
    }
}

/// Plain shapes, because a Canvas would keep about 50 MB of graphics memory busy for one still picture.
struct Sea: View {
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            LinearGradient(colors: [palette.skyTop, palette.skyBottom], startPoint: .top, endPoint: .bottom)
            Disk(y: 20, radius: 380).fill(Color(hex: 0xC9F0F4).opacity(palette.glow.0))
            Disk(y: 20, radius: 230).fill(Color(hex: 0xE8F9FB).opacity(palette.glow.1))
            Disk(y: 38, radius: 104).fill(LinearGradient(colors: [Color(hex: 0xFF9076), Color(hex: 0xEE4A2A)], startPoint: .top, endPoint: .bottom))
            Wave(points: [226, 176, 214, 246, 276, 214], xs: [160, 300, 464, 780]).fill(palette.nearWave)
            Wave(points: [292, 258, 306, 304, 280, 296], xs: [180, 330, 520, 800]).fill(palette.frontWave)
        }
        .accessibilityHidden(true)
    }

    private struct Disk: Shape {
        let y, radius: CGFloat
        func path(in rect: CGRect) -> Path { Path(ellipseIn: CGRect(x: rect.midX - radius, y: rect.minY + y - radius, width: radius * 2, height: radius * 2)) }
    }

    /// Drawn on a 928 point wide board, then stretched sideways to the window.
    private struct Wave: Shape {
        let points, xs: [CGFloat]
        func path(in rect: CGRect) -> Path {
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.width / 928, y: rect.minY + y) }
            var path = Path()
            path.move(to: at(0, points[0]))
            path.addCurve(to: at(xs[2], points[3]), control1: at(xs[0], points[1]), control2: at(xs[1], points[2]))
            // The second half mirrors the last handle, so the two halves meet without a corner.
            path.addCurve(to: at(928, points[5]), control1: at(2 * xs[2] - xs[1], 2 * points[3] - points[2]), control2: at(xs[3], points[4]))
            path.addLine(to: at(928, rect.height))
            path.addLine(to: at(0, rect.height))
            path.closeSubpath()
            return path
        }
    }
}

/// A Dock with a preview box above it. It changes with every choice.
struct DockStage: View {
    let settings: DockPreviewSettings
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let apps: [SceneApp] = [.notes, .safari, .terminal, .messages, .music]

    private var thumb: CGSize {
        switch settings.size {
        case .small: CGSize(width: 132, height: 84)
        case .medium: CGSize(width: 172, height: 108)
        case .large: CGSize(width: 214, height: 132)
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Peek: the window you rest on, at full size behind the box.
            ExampleWindow(isPicture: true, isLive: settings.playsLive).frame(width: 440, height: 262)
                .opacity(isOn && settings.peeks ? 0.55 : 0)
                .scaleEffect(isOn && settings.peeks ? 1 : 0.94)
                .padding(.bottom, 74)
            HStack(spacing: 12) {
                ForEach(Self.apps) { app in
                    AppIcon(app: app).frame(width: 46, height: 46).scaleEffect(isOn && app == .safari ? 1.16 : 1, anchor: .bottom)
                }
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 46, height: 46)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.white.opacity(0.42), in: .rect(cornerRadius: 22, style: .continuous))
            .padding(.bottom, 16)
            VStack(alignment: .leading, spacing: 10) {
                Text("Safari, 2 windows").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).padding(.leading, 4)
                HStack(spacing: 12) {
                    ExampleWindow(isPicture: true, isLive: settings.playsLive).frame(width: thumb.width, height: thumb.height)
                    ExampleWindow(isPicture: false, isLive: false).frame(width: thumb.width, height: thumb.height)
                }
            }
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
            .background(.black, in: .rect(cornerRadius: 24, style: .continuous))
            .scaleEffect(isOn ? 1 : 0.9, anchor: .bottom)
            .opacity(isOn ? 1 : 0)
            .padding(.bottom, 96)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(reduceMotion ? nil : Motion.open, value: isOn)
        .animation(reduceMotion ? nil : Motion.open, value: settings.peeks)
        .animation(reduceMotion ? nil : Motion.open, value: settings.size)
        .animation(Motion.quick, value: settings.playsLive)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example of a Dock preview")
    }
}

private struct ExampleWindow: View {
    let isPicture: Bool
    let isLive: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { Circle().fill(Color(hex: $0)).frame(width: 6, height: 6) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(height: 15)
            .background(.white)
            if isPicture {
                Color.clear.overlay { Seascape().aspectRatio(1, contentMode: .fill) }
                    .overlay {
                        Image(systemName: isLive ? "play.fill" : "photo").font(.system(size: 20)).foregroundStyle(.white)
                            .padding(12).background(.black.opacity(0.35), in: .circle)
                    }
                    .clipped()
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach([0.55, 0.9, 0.86, 0.6], id: \.self) { part in
                        GeometryReader { Capsule().fill(Color(hex: 0x9CABAE)).frame(width: $0.size.width * part) }.frame(height: 5)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(hex: 0xF1F6F7))
            }
        }
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
    }
}

/// Pretend content for the example. Nothing here reaches your Mac, your files or your clipboard.
enum Example {
    static let commands: [(typed: String, does: String)] = [
        ("25", "Starts a 25 minute timer"), ("note buy milk", "Saves it to Notes"), ("study", "Starts your Study scene"),
        ("physics", "Jumps to that window"), ("dark", "Switches dark mode")]

    static func model(like real: HubModel) -> HubModel {
        let model = HubModel(defaults: UserDefaults(suiteName: "com.macbests.notchhub.example") ?? .standard, settings: real.settings,
                             scenes: real.scenes, system: StillSystem(), pasteboard: .withUniqueName())
        model.place = NotchGeometry(screen: .zero, notch: real.place.isReal ? real.place.notch : CGSize(width: 185, height: 33.5), isReal: true)
        model.player.pose(Media(app: "com.apple.Music", title: "Slow Tide", artist: "Marlow Kay", duration: 222, playing: true, rate: 0,
                                commands: [2, 4, 5, 24], position: 84), art: cover)
        model.timer.pose(remaining: 1491, total: 1500)
        model.calendar.preview(.granted, NextEvent(title: "Physics review", start: model.now + 290, end: model.now + 3890, link: nil))
        let folder = URL(filePath: "/Example")
        model.shelf.pose([folder.appending(path: "Lab report.pdf"), folder.appending(path: "Beach.jpg"),
                          folder.appending(path: "Project", directoryHint: .isDirectory)])
        model.clipboard.pose([Clip(content: .link("https://github.com/lakvijayaku/Hubon"), date: model.now),
                              Clip(content: .text("Buy milk, eggs and rice"), date: model.now - 120),
                              Clip(content: .color("#F05133"), date: model.now - 540)])
        model.dock.checkAccessibility = { true }
        model.dock.checkRecording = { true }
        model.dock.pose([OpenWindow(id: 1, app: "Safari", title: "Physics lab")])
        model.actions.refresh()
        return model
    }

    private static let cover = NSImage(size: NSSize(width: 148, height: 148), flipped: true) { rect in
        func fill(_ hex: Int, _ path: NSBezierPath) { NSColor(Color(hex: hex)).setFill(); path.fill() }
        fill(0xFFC4B7, NSBezierPath(rect: rect))
        fill(0xEC5639, NSBezierPath(ovalIn: NSRect(x: 62, y: 26, width: 60, height: 60)))
        for (hex, top) in [(0x2CA0AC, 88.0), (0x004C53, 116.0)] {
            let wave = NSBezierPath()
            wave.move(to: NSPoint(x: 0, y: top))
            wave.curve(to: NSPoint(x: 148, y: top - 6), controlPoint1: NSPoint(x: 50, y: top - 20), controlPoint2: NSPoint(x: 80, y: top + 14))
            wave.line(to: NSPoint(x: 148, y: 148))
            wave.line(to: NSPoint(x: 0, y: 148))
            fill(hex, wave)
        }
        return true
    }
}

/// Changes nothing. The example only looks as if Keep awake is on.
private final class StillSystem: SystemControl {
    let isAwake = true, isDark = false, iconsHidden = false
    let micMuted: Bool? = false, wifiOn: Bool? = true
    func setWifi(_ on: Bool) -> Bool { false }
    func emptyTrash() async -> TrashResult { .failed }
    func lockScreen() {}
    func setAwake(_ on: Bool) -> Bool { false }
    func setDark(_ on: Bool) async -> Bool { false }
    func setIconsHidden(_ on: Bool) {}
    func setMicMuted(_ on: Bool) -> Bool { false }
    func openScreenshot() {}
    func openDownloads() {}
    func pickColor(_ done: @escaping (String?) -> Void) {}
    func saveNote(_ text: String) async -> Bool { false }
    func open(_ windows: [SceneWindow], in area: NSRect) async -> ScenesModel.Outcome { .failed }
    func playDoneSound() {}
}
