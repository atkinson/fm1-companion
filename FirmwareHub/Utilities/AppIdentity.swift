import Foundation

enum AppIdentity {
    static let displayName = "FM-1 Companion"
    static let supportFolderName = "FM1Companion"
    static let legacySupportFolderName = "FirmwareHub"
    static let legacyBundleID = "local.firmwarehub.FirmwareHub"
    static let migrationKey = "FM1Companion.migration.v1"
    nonisolated(unsafe) private(set) static var migrationError: String?

    nonisolated static var supportRoot: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return support.appendingPathComponent(supportFolderName, isDirectory: true)
    }

    nonisolated static var legacySupportRoot: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return support.appendingPathComponent(legacySupportFolderName, isDirectory: true)
    }

    /// Copies old user data into the new support folder without deleting the
    /// old one. Backups, packages, imports and unit labels remain available to
    /// the previous build, and the new build gets its own copy.
    nonisolated static func copyMissingItems(from oldRoot: URL, to newRoot: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: oldRoot.path) else {
            try fm.createDirectory(at: newRoot, withIntermediateDirectories: true)
            return
        }
        try fm.createDirectory(at: newRoot, withIntermediateDirectories: true)
        let items = try fm.contentsOfDirectory(
            at: oldRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        for item in items {
            let destination = newRoot.appendingPathComponent(item.lastPathComponent)
            if !fm.fileExists(atPath: destination.path) {
                try fm.copyItem(at: item, to: destination)
            }
        }
    }

    /// Run once, before the stores are constructed. The old folder is left in
    /// place; migration is a copy, so a rollback to the old build still works.
    static func migrateIfNeeded() {
        let defaults = UserDefaults.standard
        migrateIfNeeded(defaults: defaults)
    }

    static func migrateIfNeeded(defaults: UserDefaults) {
        migrationError = nil
        guard !defaults.bool(forKey: migrationKey) else { return }

        var supportOK = true
        do {
            try copyMissingItems(from: legacySupportRoot, to: supportRoot)
        } catch {
            supportOK = false
            migrationError = "Old data could not be copied from \(legacySupportRoot.path): \(error.localizedDescription). The new folder may be incomplete; the old folder was left untouched."
        }

        let oldDomain = defaults.persistentDomain(forName: legacyBundleID) ?? [:]
        let keys = [
            "favoriteFirmwareIDs",
            "favoriteAuthors",
            "detectedFlashID",
            "selectedUnitID",
        ]
        for key in keys where defaults.object(forKey: key) == nil {
            if let value = oldDomain[key] {
                defaults.set(value, forKey: key)
            }
        }

        if supportOK {
            defaults.set(true, forKey: migrationKey)
        }
    }
}
