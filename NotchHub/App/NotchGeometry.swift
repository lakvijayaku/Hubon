import AppKit

/// Where the notch is, and how big the black shape is in each state.
struct NotchGeometry: Equatable {
    var screen: NSRect
    var notch: CGSize
    var isReal: Bool

    static let openSize = CGSize(width: 680, height: 252)
    static let dropSize = CGSize(width: 380, height: 152)
    static let doneSize = CGSize(width: 400, height: 112)
    static let margin: CGFloat = 48     // room around the shape for its shadow

    static var windowSize: CGSize {
        CGSize(width: openSize.width + margin * 2, height: openSize.height + margin)
    }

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
        case .open: Self.openSize
        case .drop: Self.dropSize
        case .done: Self.doneSize
        case .closed: CGSize(width: notch.width + (ear?.width ?? 0) * 2, height: notch.height)
        }
    }

    /// The shape in screen coordinates. It reaches past the top edge, where the cursor can rest.
    func hitRect(_ size: CGSize) -> NSRect {
        NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height,
               width: size.width, height: size.height + 10)
    }

    var windowFrame: NSRect {
        let size = Self.windowSize
        return NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height,
                      width: size.width, height: size.height)
    }
}

enum Presentation: Equatable { case closed, open, drop, done }
