import Foundation

// MARK: - Catalogue

/// The offline snapshot of The Firmware Hub's catalogue.
///
/// The bundled JSON is normalized from the hub's CC BY 4.0 catalogue:
/// https://thefirmwarehub.com/catalog.json
struct Catalogue: Decodable, Sendable {
    let schema: Int
    let snapshotDate: String
    let catalogUpdated: String
    let source: CatalogueSource
    let devices: [String: DeviceInfo]
    let stock: StockFirmware?
    let firmwares: [Firmware]

    var fm1Firmwares: [Firmware] {
        firmwares.filter { $0.isForFM1 }
    }

    var snapshotDateValue: Date? {
        DateFormatters.day.date(from: snapshotDate)
    }
}

struct CatalogueSource: Decodable, Sendable {
    let name: String
    let url: String
    let catalogURL: String
    let license: String
    let attribution: String
    let note: String
    let readAtMost: String
}

struct DeviceInfo: Decodable, Hashable, Sendable {
    let name: String
    let maker: String
}

struct StockFirmware: Decodable, Hashable, Sendable {
    let name: String
    let version: String
    let product: String
    let file: String
    let sha256: String
    let size: Int
    let license: String
    let sourceURL: String
    let note: String
}

/// One firmware in the catalogue. Every field is present in the bundled
/// snapshot; the model deliberately mirrors the source rather than trying to
/// hide it.
struct Firmware: Decodable, Identifiable, Hashable, Sendable {
    let order: Int
    let id: String
    let name: String
    let author: String
    let repo: String
    let repoURL: String
    let kind: String
    let kinds: [String]
    let what: String
    let version: String
    let date: String
    let published: String
    let added: String
    let lic: String
    let openSource: Bool
    let product: String
    let ident: String
    let size: Int
    let sha256: String
    let packageFile: String
    let packageURL: String
    let siteURL: String
    let releaseURL: String
    let sourceURL: String
    let installerURL: String
    let editorURL: String
    let playURL: String
    let videoURL: String
    let manualURL: String?
    let talkURL: String
    let cardURL: String
    let color: String
    let beta: Bool
    let chip: String
    let loader: String
    let installPolicy: String
    let installNote: String
    let requiresMbootloader: Bool
    let devices: [String]
    let stars: Int
    let installs: Int
    let installs7: Int
    let commits: Int
    let flags: [String]
    let notice: String

    var kindValue: FirmwareKind { FirmwareKind(rawValue: kind) ?? .other }
    var extraKinds: [FirmwareKind] { kinds.compactMap(FirmwareKind.init(rawValue:)).filter { $0 != kindValue } }
    var policy: InstallPolicy { InstallPolicy(rawValue: installPolicy) ?? .standard }

    var packageURLValue: URL? {
        guard !packageURL.isEmpty else { return nil }
        return URL(string: packageURL)
    }

    var manualURLValue: URL? {
        guard let manualURL, !manualURL.isEmpty else { return nil }
        return URL(string: manualURL)
    }

    var manualIsImage: Bool {
        guard let manualURLValue else { return false }
        return ["png", "jpg", "jpeg", "gif", "webp"].contains(manualURLValue.pathExtension.lowercased())
    }

    var isInstallable: Bool {
        hasResolvableMakerRelease && !sha256.isEmpty && size > 0 && product.contains("_")
    }

    var isForFM1: Bool { devices.contains("m-vave-fm-1") || devices.isEmpty }

    var displayVersion: String { version.isEmpty ? "unversioned" : version }
    var licenseLabel: String { lic.isEmpty ? "Not stated" : lic }
    var shortSHA: String { String(sha256.prefix(12)) }
    var sizeText: String { Formatters.bytes(size) }

    var releaseDate: Date? {
        DateFormatters.iso.date(from: published) ?? DateFormatters.day.date(from: date)
    }

    var addedDate: Date? { DateFormatters.day.date(from: added) }

    var supportsNewChip: Bool { chip.lowercased() != "old" }
    var hasChipCaveat: Bool { chip.lowercased() == "old" }
    var hasChipUncertainty: Bool { chip.lowercased() == "any" }

    var chipBadge: String {
        switch chip.lowercased() {
        case "old": return "First FM-1s only"
        case "new": return "Newer-chip ready"
        case "any": return "Chip-agnostic"
        default: return "Any FM-1"
        }
    }

    var chipLabel: String {
        switch chip.lowercased() {
        case "old": return "First FM-1s only (0x856014)"
        case "new": return "Every FM-1 · newer chip safe"
        default: return "Any FM-1 · newer chip untested"
        }
    }

    /// `nil` when the package is known to work on every FM-1, including the
    /// newer flash chip. Otherwise this is the full consequence for the user.
    var chipWarning: String? {
        switch chip.lowercased() {
        case "old":
            return "This firmware is for the first FM-1s only (flash chip 0x856014). On a newer FM-1 (0xB36014) it keeps saves in RAM and updates from it may fail. Do not install it on a newer unit; choose a firmware marked “Saves on newer FM-1s”."
        case "any":
            return "This firmware does not check the flash chip. The hub has not tested it on the newer 0xB36014 chip, so saves and updates on a newer FM-1 are unverified."
        default:
            return nil
        }
    }

    var isBeta: Bool { beta }

    var initials: String {
        let words = name
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        if words.count >= 2 {
            return (String(words[0].prefix(1)) + String(words[1].prefix(1))).uppercased()
        }
        if let only = words.first {
            return String(only.prefix(2)).uppercased()
        }
        return "?"
    }

