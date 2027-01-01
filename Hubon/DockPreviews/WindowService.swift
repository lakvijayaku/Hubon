import AppKit
import ApplicationServices
import ScreenCaptureKit

nonisolated struct WindowInfo: Identifiable, Equatable, @unchecked Sendable {
    var id: CGWindowID
    var pid: pid_t
    var title: String
    var frame: CGRect               // from the top left of the main screen
    var isMinimized = false
    var place: String?              // "Desktop 2", "Full screen" or "Hidden", when it is not in front of you
    var element: AXUIElement?       // nil for a window on another desktop

    var size: CGSize { frame.size }
    var tag: String? { isMinimized ? "Minimized" : place }
    var canClose: Bool { element != nil }

    static func == (a: WindowInfo, b: WindowInfo) -> Bool {
        a.id == b.id && a.pid == b.pid && a.title == b.title && a.frame == b.frame && a.tag == b.tag && a.canClose == b.canClose
    }
}

/// macOS has no public way to do these six things. Each is looked up by name, so if a macOS update
/// removes one, that feature falls back instead of the app crashing.
nonisolated enum Private {
    typealias WindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    typealias Connection = @convention(c) () -> Int32
    typealias Spaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    typealias Displays = @convention(c) (Int32) -> Unmanaged<CFArray>?
    typealias ProcessFor = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    typealias Notify = @convention(c) (Int32, @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?, Int32) -> Void,
                                       UInt32, UnsafeMutableRawPointer?) -> Int32
    typealias SetFront = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError

    private static func find<T>(_ name: String, in path: String, as type: T.Type) -> T? {
        guard let library = dlopen(path, RTLD_LAZY), let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }
    private static let services = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
    private static let skyLight = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"

    static let windowID = find("_AXUIElementGetWindow", in: services, as: WindowID.self)
    static let connection = find("SLSMainConnectionID", in: skyLight, as: Connection.self)
    static let spaces = find("SLSCopySpacesForWindows", in: skyLight, as: Spaces.self)
    static let displays = find("SLSCopyManagedDisplaySpaces", in: skyLight, as: Displays.self)
    static let processFor = find("GetProcessForPID", in: services, as: ProcessFor.self)
    static let notify = find("SLSRegisterConnectionNotifyProc", in: skyLight, as: Notify.self)
    static let setFront = find("_SLPSSetFrontProcessWithOptions", in: skyLight, as: SetFront.self)

    /// The desktops a window is on. None at all means it is a leftover the app keeps hidden.
    static func desktops(of id: CGWindowID) -> [Int] {
        guard let connection, let spaces else { return [] }
        return (spaces(connection(), 7, [NSNumber(value: id)] as CFArray)?.takeRetainedValue() as? [NSNumber])?.map(\.intValue) ?? []
    }

    /// The name of every desktop, numbered like Mission Control does, and the ones on screen now.
    static func desktopNames() -> (names: [Int: String], current: Set<Int>) {
        guard let connection, let displays,
              let list = displays(connection())?.takeRetainedValue() as? [[String: Any]] else { return ([:], []) }
        var names: [Int: String] = [:], current: Set<Int> = [], number = 0
        for display in list {
            if let id = (display["Current Space"] as? [String: Any])?["id64"] as? Int { current.insert(id) }
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                guard let id = space["id64"] as? Int else { continue }
                if space["type"] as? Int == 0 {
                    number += 1
                    names[id] = "Desktop \(number)"
                } else {
                    names[id] = "Full screen"
                }
            }
        }
        return (names, current)
    }
}

