import Foundation

enum PackageCompatibility: Sendable, Equatable {
    case compatible(String)
    case caution(String)
    case blocked(String)
    case unlisted(String)

    var title: String {
        switch self {
        case .compatible: return "Compatible with this FM-1"
        case .caution: return "Check before installing"
        case .blocked: return "Not suitable for this FM-1"
        case .unlisted: return "Unlisted package"
        }
    }

    var message: String {
        switch self {
        case .compatible(let message), .caution(let message),
             .blocked(let message), .unlisted(let message):
            return message
        }
    }

    var icon: String {
        switch self {
        case .compatible: return "checkmark.shield.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .blocked: return "xmark.octagon.fill"
        case .unlisted: return "questionmark.circle.fill"
        }
    }

    var isBlocked: Bool {
        if case .blocked = self { return true }
        return false
    }

    /// Compatibility of a catalogue-matched package. Kept separate from the
    /// view so it can be tested without a window.
    static func forCatalogue(
        chip: String,
        product: String,
        packageProduct: String,
        requiresMbootloader: Bool,
        detectedFlashID: String?
    ) -> PackageCompatibility {
        guard product.caseInsensitiveCompare(packageProduct) == .orderedSame else {
            return .blocked("The package identity is \(packageProduct), but the catalogue entry expects \(product). Do not install this file.")
        }

        let unitChip = detectedFlashID?.uppercased()
        let hasNewerChip = unitChip?.contains("B36014") == true
        let isOldOnly = chip.lowercased() == "old"
        let isChipUncertain = chip.lowercased() == "any"

        if isOldOnly && hasNewerChip {
            return .blocked("This firmware is for the original 0x856014 flash chip only. The last full-flash read identified the newer 0xB36014 chip, where it keeps saves in RAM and updates may fail.")
        }
        if isOldOnly && unitChip == nil {
            return .caution("This firmware is for the original 0x856014 flash chip only, and the app has not identified this unit's chip. Take a full-flash backup before installing.")
        }
        if isChipUncertain && hasNewerChip {
            return .caution("The hub has not tested this firmware on the newer 0xB36014 chip. It may install, but saves and updates on a newer unit are unverified.")
        }
        if requiresMbootloader {
            return .caution("This firmware expects m-bootloader. Do not use the stock bootloader path unless you have a full-flash backup and know how to recover the unit.")
        }
        return .compatible("The package digest, product identity and chip notes agree with the catalogue. The normal install sheet still verifies hardware and requires your confirmation.")
    }
}

struct PackageInspection: Identifiable, Sendable {
    let url: URL
    let package: FirmwarePackage
    let firmware: Firmware?
    let stock: StockFirmware?
    let imported: PackageStore.ImportedPackage?
    let detectedFlashID: String?

    var id: String { url.path + ":" + package.sha256 }

    var isCatalogueMatched: Bool { firmware != nil || stock != nil }

    var title: String {
        if let firmware { return firmware.name }
        if let stock { return stock.name }
        if let imported { return imported.name }
        return url.deletingPathExtension().lastPathComponent
    }

    var compatibility: PackageCompatibility {
        if stock != nil {
            return .compatible("This is the official M-VAVE image, and its SHA-256 matches the published stock package. Keep it as the way back.")
        }
        if let firmware {
            return .forCatalogue(
                chip: firmware.chip,
                product: firmware.product,
                packageProduct: package.product,
                requiresMbootloader: firmware.requiresMbootloader,
                detectedFlashID: detectedFlashID
            )
        }
        return .unlisted("This package is not in the offline catalogue, so its digest cannot be corroborated here. The file parses as a valid FM-1 package; add it to the library only if you trust where it came from.")
    }

    var detectedChipText: String {
        guard let detectedFlashID else { return "Not identified — take a full-flash backup" }
        if detectedFlashID.uppercased().contains("B36014") { return "Newer 0xB36014" }
        if detectedFlashID.uppercased().contains("856014") { return "Original 0x856014" }
        return detectedFlashID
    }
}