    var installsText: String {
        guard installs > 0 else { return "—" }
        return Formatters.compactNumber(installs)
    }

    var searchHaystack: String {
        [name, author, what, id, repo, product, version, lic, installNote]
            .joined(separator: " ")
            .lowercased()
    }

    func isRecent(reference: Date?) -> Bool {
        guard let releaseDate, let reference else { return false }
        return reference.timeIntervalSince(releaseDate) <= 60 * 60 * 24 * 45
    }
}

enum FirmwareKind: String, CaseIterable, Identifiable, Sendable {
    case synth
    case groove
    case drums
    case chords
    case tracker
    case dev
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .synth: return "Synth"
        case .groove: return "Groovebox"
        case .drums: return "Drums"
        case .chords: return "Chords"
        case .tracker: return "Tracker"
        case .dev: return "Developer"
        case .other: return "Other"
        }
    }

    var pluralLabel: String {
        switch self {
        case .synth: return "Synths"
        case .groove: return "Grooveboxes"
        case .drums: return "Drum machines"
        case .chords: return "Chord tools"
        case .tracker: return "Trackers"
        case .dev: return "Developer tools"
        case .other: return "Other"
        }
    }

    var icon: String {
        switch self {
        case .synth: return "waveform"
        case .groove: return "square.grid.2x2"
        case .drums: return "circle.grid.3x3"
        case .chords: return "pianokeys"
        case .tracker: return "list.bullet.rectangle"
        case .dev: return "hammer"
        case .other: return "shippingbox"
        }
    }
}

enum InstallPolicy: String, Sendable {
    /// The hub mirrors the package and installs it with the standard update protocol.
    case standard
    /// The maker publishes a dedicated installer, or the package uses M-VAVE's SDK.
    /// The mirrored package can still be written, but the hub's own installer does not.
    case maker

    var needsExtraConfirmation: Bool { self == .maker }
}

// MARK: - Seed manifest

struct SeedManifest: Decodable, Sendable {
    let generated: String
    let packages: [SeedPackage]
}

struct SeedPackage: Decodable, Hashable, Identifiable, Sendable {
    let firmwareID: String
    let file: String
    let sha256: String
    let size: Int
    let product: String
    let name: String
    let version: String
    let author: String
    let lic: String
    let sourceURL: String

    var id: String { firmwareID }
}

// MARK: - Loader

enum AppResources {
    static var bundle: Bundle { .main }

    static func url(named name: String, extension ext: String? = nil, subdirectory: String? = nil) -> URL? {
        bundle.url(forResource: name, withExtension: ext, subdirectory: subdirectory)
    }
}

enum CatalogueLoader {
    nonisolated static var cacheURL: URL {
        AppIdentity.supportRoot.appendingPathComponent("catalog-refresh.json", isDirectory: false)
    }

    static func load() throws -> Catalogue {
        guard let url = AppResources.url(named: "catalog", extension: "json") else {
            throw CatalogueError.missingCatalogue
        }
        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            return try JSONDecoder().decode(Catalogue.self, from: data)
        } catch let error as DecodingError {
            throw CatalogueError.invalidCatalogue(String(describing: error))
        } catch {
            throw CatalogueError.unreadable(error)
        }
    }

    /// A successful refresh is kept normalized beside the app's other local
    /// data, so the newer catalogue is available offline on the next launch.
    static func loadCached() throws -> Catalogue {
        let data = try Data(contentsOf: cacheURL, options: .mappedIfSafe)
        return try JSONDecoder().decode(Catalogue.self, from: data)
    }

    static func loadPreferred() throws -> Catalogue {
        let bundled = try load()
        guard FileManager.default.fileExists(atPath: cacheURL.path) else {
            return bundled
        }
        let cached: Catalogue
        do {
            cached = try loadCached()
        } catch {
            // The bundled snapshot is the recovery path. A corrupt local cache
            // must never make the whole app unusable.
            return bundled
        }
        guard let cachedDate = cached.snapshotDateValue else {
            return bundled
        }
        guard cached.schema >= bundled.schema else {
            // Older cached refreshes do not carry maker-guide URLs. Use the
            // bundled snapshot until the next refresh writes the current schema.
            return bundled
        }
        if let bundledDate = bundled.snapshotDateValue, cachedDate < bundledDate {
            return bundled
        }
        return cached
    }

    static func loadSeed() throws -> SeedManifest {
        guard let url = AppResources.url(named: "seed", extension: "json") else {
            return SeedManifest(generated: "", packages: [])
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try JSONDecoder().decode(SeedManifest.self, from: data)
    }
}

enum CatalogueError: LocalizedError {
    case missingCatalogue
    case invalidCatalogue(String)
    case invalidCachedCatalogue(String)
    case unreadable(Error)

    var errorDescription: String? {
        switch self {
        case .missingCatalogue:
            return "The offline catalogue is missing from the app bundle."
        case .invalidCatalogue:
            return "The offline catalogue could not be read."
        case .invalidCachedCatalogue(let detail):
            return "The refreshed catalogue on this Mac could not be read: \(detail)"
        case .unreadable(let error):
            return "The offline catalogue could not be opened: \(error.localizedDescription)"
        }
    }

    var recoverySuggestion: String? {
        "Delete the cached refresh file at Application Support/FM1Companion/catalog-refresh.json and relaunch; the bundled snapshot will be used. Report the malformed file if it recurs."
    }
}
