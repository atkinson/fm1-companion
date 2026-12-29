import Foundation
import Observation

/// One physical FM-1, identified by the factory unit ID read in download mode.
/// Backups are grouped by that ID; the label is the user's name for the unit.
struct UnitProfile: Identifiable, Sendable {
    let unitID: String
    let label: String
    let backups: [FM1Backup]
    let events: [UnitEvent]
    let verifiedIDs: Set<String>

    var id: String { unitID }
    var isKnown: Bool { !unitID.isEmpty && unitID != "—" && unitID.lowercased() != "unknown" }
    var displayName: String {
        if !label.isEmpty { return label }
        if isKnown { return "FM-1 \(unitID.suffix(6))" }
        return "Unknown unit"
    }
    var shortUnitID: String {
        guard isKnown else { return "No unit ID" }
        return unitID.count > 8 ? "…\(unitID.suffix(8))" : unitID
    }
    var latestBackup: FM1Backup? { backups.first }
    var latestVerifiedBackup: FM1Backup? {
        backups.first(where: { verifiedIDs.contains($0.id) })
    }
    var backupCount: Int { backups.count }
    var verifiedCount: Int { backups.filter { verifiedIDs.contains($0.id) }.count }
    var model: String { latestBackup?.model ?? "Unknown" }
    var flashID: String { latestBackup?.flashID ?? "—" }
    var flashChipLabel: String { latestBackup?.flashChipLabel ?? "Flash chip unknown" }
    var flashChipBadge: String { latestBackup?.flashChipBadge ?? "Unknown chip" }
    var bootloader: String { latestBackup?.bootloader ?? "Unknown" }
    var firmware: String { latestBackup?.firmware ?? "Unknown" }
    var appStatus: String { latestBackup?.appStatus ?? "Unknown" }
    var loader: String { latestBackup?.loader ?? "Unknown" }
    var lastBackupText: String { latestBackup?.savedText ?? "No backup" }

    var sortDate: Date {
        let backupDate = latestBackup?.savedAt ?? .distantPast
        let eventDate = events.first?.date ?? .distantPast
        return max(backupDate, eventDate)
    }

    static func group(
        backups: [FM1Backup],
        labels: [String: String],
        events: [UnitEvent],
        verifiedIDs: Set<String>
    ) -> [UnitProfile] {
        let grouped = Dictionary(grouping: backups) { backup -> String in
            let raw = backup.unitID.trimmingCharacters(in: .whitespacesAndNewlines)
            return raw.isEmpty || raw == "—" ? "unknown" : raw
        }
        return grouped.map { unitID, items in
            let sorted = items.sorted {
                ($0.savedAt ?? .distantPast) > ($1.savedAt ?? .distantPast)
            }
            return UnitProfile(
                unitID: unitID,
                label: labels[unitID] ?? "",
                backups: sorted,
                events: events
                    .filter { $0.unitID == unitID }
                    .sorted { $0.date > $1.date },
                verifiedIDs: verifiedIDs
            )
        }
        .sorted { left, right in
            if left.isKnown != right.isKnown { return left.isKnown }
            return left.sortDate > right.sortDate
        }
    }
}

struct UnitEvent: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case install
        case restore
        case note
    }

    let id: UUID
    let unitID: String?
    let date: Date
    let kind: Kind
    let title: String
    let detail: String
    let digest: String?
    let result: String

    init(
        id: UUID = UUID(),
        unitID: String?,
        date: Date = Date(),
        kind: Kind,
        title: String,
        detail: String,
        digest: String? = nil,
        result: String = "Succeeded"
    ) {
        self.id = id
        self.unitID = unitID
        self.date = date
        self.kind = kind
        self.title = title
        self.detail = detail
        self.digest = digest
        self.result = result
    }
}

/// Persistent, user-owned metadata for the units: names and install/restore
/// events. Backup images themselves stay in `FM1BackupStore`.
@MainActor
@Observable
final class UnitRegistry {
    private struct State: Codable {
        var labels: [String: String] = [:]
        var events: [UnitEvent] = []
    }

    let fileURL: URL
    private(set) var labels: [String: String] = [:]
    private(set) var events: [UnitEvent] = []
    private(set) var lastError: String?

    init(fileURL: URL = UnitRegistry.defaultFileURL) {
        self.fileURL = fileURL
        load()
    }

    nonisolated static var defaultFileURL: URL {
        AppIdentity.supportRoot.appendingPathComponent("units.json", isDirectory: false)
    }

    func label(for unitID: String) -> String {
        labels[unitID] ?? ""
    }

    func setLabel(_ label: String, for unitID: String) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            labels.removeValue(forKey: unitID)
        } else {
            labels[unitID] = String(trimmed.prefix(60))
        }
        save()
    }

    func events(for unitID: String) -> [UnitEvent] {
        events
            .filter { $0.unitID == unitID }
            .sorted { $0.date > $1.date }
    }

    func record(_ event: UnitEvent) {
        events.insert(event, at: 0)
        if events.count > 250 {
            events.removeLast(events.count - 250)
        }
        save()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let state = try decoder.decode(State.self, from: data)
            labels = state.labels
            events = state.events.sorted { $0.date > $1.date }
        } catch {
            lastError = "Unit labels and activity could not be read from \(fileURL.path): \(error.localizedDescription)"
        }
    }

    private func save() {
        let fm = FileManager.default
        do {
            try fm.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let state = State(labels: labels, events: events)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(state)
            try data.write(to: fileURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            // A failed label/event write must not block a backup or restore, but
            // it is surfaced in the Units page rather than discarded.
            lastError = "Unit labels and activity could not be saved: \(error.localizedDescription)"
        }
    }
}
