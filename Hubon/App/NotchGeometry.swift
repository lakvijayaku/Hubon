import AppKit

/// Where the notch is, and how big the black shape is in each state.
struct NotchGeometry: Equatable {
    var screen: NSRect
    var notch: CGSize
    var isReal: Bool
    var openWidth: CGFloat = 680        // your choice in the Hubon window

    static let openHeight: CGFloat = 252
    static let dropSize = CGSize(width: 380, height: 152)
    static let doneSize = CGSize(width: 400, height: 112)
    static let margin: CGFloat = 48     // room around the shape for its shadow

    /// Always big enough for the widest notch, so changing the width never moves the window itself.
    static let windowSize = CGSize(width: HubSettings.widths.upperBound + margin * 2, height: openHeight + margin)

    var openSize: CGSize { CGSize(width: openWidth, height: Self.openHeight) }

    /// Uses the notch screen. With the lid closed, falls back to the top of the main screen.
    static func current() -> NotchGeometry? {
        for screen in NSScreen.screens {
            if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
               right.minX > left.maxX {
                return NotchGeometry(screen: screen.frame,
                                     notch: CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top),
                                     isReal: true)
            }
        }
        guard let main = NSScreen.main ?? NSScreen.screens.first else { return nil }
        let bar = max(24, main.frame.maxY - main.visibleFrame.maxY)
        return NotchGeometry(screen: main.frame, notch: CGSize(width: 185, height: bar), isReal: false)
    }

    func size(_ presentation: Presentation, ear: Ear?) -> CGSize {
        switch presentation {
        case .open: openSize
        case .drop: Self.dropSize
        case .done: Self.doneSize
        case .closed: CGSize(width: notch.width + (ear?.leftWidth ?? 0) + (ear?.rightWidth ?? 0), height: notch.height)
        }
    }

    /// How far the middle of the shape is from the middle of the notch. Only a closed notch with one longer side moves.
    func shift(_ presentation: Presentation, ear: Ear?) -> CGFloat {
        guard presentation == .closed, let ear else { return 0 }
        return (ear.rightWidth - ear.leftWidth) / 2
    }

    /// The shape in screen coordinates. It reaches past the top edge, where the cursor can rest.
    func hitRect(_ size: CGSize, shift: CGFloat = 0) -> NSRect {
        NSRect(x: screen.midX + shift - size.width / 2, y: screen.maxY - size.height,
               width: size.width, height: size.height + 10)
    }

    var windowFrame: NSRect {
        let size = Self.windowSize
        return NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height,
                      width: size.width, height: size.height)
    }
}

enum Presentation: Equatable { case closed, open, drop, done }

/// What shows beside the notch while it is closed. Each side is only as wide as it needs to be, because menu bar
/// icons start close to the notch.
struct Ear: Equatable {
    enum Side: Equatable {
        case art, bars, ring, time(String), calendar, event(String), icon(String), message(String)

        var width: CGFloat {
            switch self {
            case .art, .bars, .ring, .calendar: 38
            case .time, .event, .icon, .message: 50
            }
        }
    }

    var left: Side?
    var right: Side?
    /// Short messages appear by themselves, so they never react to the mouse resting there.
    var isMessage = false

    var leftWidth: CGFloat { left?.width ?? 0 }
    var rightWidth: CGFloat { right?.width ?? 0 }

    init?(left: Side?, right: Side?) {
        guard left != nil || right != nil else { return nil }
        self.left = left
        self.right = right
    }

    static func message(_ icon: String, _ text: String) -> Ear {
        var ear = Ear(left: .icon(icon), right: .message(text))!
        ear.isMessage = true
        return ear
    }
}
