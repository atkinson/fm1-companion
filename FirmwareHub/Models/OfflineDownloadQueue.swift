import Foundation
import Observation

/// A persistent, user-started queue of catalogue packages to fetch for offline
/// use. Nothing downloads until the user asks for it; a completed package is
/// then indistinguishable from a bundled one for installs.
@MainActor
@Observable
final class OfflineDownloadQueue {
    static let defaultsKey = "offlineDownloadQueueIDs"

    let defaults: UserDefaults
    private(set) var ids: [String]
    private(set) var activeID: String?
    private(set) var lastError: String?
    var isRunning = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ids = defaults.stringArray(forKey: Self.defaultsKey) ?? []
    }

    var count: Int { ids.count }
    var isEmpty: Bool { ids.isEmpty }

    @discardableResult
    func enqueue(_ firmwareIDs: [String]) -> Int {
        let existing = Set(ids)
        var added = 0
        for id in firmwareIDs where !existing.contains(id) && !ids.contains(id) {
            ids.append(id)
            added += 1
        }
        if added > 0 { save() }
        return added
    }

    func remove(_ id: String) {
        ids.removeAll { $0 == id }
        if activeID == id { activeID = nil }
        save()
    }

    func clear() {
        ids.removeAll()
        activeID = nil
        lastError = nil
        save()
    }

    func markActive(_ id: String) {
        activeID = id
    }

    /// Put a transient failure at the back so the rest of the queue can make
    /// progress before the automatic retry.
    func moveToEnd(_ id: String) {
        guard let index = ids.firstIndex(of: id) else { return }
        ids.remove(at: index)
        ids.append(id)
        save()
    }

    func complete(_ id: String) {
        ids.removeAll { $0 == id }
        if activeID == id { activeID = nil }
        save()
    }

    func fail(_ message: String) {
        lastError = message
        activeID = nil
        save()
    }

    func clearError() {
        lastError = nil
    }

    func note(_ message: String) {
        lastError = message
    }

    private func save() {
        defaults.set(ids, forKey: Self.defaultsKey)
    }
}
