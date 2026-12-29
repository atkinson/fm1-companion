import AppKit
import Foundation
import Observation

/// One full-flash backup written by the M-Flasher helper.
///
/// M-Flasher saves a 1 MiB `.bin` image and a small `.json` beside it. The
/// metadata is what the download-mode loader read from the unit: model,
/// bootloader, running firmware, flash chip, factory unit ID and digests.
struct FM1Backup: Identifiable, Hashable, Sendable {
    let imageURL: URL
    let metadataURL: URL
    let model: String
    let bootloader: String
    let firmware: String
    let appStatus: String
    let chipKey: String
    let flashID: String
    let unitID: String
    let loader: String
    let saved: String
    let sha256: String
    let size: Int

    var id: String { imageURL.path }
    var name: String { imageURL.deletingPathExtension().lastPathComponent }

    var savedAt: Date? { Self.stampFormatter.date(from: saved) }

    var savedText: String {
        guard let savedAt else { return saved.isEmpty ? "Unknown date" : saved }
        return Self.displayFormatter.string(from: savedAt)
    }

    var isOriginalChip: Bool { flashID.uppercased().contains("856014") }
    var isNewerChip: Bool { flashID.uppercased().contains("B36014") }

    var flashChipLabel: String {
        if isOriginalChip { return "Original flash chip 0x856014" }
        if isNewerChip { return "Newer flash chip 0xB36014" }
        return "Flash chip \(flashID)"
    }

    var flashChipBadge: String {
        if isOriginalChip { return "Original chip" }
        if isNewerChip { return "Newer chip" }
        return "Unknown chip"
    }

    var sizeText: String { Formatters.bytes(size) }
    var isFullFlashSize: Bool { size == 1_048_576 }

    var deviceInfo: MFlasherDeviceInfo {
        MFlasherDeviceInfo(
            model: model,
            bootloader: bootloader,
            firmware: firmware,
            appStatus: appStatus,
            chipKey: chipKey,
            flashID: flashID,
            unitID: unitID,
            loader: loader
        )
    }

    init(imageURL: URL, metadataURL: URL) throws {
        let data = try Data(contentsOf: metadataURL)
        let values = try JSONDecoder().decode([String: String].self, from: data)
        guard let sha = values["sha256"], sha.count == 64 else {
            throw FM1BackupError.missingDigest
        }
        self.imageURL = imageURL
        self.metadataURL = metadataURL
        self.model = values["model"] ?? "Unknown"
        self.bootloader = values["bootloader"] ?? "Unknown"
        self.firmware = values["firmware"] ?? "Unknown"
        self.appStatus = values["app"] ?? "Unknown"
        self.chipKey = values["chip key"] ?? "—"
        self.flashID = values["flash"] ?? "—"
        self.unitID = values["unit id"] ?? "—"
        self.loader = values["loader"] ?? "Unknown"
        self.saved = values["saved"] ?? ""
        self.sha256 = sha.lowercased()
        self.size = (try? imageURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    /// Re-reads the image and compares it with the digest saved by the helper.
    func verify() throws -> Bool {
        let data = try Data(contentsOf: imageURL)
        return FirmwarePackage.sha256Hex(data).caseInsensitiveCompare(sha256) == .orderedSame
    }

    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}

enum FM1BackupError: LocalizedError {
    case missingDigest
    case notFound(String)
    case verificationFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingDigest:
            return "The backup metadata has no valid SHA-256 digest."
        case .notFound(let name):
            return "No backup named \(name) was found."
        case .verificationFailed(let name):
            return "The backup \(name) does not match its saved SHA-256. Do not restore it."
        }
    }
}

struct BackupImportReport: Sendable {
    var imported: [String] = []
    var duplicates: [String] = []
    var failures: [String] = []

    var isEmpty: Bool { imported.isEmpty && duplicates.isEmpty && failures.isEmpty }

    var summary: String {
        var parts: [String] = []
        if !imported.isEmpty { parts.append("Imported \(imported.count)") }
        if !duplicates.isEmpty { parts.append("skipped \(duplicates.count) duplicate\(duplicates.count == 1 ? "" : "s")") }
        if !failures.isEmpty { parts.append("\(failures.count) failed") }
        return parts.isEmpty ? "Nothing to import." : parts.joined(separator: ", ") + "."
    }
}

/// The user's full-flash backup library.
///
/// Backups live in `~/Library/Application Support/FM1Companion/Backups`, in the
/// app's own support folder so macOS does not need a Documents-folder
/// permission prompt. The helper writes there directly; this store only reads
/// and verifies the files. Finder can reveal them on demand.
@MainActor
@Observable
final class FM1BackupStore {
    private(set) var backups: [FM1Backup] = []
    private(set) var verified: Set<String> = []
    private(set) var verifiedAt: [String: Date] = [:]
    private(set) var lastError: String?
    private(set) var loadFailures: [String] = []

    let directory: URL

    init(directory: URL = FM1BackupStore.defaultDirectory) {
        self.directory = directory
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        refresh()
    }

    nonisolated static var defaultDirectory: URL {
        AppIdentity.supportRoot.appendingPathComponent("Backups", isDirectory: true)
    }

