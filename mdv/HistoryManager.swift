import Foundation

struct HistoryEntry: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    let path: String
    let addedAt: Date

    var filename: String {
        URL(fileURLWithPath: path).lastPathComponent
    }
}

class HistoryManager: ObservableObject {
    @Published var entries: [HistoryEntry] = []

    private let key = "mdv_history"
    private let maxEntries = 100

    init() {
        load()
        // Bring the FTS index into sync with what's on disk for any entries
        // that pre-date the search feature, or files that have been edited
        // since they were last opened. Mtime-aware, so it's cheap.
        Database.shared.reindex(paths: entries.map { $0.path })
    }

    @discardableResult
    func add(path: String) -> HistoryEntry {
        var updated = entries
        updated.removeAll { $0.path == path }
        let entry = HistoryEntry(id: UUID(), path: path, addedAt: Date())
        updated.insert(entry, at: 0)
        entries = Array(updated.prefix(maxEntries))

        save()
        Database.shared.indexFile(at: path)
        return entry
    }

    /// Insert a directory's markdown files as one observable/persistence
    /// transaction. `pathsInDisplayOrder` is the desired order at the front of
    /// history (typically README first, then alphabetical siblings).
    @discardableResult
    func addBatch(pathsInDisplayOrder paths: [String], primaryPath: String) -> HistoryEntry? {
        var seen: Set<String> = []
        let orderedPaths = paths.filter { seen.insert($0).inserted }
        guard orderedPaths.contains(primaryPath) else { return nil }

        let imported = orderedPaths.map {
            HistoryEntry(id: UUID(), path: $0, addedAt: Date())
        }
        let importedPaths = Set(orderedPaths)
        let retained = entries.filter { !importedPaths.contains($0.path) }
        entries = Array((imported + retained).prefix(maxEntries))
        save()
        Database.shared.reindex(paths: orderedPaths)
        return imported.first { $0.path == primaryPath }
    }

    func remove(_ entry: HistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
        Database.shared.removeFile(at: entry.path)
    }

    func clear() {
        let removed = entries.map { $0.path }
        entries.removeAll()
        save()
        for p in removed { Database.shared.removeFile(at: p) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) else { return }
        entries = decoded
    }
}
