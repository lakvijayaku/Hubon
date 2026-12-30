import SwiftUI

/// Every animation in one place, so the whole app moves the same way.
enum Motion {
    static let open = Animation.spring(duration: 0.42, bounce: 0.16)
    static let close = Animation.spring(duration: 0.34, bounce: 0)
    static let glide = Animation.spring(duration: 0.3, bounce: 0.12)
    static let content = Animation.smooth(duration: 0.26)
    static let quick = Animation.easeOut(duration: 0.14)
    static let toggle = Animation.spring(duration: 0.22, bounce: 0.2)

    /// The shape makes room first, then the content settles in. Leaving is quicker than arriving.
    static func arrive(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: AnyTransition(Arrive(scale: reduceMotion ? 1 : 0.95, blur: reduceMotion ? 0 : 5))
                        .animation(.smooth(duration: 0.3).delay(reduceMotion ? 0 : 0.07)),
                    removal: leave)
    }

    /// Views come in from the side of the tab you picked, after the old one has gone. Two half-faded
    /// screens on top of each other would look muddy.
    static func slide(_ direction: CGFloat, reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: AnyTransition(Arrive(offset: reduceMotion ? 0 : 14 * direction)).animation(content.delay(0.05)),
                    removal: AnyTransition(Arrive()).animation(.easeOut(duration: 0.06)))
    }

    private static let leave = AnyTransition(Arrive()).animation(.easeOut(duration: 0.1))
}

private struct Arrive: Transition {
    var scale: CGFloat = 1
    var blur: CGFloat = 0
    var offset: CGFloat = 0

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .scaleEffect(phase.isIdentity ? 1 : scale, anchor: .top)
            .blur(radius: phase.isIdentity ? 0 : blur)
            .offset(x: phase.isIdentity ? 0 : offset)
            .opacity(phase.isIdentity ? 1 : 0)
            .allowsHitTesting(phase != .didDisappear)
    }
}
