import Foundation

/// The identity a running FM-1 reports over SysEx, e.g. `FM-1_918`.
///
/// A device in its update loader reports `ota-FM-1_900`; that prefix is how the
/// installer knows it must serve a write rather than stage a loader.
struct FM1Identity: Hashable, Sendable, CustomStringConvertible {
    let text: String
    let model: String
    let version: Int

    var description: String { text }

    var isUpdateLoader: Bool {
        model.lowercased().hasPrefix("ota-")
    }

    /// `FM-1` for both `FM-1` and `ota-FM-1`.
    var hardwareModel: String {
        var name = model
        if name.lowercased().hasPrefix("ota-") {
            name = String(name.dropFirst(4))
        }
        return name
    }

    var normalizedHardwareModel: String {
        Self.normalizedHardwareModel(hardwareModel)
    }

    var loaderIsKnownFamily: Bool {
        // SLOOP / Felucca packages stage "ota-FM-1_9xx". A device left in the
        // update mode of another firmware is never written through here.
        isUpdateLoader && text.range(of: #"^ota-FM-1_9\d\d$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The loader staged by this exact package, e.g. `FM-1_728` stages
    /// `ota-FM-1_728`. This is the safe general case; the 9xx rule above keeps
    /// compatibility with the older SLOOP/Felucca loaders.
    func isLoader(forProduct product: String) -> Bool {
        isUpdateLoader && text.caseInsensitiveCompare("ota-\(product)") == .orderedSame
    }

    static func parse(_ text: String) -> FM1Identity? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let underscore = trimmed.lastIndex(of: "_") else { return nil }
        let model = String(trimmed[..<underscore])
        let suffix = String(trimmed[trimmed.index(after: underscore)...])
        guard !model.isEmpty, !suffix.isEmpty, suffix.allSatisfy({ $0.isNumber }),
              let version = Int(suffix) else {
            return nil
        }
        return FM1Identity(text: trimmed, model: model, version: version)
    }

    static func normalizedHardwareModel(_ model: String) -> String {
        let upper = model.trimmingCharacters(in: .whitespaces).uppercased()
        if upper == "POCKET FM" { return "FM-1" }
        return model.trimmingCharacters(in: .whitespaces)
    }

    /// The hardware part of a package product (`FM-1_918` -> `FM-1`).
    static func hardwareModel(ofProduct product: String) -> String? {
        guard let underscore = product.lastIndex(of: "_") else { return nil }
        let model = String(product[..<underscore])
        return model.isEmpty ? nil : model
    }

    /// The three-digit identities some fm1-base firmwares report first.
    static func isShortIdentity(_ text: String) -> Bool {
        guard let underscore = text.lastIndex(of: "_") else { return false }
        let suffix = text[text.index(after: underscore)...]
        return suffix.count == 3 && suffix.allSatisfy(\.isNumber)
    }

    /// Identities compare exactly, or by the short form a firmware may report
    /// while it is still starting. A short *actual* identity may prefix a
    /// longer expected one; the reverse is unsafe because `FM-1_910` is also a
    /// prefix of a different firmware's `FM-1_91061`.
    static func matches(expected: String, actual: String) -> Bool {
        let expectedLower = expected.lowercased()
        let actualLower = actual.lowercased()
        if expectedLower == actualLower { return true }
        if isShortIdentity(actual) && expectedLower.hasPrefix(actualLower) { return true }
        return false
    }

    func matchesHardware(ofProduct product: String) -> Bool {
        guard let expected = Self.hardwareModel(ofProduct: product) else { return false }
        return Self.normalizedHardwareModel(hardwareModel)
            .caseInsensitiveCompare(Self.normalizedHardwareModel(expected)) == .orderedSame
    }
}
