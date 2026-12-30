import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// The colors on the black notch. The Hubon window has its own in `Palette`.
enum Theme {
    static let accent = Color(hex: 0x4CBAC6)    // Tide: what you chose
    static let sun = Color(hex: 0xFF7A5F)       // Sun: happening right now
    static let card = Color(hex: 0x1B2224)
    static let raised = Color(hex: 0x2A3437)
    static let control = Color(hex: 0x343E41)
    static let quiet = Color(hex: 0xAAB4B7)
    static let title = Color(hex: 0xD5DFE1)
    static let icon = Color(hex: 0xC3CED1)
}

extension EnvironmentValues {
    /// Room for content in the open notch. It follows the width you choose.
    @Entry var hubWidth: CGFloat = 640
    /// Inner corners follow the outer ones, so nested shapes look like they belong together.
    @Entry var hubCorner: CGFloat = 20
    /// True for the example at the top of the Hubon window. It looks the same but never reacts.
    @Entry var isExample = false
}

/// The black shape, with small curves where it meets the top edge of the screen. It is drawn at `size`,
/// in the top middle, so growing it only redraws one outline and never lays out the content again.
struct NotchShape: Shape {
    var size: CGSize
    var radius: CGFloat
    var shoulder: CGFloat
    var shift: CGFloat = 0      // to the right, when only one side of the closed notch shows something

    var animatableData: AnimatablePair<CGSize.AnimatableData, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get { AnimatablePair(size.animatableData, AnimatablePair(radius, AnimatablePair(shoulder, shift))) }
        set {
            size.animatableData = newValue.first
            radius = newValue.second.first
            shoulder = newValue.second.second.first
            shift = newValue.second.second.second
        }
    }

    func path(in space: CGRect) -> Path {
        let rect = CGRect(x: space.midX + shift - size.width / 2 - shoulder, y: space.minY, width: size.width + shoulder * 2, height: size.height)
        let left = rect.minX + shoulder, right = rect.maxX - shoulder
        let r = max(0, min(radius, rect.height - shoulder, (right - left) / 2))
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: left, y: rect.minY), tangent2End: CGPoint(x: left, y: rect.maxY), radius: shoulder)
        path.addArc(tangent1End: CGPoint(x: left, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.maxY), radius: r)
        path.addArc(tangent1End: CGPoint(x: right, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.minY), radius: r)
        path.addArc(tangent1End: CGPoint(x: right, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: shoulder)
        path.closeSubpath()
        return path
    }
}

/// A thin line between rows.
struct Hairline: View {
    let inset: CGFloat
    var body: some View { Color.white.opacity(0.08).frame(height: 1).padding(.leading, inset).padding(.trailing, 12) }
}

struct Pill: View {
    enum Look { case bright, control, raised }
    let title: String
    var look = Look.control
    var fill = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(look == .bright ? .black : .white)
                .padding(.horizontal, fill ? 0 : 14)
                .frame(maxWidth: fill ? .infinity : nil)
                .frame(height: 32)
                .background(LitFill(color: look == .bright ? .white : look == .control ? Theme.control : Theme.raised, shape: .capsule))
                .contentShape(.capsule)
        }
        .buttonStyle(HubButtonStyle())
        .hitTarget(title)
    }
}

extension View {
    /// A box that lights up. Without a radius it uses the notch's own inner corner.
    func card(_ color: Color = Theme.card, radius: CGFloat? = nil) -> some View { modifier(Card(color: color, radius: radius)) }
    /// A box that only holds other things.
    func tray() -> some View { modifier(Tray()) }

    /// In test builds, records where a control is so the tests can click it. Does nothing in the released app.
    @ViewBuilder func hitTarget(_ name: String) -> some View {
        #if DEBUG
        if HitTargets.isRecording {
            modifier(HitRecorder(name: name))
        } else { self }
        #else
        self
        #endif
    }
}

private struct Card: ViewModifier {
    let color: Color
    let radius: CGFloat?
    @Environment(\.hubCorner) private var corner

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius ?? corner, style: .continuous)
        content.background(LitFill(color: color, shape: shape)).contentShape(shape)
    }
}

private struct Tray: ViewModifier {
    @Environment(\.hubCorner) private var corner
    func body(content: Content) -> some View { content.background(Theme.card, in: .rect(cornerRadius: corner, style: .continuous)) }
}

#if DEBUG
enum HitTargets {
    static var isRecording = false
    static var frames: [String: CGRect] = [:]
    static var owners: [String: UUID] = [:]
    static var pressed: CGRect?     // the button that really received the last press
    static var isDown = false
}

struct PressRecorder: View {
    let isPressed: Bool
    var body: some View {
        GeometryReader { space in
            Color.clear.onChange(of: isPressed) {
                HitTargets.isDown = isPressed
                if isPressed { HitTargets.pressed = space.frame(in: .global) }
            }
        }
    }
}

/// Forgets a control only if a newer one with the same name hasn't replaced it.
private struct HitRecorder: ViewModifier {
    let name: String
    @State private var id = UUID()
    @State private var isGone = false       // a page that is fading out keeps moving
    @Environment(\.isExample) private var isExample

    func body(content: Content) -> some View {
        if isExample { content } else { record(content) }
    }

    private func record(_ content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                guard !isGone else { return }
                HitTargets.frames[name] = $0
                HitTargets.owners[name] = id
            }
            .onChange(of: name) { old, new in       // the same row now shows something else
                if HitTargets.owners[old] == id { HitTargets.frames[new] = HitTargets.frames.removeValue(forKey: old); HitTargets.owners[new] = id }
            }
            .onAppear { isGone = false }
            .onDisappear { isGone = true; if HitTargets.owners[name] == id { HitTargets.frames[name] = nil } }
    }
}
#endif

/// Shown in place of content that needs a permission first.
struct ConnectPrompt: View {
    let title: String
    let detail: String
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
            Pill(title: button, look: .bright, action: action).padding(.top, 8)
        }
        .frame(maxWidth: 430, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
    }
}
