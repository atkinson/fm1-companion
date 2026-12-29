import Foundation

struct FirmwareSuggestion: Identifiable, Equatable, Sendable {
    let firmware: Firmware
    let reason: String

    var id: String { firmware.id }
}

/// A transparent, deterministic shortlist. It does not use maker artwork or a
/// remote service: it only ranks catalogue facts the user can inspect.
enum FirmwareSuggestions {
    static func make(
        firmwares: [Firmware],
        favoriteIDs: Set<String>,
        favoriteAuthors: Set<String>,
        localIDs: Set<String>,
        detectedFlashID: String?,
        referenceDate: Date?,
        limit: Int = 3
    ) -> [FirmwareSuggestion] {
        guard limit > 0 else { return [] }
        let newerChip = detectedFlashID?.uppercased().contains("B36014") == true

        let scored = firmwares
            .filter { firmware in
                firmware.isForFM1
                    && firmware.isInstallable
                    && !(newerChip && firmware.hasChipCaveat)
            }
            .map { firmware -> (Firmware, Int, String) in
                var score = 0
                var reasons: [String] = []

                if favoriteIDs.contains(firmware.id) {
                    score += 100
                    reasons.append("In your Favorites")
                } else if favoriteAuthors.contains(firmware.author) {
                    score += 80
                    reasons.append("From a maker you watch")
                }

                if firmware.isRecent(reference: referenceDate) {
                    score += 25
                    reasons.append("Recently released")
                }

                let installWeight = min(firmware.installs / 1_000, 25)
                let weeklyWeight = min(firmware.installs7 / 100, 10)
                score += installWeight + weeklyWeight
                if firmware.installs > 0 {
                    reasons.append("\(firmware.installsText) installs")
                }

                if localIDs.contains(firmware.id) {
                    score += 45
                    reasons.append("Ready offline")
                }

                if firmware.beta { score -= 10 }
                if firmware.hasChipUncertainty { score -= 5 }
                let reason = reasons.isEmpty ? "Worth a look" : reasons.prefix(2).joined(separator: " · ")

                return (firmware, score, reason)
            }

        var picked: [FirmwareSuggestion] = []
        var pickedKinds = Set<String>()
        for (firmware, _, reason) in scored.sorted(by: {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            if $0.0.installs != $1.0.installs { return $0.0.installs > $1.0.installs }
            return $0.0.order < $1.0.order
        }) {
            // Prefer a different kind for the second and third slots so the
            // shortlist broadens the user's options rather than repeating one
            // category.
            if picked.count > 0, pickedKinds.contains(firmware.kind), picked.count < limit {
                continue
            }
            picked.append(FirmwareSuggestion(firmware: firmware, reason: reason))
            pickedKinds.insert(firmware.kind)
            if picked.count == limit { break }
        }

        if picked.count < limit {
            for (firmware, _, reason) in scored where !picked.contains(where: { $0.firmware.id == firmware.id }) {
                picked.append(FirmwareSuggestion(firmware: firmware, reason: reason))
                if picked.count == limit { break }
            }
        }
        return picked
    }
}
