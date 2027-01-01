import AppKit

/// What the whole screen is doing, read from the windows on it.
nonisolated enum SpaceState: Equatable {
    case still, missionControl, swiping

    struct Window {
        var owner: String
        var layer: Int
        var frame: CGRect
    }

    private static let desktopLayer = -2_147_483_000       // wallpapers sit below this

    static func isMissionControl(owner: String, layer: Int) -> Bool {
        (owner == "WindowManager" && layer == 19) || (owner == "Dock" && layer == 18)      // macOS 27, and older ones
    }

    /// Mission Control covers the screen with a window of its own. The Dock does too, at layer 20, whenever it shows, so that one doesn't count.
    /// During a swipe the wallpapers of the desktops slide past, so one of them is beside the screen instead of on it.
    static func read(_ windows: [Window], screens: [CGRect]) -> SpaceState {
        func fills(_ frame: CGRect) -> Bool { screens.contains { $0.size == frame.size } }
        if windows.contains(where: { isMissionControl(owner: $0.owner, layer: $0.layer) && fills($0.frame) }) { return .missionControl }
        let isMoving = windows.contains { window in
            window.layer < desktopLayer && fills(window.frame)
                && !screens.contains { $0.size == window.frame.size && abs($0.minX - window.frame.minX) < 2 }
        }
        return isMoving ? .swiping : .still
    }

    /// Takes about half a millisecond and needs no permission.
    static func now() -> SpaceState {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        return read(list.compactMap(window), screens: ids.prefix(Int(count)).map(CGDisplayBounds))
    }

    static func window(_ info: [String: Any]) -> Window? {
        guard let owner = info[kCGWindowOwnerName as String] as? String, let layer = info[kCGWindowLayer as String] as? Int,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return Window(owner: owner, layer: layer, frame: frame)
    }
}

/// Notices Mission Control and swipes between desktops. It looks at the screen only after a hint that one may have begun,
/// and until it is over, so it costs nothing the rest of the time.
final class SpaceWatcher {
    private(set) var isAway = false
    var changed: (_ isAway: Bool) -> Void = { _ in }

    /// Tests replace these two.
    var read: () -> SpaceState = SpaceState.now
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    static let patience = 0.3       // how long to keep looking after a hint

    private var lookUntil = -Double.infinity      // keeps checking the screen
    private var awayUntil = -Double.infinity      // stays away even if the screen looks still
    private var ticker: Timer?
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var monitors: [Any] = []
    private var observer: NSObjectProtocol?
    private static weak var current: SpaceWatcher?

    var isLooking: Bool { ticker != nil }

    // MARK: Deciding

    /// Something may be starting.
    func hint() {
        lookUntil = clock() + Self.patience
        look()
    }

    /// Fingers are swiping between desktops. This arrives before anything moves, so don't wait to see it.
    func swipe() {
        awayUntil = clock() + Self.patience
        set(true)
        updateTicker()
    }

    func look() {
        if read() != .still {
            awayUntil = clock() + 0.05      // one still look can fall between two desktops
            set(true)
        } else if clock() >= awayUntil {
            set(false)
        }
        updateTicker()
    }

    private func set(_ away: Bool) {
        guard away != isAway else { return }
        isAway = away
        changed(away)
    }

    private func updateTicker() {
        let needed = isAway || clock() < lookUntil
        if needed, ticker == nil {
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        } else if !needed {
            ticker?.invalidate()
            ticker = nil
        }
    }

    // MARK: Hints

    func start() {
        Self.current = self
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                                     object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hint() }
        }
        // Control with an arrow key switches desktops too. Holding Control is the hint; no other key is read.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            let isControl = event.modifierFlags.contains(.control)
            MainActor.assumeIsolated { self?.controlKey(isControl) }
        }) { monitors.append(monitor) }
        listenForWindows()
        listenForGestures()
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
    }

    func controlKey(_ isDown: Bool) {
        lookUntil = clock() + (isDown ? 2 : Self.patience)
        look()
    }

    /// macOS tells us about each new window, and Mission Control begins with one.
    private func listenForWindows() {
        guard let connection = Private.connection, let notify = Private.notify else { return }
        _ = notify(connection(), { _, data, length, _, _ in
            guard let data, length >= 12 else { return }
            let id = data.loadUnaligned(fromByteOffset: 8, as: UInt32.self)
            DispatchQueue.main.async { SpaceWatcher.current?.appeared(id) }
        }, 1325, nil)
    }

    private func appeared(_ id: CGWindowID) {
        guard let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
              let window = SpaceState.window(info), SpaceState.isMissionControl(owner: window.owner, layer: window.layer) else { return }
        hint()
    }

    /// The trackpad's swipe between desktops. Needs Accessibility, and never asks for it. Call again once you have it.
    func listenForGestures() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        let gesture = CGEventMask(1) << 30
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: gesture, callback: { _, type, event, _ in
            let isOff = type == .tapDisabledByTimeout || type == .tapDisabledByUserInput
            let kind = isOff ? 0 : event.getIntegerValueField(CGEventField(rawValue: 110)!)
            let direction = isOff ? 0 : event.getIntegerValueField(CGEventField(rawValue: 123)!)
            MainActor.assumeIsolated { SpaceWatcher.current?.gesture(isOff: isOff, kind: kind, direction: direction) }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil)
        guard let tap else { return }
        tapSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func gesture(isOff: Bool, kind: Int64, direction: Int64) {
        if isOff, let tap { return CGEvent.tapEnable(tap: tap, enable: true) }
        guard kind == 23 else { return }        // 23 is a swipe that moves desktops, 1 is sideways
        if direction == 1 { swipe() } else { hint() }
    }
}
