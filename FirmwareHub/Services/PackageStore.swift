import AppKit
import Foundation
import Observation

/// The local, offline-first package library.
///
/// - The seed packages ship inside the app bundle (byte-for-byte from their
///   makers' releases, verified against the catalogue).
/// - Anything else is downloaded once from the hub or the maker's release and
///   kept in Application Support.
/// - Imported `.fwsc` files are copied in and remain installable offline.
@MainActor
@Observable
final class PackageStore {
    enum Availability: String {
        case bundled
        case downloaded
        case imported
        case missing

        var isLocal: Bool { self != .missing }
        var label: String {
            switch self {
            case .bundled: return "Bundled"
            case .downloaded: return "On this Mac"
            case .imported: return "Imported"
            case .missing: return "Not downloaded"
            }
        }
    }

    enum DownloadState: Equatable {
        case idle
        case downloading
        case failed(String)
    }

    struct ImportedPackage: Identifiable, Codable, Hashable, Sendable {
        let sha256: String
        let name: String
        let product: String
        let size: Int
        let importedAt: Date
        let matchedFirmwareID: String?

        var id: String { sha256 }
    }

    struct ImportResult {
        let firmware: Firmware?
        let stock: StockFirmware?
        let imported: ImportedPackage?

        var isKnown: Bool { firmware != nil || stock != nil }
    }

    private(set) var revision = 0
    private(set) var downloadStates: [String: DownloadState] = [:]
    private(set) var imports: [ImportedPackage] = []
    private(set) var lastError: String?

    let seed: SeedManifest
    let storageRoot: URL
    let cacheDirectory: URL
    let importsDirectory: URL

    private let catalogue: Catalogue?
    private let firmwaresBySHA: [String: Firmware]
    private let firmwaresByID: [String: Firmware]
    private var seedByFirmwareID: [String: SeedPackage] = [:]

