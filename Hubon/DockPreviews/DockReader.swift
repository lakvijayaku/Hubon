import AppKit
import ApplicationServices

/// A running app's icon in the Dock.
struct DockIcon: Equatable {
    var pid: pid_t
    var name: String
    var frame: CGRect
}

extension AXUIElement {
    nonisolated func value<T>(_ name: String, as type: T.Type = T.self) -> T? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &result) == .success else { return nil }
        return result as? T
    }

    /// In Accessibility coordinates: the origin is the top left of the main screen.
    nonisolated var axFrame: CGRect? {
        var position: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(self, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size,
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin)
        AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
        return frame
    }
}

/// Asks the Dock which icon is under the mouse. Needs the Accessibility permission.
final class DockReader {
    private var dock: (pid: pid_t, app: AXUIElement, list: AXUIElement)?

    private func connect() -> AXUIElement? {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        if let dock, dock.pid == running.processIdentifier { return dock.list }     // the Dock can restart
        let app = AXUIElementCreateApplication(running.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.1)
        guard let children: [AXUIElement] = app.value(kAXChildrenAttribute),
              let list = children.first(where: { $0.value(kAXRoleAttribute) == kAXListRole }) else { return nil }
        AXUIElementSetMessagingTimeout(list, 0.1)
        dock = (running.processIdentifier, app, list)
        return list
    }

    static var mainScreenHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func flip(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: mainScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// `mouse` is in window coordinates.
    func icon(at mouse: CGPoint, edge: DockEdge) -> DockIcon? {
        guard let list = connect() else { return nil }
        // The Dock marks the icon it is labelling as selected, so the box always agrees with the label.
        if let selected: [AXUIElement] = list.value(kAXSelectedChildrenAttribute), let item = selected.first,
           let icon = running(item, under: mouse, edge: edge) { return icon }
        var hit: AXUIElement?
        guard let app = dock?.app,
              AXUIElementCopyElementAtPosition(app, Float(mouse.x), Float(Self.mainScreenHeight - mouse.y), &hit) == .success,
              let hit else { return nil }
        return running(hit, under: mouse, edge: edge)
    }

    private func running(_ item: AXUIElement, under mouse: CGPoint, edge: DockEdge) -> DockIcon? {
        guard item.value(kAXSubroleAttribute) == "AXApplicationDockItem",
              item.value("AXIsApplicationRunning") == true,
              let frame = item.axFrame.map(Self.flip) else { return nil }
        // Only along the Dock: between the icon and the screen edge still counts as on the icon.
        let along = edge == .bottom ? (frame.minX - 4...frame.maxX + 4).contains(mouse.x) && mouse.y <= frame.maxY + 2
            : (frame.minY - 4...frame.maxY + 4).contains(mouse.y)
                && (edge == .left ? mouse.x <= frame.maxX + 2 : mouse.x >= frame.minX - 2)
        guard along else { return nil }

        let name: String = item.value(kAXTitleAttribute) ?? ""
        let url: URL? = item.value(kAXURLAttribute)
        let path = url?.resolvingSymlinksInPath().path
        let apps = NSWorkspace.shared.runningApplications
        guard let app = apps.first(where: { path != nil && $0.bundleURL?.resolvingSymlinksInPath().path == path })
                ?? apps.first(where: { $0.activationPolicy == .regular && $0.localizedName == name }) else { return nil }
        return DockIcon(pid: app.processIdentifier, name: app.localizedName ?? name, frame: frame)
    }

    /// Whether the menu of any Dock icon is open. Takes about 2 ms, so it is asked only when a box is about to show or is up.
    func isMenuOpen() -> Bool {
        guard let list = connect(), let items: [AXUIElement] = list.value(kAXChildrenAttribute) else { return false }
        for item in items {
            AXUIElementSetMessagingTimeout(item, 0.1)
            var menu: CFTypeRef?
            switch AXUIElementCopyAttributeValue(item, kAXShownMenuUIElementAttribute as CFString, &menu) {
            case .success: if menu != nil { return true }
            case .cannotComplete: return false      // the Dock is busy, so don't wait for every icon in turn
            default: break
            }
        }
        return false
    }

    /// Where an app's icon is, for the self check. A hidden Dock keeps its icons just below the screen.
    func icon(of pid: pid_t) -> DockIcon? {
        guard let item = item(of: pid), let frame = item.axFrame else { return nil }
        return DockIcon(pid: pid, name: item.value(kAXTitleAttribute) ?? "", frame: Self.flip(frame))
    }

    func item(of pid: pid_t) -> AXUIElement? {
        guard let list = connect(), let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        return list.value(kAXChildrenAttribute, as: [AXUIElement].self)?.first { $0.value(kAXTitleAttribute) == app.localizedName }
    }

    /// For the self check: how many icons the Dock reports, and one frame.
    func summary() -> [String: Any] {
        guard let list = connect(), let items: [AXUIElement] = list.value(kAXChildrenAttribute) else { return ["connected": false] }
        let apps = items.filter { $0.value("AXIsApplicationRunning") == true }
        return ["connected": true, "icons": items.count, "running": apps.count,
                "frames": apps.prefix(4).compactMap { $0.axFrame.map { NSStringFromRect(Self.flip($0)) } }]
    }
}
