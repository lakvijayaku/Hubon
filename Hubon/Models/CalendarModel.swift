import EventKit
import AppKit
import Observation

struct NextEvent: Equatable {
    var title: String
    var start: Date
    var end: Date
    var link: URL?
}

@Observable
final class CalendarModel {
    enum Access { case notAsked, denied, granted }

    private(set) var access = Access.notAsked
    var next: NextEvent?
    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?

    func start() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// Quick enough to ask every second. Reads the events only when the answer changed.
    func checkAccess() {
        let allowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        if allowed != (access == .granted) { refresh() }
    }

    func refresh() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: access = .notAsked
        case .fullAccess: access = .granted
        default: access = .denied
        }
        guard access == .granted, let limit = Calendar.current.date(byAdding: .day, value: 7, to: .now) else { return }
        let query = store.predicateForEvents(withStart: .now, end: limit, calendars: nil)
        let events = store.events(matching: query).filter { event in
            !event.isAllDay && event.status != .canceled
                && event.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined
        }.map { event in
            NextEvent(title: event.title ?? "Untitled", start: event.startDate, end: event.endDate,
                      link: Self.meetingLink(in: [event.url?.absoluteString, event.location, event.notes]))
        }
        next = Self.pick(events, now: .now)
    }

    /// Shows the macOS permission prompt. Only runs when you press Connect.
    func connect() {
        if access == .denied { return SystemSettings.open(.calendars) }     // macOS asks only once
        Task {
            _ = try? await store.requestFullAccessToEvents()
            refresh()
        }
    }

    func dropFinished(now: Date) {
        if let next, Self.pick([next], now: now) == nil { refresh() }
    }

    /// The next event. One that began up to 10 minutes ago still counts, so you can join late.
    static func pick(_ events: [NextEvent], now: Date) -> NextEvent? {
        events.filter { $0.end > now && $0.start > now.addingTimeInterval(-600) }.min { $0.start < $1.start }
    }

    static func minutes(until start: Date, now: Date) -> Int { Int((start.timeIntervalSince(now) / 60).rounded(.up)) }

    static func countdown(to start: Date, now: Date, calendar: Calendar = .current) -> String {
        let minutes = minutes(until: start, now: now)
        if minutes <= 0 { return "Now" }
        if minutes < 60 { return "In \(minutes) min" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: start)).day ?? 0
        if days == 0 { return "In \(minutes / 60) hr" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min") }
        return days == 1 ? "Tomorrow" : start.formatted(.dateTime.weekday(.wide))
    }

    /// Beside the notch from 5 minutes before until 1 minute after the start.
    func earText(now: Date) -> String? {
        guard let next else { return nil }
        let minutes = Self.minutes(until: next.start, now: now)
        guard (-1...5).contains(minutes) else { return nil }
        return minutes <= 0 ? "Now" : "\(minutes) min"
    }

    static func meetingLink(in texts: [String?]) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com"]
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap({ $0 }) {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let url = match.url, url.scheme == "https", let host = url.host()?.lowercased(),
                   hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }

    /// Used by the example in the Hubon window, and by the tests.
    func preview(_ access: Access, _ event: NextEvent?) { self.access = access; next = event }

    func openNext() {
        if let link = next?.link { NSWorkspace.shared.open(link); return }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }
}