nonisolated enum WindowService {
    // MARK: Listing

    /// Runs off the main thread, because a frozen app answers slowly.
    @concurrent static func windows(of pid: pid_t) async -> [WindowInfo] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        let desktops = Private.desktopNames()
        func place(_ id: CGWindowID) -> String? {
            let on = Private.desktops(of: id)
            return on.isEmpty || !desktops.current.isDisjoint(with: on) ? nil : on.compactMap { desktops.names[$0] }.first
        }
        let isHidden = app.value(kAXHiddenAttribute) == true
        var result: [WindowInfo] = []
        for element in app.value(kAXWindowsAttribute, as: [AXUIElement].self) ?? [] {
            let subrole: String? = element.value(kAXSubroleAttribute)
            guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole,
                  let frame = element.axFrame, frame.width >= 60, frame.height >= 40, let id = id(of: element) else { continue }
            result.append(WindowInfo(id: id, pid: pid, title: element.value(kAXTitleAttribute) ?? "", frame: frame,
                                     isMinimized: element.value(kAXMinimizedAttribute) ?? false,
                                     place: isHidden ? "Hidden" : place(id), element: element))
        }
        // Accessibility leaves out windows on other desktops, full-screen ones included.
        let seen = Set(result.map(\.id))
        let others = elsewhere(pid, place: place).filter { !seen.contains($0.id) }
        let titled = others.filter { !$0.title.isEmpty }
        if !titled.isEmpty {
            result += titled
        } else if result.isEmpty, let largest = others.max(by: { $0.size.width * $0.size.height < $1.size.width * $1.size.height }) {
            result.append(largest)      // titles are hidden without Screen Recording
        }
        return result
    }

    static func id(of element: AXUIElement) -> CGWindowID? {
        var id = CGWindowID(0)
        return Private.windowID?(element, &id) == .success && id != 0 ? id : nil
    }

    private static func elsewhere(_ pid: pid_t, place: (CGWindowID) -> String?) -> [WindowInfo] {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard entry[kCGWindowOwnerPID as String] as? pid_t == pid,
                  entry[kCGWindowLayer as String] as? Int == 0,
                  entry[kCGWindowIsOnscreen as String] as? Bool != true,
                  (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = entry[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  bounds.width >= 160, bounds.height >= 120,
                  let place = place(id) else { return nil }    // only windows that really are on another desktop
            return WindowInfo(id: id, pid: pid, title: entry[kCGWindowName as String] as? String ?? "", frame: bounds, place: place)
        }
    }

    // MARK: Pictures

    /// Takes one picture of each window, all at once, and hands over each as it is ready.
    @concurrent static func capture(_ windows: [WindowInfo], fit: CGSize,
                                    each: @escaping @MainActor (CGWindowID, CGImage) -> Void) async {
        guard CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
        await withTaskGroup(of: Void.self) { group in
            for info in windows {
                guard let window = content.windows.first(where: { $0.windowID == info.id }) else { continue }
                guard let configuration = configuration(for: window.frame.size, fit: fit) else { continue }
                let filter = SCContentFilter(desktopIndependentWindow: window)
                group.addTask {
                    guard !Task.isCancelled,
                          let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                    else { return }
                    await each(info.id, image)
                }
            }
        }
    }

    /// Sharp on a Retina screen and no bigger, so little memory is used.
    static func configuration(for size: CGSize, fit: CGSize) -> SCStreamConfiguration? {
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(fit.height * 2 / size.height, fit.width * 2 / size.width, 2)
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int(size.width * scale))
        configuration.height = max(1, Int(size.height * scale))
        configuration.showsCursor = false
        configuration.colorSpaceName = CGColorSpace.displayP3    // otherwise colors look washed out
        configuration.ignoreShadowsSingleWindow = true
        return configuration
    }

    // MARK: Switching

    @concurrent static func focus(_ window: WindowInfo) async {
        let app = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        if app.value(kAXHiddenAttribute) == true {
            AXUIElementSetAttributeValue(app, kAXHiddenAttribute as CFString, kCFBooleanFalse)
        }
        if let element = window.element, window.isMinimized {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        var process = ProcessSerialNumber()
        // 0x200 means "the person asked for this". It also moves to the desktop the window is on.
        if let processFor = Private.processFor, let setFront = Private.setFront,
           processFor(window.pid, &process) == noErr, setFront(&process, window.id, 0x200) == .success {
        } else {
            AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
        if let element = window.element {
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }
    }

    /// Fills half of `area`, which is the screen without the menu bar and Dock, from the top left of the main screen.
    @concurrent static func tile(_ window: WindowInfo, left: Bool, in area: CGRect) async {
        await focus(window)
        // A window on another desktop can only be reached once macOS has moved there.
        var element = window.element
        for _ in 0..<25 where element == nil {
            try? await Task.sleep(for: .milliseconds(60))
            element = AXUIElementCreateApplication(window.pid).value(kAXWindowsAttribute, as: [AXUIElement].self)?.first { id(of: $0) == window.id }
        }
        guard let element else { return }
        AXUIElementSetMessagingTimeout(element, 0.5)
        if element.value("AXFullScreen") == true {
            AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, kCFBooleanFalse)
            try? await Task.sleep(for: .seconds(1))
        } else if window.isMinimized {
            try? await Task.sleep(for: .milliseconds(350))
        }
        var half = area
        half.size.width = (area.width / 2).rounded(.down)
        if !left { half.origin.x = area.maxX - half.width }
        // Twice, because a window near the edge may refuse its new size until it has moved.
        for _ in 0..<2 {
            if let value = AXValueCreate(.cgPoint, &half.origin) { AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value) }
            if let value = AXValueCreate(.cgSize, &half.size) { AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value) }
        }
        // Some apps have a smallest width. Keep those on screen, against their edge.
        if !left, let real = element.axFrame, real.maxX > area.maxX + 1 {
            var origin = CGPoint(x: max(area.minX, area.maxX - real.width), y: area.minY)
            if let value = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value) }
        }
    }

    /// Presses the window's own close button. Returns false when it stayed open, usually to ask about saving.
    @concurrent static func close(_ window: WindowInfo) async -> Bool {
        guard let element = window.element, let button: AXUIElement = element.value(kAXCloseButtonAttribute) else { return false }
        AXUIElementPerformAction(button, kAXPressAction as CFString)
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(70))
            if id(of: element) == nil || element.axFrame == nil { return true }
        }
        return false
    }

    /// Finds the app's own "New Window" command. Some apps, such as Music, don't have one.
    private static func newWindowItem(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let bar: AXUIElement = app.value(kAXMenuBarAttribute),
              let menus: [AXUIElement] = bar.value(kAXChildrenAttribute) else { return nil }
        var second: AXUIElement?
        for menu in menus.dropFirst(2).prefix(2) {      // skips the Apple menu and the app's own
            let items = menu.value(kAXChildrenAttribute, as: [AXUIElement].self)?.first?.value(kAXChildrenAttribute, as: [AXUIElement].self) ?? []
            for item in items {
                guard let title: String = item.value(kAXTitleAttribute), title.hasPrefix("New "), title.contains("Window") else { continue }
                // Terminal lists its styles in a submenu, with the usual one first.
                if let submenu = item.value(kAXChildrenAttribute, as: [AXUIElement].self)?.first {
                    if title == "New Window" { return submenu.value(kAXChildrenAttribute, as: [AXUIElement].self)?.first }
                    continue
                }
                if title == "New Window" || title == "New Finder Window" { return item }
                let isPrivate = title.contains("Private") || title.contains("Incognito")
                if second == nil, !isPrivate { second = item }
            }
        }
        return second
    }

    @concurrent static func canOpenNew(_ pid: pid_t) async -> Bool { newWindowItem(pid) != nil }

    @concurrent static func openNew(_ pid: pid_t) async {
        guard let item = newWindowItem(pid) else { return }
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(item, kAXPressAction as CFString)
    }
}
