import AppKit
import UniformTypeIdentifiers
import Observation

struct ShelfItem: Identifiable, Equatable {
    let id = UUID()
    var url: URL
    var name: String { url.lastPathComponent }
    /// Falls back to the picture for its kind when the file itself is gone.
    var icon: NSImage {
        FileManager.default.fileExists(atPath: url.path) ? NSWorkspace.shared.icon(forFile: url.path)
            : NSWorkspace.shared.icon(for: UTType(filenameExtension: url.pathExtension) ?? (url.hasDirectoryPath ? .folder : .data))
    }
}

/// Remembers where files are. It never moves, copies or deletes them.
@Observable
final class ShelfModel {
    private(set) var items: [ShelfItem] = []
    private(set) var undoItems: [ShelfItem]?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var bookmarks: [Data] = []

    /// When this is off, the shelf lives in memory only and starts empty after a restart.
    @ObservationIgnored var keepsFiles: Bool { didSet { if keepsFiles != oldValue { save() } } }

    init(defaults: UserDefaults, keepsFiles: Bool = true) {
        self.defaults = defaults
        self.keepsFiles = keepsFiles
        // A bookmark still finds a file after it was moved or renamed.
        bookmarks = keepsFiles ? defaults.array(forKey: "shelf") as? [Data] ?? [] : []
        items = bookmarks.compactMap(Self.resolve).map { ShelfItem(url: $0) }
    }

    /// Examples for the Hubon window. Nothing is saved.
    func pose(_ urls: [URL]) { items = urls.map { ShelfItem(url: $0) } }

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
        let saved = bookmarks.compactMap(Self.resolve)
        items = saved.map { url in kept.first { $0.url == url } ?? ShelfItem(url: url) }
        undoItems = nil
        save()
    }

    private func save() {
        bookmarks = items.compactMap { try? $0.url.bookmarkData() }
        if keepsFiles { defaults.set(bookmarks, forKey: "shelf") } else { defaults.removeObject(forKey: "shelf") }
    }

    func airDrop() {
        guard !items.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate()
        service.perform(withItems: items.map(\.url))
    }
}
