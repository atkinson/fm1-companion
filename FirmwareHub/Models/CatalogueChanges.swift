import Foundation

/// A small, persisted summary of what changed when the catalogue was refreshed.
/// It is only a local notification; it does not imply anything about install
/// safety beyond the normal catalogue and installer checks.
struct CatalogueChanges: Codable, Sendable, Equatable {
    static let defaultsKey = "catalogueChanges.v1"

    let newIDs: [String]
    let updatedIDs: [String]
    let checkedAt: Date

    var total: Int { newIDs.count + updatedIDs.count }
    var allIDs: Set<String> { Set(newIDs).union(updatedIDs) }
    var isEmpty: Bool { total == 0 }

    static func compare(old: Catalogue, new: Catalogue) -> CatalogueChanges {
        let oldByID = Dictionary(
            old.firmwares.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var newIDs: [String] = []
        var updatedIDs: [String] = []
        for firmware in new.firmwares {
            guard let previous = oldByID[firmware.id] else {
                newIDs.append(firmware.id)
                continue
            }
            if previous.sha256.caseInsensitiveCompare(firmware.sha256) != .orderedSame
                || previous.version != firmware.version {
                updatedIDs.append(firmware.id)
            }
        }
        return CatalogueChanges(newIDs: newIDs, updatedIDs: updatedIDs, checkedAt: Date())
    }

    static func load(from defaults: UserDefaults = .standard) -> CatalogueChanges? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(CatalogueChanges.self, from: data)
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}
