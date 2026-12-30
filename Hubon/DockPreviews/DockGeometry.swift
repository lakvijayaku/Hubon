import AppKit

enum DockEdge: String { case bottom, left, right }

/// The Dock's own settings, read fresh each time so changes in System Settings just work.
struct DockSettings: Equatable {
    var edge = DockEdge.bottom
    var iconSize: CGFloat = 64      // the largest an icon gets, magnified or not

    static func current() -> DockSettings {
        let app = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(app)
        func number(_ key: String) -> CGFloat? {
            (CFPreferencesCopyAppValue(key as CFString, app) as? NSNumber).map { CGFloat($0.doubleValue) }
        }
        let tile = number("tilesize") ?? 64
        let large = (number("magnification") ?? 0) != 0 ? number("largesize") ?? 128 : 0
        let edge = CFPreferencesCopyAppValue("orientation" as CFString, app) as? String
        return DockSettings(edge: edge.flatMap(DockEdge.init) ?? .bottom, iconSize: max(tile, large))
    }
}

/// Where things go. All rects use the Mac's window coordinates: the origin is bottom left.
struct DockGeometry {
    static let margin: CGFloat = 14     // from the screen edge to the icons
    static let label: CGFloat = 42      // from the icons to the far side of the name the Dock shows over them
    static let tail: CGFloat = 8
    static let screenInset: CGFloat = 8

    let settings: DockSettings
    let screen: CGRect
    var nameWidth: CGFloat = 0      // of the app's name, which on a Dock at the side reaches towards the box

    /// How wide the Dock writes a name. A little generous, because its exact font isn't documented.
    static func width(ofName name: String) -> CGFloat {
        (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 14, weight: .medium)]).width.rounded(.up)
    }

    /// From the icons to the box, so that both the Dock's name label and the box's pointer fit in between.
    private var gap: CGFloat { (settings.edge == .bottom ? Self.label : Self.label + min(nameWidth, 300)) + Self.tail }

    private var depth: CGFloat { settings.iconSize + Self.margin }

    /// The only part of the screen where the Dock is ever asked anything.
    var strip: CGRect { band(depth + 16) }

    private func band(_ depth: CGFloat) -> CGRect {
        switch settings.edge {
        case .bottom: CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: depth)
        case .left: CGRect(x: screen.minX, y: screen.minY, width: depth, height: screen.height)
        case .right: CGRect(x: screen.maxX - depth, y: screen.minY, width: depth, height: screen.height)
        }
    }

    /// Lined up with the icon, clear of the tallest icon and its name, and always fully on screen.
    /// The distance is fixed, so the box stays still while icons grow and shrink.
    func boxFrame(size: CGSize, icon: CGRect) -> CGRect {
        let away = depth + gap, inset = Self.screenInset
        var origin: CGPoint
        switch settings.edge {
        case .bottom: origin = CGPoint(x: icon.midX - size.width / 2, y: screen.minY + away)
        case .left: origin = CGPoint(x: screen.minX + away, y: icon.midY - size.height / 2)
        case .right: origin = CGPoint(x: screen.maxX - away - size.width, y: icon.midY - size.height / 2)
        }
        origin.x = max(screen.minX + inset, min(origin.x, screen.maxX - inset - size.width))
        origin.y = max(screen.minY + inset, min(origin.y, screen.maxY - inset - size.height))
        return CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
    }

    /// The space between the icon and the box. Crossing it keeps the box open.
    func bridge(icon: CGRect, box: CGRect) -> CGRect {
        switch settings.edge {
        case .bottom:
            CGRect(x: icon.minX - 12, y: screen.minY, width: icon.width + 24, height: box.minY - screen.minY + 1)
        case .left:
            CGRect(x: screen.minX, y: icon.minY - 12, width: box.minX - screen.minX + 1, height: icon.height + 24)
        case .right:
            CGRect(x: box.maxX - 1, y: icon.minY - 12, width: screen.maxX - box.maxX + 1, height: icon.height + 24)
        }
    }

    /// The strip between the icons and the box, where the name is. No icon is here, so all of it leads to the box.
    func landing(box: CGRect) -> CGRect {
        switch settings.edge {
        case .bottom: CGRect(x: box.minX, y: screen.minY + depth, width: box.width, height: box.minY - screen.minY - depth + 1)
        case .left: CGRect(x: screen.minX + depth, y: box.minY, width: box.minX - screen.minX - depth + 1, height: box.height)
        case .right: CGRect(x: box.maxX - 1, y: box.minY, width: screen.maxX - depth - box.maxX + 1, height: box.height)
        }
    }

    /// The window is a little larger than the box, on the side where the pointer sticks out.
    func panelFrame(box: CGRect) -> CGRect {
        switch settings.edge {
        case .bottom: CGRect(x: box.minX, y: box.minY - Self.tail, width: box.width, height: box.height + Self.tail)
        case .left: CGRect(x: box.minX - Self.tail, y: box.minY, width: box.width + Self.tail, height: box.height)
        case .right: CGRect(x: box.minX, y: box.minY, width: box.width + Self.tail, height: box.height)
        }
    }

    /// How far along the box the pointer sits, from its left or top, so that it points at the icon.
    func tailPosition(box: CGRect, icon: CGRect) -> CGFloat {
        let raw = settings.edge == .bottom ? icon.midX - box.minX : box.maxY - icon.midY
        let length = settings.edge == .bottom ? box.width : box.height
        return max(34, min(raw, length - 34))
    }

    /// The most room the box may use.
    var maxBoxSize: CGSize {
        let away = depth + gap + Self.screenInset, inset = Self.screenInset * 2
        return settings.edge == .bottom
            ? CGSize(width: screen.width - inset, height: min(screen.height - away, screen.height * 0.7))
            : CGSize(width: min(screen.width - away, screen.width * 0.6), height: screen.height - inset)
    }
}

