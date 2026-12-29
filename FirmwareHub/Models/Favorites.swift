import Foundation
import Observation

/// User-owned watchlist. Kept in UserDefaults because it is a small pair of
/// sets; losing it is harmless and it never contains flash data.
@MainActor
@Observable
final class FavoritesStore {
    private enum Keys {
        static let firmware = "favoriteFirmwareIDs"
        static let authors = "favoriteAuthors"
    }

    let defaults: UserDefaults
    private(set) var firmwareIDs: Set<String>
    private(set) var authors: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        firmwareIDs = Set(defaults.stringArray(forKey: Keys.firmware) ?? [])
        authors = Set(defaults.stringArray(forKey: Keys.authors) ?? [])
    }

    func isFavorite(_ firmware: Firmware) -> Bool {
        firmwareIDs.contains(firmware.id) || authors.contains(firmware.author)
    }

    func isFavoriteAuthor(_ author: String) -> Bool {
        authors.contains(author)
    }

    func toggle(_ firmware: Firmware) {
        if firmwareIDs.contains(firmware.id) {
            firmwareIDs.remove(firmware.id)
        } else {
            firmwareIDs.insert(firmware.id)
        }
        save()
    }

    func toggleAuthor(_ author: String) {
        guard !author.isEmpty else { return }
        if authors.contains(author) {
            authors.remove(author)
        } else {
            authors.insert(author)
        }
        save()
    }

    private func save() {
        defaults.set(firmwareIDs.sorted(), forKey: Keys.firmware)
        defaults.set(authors.sorted(), forKey: Keys.authors)
    }
}