    init(catalogue: Catalogue?) {
        self.catalogue = catalogue
        self.firmwaresBySHA = Dictionary(
            (catalogue?.firmwares ?? []).map { ($0.sha256.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        self.firmwaresByID = Dictionary(
            (catalogue?.firmwares ?? []).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let root = AppIdentity.supportRoot
        storageRoot = root
        cacheDirectory = root.appendingPathComponent("Packages", isDirectory: true)
        importsDirectory = root.appendingPathComponent("Imported", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: importsDirectory, withIntermediateDirectories: true)
        } catch {
            lastError = "Could not create the package library: \(error.localizedDescription)"
        }

        do {
            let manifest = try CatalogueLoader.loadSeed()
            seed = manifest
            for package in manifest.packages {
                seedByFirmwareID[package.firmwareID] = package
            }
        } catch {
            seed = SeedManifest(generated: "", packages: [])
            lastError = "The bundled package manifest could not be read: \(error.localizedDescription)"
        }

        loadImports()
        refreshCacheIndex()
    }

    // MARK: Stock

    var stock: StockFirmware? { catalogue?.stock }

    var stockURL: URL? {
        guard let stock else { return nil }
        return resourceURL(for: stock.file) ?? cachedURL(forSHA: stock.sha256)
    }

    // MARK: Lookup

    var allFirmwares: [Firmware] { catalogue?.firmwares ?? [] }

    func firmware(id: String) -> Firmware? { firmwaresByID[id] }
    func firmware(sha256: String) -> Firmware? { firmwaresBySHA[sha256.lowercased()] }
    func imported(id: String) -> ImportedPackage? { imports.first { $0.id == id } }
    func imported(sha256: String) -> ImportedPackage? { imports.first { $0.sha256 == sha256 } }

    func availability(for firmware: Firmware) -> Availability {
        if let url = url(for: firmware) {
            if isBundled(url: url) { return .bundled }
            if url.deletingLastPathComponent().standardizedFileURL == cacheDirectory.standardizedFileURL {
                if seedByFirmwareID[firmware.id] != nil { return .bundled }
                return .downloaded
            }
            return .imported
        }
        return .missing
    }

    func isLocal(_ firmware: Firmware) -> Bool { url(for: firmware) != nil }
    func isBundled(_ firmware: Firmware) -> Bool { availability(for: firmware) == .bundled }
    func isDownloaded(_ firmware: Firmware) -> Bool { availability(for: firmware) == .downloaded }

    func url(for firmware: Firmware) -> URL? {
        if let seedPackage = seedByFirmwareID[firmware.id],
           let bundled = resourceURL(for: seedPackage.file),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }
        if let cached = cachedURL(forSHA: firmware.sha256),
           FileManager.default.fileExists(atPath: cached.path) {
            return cached
        }
        if imported(sha256: firmware.sha256) != nil {
            let url = importedURL(forSHA: firmware.sha256)
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    func url(forImported package: ImportedPackage) -> URL? {
        let url = importedURL(forSHA: package.sha256)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var localFirmwares: [Firmware] {
        allFirmwares.filter { isLocal($0) }
    }

    var bundledFirmwares: [Firmware] {
        allFirmwares.filter { isBundled($0) }
    }

    var downloadedFirmwares: [Firmware] {
        allFirmwares.filter { isDownloaded($0) }
    }

    var importedFirmwares: [Firmware] {
        allFirmwares.filter { availability(for: $0) == .imported }
    }

    var localCount: Int { localFirmwares.count }

    var bundledBytes: Int { seed.packages.reduce(0) { $0 + $1.size } + (stock?.size ?? 0) }
    var cacheBytes: Int { directoryBytes(cacheDirectory) }
    var importsBytes: Int { directoryBytes(importsDirectory) }

    // MARK: Downloads

    func downloadState(for firmware: Firmware) -> DownloadState {
        downloadStates[firmware.id] ?? .idle
    }

    @discardableResult
    func download(_ firmware: Firmware) async throws -> URL {
        downloadStates[firmware.id] = .downloading
        do {
            guard let remote = try await PackageReleaseResolver.resolve(firmware) else {
                throw PackageStoreError.noMakerRelease(firmware.name, firmware.makerReleasePage)
            }
            return try await fetch(from: remote, firmware: firmware)
        } catch is CancellationError {
            downloadStates[firmware.id] = .idle
            throw CancellationError()
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            downloadStates[firmware.id] = .failed(message)
            throw error
        }
    }

    private func fetch(from remote: URL, firmware: Firmware) async throws -> URL {
        var request = URLRequest(url: remote)
        request.timeoutInterval = 90
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("FM-1 Companion/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        let (temporary, response) = try await URLSession.shared.download(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw PackageStoreError.httpStatus(http.statusCode, firmware.name)
        }
        let data = try Data(contentsOf: temporary)
        let package = try FirmwarePackage(data: data)
        try package.verify(expectedSHA256: firmware.sha256, expectedSize: firmware.size)

        let destination = cacheURL(forSHA: firmware.sha256)
        try data.write(to: destination, options: .atomic)
        refreshCacheIndex()
        downloadStates[firmware.id] = .idle
        revision += 1
        return destination
    }

    func clearDownloadFailure(for firmware: Firmware) {
        downloadStates[firmware.id] = nil
    }

    /// Removes every downloaded package, leaving the bundled seed and imports
    /// untouched. The catalogue and imports stay usable offline.
    func clearDownloads() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        for url in urls where url.pathExtension.lowercased() == "fwsc" {
            try? FileManager.default.removeItem(at: url)
        }
        refreshCacheIndex()
        revision += 1
    }

    func removeDownload(for firmware: Firmware) {
        guard !isBundled(firmware) else { return }
        let url = cacheURL(forSHA: firmware.sha256)
        try? FileManager.default.removeItem(at: url)
        refreshCacheIndex()
        revision += 1
    }

    // MARK: Import

    @discardableResult
    func importPackage(from source: URL) throws -> ImportResult {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: source, options: .mappedIfSafe)
        let package = try FirmwarePackage(data: data, url: source)
        let sha = package.sha256.lowercased()

        if let stock, stock.sha256.lowercased() == sha {
            try write(data, to: cacheURL(forSHA: sha))
            refreshCacheIndex()
            revision += 1
            return ImportResult(firmware: firmwaresBySHA[sha], stock: stock, imported: nil)
        }

        if let firmware = firmwaresBySHA[sha] {
            try write(data, to: cacheURL(forSHA: sha))
            refreshCacheIndex()
            revision += 1
            return ImportResult(firmware: firmware, stock: nil, imported: nil)
        }

        // Unlisted package: keep it, describe it by its own identity, and make
        // clear in the UI that it is not catalogue-verified.
        let destination = importedURL(forSHA: sha)
        try write(data, to: destination)
        var record = imports.first(where: { $0.sha256 == sha })
        if record == nil {
            record = ImportedPackage(
                sha256: sha,
                name: source.deletingPathExtension().lastPathComponent,
                product: package.product,
                size: package.size,
                importedAt: Date(),
                matchedFirmwareID: nil
            )
            imports.insert(record!, at: 0)
            saveImports()
        }
        revision += 1
        return ImportResult(firmware: nil, stock: nil, imported: record)
    }

    func removeImported(_ package: ImportedPackage) {
        lastError = nil
        let url = importedURL(forSHA: package.sha256)
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } catch {
                lastError = "Could not move \(package.name) to the Trash: \(error.localizedDescription)"
                return
            }
        }
        imports.removeAll { $0.id == package.id }
        saveImports()
        revision += 1
    }

    func revealStorageInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([cacheDirectory])
    }

