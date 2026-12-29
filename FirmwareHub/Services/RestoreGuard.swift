import Foundation

enum RestoreGuardError: LocalizedError {
    case digestMismatch
    case unreadableBackup(String)
    case notFullFlash(Int)
    case invalidUnitID(String)
    case differentUnit(String, String)
    case differentChip(String, String)
    case differentModel(String, String)

    var errorDescription: String? {
        switch self {
        case .digestMismatch:
            return "The backup image does not match its saved SHA-256. Nothing will be written."
        case .unreadableBackup(let message):
            return "The backup image could not be read: \(message). Nothing will be written."
        case .notFullFlash(let size):
            return "This is not a full 1 MiB flash backup (\(Formatters.bytes(size))). Nothing will be written."
        case .invalidUnitID(let id):
            return "The FM-1 did not report a valid factory unit ID (\(id)), so the app cannot prove this backup belongs to it."
        case .differentUnit(let backup, let current):
            return "This backup belongs to FM-1 unit \(backup); the connected unit is \(current). Refusing to write another unit’s factory data."
        case .differentChip(let backup, let current):
            return "The backup was made on flash chip \(backup); the connected FM-1 has \(current). Refusing to write a different chip’s image."
        case .differentModel(let backup, let current):
            return "The backup is for \(backup); the connected unit reports \(current). Refusing to write."
        }
    }
}

/// Pre-flight checks before a full-flash restore. The app refuses to write
/// unless the image is intact and the connected unit is the one that made it.
enum RestoreGuard {
    static func validate(backup: FM1Backup, info: MFlasherDeviceInfo) throws {
        guard backup.isFullFlashSize else {
            throw RestoreGuardError.notFullFlash(backup.size)
        }
        do {
            guard try backup.verify() else {
                throw RestoreGuardError.digestMismatch
            }
        } catch let error as RestoreGuardError {
            throw error
        } catch {
            throw RestoreGuardError.unreadableBackup(error.localizedDescription)
        }

        let backupUnit = normalizeUnitID(backup.unitID)
        let currentUnit = normalizeUnitID(info.unitID)
        guard let backupUnit else {
            throw RestoreGuardError.invalidUnitID(backup.unitID)
        }
        guard let currentUnit else {
            throw RestoreGuardError.invalidUnitID(info.unitID)
        }
        guard backupUnit == currentUnit else {
            throw RestoreGuardError.differentUnit(backupUnit, currentUnit)
        }

        let backupChip = normalizeChip(backup.flashID)
        let currentChip = normalizeChip(info.flashID)
        guard backupChip == currentChip else {
            throw RestoreGuardError.differentChip(backup.flashID, info.flashID)
        }

        let backupModel = normalizeModel(backup.model)
        let currentModel = normalizeModel(info.model)
        guard backupModel == currentModel else {
            throw RestoreGuardError.differentModel(backup.model, info.model)
        }
    }

    static func normalizeUnitID(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 16, trimmed.allSatisfy(\.isHexDigit) else { return nil }
        return trimmed.uppercased()
    }

    static func normalizeChip(_ raw: String) -> String {
        raw.uppercased()
            .replacingOccurrences(of: " ", with: "")
    }

    static func normalizeModel(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}
