import SwiftUI

enum Theme {
    static let accent = Color(red: 0x8F / 255, green: 0xD3 / 255, blue: 0xE0 / 255)
    static let card = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    static let raised = Color(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255)
    static let control = Color(red: 0x3A / 255, green: 0x3A / 255, blue: 0x3C / 255)
    static let quiet = Color(red: 0xAE / 255, green: 0xAE / 255, blue: 0xB2 / 255)
    static let title = Color(red: 0xD1 / 255, green: 0xD1 / 255, blue: 0xD6 / 255)
    static let icon = Color(red: 0xC7 / 255, green: 0xC7 / 255, blue: 0xCC / 255)
}

/// The black shape, with small curves where it meets the top edge of the screen. It is drawn at `size`,
/// in the top middle, so growing it only redraws one outline and never lays out the content again.
struct NotchShape: Shape {
    var size: CGSize
    var radius: CGFloat
    var shoulder: CGFloat

    var animatableData: AnimatablePair<CGSize.AnimatableData, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(size.animatableData, AnimatablePair(radius, shoulder)) }
        set {
            size.animatableData = newValue.first
            radius = newValue.second.first
            shoulder = newValue.second.second
        }
    }

    func path(in space: CGRect) -> Path {
        let rect = CGRect(x: space.midX - size.width / 2 - shoulder, y: space.minY, width: size.width + shoulder * 2, height: size.height)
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
    func card(_ color: Color = Theme.card, radius: CGFloat = 16) -> some View {
        background(LitFill(color: color, shape: .rect(cornerRadius: radius, style: .continuous)))
            .contentShape(.rect(cornerRadius: radius, style: .continuous))
    }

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

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                HitTargets.frames[name] = $0
                HitTargets.owners[name] = id
            }
            .onDisappear { if HitTargets.owners[name] == id { HitTargets.frames[name] = nil } }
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
