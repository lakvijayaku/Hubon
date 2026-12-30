import SwiftUI

/// Lights up the control under the mouse.
///
/// SwiftUI's own `onHover` is made for the active app, and Hubon never becomes active. So the
/// controller, which always knows where the mouse is, passes the position here instead.
final class HoverTracker {
    static let shared = HoverTracker()
    private var targets: [ObjectIdentifier: HoverTarget] = [:]
    private(set) var point: CGPoint?

    /// `point` is measured from the top left of the window. nil means the mouse is not on the panel.
    func move(to point: CGPoint?) {
        self.point = point
        for target in targets.values { target.update(point) }
    }

    func add(_ target: HoverTarget) {
        targets[ObjectIdentifier(target)] = target
        target.update(point)        // it may have appeared right under a still mouse
    }

    func remove(_ target: HoverTarget) {
        targets[ObjectIdentifier(target)] = nil
        target.update(nil)
    }
}

@Observable
final class HoverTarget {
    private(set) var isHovering = false
    @ObservationIgnored var frame = CGRect.zero { didSet { update(HoverTracker.shared.point) } }
    @ObservationIgnored var visibleArea: CGRect? { didSet { update(HoverTracker.shared.point) } }

    func update(_ point: CGPoint?) {
        let now = point.map { frame.contains($0) && visibleArea?.contains($0) != false } ?? false
        if now != isHovering { isHovering = now }   // only the boxes that change are redrawn
    }
}

extension EnvironmentValues {
    @Entry var isHubHovering = false
    /// The visible part of a scroll view, so rows scrolled out of sight never light up.
    @Entry var hoverArea: CGRect?
}

/// Every button uses this: it lights up under the mouse and gives a little while pressed.
struct HubButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.22, bounce: 0.3), value: configuration.isPressed)
            #if DEBUG
            .background { if HitTargets.isRecording { PressRecorder(isPressed: configuration.isPressed) } }
            #endif
            .modifier(LightsUp())
    }
}

/// Follows the mouse and tells the content inside when it is under it.
private struct LightsUp: ViewModifier {
    @State private var target = HoverTarget()
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.hoverArea) private var hoverArea
    @Environment(\.isExample) private var isExample

    func body(content: Content) -> some View {
        if isExample { content } else { follow(content) }
    }

    private func follow(_ content: Content) -> some View {
        content
            .environment(\.isHubHovering, target.isHovering && isEnabled)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { target.frame = $0 }
            .onChange(of: hoverArea, initial: true) { target.visibleArea = hoverArea }
            .onAppear { HoverTracker.shared.add(target) }
            .onDisappear { HoverTracker.shared.remove(target) }
    }
}

/// The fill of a box or button. Dark ones turn light grey under the mouse, white ones turn darker.
/// It is a plain color, not a filter. It appears in the very next frame, and only fades on the way out.
struct LitFill<S: Shape>: View {
    let color: Color
    let shape: S
    @Environment(\.isHubHovering) private var isHovering

    var body: some View {
        shape.fill(color).overlay {
            shape.fill(color == .white ? Color.black.opacity(0.16) : Color.white.opacity(0.14))
                .opacity(isHovering ? 1 : 0)
                .animation(isHovering ? nil : Motion.quick, value: isHovering)
        }
    }
}

/// The grey patch behind buttons that are only an icon.
struct HoverPatch: View {
    var onWhite = false
    @Environment(\.isHubHovering) private var isHovering
    var body: some View {
        Capsule().fill(onWhite ? Color.black.opacity(0.16) : Color(white: 0.2))
            .opacity(isHovering ? 1 : 0)
            .animation(isHovering ? nil : Motion.quick, value: isHovering)
    }
}

private struct HoverArea: ViewModifier {
    @State private var area: CGRect?
    func body(content: Content) -> some View {
        content
            .environment(\.hoverArea, area)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { area = $0 }
    }
}

extension View {
    /// For boxes that aren't buttons, such as files on the shelf.
    func lightsUp() -> some View { modifier(LightsUp()) }
    func limitsHover() -> some View { modifier(HoverArea()) }
}