    func refresh() {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let files = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
            var failures: [String] = []
            var loaded: [FM1Backup] = []
            for json in files where json.pathExtension.lowercased() == "json" {
                let bin = json.deletingPathExtension().appendingPathExtension("bin")
                guard fm.fileExists(atPath: bin.path) else {
                    failures.append("\(json.lastPathComponent): missing matching .bin image")
                    continue
                }
                do {
                    loaded.append(try FM1Backup(imageURL: bin, metadataURL: json))
                } catch {
                    failures.append("\(json.lastPathComponent): \(error.localizedDescription)")
                }
            }
            loaded.sort {
                ($0.savedAt ?? .distantPast) > ($1.savedAt ?? .distantPast)
            }
            backups = loaded
            // The images are local and 1 MiB each. Hash them on load so a
            // backup that was verified once is shown as verified again after a
            // relaunch, without a separate click.
            var checked = Set<String>()
            var dates: [String: Date] = [:]
            for backup in loaded {
                do {
                    guard backup.isFullFlashSize else {
                        failures.append("\(backup.metadataURL.lastPathComponent): not a full 1 MiB flash image")
                        continue
                    }
                    if try backup.verify() {
                        checked.insert(backup.id)
                        dates[backup.id] = Date()
                    } else {
                        failures.append("\(backup.metadataURL.lastPathComponent): SHA-256 mismatch")
                    }
                } catch {
                    failures.append("\(backup.metadataURL.lastPathComponent): \(error.localizedDescription)")
                }
            }
            verified = checked
            verifiedAt = dates
            loadFailures = failures
            lastError = failures.isEmpty ? nil : "\(failures.count) backup item(s) could not be loaded; see the warning above."
        } catch {
            backups = []
            loadFailures = []
            lastError = "Could not read \(directory.path): \(error.localizedDescription)"
        }
    }

    @discardableResult
    func verify(_ backup: FM1Backup) -> Bool {
        guard backup.isFullFlashSize else {
            verified.remove(backup.id)
            verifiedAt.removeValue(forKey: backup.id)
            lastError = "\(backup.metadataURL.lastPathComponent): not a full 1 MiB flash image"
            return false
        }
        do {
            let ok = try backup.verify()
            if ok {
                verified.insert(backup.id)
                verifiedAt[backup.id] = Date()
            } else {
                verified.remove(backup.id)
                verifiedAt.removeValue(forKey: backup.id)
            }
            return ok
        } catch {
            verified.remove(backup.id)
            lastError = error.localizedDescription
            return false
        }
    }

    var verifiedFullFlashBackups: [FM1Backup] {
        backups.filter { verified.contains($0.id) && $0.isFullFlashSize }
    }

    func hasVerifiedFullFlashBackup(for unitID: String?) -> Bool {
        guard let unitID, let wanted = RestoreGuard.normalizeUnitID(unitID) else { return false }
        return verifiedFullFlashBackups.contains {
            RestoreGuard.normalizeUnitID($0.unitID) == wanted
        }
    }

    var totalSize: Int { backups.reduce(0) { $0 + $1.size } }

    var totalSizeText: String { Formatters.bytes(totalSize) }

    /// IDs whose image digest appears more than once in the library. Nothing
    /// is deleted automatically; the duplicate tag is only a warning.
    var duplicateIDs: Set<String> {
        let grouped = Dictionary(grouping: backups, by: { $0.sha256 })
        return Set(grouped.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
    }

    func verifiedAtText(for backup: FM1Backup) -> String? {
        guard let date = verifiedAt[backup.id] else { return nil }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    @discardableResult
    func verifyAll() -> (verified: Int, failed: Int) {
        var ok = 0
        var failed = 0
        var checked = Set<String>()
        for backup in backups {
            do {
                if try backup.verify() {
                    checked.insert(backup.id)
                    verifiedAt[backup.id] = Date()
                    ok += 1
                } else {
                    verifiedAt.removeValue(forKey: backup.id)
                    lastError = "\(backup.metadataURL.lastPathComponent): SHA-256 mismatch"
                    failed += 1
                }
            } catch {
                verifiedAt.removeValue(forKey: backup.id)
                lastError = "\(backup.metadataURL.lastPathComponent): \(error.localizedDescription)"
                failed += 1
            }
        }
        verified = checked
        return (ok, failed)
    }

    /// Imports M-Flasher pairs from anywhere on disk. The originals are never
    /// modified. A pair is accepted only after its SHA-256 verifies and it is
    /// exactly one full 1 MiB flash image. Duplicate digests are skipped.
    @discardableResult
    func importBackups(from urls: [URL]) -> BackupImportReport {
        let fm = FileManager.default
        var report = BackupImportReport()

        var pairs: [String: [String: URL]] = [:]
        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard ext == "bin" || ext == "json" else {
                report.failures.append("\(url.lastPathComponent): choose .bin and .json files")
                continue
            }
            let key = url.deletingPathExtension().path
            pairs[key, default: [:]][ext] = url
        }

        // If only one half of a pair was selected, look beside it.
        for key in Array(pairs.keys) {
            let base = URL(fileURLWithPath: key)
            if pairs[key]?["bin"] == nil {
                let sibling = base.appendingPathExtension("bin")
                if fm.fileExists(atPath: sibling.path) { pairs[key]?["bin"] = sibling }
            }
            if pairs[key]?["json"] == nil {
                let sibling = base.appendingPathExtension("json")
                if fm.fileExists(atPath: sibling.path) { pairs[key]?["json"] = sibling }
            }
        }

        var existingDigests = Set(
            backups
                .filter { verified.contains($0.id) }
                .map { $0.sha256.lowercased() }
        )
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)

        for key in pairs.keys.sorted() {
            guard let imageURL = pairs[key]?["bin"], let metadataURL = pairs[key]?["json"] else {
                report.failures.append("\(URL(fileURLWithPath: key).lastPathComponent): missing the .bin or .json half")
                continue
            }
            do {
                let candidate = try FM1Backup(imageURL: imageURL, metadataURL: metadataURL)
                guard candidate.isFullFlashSize else {
                    throw FM1BackupError.verificationFailed("not a 1 MiB full-flash image")
                }
                guard try candidate.verify() else {
                    throw FM1BackupError.verificationFailed("SHA-256 mismatch")
                }
                let digest = candidate.sha256.lowercased()
                if existingDigests.contains(digest) {
                    report.duplicates.append(candidate.name)
                    continue
                }
                let stem = uniqueStem(in: directory, basedOn: candidate.name)
                let destinationBin = directory.appendingPathComponent(stem + ".bin")
                let destinationJSON = directory.appendingPathComponent(stem + ".json")
                try fm.copyItem(at: imageURL, to: destinationBin)
                do {
                    try fm.copyItem(at: metadataURL, to: destinationJSON)
                } catch {
                    try? fm.removeItem(at: destinationBin)
                    throw error
                }
                for url in [destinationBin, destinationJSON] {
                    try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
                }
                existingDigests.insert(digest)
                report.imported.append(stem)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                report.failures.append("\(URL(fileURLWithPath: key).lastPathComponent): \(message)")
            }
        }

        refresh()
        return report
    }

    /// Copies a pair out of the library. The source files remain untouched.
    @discardableResult
    func export(_ backup: FM1Backup, to directory: URL) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let stem = uniqueStem(in: directory, basedOn: backup.name)
        let destinationBin = directory.appendingPathComponent(stem + ".bin")
        let destinationJSON = directory.appendingPathComponent(stem + ".json")
        try fm.copyItem(at: backup.imageURL, to: destinationBin)
        do {
            try fm.copyItem(at: backup.metadataURL, to: destinationJSON)
        } catch {
            try? fm.removeItem(at: destinationBin)
            throw error
        }
        return [destinationBin, destinationJSON]
    }

    private func uniqueStem(in directory: URL, basedOn name: String) -> String {
        let fm = FileManager.default
        var stem = name
        var suffix = 1
        while fm.fileExists(atPath: directory.appendingPathComponent(stem + ".bin").path)
            || fm.fileExists(atPath: directory.appendingPathComponent(stem + ".json").path) {
            stem = "\(name)-imported-\(suffix)"
            suffix += 1
        }
        return stem
    }

    /// Copies a live pre-restore snapshot into the library before a write.
    /// The copy, not the temporary helper output, is what survives.
    @discardableResult
    func adoptSnapshot(_ snapshot: FM1Backup, prefix: String = "pre-restore") throws -> FM1Backup {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var stem = "\(prefix)-\(snapshot.name)"
        var destination = directory.appendingPathComponent(stem + ".bin")
        var suffix = 1
        while fm.fileExists(atPath: destination.path) {
            stem = "\(prefix)-\(snapshot.name)-\(suffix)"
            destination = directory.appendingPathComponent(stem + ".bin")
            suffix += 1
        }
        let metadata = directory.appendingPathComponent(stem + ".json")
        try fm.copyItem(at: snapshot.imageURL, to: destination)
        do {
            try fm.copyItem(at: snapshot.metadataURL, to: metadata)
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
        for url in [destination, metadata] {
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        refresh()
        guard let adopted = backups.first(where: { $0.imageURL.lastPathComponent == destination.lastPathComponent }) else {
            throw FM1BackupError.notFound(stem)
        }
        return adopted
    }

    func delete(_ backup: FM1Backup) throws {
        let fm = FileManager.default
        try fm.trashItem(at: backup.imageURL, resultingItemURL: nil)
        if fm.fileExists(atPath: backup.metadataURL.path) {
            try? fm.trashItem(at: backup.metadataURL, resultingItemURL: nil)
        }
        verified.remove(backup.id)
        refresh()
    }

    func reveal(_ backup: FM1Backup) {
        NSWorkspace.shared.activateFileViewerSelecting([backup.imageURL])
    }

    /// Protects the image and metadata from other users on the Mac. The flash
    /// contains the unit's presets, patterns and projects.
    func protectFiles(_ backup: FM1Backup) {
        for url in [backup.imageURL, backup.metadataURL] {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: url.path
            )
        }
    }
}
