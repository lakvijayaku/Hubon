import Foundation
import Observation

@Observable
final class TimerModel {
    private(set) var remaining = 0          // seconds
    private(set) var total = 0
    private(set) var isDone = false
    var isRunning: Bool { end != nil }

    @ObservationIgnored var onFinish: () -> Void = {}
    @ObservationIgnored var clock: () -> Date = { .now }
    private var end: Date?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) { self.defaults = defaults }

    var label: String { Self.label(remaining) }
    /// Fits beside the notch: 24:51, or 1h 5m for long timers.
    var shortLabel: String {
        remaining >= 3600 ? "\(remaining / 3600)h \(remaining / 60 % 60)m" : label
    }
    var fraction: Double { total > 0 ? Double(remaining) / Double(total) : 0 }

    static func label(_ seconds: Int) -> String {
        seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    func start(minutes: Int) { run(until: clock().addingTimeInterval(Double(minutes * 60)), total: minutes * 60) }

    func addFive() {
        if let end { run(until: end.addingTimeInterval(300), total: total + 300) } else { start(minutes: 5) }
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        end = nil
        remaining = 0
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        defaults.removeObject(forKey: "timerEnd")
    }

    /// A timer that stands still, for the example in the Hubon window.
    func pose(remaining: Int, total: Int) {
        self.remaining = remaining
        self.total = total
        end = .distantFuture
    }

    func dismissDone() { isDone = false }

    /// Picks up a timer that was running when the app last quit.
    func restore() {
        guard let saved = defaults.object(forKey: "timerEnd") as? Date, saved > clock() else {
            return defaults.removeObject(forKey: "timerEnd")
        }
        run(until: saved, total: max(defaults.integer(forKey: "timerTotal"), 1))
    }

    // Stores the end time instead of counting ticks, so sleep or a late tick can't make it drift.
    private func run(until date: Date, total: Int) {
        stop()
        isDone = false
        end = date
        self.total = total
        defaults.set(date, forKey: "timerEnd")
        defaults.set(total, forKey: "timerTotal")
        // Stops macOS from slowing down this background app while a timer runs.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Timer")
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        tick()
    }

    func tick() {
        guard let end else { return }
        let left = max(0, Int(end.timeIntervalSince(clock()).rounded(.up)))
        if left != remaining { remaining = left }
        guard left == 0 else { return }
        stop()
        isDone = true
        onFinish()
    }
}