    // MARK: Files

    private func resourceURL(for file: String) -> URL? {
        let ns = file as NSString
        let name = ns.deletingPathExtension
        let ext = ns.pathExtension
        return Bundle.main.url(forResource: name, withExtension: ext)
            ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Packages")
            ?? Bundle.main.url(forResource: file, withExtension: nil)
    }

    private func isBundled(url: URL) -> Bool {
        guard let resources = Bundle.main.resourceURL else { return false }
        return url.standardizedFileURL.path.hasPrefix(resources.standardizedFileURL.path + "/")
    }

    private func cacheURL(forSHA sha: String) -> URL {
        cacheDirectory.appendingPathComponent("\(sha.lowercased()).fwsc")
    }

    private func cachedURL(forSHA sha: String) -> URL? {
        let url = cacheURL(forSHA: sha)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func importedURL(forSHA sha: String) -> URL {
        importsDirectory.appendingPathComponent("\(sha.lowercased()).fwsc")
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Kept as a cheap directory touch so callers have one place to refresh
    /// after a file changes on disk.
    private func refreshCacheIndex() {
        _ = try? FileManager.default.contentsOfDirectory(atPath: cacheDirectory.path)
    }

    private func directoryBytes(_ directory: URL) -> Int {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []
        return urls.reduce(0) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + size
        }
    }

    private var importsFileURL: URL {
        storageRoot.appendingPathComponent("imports.json")
    }

    private func loadImports() {
        guard FileManager.default.fileExists(atPath: importsFileURL.path) else { return }
        do {
            let data = try Data(contentsOf: importsFileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            imports = try decoder.decode([ImportedPackage].self, from: data)
        } catch {
            imports = []
            lastError = "Imported packages could not be read from \(importsFileURL.path): \(error.localizedDescription)"
        }
    }

    private func saveImports() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(imports)
            try data.write(to: importsFileURL, options: .atomic)
        } catch {
            lastError = "Imported packages could not be saved: \(error.localizedDescription)"
        }
    }
}

enum PackageStoreError: LocalizedError {
    case noMakerRelease(String, URL?)
    case httpStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .noMakerRelease(let name, let page):
            if let page {
                return "\(name) has no resolvable GitHub maker release page. Open the maker's release page instead: \(page.absoluteString). The hub's package mirror is not used."
            }
            return "\(name) has no maker release link in the offline catalogue. The hub's package mirror is not used."
        case .httpStatus(let code, let name):
            return "Could not download \(name) from the maker: the server answered HTTP \(code)."
        }
    }

    var recoverySuggestion: String? {
        "Check your internet connection, then try again. The rest of the library stays usable offline."
    }
}
