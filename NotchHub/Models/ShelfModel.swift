import AppKit
import Observation

struct ShelfItem: Identifiable, Equatable {
    let id = UUID()
    var url: URL
    var name: String { url.lastPathComponent }
}

/// Remembers where files are. It never moves, copies or deletes them.
@Observable
final class ShelfModel {
    private(set) var items: [ShelfItem] = []
    private(set) var undoItems: [ShelfItem]?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        // A bookmark still finds a file after it was moved or renamed.
        items = (defaults.array(forKey: "shelf") as? [Data] ?? []).compactMap(Self.resolve).map(ShelfItem.init)
    }

    private static func resolve(_ data: Data) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func add(_ urls: [URL]) {
        for url in urls.map(\.standardizedFileURL) where !items.contains(where: { $0.url == url }) {
            items.append(ShelfItem(url: url))
        }
        undoItems = nil
        save()
    }

    func remove(_ item: ShelfItem) {
        undoItems = items
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        undoItems = items
        items = []
        save()
    }

    func undo() {
        guard let undoItems else { return }
        items = undoItems
        self.undoItems = nil
        save()
    }

    /// Drops files that were deleted since last time.
    func refresh() {
        let kept = items.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        if kept.count == items.count { return }
        let saved = (defaults.array(forKey: "shelf") as? [Data] ?? []).compactMap(Self.resolve)
        items = saved.map { url in kept.first { $0.url == url } ?? ShelfItem(url: url) }
        undoItems = nil
        save()
    }

    private func save() {
        defaults.set(items.compactMap { try? $0.url.bookmarkData() }, forKey: "shelf")
    }

    func airDrop() {
        guard !items.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate()
        service.perform(withItems: items.map(\.url))
    }
}
