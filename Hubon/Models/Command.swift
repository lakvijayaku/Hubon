import Foundation

/// Turns what you type into something to run.
enum Command: Hashable {
    case timer(Int), note(String), scene(WorkScene), action(QuickAction), dockPreviews, open(HubTab), customize, window(OpenWindow)

    static let suggestions: [Command] =
        [.timer(25), .scene(.study), .scene(.code), .scene(.unwind)] + QuickAction.allCases.map(Command.action)
            + [.dockPreviews, .open(.shelf), .open(.clips), .open(.actions), .open(.scenes), .customize]

    static func matches(for query: String, tools: [HubTab] = HubTab.tools) -> [Command] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let minutes = minutes(in: text) { return [.timer(minutes)] }
        let lower = text.lowercased()
        if lower.hasPrefix("note "), case let note = text.dropFirst(5).trimmingCharacters(in: .whitespaces), !note.isEmpty {
            return [.note(note)]
        }
        let suggestions = suggestions.filter { if case .open(let tab) = $0 { tools.contains(tab) } else { true } }
        guard !lower.isEmpty else { return Array(suggestions.prefix(3)) }
        return Array(suggestions.filter { command in
            lower.split(separator: " ").allSatisfy { (command.title + " " + command.otherWords).lowercased().contains($0) }
        }.prefix(3))
    }

    /// Understands 25, 25m, 25 min, 25 minutes, 2h, 1h 30m and 1:30 (hours and minutes).
    static func minutes(in text: String) -> Int? {
        let hours = #/^(\d{1,2})\s*(?:h|hr|hrs|hour|hours)(?:\s*(\d{1,2})\s*(?:m|min|mins|minute|minutes)?)?$/#.ignoresCase()
        let colon = #/^(\d{1,2}):(\d{2})$/#
        let plain = #/^(\d{1,3})\s*(?:m|min|mins|minute|minutes)?$/#.ignoresCase()
        var total: Int?
        if let match = text.wholeMatch(of: hours) {
            total = (Int(match.1) ?? 0) * 60 + (match.2.flatMap { Int($0) } ?? 0)
        } else if let match = text.wholeMatch(of: colon) {
            total = (Int(match.1) ?? 0) * 60 + (Int(match.2) ?? 0)
        } else if let match = text.wholeMatch(of: plain) {
            total = Int(match.1)
        }
        guard let total, (1...600).contains(total) else { return nil }
        return total
    }

    /// Shown at the end of the row, so you can tell two windows apart.
    var detail: String? {
        if case .window(let window) = self, !window.title.isEmpty { window.app } else { nil }
    }

    var title: String {
        switch self {
        case .timer(let minutes): "Start a \(minutes) minute timer"
        case .note(let text): "Save note: \(text)"
        case .scene(let scene): "Start the \(scene.name) scene"
        case .action(let action): action.command
        case .customize: "Customize Hubon"
        case .dockPreviews: "Turn dock previews on or off"
        case .window(let window): window.title.isEmpty ? "Go to \(window.app)" : "Go to \(window.title)"
        case .open(let tab): "Open \(tab == .shelf ? "the shelf" : tab.name.lowercased())"
        }
    }

    /// Words you might type that aren't in the title.
    private var otherWords: String {
        switch self {
        case .customize: "settings preferences options"
        case .action(let action): action.name + (action == .muteMic ? " mic" : action == .wifi ? " wifi internet" : "")
        default: ""
        }
    }

    var icon: String {
        switch self {
        case .timer: "timer"
        case .note: "note.text"
        case .scene: HubTab.scenes.icon
        case .action(let action): action.icon
        case .customize: "slider.horizontal.3"
        case .dockPreviews: "dock.rectangle"
        case .window: "macwindow"
        case .open(let tab): tab.icon
        }
    }
}
