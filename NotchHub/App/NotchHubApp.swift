import SwiftUI

@main
struct NotchHubApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Notch Hub", systemImage: "rectangle.topthird.inset.filled") {
            Button("Open Notch Hub") { delegate.controller?.open(tab: .home, keyboard: true) }
            Button("Dock Previews") { delegate.controller?.open(tab: .dock, keyboard: true) }
            Button("Settings") { delegate.controller?.open(tab: .settings, keyboard: true) }
            Divider()
            Button("Quit Notch Hub") { NSApp.terminate(nil) }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var controller: NotchController?
    private var model: HubModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The tests create their own controller.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        if let index = CommandLine.arguments.firstIndex(of: "--check"), CommandLine.arguments.count > index + 1 {
            return SelfCheck.run(writingTo: CommandLine.arguments[index + 1])
        }
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--drive-menu"), CommandLine.arguments.count > index + 2 {
            return Drive.menu(bundleID: CommandLine.arguments[index + 1], file: CommandLine.arguments[index + 2])
        }
        if let index = CommandLine.arguments.firstIndex(of: "--drive"), CommandLine.arguments.count > index + 2 {
            return Drive.run(bundleID: CommandLine.arguments[index + 1], folder: CommandLine.arguments[index + 2])
        }
        #endif
        // Two copies would draw over each other, so a second one quits.
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if copies.contains(where: { $0 != .current && !$0.isTerminated }) { return NSApp.terminate(nil) }

        let model = HubModel()
        self.model = model
        controller = NotchController(model: model)
        model.startServices()
        Task {
            try? await Task.sleep(for: .seconds(1))
            await WarmUp.run(model)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.stopServices()
        controller?.shutDown()
    }
}
