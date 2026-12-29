import Foundation

struct FlashRegion: Identifiable, Hashable, Sendable {
    let name: String
    let detail: String
    let range: Range<Int>
    var id: String { name }
}

struct FlashRegionDiff: Identifiable, Sendable {
    let region: FlashRegion
    let changedSectors: Int
    let totalSectors: Int
    var id: String { region.id }
    var isChanged: Bool { changedSectors > 0 }
}

/// A sector-level comparison between the live flash and a backup.
///
/// One FM-1 flash is 1 MiB: 256 sectors of 4 KiB. The regions follow M-Flasher's
/// FM-1 model: the boot area and chip-key record, the application, saved data,
/// and the last sector's factory/MAC data.
struct FlashDiff: Sendable {
    static let sectorSize = 4096
    static let flashSize = 1_048_576

    let currentSize: Int
    let targetSize: Int
    let changedSectors: [Int]

    var sectorCount: Int { max(currentSize, targetSize) / Self.sectorSize }
    var isIdentical: Bool { changedSectors.isEmpty }
    var changedSectorCount: Int { changedSectors.count }

    init(current: Data, target: Data) {
        currentSize = current.count
        targetSize = target.count
        let count = max(current.count, target.count) / Self.sectorSize
        var changed: [Int] = []
        for index in 0..<count {
            let start = index * Self.sectorSize
            let end = start + Self.sectorSize
            guard start >= 0, end <= current.count, end <= target.count else {
                changed.append(index)
                continue
            }
            if current[start..<end] != target[start..<end] {
                changed.append(index)
            }
        }
        changedSectors = changed
    }

    static let fm1Regions: [FlashRegion] = [
        FlashRegion(
            name: "Boot area",
            detail: "SPL, chip key and bootloader records",
            range: 0x00000..<0x04000
        ),
        FlashRegion(
            name: "Firmware application",
            detail: "The running firmware image",
            range: 0x04000..<0x93000
        ),
        FlashRegion(
            name: "Saved data",
            detail: "Presets, patterns and projects",
            range: 0x93000..<0xFF000
        ),
        FlashRegion(
            name: "Factory / MAC",
            detail: "Per-unit factory and Bluetooth address",
            range: 0xFF000..<0x100000
        ),
    ]

    var regionDiffs: [FlashRegionDiff] {
        Self.fm1Regions.map { region in
            let lower = region.range.lowerBound
            let upper = min(region.range.upperBound, max(currentSize, targetSize))
            let total = max(0, (upper - lower) / Self.sectorSize)
            let changed = changedSectors.filter { sector in
                let start = sector * Self.sectorSize
                return start >= lower && start < upper
            }.count
            return FlashRegionDiff(region: region, changedSectors: changed, totalSectors: total)
        }
    }

    /// A stable, short list of changed sector numbers for diagnostics/tests.
    var changedSectorText: String {
        changedSectors.map { String(format: "%02X", $0) }.joined(separator: ", ")
    }
}
