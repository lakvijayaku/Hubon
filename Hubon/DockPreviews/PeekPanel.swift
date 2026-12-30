import AppKit

/// Shows one window at full size, exactly where the real one is, with everything behind it dimmed.
/// It never catches a click, and sits below the Dock and the box.
final class PeekPanel {
    let panel: NSPanel
    private let frameView = NSView()
    private var surface: LiveSurface?
    private var feed: LiveFeed?
    private(set) var window: WindowInfo?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let content = NSView()
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.5).cgColor
        frameView.wantsLayer = true
        frameView.layer?.cornerRadius = 12
        frameView.layer?.cornerCurve = .continuous
        frameView.layer?.masksToBounds = true
        frameView.layer?.contentsGravity = .resize
        content.addSubview(frameView)
        panel.contentView = content
    }

    /// Where the window goes on `screen`. One that is off screen, or on another display, is moved to the middle.
    static func place(_ window: CGRect, on screen: CGRect) -> CGRect {
        let shared = window.intersection(screen)
        if !shared.isNull, shared.width * shared.height > window.width * window.height * 0.6 { return window }
        let scale = min(1, screen.width * 0.9 / window.width, screen.height * 0.85 / window.height)
        let size = CGSize(width: window.width * scale, height: window.height * scale)
        return CGRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// `picture` is what the small preview shows. It fills in for the moment until the sharp picture arrives.
    func show(_ window: WindowInfo, picture: Any?, on screen: CGRect, live: Bool) {
        stopFeed()
        self.window = window
        let frame = Self.place(DockReader.flip(window.frame), on: screen)
        if panel.frame != screen { panel.setFrame(screen, display: false) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frameView.frame = frame.offsetBy(dx: -screen.minX, dy: -screen.minY)
        frameView.layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
        frameView.layer?.contents = picture
        CATransaction.commit()

        if live {
            feed = LiveFeed([window], fit: window.size) { [weak self] _, frame in
                guard let self, self.window?.id == window.id else { return }
                if self.surface == nil {
                    let surface = LiveSurface()
                    surface.frame = self.frameView.bounds
                    self.surface = surface
                    self.frameView.addSubview(surface)
                    self.frameView.layer?.backgroundColor = nil
                }
                self.surface?.show(frame)
            }
        }
        if !window.isMinimized {
            Task { [weak self] in
                await WindowService.capture([window], fit: window.size) { _, image in
                    guard let self, self.window?.id == window.id, self.surface == nil else { return }
                    self.frameView.layer?.contents = image
                }
            }
        }
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        fade(to: 1)
    }

    /// `after` gives a real window time to come forward underneath, so choosing one never blinks.
    func hide(after delay: Double = 0) {
        guard let old = window else { return }
        window = nil
        Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let self, self.window == nil else { return }
            self.fade(to: 0) { [weak self] in
                guard let self, self.window == nil else { return }
                self.panel.orderOut(nil)
                self.stopFeed()
                self.frameView.layer?.contents = nil
            }
        }
        _ = old
    }

    private func stopFeed() {
        feed?.stop()
        feed = nil
        surface?.removeFromSuperview()
        surface = nil
    }

    private func fade(to alpha: CGFloat, then done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            panel.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { done?() } })
    }
}
