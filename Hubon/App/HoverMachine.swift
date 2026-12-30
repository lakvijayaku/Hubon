import Foundation

/// Decides when the panel opens and closes. No windows or mouse in here, so tests can check every case.
struct HoverMachine {
    enum Zone { case outside, notch, ears }
    enum Action: Equatable { case open, close }

    var notchDelay = 0.1            // sweeping across the menu bar must not open the panel
    var earsDelay: Double { notchDelay + 0.2 }      // the ears sit over the menu bar, so be more careful there
    static let closeDelay = 0.28    // forgives a small slip off the edge

    private(set) var isOpen = false
    private var enteredAt: TimeInterval?
    private var leftAt: TimeInterval?
    private var hasBeenInside = false
    private var waitForExit = false

    var isPending: Bool { enteredAt != nil }

    /// `moved` is true only for real mouse movement. A notch that grows under a still mouse never opens.
    mutating func whileClosed(zone: Zone, moved: Bool, allowed: Bool, now: TimeInterval) -> Action? {
        guard zone != .outside else {
            enteredAt = nil
            waitForExit = false
            return nil
        }
        guard allowed, !waitForExit else {
            enteredAt = nil
            return nil
        }
        if enteredAt == nil {
            guard moved else { return nil }
            enteredAt = now
        }
        let delay = zone == .notch ? notchDelay : earsDelay
        return now - (enteredAt ?? now) >= delay ? .open : nil
    }

    /// Opened from the keyboard, the panel stays until the mouse has visited it and left.
    mutating func whileOpen(inside: Bool, hold: Bool, now: TimeInterval) -> Action? {
        if inside || hold {
            if inside { hasBeenInside = true }
            leftAt = nil
            return nil
        }
        guard hasBeenInside else { return nil }
        if leftAt == nil { leftAt = now }
        return now - leftAt! >= Self.closeDelay ? .close : nil
    }

    mutating func didOpen(mouseInside: Bool) {
        isOpen = true
        hasBeenInside = mouseInside
        enteredAt = nil
        leftAt = nil
    }

    /// After closing with the mouse still on the notch (Esc, for example), it must leave before hover works again.
    mutating func didClose(mouseInside: Bool) {
        isOpen = false
        waitForExit = mouseInside
        enteredAt = nil
        leftAt = nil
    }
}
