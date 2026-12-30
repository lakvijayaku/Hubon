import Foundation

/// Decides when the preview box appears, swaps to another app, and goes away.
/// No windows or mouse in here, so tests can check every case.
struct DockHoverMachine {
    enum Action: Equatable { case show(pid_t), hide }

    static let openDelay = 0.18     // sweeping across the Dock must not open anything
    static let switchDelay = 0.08   // lets you cut the corner over a neighbour on the way up to the box
    static let closeDelay = 0.28    // forgives a small slip off the edge

    private(set) var shown: pid_t?
    private var candidate: (pid: pid_t, since: TimeInterval)?
    private var leftAt: TimeInterval?
    private var ignored: pid_t?     // clicked just now, so stay quiet until the mouse leaves that icon

    /// The app whose windows are worth fetching right now.
    var wanted: pid_t? { candidate?.pid ?? shown }
    var isIdle: Bool { shown == nil && candidate == nil }

    /// `icon` is the running app under the mouse. `inside` means the mouse is on the box or on the way to it.
    mutating func step(icon: pid_t?, inside: Bool, now: TimeInterval) -> Action? {
        if icon != ignored { ignored = nil }
        let icon = icon == ignored ? nil : icon

        if inside || (icon != nil && icon == shown) {
            candidate = nil
            leftAt = nil
            return nil
        }
        if let icon {
            leftAt = nil
            if candidate?.pid != icon { candidate = (icon, now) }
            guard now - candidate!.since >= (shown == nil ? Self.openDelay : Self.switchDelay) else { return nil }
            candidate = nil
            shown = icon
            return .show(icon)
        }
        candidate = nil
        guard shown != nil else { return nil }
        if leftAt == nil { leftAt = now }
        guard now - leftAt! >= Self.closeDelay else { return nil }
        shown = nil
        leftAt = nil
        return .hide
    }

    /// Closes at once, after a click. `on` is the icon the mouse is still resting on.
    mutating func dismiss(on icon: pid_t?) {
        shown = nil
        candidate = nil
        leftAt = nil
        ignored = icon
    }

    /// The box never swapped, because the mouse reached it first.
    mutating func keep(_ pid: pid_t) { shown = pid }
}

/// Decides when a preview is shown at full size. Resting on one starts it. After that, moving to another is instant.
struct PeekMachine {
    enum Action: Equatable { case show(UInt32), hide }
    static let restDelay = 0.35
    static let leaveDelay = 0.12    // the gap between two previews must not flash

    private(set) var shown: UInt32?
    private var candidate: (id: UInt32, since: TimeInterval)?
    private var leftAt: TimeInterval?

    mutating func step(on window: UInt32?, now: TimeInterval) -> Action? {
        guard let window else {
            candidate = nil
            guard shown != nil else { return nil }
            if leftAt == nil { leftAt = now }
            guard now - leftAt! >= Self.leaveDelay else { return nil }
            reset()
            return .hide
        }
        leftAt = nil
        if window == shown { return nil }
        if candidate?.id != window { candidate = (window, now) }
        guard shown != nil || now - candidate!.since >= Self.restDelay else { return nil }
        candidate = nil
        shown = window
        return .show(window)
    }

    mutating func reset() {
        shown = nil
        candidate = nil
        leftAt = nil
    }
}
