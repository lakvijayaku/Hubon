import AppKit

/// `Notch Hub --check <file>` writes what the app can see, then quits. Counts and sizes only, no window titles.
enum SelfCheck {
    static func run(writingTo path: String) {
        Task {
            var report: [String: Any] = ["accessibility": AXIsProcessTrusted(), "screenRecording": CGPreflightScreenCaptureAccess()]
            let settings = DockSettings.current()
            report["dockEdge"] = settings.edge.rawValue
            report["iconSize"] = settings.iconSize
            report["dock"] = DockReader().summary()
            var apps: [[String: Any]] = []
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                let start = ProcessInfo.processInfo.systemUptime
                let windows = await WindowService.windows(of: app.processIdentifier)
                let listed = ProcessInfo.processInfo.systemUptime
                var captured: Set<CGWindowID> = []
                await WindowService.capture(windows, fit: CGSize(width: 252, height: 140)) { id, _ in captured.insert(id) }
                let finished = ProcessInfo.processInfo.systemUptime
                // Two seconds of live video, counting frames.
                var frames: [CGWindowID: Int] = [:], changed: [CGWindowID: Int] = [:]
                if !windows.isEmpty, CGPreflightScreenCaptureAccess() {
                    let feed = LiveFeed(windows, fit: CGSize(width: 252, height: 140)) { id, frame in
                        frames[id, default: 0] += 1
                        if frame.isNew { changed[id, default: 0] += 1 }
                    }
                    try? await Task.sleep(for: .seconds(2))
                    feed.stop()
                }
                let menuStart = ProcessInfo.processInfo.systemUptime
                let canOpenNew = await WindowService.canOpenNew(app.processIdentifier)
                let menuMs = Int((ProcessInfo.processInfo.systemUptime - menuStart) * 1000)
                apps.append(["newWindow": canOpenNew, "menuMs": menuMs, "app": app.localizedName ?? "", "listMs": Int((listed - start) * 1000), "captureMs": Int((finished - listed) * 1000),
                             "windows": windows.map { ["size": NSStringFromSize($0.size), "tag": $0.tag ?? "", "changedFrames": changed[$0.id] ?? 0, "titled": !$0.title.isEmpty,
                                                       "otherDesktop": $0.element == nil, "picture": captured.contains($0.id), "liveFrames": frames[$0.id] ?? 0] as [String: Any] }])
            }
            report["apps"] = apps
            let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try? data?.write(to: URL(filePath: path))
            NSApp.terminate(nil)
        }
    }
}