/// Everything in the box that can be pointed at or clicked.
enum BoxPart: Equatable {
    case card(Int), left(Int), right(Int), close(Int), newWindow, turnOn, openOne

    var window: Int? {
        switch self {
        case .card(let i), .left(let i), .right(let i), .close(let i): i
        case .newWindow, .turnOn, .openOne: nil
        }
    }
}

/// The size of the box and the place of everything in it, measured from its top left corner.
/// Drawing and clicking both use these numbers, so what lights up is always what gets clicked.
struct BoxLayout: Equatable {
    static let padding: CGFloat = 10
    static let header: CGFloat = 36
    static let banner: CGFloat = 40
    static let cardInset: CGFloat = 8
    static let title: CGFloat = 25
    static let spacing: CGFloat = 4
    static let minWidth: CGFloat = 236
    static let emptyHeight: CGFloat = 92
    static let button: CGFloat = 30

    var size = CGSize.zero
    var cards: [CGRect] = []
    var thumbHeight: CGFloat = 0
    var hiddenCount = 0
    var isLocked = false

    init() {}

    /// Uses the size you chose, or the biggest that fits. With very many windows, the last ones are counted instead of shown.
    init(windows: [CGSize], limit: CGSize, thumbHeight: CGFloat = 140, isLocked: Bool = false) {
        self.isLocked = isLocked
        guard !windows.isEmpty else {
            size = CGSize(width: Self.minWidth + Self.padding * 2, height: top + Self.emptyHeight + Self.padding)
            return
        }
        for height in [thumbHeight] + [140, 120, 100, 84, 70].filter({ $0 < thumbHeight }) {
            place(windows, thumbHeight: height, limit: limit)
            if hiddenCount == 0 { return }
        }
    }

    /// Where the windows start, below the header and the reminder about Screen Recording.
    private var top: CGFloat { Self.padding + Self.header + (isLocked ? Self.banner + 8 : 0) }

    private mutating func place(_ windows: [CGSize], thumbHeight: CGFloat, limit: CGSize) {
        self.thumbHeight = thumbHeight
        cards = []
        let cardHeight = thumbHeight + Self.title + Self.cardInset * 2
        let room = limit.width - Self.padding * 2
        var rows: [[CGFloat]] = [[]]
        for window in windows {
            let shape = window.height > 0 ? window.width / window.height : 1.6
            // Never too narrow for the three buttons.
            let width = max(112, (thumbHeight * min(max(shape, 0.8), 1.8)).rounded()) + Self.cardInset * 2
            let used = rows[rows.count - 1].reduce(0) { $0 + $1 + Self.spacing }
            if used + width > room, !rows[rows.count - 1].isEmpty { rows.append([]) }
            rows[rows.count - 1].append(width)
        }
        let roomForRows = limit.height - top - Self.padding
        let maxRows = max(1, Int((roomForRows + Self.spacing) / (cardHeight + Self.spacing)))
        rows = Array(rows.prefix(maxRows))

        let widths = rows.map { $0.reduce(0, +) + CGFloat(max(0, $0.count - 1)) * Self.spacing }
        let inner = max(widths.max() ?? 0, Self.minWidth)
        for (index, row) in rows.enumerated() {
            var x = Self.padding + ((inner - widths[index]) / 2).rounded()
            let y = top + CGFloat(index) * (cardHeight + Self.spacing)
            for width in row {
                cards.append(CGRect(x: x, y: y, width: width, height: cardHeight))
                x += width + Self.spacing
            }
        }
        hiddenCount = windows.count - cards.count
        size = CGSize(width: inner + Self.padding * 2,
                      height: top + CGFloat(rows.count) * (cardHeight + Self.spacing) - Self.spacing + Self.padding)
    }

    /// A preview that was just closed can be asked about once more while it goes away, so a missing one is empty, not a crash.
    func frame(of part: BoxPart) -> CGRect {
        if let card = part.window, !cards.indices.contains(card) { return .zero }
        func action(_ card: Int, _ fromRight: CGFloat) -> CGRect {
            CGRect(x: cards[card].maxX - 14 - Self.button - fromRight * (Self.button + 4), y: cards[card].minY + 14,
                   width: Self.button, height: Self.button)
        }
        let inner = size.width - Self.padding * 2
        return switch part {
        case .card(let i): cards[i]
        case .left(let i): action(i, 2)
        case .right(let i): action(i, 1)
        case .close(let i): action(i, 0)
        case .newWindow: CGRect(x: size.width - Self.padding - 34, y: Self.padding, width: 32, height: 32)
        case .turnOn: CGRect(x: Self.padding, y: Self.padding + Self.header, width: inner, height: Self.banner)
        case .openOne: CGRect(x: Self.padding, y: top, width: inner, height: Self.emptyHeight)
        }
    }

    func part(at point: CGPoint, canClose: (Int) -> Bool = { _ in true }) -> BoxPart? {
        func hit(_ part: BoxPart) -> Bool { frame(of: part).contains(point) }
        if hit(.newWindow) { return .newWindow }
        if isLocked, hit(.turnOn) { return .turnOn }
        if cards.isEmpty { return hit(.openOne) ? .openOne : nil }
        guard let i = cards.firstIndex(where: { $0.contains(point) }) else { return nil }
        if hit(.close(i)), canClose(i) { return .close(i) }
        return hit(.left(i)) ? .left(i) : hit(.right(i)) ? .right(i) : .card(i)
    }
}
