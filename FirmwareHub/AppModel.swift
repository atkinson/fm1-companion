import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    // MARK: Navigation

    enum Section: String, CaseIterable, Identifiable {
        case library
        case offline
        case units
        case backups
        case device
        case guide
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .library: return "Library"
            case .offline: return "On this Mac"
            case .units: return "Units"
            case .backups: return "Backups"
            case .device: return "FM-1"
            case .guide: return "Safety & Rescue"
            case .about: return "About"
            }
        }

        var icon: String {
            switch self {
            case .library: return "square.grid.2x2"
            case .offline: return "internaldrive"
            case .units: return "person.2"
            case .backups: return "archivebox"
            case .device: return "cable.connector"
            case .guide: return "lifepreserver"
            case .about: return "info.circle"
            }
        }
    }

    enum Route: Hashable {
        case firmware(String)
        case stock
    }

    enum SortOrder: String, CaseIterable, Identifiable {
        case featured
        case newest
        case name
        case stars

        var id: String { rawValue }

        var title: String {
            switch self {
            case .featured: return "Most installed"
            case .newest: return "Newest release"
            case .name: return "Name"
            case .stars: return "Repository stars"
            }
        }
    }

    enum QuickFilter: String, CaseIterable, Identifiable {
        case offline
        case favorites
        case compatible
        case openSource
        case stable
        case newChip
        case recent
        case newReleases

        var id: String { rawValue }

        var title: String {
            switch self {
            case .offline: return "Offline ready"
            case .favorites: return "Favorites"
            case .compatible: return "Fits this FM-1"
            case .openSource: return "Open source"
            case .stable: return "Stable"
            case .newChip: return "Saves on newer FM-1s"
            case .recent: return "Recent"
            case .newReleases: return "New releases"
            }
        }

        var icon: String {
            switch self {
            case .offline: return "internaldrive"
            case .favorites: return "star.fill"
            case .compatible: return "checkmark.shield"
            case .openSource: return "chevron.left.forwardslash.chevron.right"
            case .stable: return "checkmark.seal"
            case .newChip: return "memorychip"
            case .recent: return "sparkles"
            case .newReleases: return "arrow.triangle.2.circlepath"
            }
        }

        var help: String? {
            switch self {
            case .favorites:
                return "Firmware you starred, plus everything from makers you watch."
            case .compatible:
                return "Uses the flash chip from the last full-flash read. On a newer 0xB36014 unit, firmware marked first-generation only is hidden. Take a full-flash backup to identify the chip."
            case .newChip:
                return "Firmware that saves on the newer 0xB36014 flash chip. Includes chip-agnostic firmware the hub has not tested on it."
            case .newReleases:
                return "Firmware added or updated by the last catalogue refresh."
            default:
                return nil
            }
        }
    }

    struct Toast: Identifiable {
        let id = UUID()
        var message: String
        var icon: String
        var actionTitle: String?
        var action: (() -> Void)?
    }

    enum CatalogueRefreshState: Equatable {
        case idle
        case refreshing
        case succeeded(String)
        case failed(String)
    }

    // MARK: Data

    private(set) var catalogue: Catalogue?
    private(set) var loadError: String?
    private(set) var packages: PackageStore
    let favorites: FavoritesStore
    let downloadQueue: OfflineDownloadQueue
    let midiSource: CoreMIDIDeviceSource
    let monitor: DeviceMonitor
    let backupBackend: MFlasherBackend
    let backupStore: FM1BackupStore
    let unitRegistry: UnitRegistry
    let manualCache: ManualCache
    let backupSession: BackupSession
    let restoreSession: RestoreSession

    // MARK: UI state

    var section: Section = .library {
        didSet { if section != oldValue { path.removeAll() } }
    }
    var path: [Route] = []
    var searchText = ""
    var selectedKind: FirmwareKind?
    var quickFilters: Set<QuickFilter> = []
    var sort: SortOrder = .featured
    var installTarget: InstallTarget?
    var backupSheetPresented = false
    var quickStartPresented = false
    var restoreTarget: FM1Backup?
    var selectedUnitID: String?
    var backupUnitFilter: String?
    var detectedFlashID: String?
    private(set) var catalogueRefreshState: CatalogueRefreshState = .idle
    private(set) var lastCatalogueRefreshAttempt: Date?
    private(set) var catalogueChanges: CatalogueChanges?
    var importerPresented = false
    var toast: Toast?
    var hasScannedAllPorts = false
    var sidebarVisible = true

    private var toastTask: Task<Void, Never>?
    private var didStart = false
    private var retryTask: Task<Void, Never>?
    private var retryDelaySeconds = DownloadRetryPolicy.initialRetryDelaySeconds
    private(set) var downloadIssues: [DownloadIssue] = []
    private static let downloadIssuesKey = "downloadIssues.v1"

    // MARK: Init

    init() {
        AppIdentity.migrateIfNeeded()
        let loadedCatalogue: Catalogue?
        do {
            let catalogue = try CatalogueLoader.loadPreferred()
            self.catalogue = catalogue
            self.loadError = nil
            loadedCatalogue = catalogue
        } catch {
            self.catalogue = nil
            self.loadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            loadedCatalogue = nil
        }
        self.packages = PackageStore(catalogue: loadedCatalogue)
        let favorites = FavoritesStore()
        let downloadQueue = OfflineDownloadQueue()
        let source = CoreMIDIDeviceSource()
        let monitor = DeviceMonitor(source: source)
        let store = FM1BackupStore()
        let backend = MFlasherBackend()
        let unitRegistry = UnitRegistry()
        let manualCache = ManualCache()
        self.midiSource = source
        self.monitor = monitor
        self.backupStore = store
        self.unitRegistry = unitRegistry
        self.manualCache = manualCache
        self.favorites = favorites
        self.downloadQueue = downloadQueue
        self.backupBackend = backend
        self.backupSession = BackupSession(backend: backend, store: store, monitor: monitor)
        self.restoreSession = RestoreSession(backend: backend, monitor: monitor, store: store)
        self.restoreSession.onRestore = { [weak self] backup in
            self?.recordRestore(backup)
        }
        self.detectedFlashID = UserDefaults.standard.string(forKey: "detectedFlashID")
            ?? store.backups.first?.flashID
        let savedUnit = UserDefaults.standard.string(forKey: "selectedUnitID")
        self.selectedUnitID = savedUnit ?? store.backups.first?.unitID
        self.lastCatalogueRefreshAttempt = UserDefaults.standard.object(forKey: "catalogueLastReadAttempt") as? Date
        self.catalogueChanges = CatalogueChanges.load()
        if self.catalogueChanges == nil,
           let loaded = self.catalogue,
           let bundled = try? CatalogueLoader.load(),
           loaded.snapshotDate != bundled.snapshotDate,
           UserDefaults.standard.string(forKey: "catalogueSeenSnapshot") != loaded.snapshotDate {
            let changes = CatalogueChanges.compare(old: bundled, new: loaded)
            if !changes.isEmpty {
                self.catalogueChanges = changes
                changes.save()
            }
        }
        if let data = UserDefaults.standard.data(forKey: Self.downloadIssuesKey),
           let saved = try? JSONDecoder().decode([DownloadIssue].self, from: data) {
            self.downloadIssues = saved.sorted { $0.attemptedAt > $1.attemptedAt }
        }
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        if let migrationError = AppIdentity.migrationError {
            showToast(migrationError, icon: "exclamationmark.triangle.fill")
        }
        monitor.start()
        if !downloadQueue.isEmpty {
            Task { await self.startDownloads(announce: false) }
        }
    }

    var detectedChipLabel: String? {
        guard let raw = detectedFlashID?.uppercased() else { return nil }
        if raw.contains("856014") { return "Original flash chip 0x856014" }
        if raw.contains("B36014") { return "Newer flash chip 0xB36014" }
        return "Flash chip \(detectedFlashID ?? "")"
    }

    func beginFullFlashBackup() {
        backupSession.reset()
        backupSheetPresented = true
    }

    func backupDidComplete(_ backup: FM1Backup) {
        detectedFlashID = backup.flashID
        UserDefaults.standard.set(backup.flashID, forKey: "detectedFlashID")
        backupStore.protectFiles(backup)
        backupStore.refresh()
    }

    func beginRestore(_ backup: FM1Backup) {
        restoreSession.reset()
        restoreTarget = backup
    }

    // MARK: Filtering & sorting

    var firmwares: [Firmware] { catalogue?.firmwares ?? [] }

    var filteredFirmwares: [Firmware] {
        guard let catalogue else { return [] }
        let _ = packages.revision
        var items = catalogue.firmwares

        if let selectedKind {
            items = items.filter { $0.kinds.contains(selectedKind.rawValue) }
        }

        let tokens = searchText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        if !tokens.isEmpty {
            items = items.filter { firmware in
                let haystack = firmware.searchHaystack
                return tokens.allSatisfy(haystack.contains)
            }
        }

        if quickFilters.contains(.offline) {
            items = items.filter { packages.isLocal($0) }
        }
        if quickFilters.contains(.favorites) {
            items = items.filter { favorites.isFavorite($0) }
        }
        if quickFilters.contains(.compatible) {
            items = items.filter { fitsDetectedUnit($0) }
        }
        if quickFilters.contains(.openSource) {
            items = items.filter(\.openSource)
        }
        if quickFilters.contains(.stable) {
            items = items.filter { !$0.beta }
        }
        if quickFilters.contains(.newChip) {
            items = items.filter(\.supportsNewChip)
        }
        if quickFilters.contains(.recent) {
            let reference = catalogue.snapshotDateValue
            items = items.filter { $0.isRecent(reference: reference) }
        }
        if quickFilters.contains(.newReleases) {
            let ids = catalogueChanges?.allIDs ?? []
            items = items.filter { ids.contains($0.id) }
        }

        switch sort {
        case .featured:
            items.sort {
                if $0.installs != $1.installs { return $0.installs > $1.installs }
                return $0.order < $1.order
            }
        case .newest:
            items.sort {
                let left = $0.releaseDate ?? .distantPast
                let right = $1.releaseDate ?? .distantPast
                if left != right { return left > right }
                return $0.order < $1.order
            }
        case .name:
            items.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .stars:
            items.sort {
                if $0.stars != $1.stars { return $0.stars > $1.stars }
                return $0.installs > $1.installs
            }
        }
        return items
    }

    var kindCounts: [FirmwareKind: Int] {
        guard let catalogue else { return [:] }
        var counts: [FirmwareKind: Int] = [:]
        for firmware in catalogue.firmwares {
            for kind in firmware.kinds {
                if let value = FirmwareKind(rawValue: kind) {
                    counts[value, default: 0] += 1
                }
            }
        }
        return counts
    }

    var libraryCount: Int { catalogue?.firmwares.count ?? 0 }

    var offlineCount: Int { packages.localCount }

    /// A verified full-flash backup only protects the unit it came from. When
    /// no unit has been chosen explicitly, accept it only if exactly one
    /// verified unit exists; with several, make the user choose.
    var hasFullFlashBackupForSelectedUnit: Bool {
        if let selectedUnitID {
            return backupStore.hasVerifiedFullFlashBackup(for: selectedUnitID)
        }
        let units = Set(backupStore.verifiedFullFlashBackups.compactMap {
            RestoreGuard.normalizeUnitID($0.unitID)
        })
        return units.count == 1
    }

    var units: [UnitProfile] {
        UnitProfile.group(
            backups: backupStore.backups,
            labels: unitRegistry.labels,
            events: unitRegistry.events,
            verifiedIDs: backupStore.verified
        )
    }

    var unitCount: Int { units.count }

    var selectedUnit: UnitProfile? {
        if let selectedUnitID, let unit = units.first(where: { $0.unitID == selectedUnitID }) {
            return unit
        }
        return units.first
    }

    var filteredBackups: [FM1Backup] {
        guard let backupUnitFilter else { return backupStore.backups }
        return backupStore.backups.filter { $0.unitID == backupUnitFilter }
    }

    var snapshotLabel: String {
        guard let catalogue, let date = catalogue.snapshotDateValue else { return "Catalogue snapshot" }
        return "Catalogue snapshot \(Formatters.day(date))"
    }

    var snapshotDateText: String {
        guard let date = catalogue?.snapshotDateValue else { return "—" }
        return Formatters.day(date)
    }

    var catalogueAttribution: String {
        catalogue?.source.attribution ?? "Firmware list: The Firmware Hub"
    }

    var catalogueURL: URL? {
        URL(string: catalogue?.source.url ?? "https://thefirmwarehub.com/")
    }

    var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return version
    }

    var quickStartText: String {
        guard let url = Bundle.main.url(forResource: "QUICKSTART", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "The bundled Quick Start document is missing from this build."
        }
        return text
    }

    func showQuickStart() {
        quickStartPresented = true
    }

    func stockFirmware() -> StockFirmware? { catalogue?.stock }

    func firmware(id: String) -> Firmware? {
        catalogue?.firmwares.first { $0.id == id }
    }

    // MARK: Actions

    func navigate(to section: Section) {
        path.removeAll()
        self.section = section
    }

    func open(_ firmware: Firmware) {
        path.append(.firmware(firmware.id))
    }

    func openStock() {
        path.append(.stock)
    }

    func selectUnit(_ unitID: String) {
        guard units.contains(where: { $0.unitID == unitID }) else { return }
        selectedUnitID = unitID
        UserDefaults.standard.set(unitID, forKey: "selectedUnitID")
    }

    func renameUnit(_ unitID: String, to label: String) {
        unitRegistry.setLabel(label, for: unitID)
    }

    func showBackups(for unitID: String) {
        backupUnitFilter = unitID
        navigate(to: .backups)
    }

    func clearBackupUnitFilter() {
        backupUnitFilter = nil
    }

    func recordInstall(target: InstallTarget, result: FM1InstallResult) {
        guard let unit = selectedUnit, unit.isKnown else { return }
        unitRegistry.record(UnitEvent(
            unitID: unit.unitID,
            kind: .install,
            title: "Installed \(target.title) \(target.version)".trimmingCharacters(in: .whitespaces),
            detail: "\(target.product) · update identity \(result.identity)",
            digest: target.sha256
        ))
    }

    func recordRestore(_ backup: FM1Backup) {
        let unitID = backup.unitID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !unitID.isEmpty, unitID != "—" else { return }
        unitRegistry.record(UnitEvent(
            unitID: unitID,
            kind: .restore,
            title: "Restored \(backup.firmware)",
            detail: "Verified full-flash restore of \(backup.sizeText).",
            digest: backup.sha256
        ))
    }

    func install(_ firmware: Firmware) {
        installTarget = .firmware(firmware)
    }

    func installStock() {
        guard let stock = catalogue?.stock else { return }
        installTarget = .stock(stock)
    }

    func install(imported: PackageStore.ImportedPackage) {
        installTarget = .imported(imported)
    }

    func scanNow(probeAll: Bool = false) {
        if probeAll { hasScannedAllPorts = true }
        Task { await monitor.refresh(probeAll: probeAll) }
    }

    func showDevice() {
        section = .device
    }

    func importFile() {
        importerPresented = true
    }

    func inspectPackage(at url: URL) throws -> PackageInspection {
        let package = try FirmwarePackage.load(contentsOf: url)
        let matchedFirmware = packages.firmware(sha256: package.sha256)
        let matchedStock: StockFirmware? = {
            guard let stock = packages.stock,
                  stock.sha256.caseInsensitiveCompare(package.sha256) == .orderedSame else { return nil }
            return stock
        }()
        return PackageInspection(
            url: url,
            package: package,
            firmware: matchedFirmware,
            stock: matchedStock,
            imported: packages.imported(sha256: package.sha256),
            detectedFlashID: detectedFlashID
        )
    }

    func handleImport(_ url: URL) async {
        do {
            let result = try packages.importPackage(from: url)
            if let firmware = result.firmware {
                showToast("\(firmware.name) matches the catalogue — ready to install.", icon: "checkmark.seal.fill")
                section = .offline
            } else if let stock = result.stock {
                showToast("Official \(stock.version) verified — the way back is ready.", icon: "arrow.uturn.backward.circle.fill")
                section = .offline
            } else if let imported = result.imported {
                showToast("Imported \(imported.name). It is not catalogue-verified.", icon: "exclamationmark.triangle.fill")
                section = .offline
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            showToast(message, icon: "xmark.octagon.fill")
        }
    }

    func clearDownload(_ firmware: Firmware) {
        packages.removeDownload(for: firmware)
        showToast("Removed the downloaded copy of \(firmware.name).", icon: "trash")
    }

    func showToast(
        _ message: String,
        icon: String = "checkmark.circle.fill",
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        toastTask?.cancel()
        toast = Toast(message: message, icon: icon, actionTitle: actionTitle, action: action)
        let nanoseconds: UInt64 = action == nil ? 4_000_000_000 : 8_000_000_000
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard let self, !Task.isCancelled else { return }
            self.toast = nil
        }
    }

    var suggestedFirmwares: [FirmwareSuggestion] {
        FirmwareSuggestions.make(
            firmwares: filteredFirmwares,
            favoriteIDs: favorites.firmwareIDs,
            favoriteAuthors: favorites.authors,
            localIDs: Set(packages.localFirmwares.map(\.id)),
            detectedFlashID: detectedFlashID,
            referenceDate: catalogue?.snapshotDateValue
        )
    }

    var pendingDownloadFirmwares: [Firmware] {
        downloadQueue.ids.compactMap { firmware(id: $0) }
    }

    var pendingDownloadBytes: Int {
        pendingDownloadFirmwares.reduce(0) { $0 + $1.size }
    }

    var offlineFavoriteCandidates: [Firmware] {
        firmwares.filter { favorites.isFavorite($0) && !packages.isLocal($0) }
    }

    var offlineFilteredCandidates: [Firmware] {
        filteredFirmwares.filter { !packages.isLocal($0) }
    }

    var changedFirmwares: [Firmware] {
        let ids = catalogueChanges?.allIDs ?? []
        return firmwares.filter { ids.contains($0.id) }
    }

    func hasPendingDownload(_ firmware: Firmware) -> Bool {
        downloadQueue.ids.contains(firmware.id)
    }

    func downloadStatus(for firmware: Firmware) -> FirmwareDownloadStatus {
        switch packages.availability(for: firmware) {
        case .bundled: return .bundled
        case .downloaded: return .downloaded
        case .imported: return .imported
        case .missing:
            if let issue = downloadIssue(for: firmware) {
                return .failed(issue.message)
            }
            if case .failed(let message) = packages.downloadState(for: firmware) {
                return .failed(message)
            }
            if case .downloading = packages.downloadState(for: firmware) {
                return .downloading
            }
            if downloadQueue.activeID == firmware.id, downloadQueue.isRunning {
                return .downloading
            }
            if hasPendingDownload(firmware) {
                return .pending
            }
            return .notDownloaded
        }
    }

    private func addDownloads(_ firmwares: [Firmware]) -> Int {
        let ids = firmwares.filter { !packages.isLocal($0) }.map(\.id)
        let added = downloadQueue.enqueue(ids)
        if added > 0 {
            showToast("Downloading \(added) package\(added == 1 ? "" : "s"). They will be ready offline when finished.", icon: "arrow.down.circle")
        }
        return added
    }

    func downloadFirmware(_ firmware: Firmware) {
        clearDownloadFailure(for: firmware.id)
        guard addDownloads([firmware]) > 0 else { return }
        Task { await startDownloads() }
    }

    func downloadFavorites() {
        guard addDownloads(offlineFavoriteCandidates) > 0 else { return }
        Task { await startDownloads() }
    }

    func downloadFilteredResults() {
        guard addDownloads(offlineFilteredCandidates) > 0 else { return }
        Task { await startDownloads() }
    }

    func startDownloads(announce: Bool = true) async {
        retryTask?.cancel()
        retryTask = nil
        guard !downloadQueue.isRunning else { return }
        guard let catalogue else { return }
        guard !downloadQueue.isEmpty else {
            retryDelaySeconds = DownloadRetryPolicy.initialRetryDelaySeconds
            if announce {
                showToast("There are no pending downloads.", icon: "checkmark.circle")
            }
            return
        }
        if announce {
            retryDelaySeconds = DownloadRetryPolicy.initialRetryDelaySeconds
        }

        downloadQueue.isRunning = true
        downloadQueue.clearError()
        var completed = 0
        var failed = 0
        let passIDs = downloadQueue.ids

        for id in passIDs {
            guard downloadQueue.ids.contains(id) else { continue }
            guard let firmware = catalogue.firmwares.first(where: { $0.id == id }) else {
                downloadQueue.remove(id)
                continue
            }
            if packages.isLocal(firmware) {
                clearDownloadIssue(id)
                downloadQueue.complete(id)
                continue
            }

            clearDownloadIssue(id)
            guard firmware.hasResolvableMakerRelease else {
                let message = PackageStoreError
                    .noMakerRelease(firmware.name, firmware.makerReleasePage)
                    .errorDescription ?? "No maker release is available for \(firmware.name)."
                recordDownloadIssue(for: firmware, message: message)
                downloadQueue.note(message)
                downloadQueue.remove(id)
                failed += 1
                continue
            }

            downloadQueue.markActive(id)
            do {
                _ = try await downloadWithImmediateRetry(firmware)
                clearDownloadIssue(id)
                downloadQueue.complete(id)
                completed += 1
            } catch is CancellationError {
                downloadQueue.fail("Download cancelled.")
                break
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                recordDownloadIssue(for: firmware, message: message)
                downloadQueue.fail(message)
                failed += 1
                if DownloadRetryPolicy.shouldRetry(error) {
                    // Keep it pending, but let every other item go first.
                    downloadQueue.moveToEnd(id)
                } else {
                    // Nothing automatic can fix this one. Keep the failure
                    // visible on its row instead of pretending it is pending.
                    downloadQueue.remove(id)
                }
            }
        }

        downloadQueue.isRunning = false
        if downloadQueue.isEmpty {
            retryDelaySeconds = DownloadRetryPolicy.initialRetryDelaySeconds
            if failed > 0 {
                showToast(
                    "Downloads finished. \(completed) downloaded; \(failed) couldn't be fetched.",
                    icon: "exclamationmark.triangle.fill",
                    actionTitle: "Review"
                ) { [weak self] in
                    guard let self else { return }
                    self.toast = nil
                    self.navigate(to: .offline)
                }
            } else if announce {
                showToast("Downloads complete. \(completed) package\(completed == 1 ? "" : "s") added to this Mac.", icon: "checkmark.seal.fill")
            }
        } else {
            scheduleDownloadRetry()
            if announce {
                showToast("Downloads continuing. \(failed) need another attempt; retrying automatically.", icon: "arrow.clockwise")
            }
        }
    }

    private func downloadWithImmediateRetry(_ firmware: Firmware) async throws {
        var attempt = 1
        while true {
            do {
                _ = try await packages.download(firmware)
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard attempt < DownloadRetryPolicy.immediateAttempts,
                      DownloadRetryPolicy.shouldRetry(error) else {
                    throw error
                }
                attempt += 1
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    throw CancellationError()
                }
            }
        }
    }

    private func scheduleDownloadRetry() {
        retryTask?.cancel()
        let delay = retryDelaySeconds
        retryDelaySeconds = min(
            retryDelaySeconds * 2,
            DownloadRetryPolicy.maximumRetryDelaySeconds
        )
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            // This task is the retry timer. Clear the reference before starting
            // the pass so startDownloads cannot cancel its own caller.
            self.retryTask = nil
            await self.startDownloads(announce: false)
        }
    }

    func clearPendingDownloads() {
        retryTask?.cancel()
        retryTask = nil
        retryDelaySeconds = DownloadRetryPolicy.initialRetryDelaySeconds
        downloadQueue.clear()
    }

    func retryDownload(_ firmware: Firmware) {
        clearDownloadIssue(firmware.id)
        packages.clearDownloadFailure(for: firmware)
        _ = addDownloads([firmware])
        Task { await startDownloads() }
    }

    func downloadIssue(for firmware: Firmware) -> DownloadIssue? {
        downloadIssues.first { $0.firmwareID == firmware.id }
    }

    private func recordDownloadIssue(for firmware: Firmware, message: String) {
        let issue = DownloadIssue(
            firmwareID: firmware.id,
            name: firmware.name,
            version: firmware.displayVersion,
            message: message,
            releasePage: firmware.makerReleasePage?.absoluteString ?? firmware.releaseURL,
            attemptedAt: Date()
        )
        if let index = downloadIssues.firstIndex(where: { $0.firmwareID == firmware.id }) {
            downloadIssues[index] = issue
        } else {
            downloadIssues.append(issue)
        }
        downloadIssues.sort { $0.attemptedAt > $1.attemptedAt }
        saveDownloadIssues()
    }

    func clearDownloadIssue(_ firmwareID: String) {
        guard downloadIssues.contains(where: { $0.firmwareID == firmwareID }) else { return }
        downloadIssues.removeAll { $0.firmwareID == firmwareID }
        saveDownloadIssues()
    }

    func dismissDownloadIssue(_ issue: DownloadIssue) {
        clearDownloadIssue(issue.firmwareID)
        clearDownloadFailure(for: issue.firmwareID)
    }

    func dismissAllDownloadIssues() {
        let ids = downloadIssues.map(\.firmwareID)
        guard !ids.isEmpty else { return }
        downloadIssues.removeAll()
        saveDownloadIssues()
        for id in ids {
            clearDownloadFailure(for: id)
        }
    }

    private func clearDownloadFailure(for firmwareID: String) {
        if let firmware = firmware(id: firmwareID) {
            packages.clearDownloadFailure(for: firmware)
        }
    }

    func retryDownloadIssue(_ issue: DownloadIssue) {
        guard let firmware = firmware(id: issue.firmwareID) else {
            clearDownloadIssue(issue.firmwareID)
            return
        }
        clearDownloadIssue(issue.firmwareID)
        packages.clearDownloadFailure(for: firmware)
        _ = addDownloads([firmware])
        Task { await startDownloads() }
    }

    func retryAllDownloadIssues() {
        let items = downloadIssues.compactMap { firmware(id: $0.firmwareID) }
        for item in items {
            packages.clearDownloadFailure(for: item)
        }
        downloadIssues.removeAll()
        saveDownloadIssues()
        guard !items.isEmpty else { return }
        _ = addDownloads(items)
        Task { await startDownloads() }
    }

    private func saveDownloadIssues() {
        guard let data = try? JSONEncoder().encode(downloadIssues) else { return }
        UserDefaults.standard.set(data, forKey: Self.downloadIssuesKey)
    }

    func showCatalogueChanges() {
        quickFilters.insert(.newReleases)
        section = .library
    }

    func dismissCatalogueChanges() {
        quickFilters.remove(.newReleases)
        if let snapshot = catalogue?.snapshotDate {
            UserDefaults.standard.set(snapshot, forKey: "catalogueSeenSnapshot")
        }
        catalogueChanges = nil
        CatalogueChanges.clear()
    }

    func downloadCatalogueUpdates() {
        guard addDownloads(changedFirmwares) > 0 else { return }
        Task { await startDownloads() }
    }

    var canRefreshCatalogue: Bool {
        guard !downloadQueue.isRunning else { return false }
        guard let lastCatalogueRefreshAttempt else { return true }
        return Date().timeIntervalSince(lastCatalogueRefreshAttempt) >= 24 * 60 * 60
    }

    var catalogueRefreshHelp: String {
        if downloadQueue.isRunning { return "Finish the pending downloads before refreshing the catalogue." }
        if catalogueRefreshState == .refreshing { return "Reading the catalogue from The Firmware Hub…" }
        if !canRefreshCatalogue, let lastCatalogueRefreshAttempt {
            return "The hub asks for at most one catalogue read a day. Last read \(lastCatalogueRefreshAttempt.formatted(date: .abbreviated, time: .shortened))."
        }
        return "Fetch catalog.json once. The hub asks for at most one read a day and an identifying User-Agent."
    }

    func refreshCatalogue() async {
        guard !downloadQueue.isRunning else {
            showToast("Finish the pending downloads before refreshing the catalogue.", icon: "arrow.down.circle")
            return
        }
        guard canRefreshCatalogue, catalogueRefreshState != .refreshing else { return }
        guard let source = catalogue?.source else { return }
        catalogueRefreshState = .refreshing
        do {
            let result = try await CatalogueRefreshService.fetch(
                source: source,
                appVersion: appVersion
            )
            // Build and validate the new store before replacing the cache, so a
            // malformed refresh cannot poison the next launch.
            let refreshedPackages = PackageStore(catalogue: result.catalogue)
            try FileManager.default.createDirectory(
                at: CatalogueLoader.cacheURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try result.normalizedJSON.write(to: CatalogueLoader.cacheURL, options: .atomic)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: CatalogueLoader.cacheURL.path
            )
            if let previous = catalogue {
                let changes = CatalogueChanges.compare(old: previous, new: result.catalogue)
                catalogueChanges = changes.isEmpty ? nil : changes
                if changes.isEmpty {
                    CatalogueChanges.clear()
                } else {
                    changes.save()
                }
            }
            catalogue = result.catalogue
            packages = refreshedPackages
            loadError = nil
            lastCatalogueRefreshAttempt = Date()
            UserDefaults.standard.set(lastCatalogueRefreshAttempt, forKey: "catalogueLastReadAttempt")
            catalogueRefreshState = .succeeded(result.catalogue.snapshotDate)
            if let changes = catalogueChanges {
                showToast("Catalogue refreshed: \(changes.newIDs.count) new, \(changes.updatedIDs.count) updated.", icon: "arrow.clockwise")
            } else {
                showToast("Catalogue refreshed from The Firmware Hub.", icon: "arrow.clockwise")
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            catalogueRefreshState = .failed(message)
            showToast("Catalogue refresh failed: \(message)", icon: "exclamationmark.triangle.fill")
        }
    }

    /// Looks for a unit already in ROM download mode and asks M-Flasher to
    /// restart it. This writes no flash bytes; it only leaves download mode.
    func restartDownloadMode() {
        Task {
            do {
                let units = try await backupBackend.find()
                guard let usb = units.first(where: \.isUSBDownloadMode) else {
                    showToast("No FM-1 is in ROM download mode. Connect the unit and try again.", icon: "cable.connector")
                    return
                }
                _ = try await backupBackend.restart(devicePath: usb.path)
                showToast("FM-1 restart sent. It should return to its firmware without a flash write.", icon: "power")
                await monitor.refresh()
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                showToast(message, icon: "xmark.octagon.fill")
            }
        }
    }

    var diagnosticReport: String {
        var lines: [String] = [
            "\(AppIdentity.displayName) diagnostic report",
            "Generated: \(Date().formatted(date: .abbreviated, time: .standard))",
            "App: \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown")",
            "Catalogue snapshot: \(catalogue?.snapshotDate ?? "not loaded")",
            "",
        ]
        if let device = monitor.connectedDevice {
            lines.append("Connected FM-1: \(device.port.name)")
            lines.append("MIDI identity: \(device.identity.text)")
        } else {
            lines.append("Connected FM-1: none over MIDI")
        }
        lines.append("Detected flash chip: \(detectedChipLabel ?? "not detected")")
        lines.append("Full-flash backups: \(backupStore.verified.count) verified of \(backupStore.backups.count)")
        if let last = backupStore.backups.first {
            lines.append("")
            lines.append("Last full-flash read: \(last.savedText)")
            lines.append("Model: \(last.model)")
            lines.append("Bootloader: \(last.bootloader)")
            lines.append("Firmware then: \(last.firmware)")
            lines.append("App status: \(last.appStatus)")
            lines.append("Flash chip: \(last.flashID)")
            lines.append("Unit ID: \(last.unitID)")
            lines.append("Loader: \(last.loader)")
            lines.append("Image SHA-256: \(last.sha256)")
        } else {
            lines.append("")
            lines.append("No full-flash backup has been taken yet.")
        }
        lines.append("")
        lines.append("Helper: bundled M-Flasher (MIT). No chip key or presets are included in this report.")
        return lines.joined(separator: "\n")
    }

    var favoriteCount: Int {
        catalogue?.firmwares.filter { favorites.isFavorite($0) }.count ?? 0
    }

    func isFavorite(_ firmware: Firmware) -> Bool {
        favorites.isFavorite(firmware)
    }

    func toggleFavorite(_ firmware: Firmware) {
        favorites.toggle(firmware)
    }

    func isFavoriteAuthor(_ author: String) -> Bool {
        favorites.isFavoriteAuthor(author)
    }

    func toggleFavoriteAuthor(_ author: String) {
        favorites.toggleAuthor(author)
    }

    func isRecent(_ firmware: Firmware) -> Bool {
        firmware.isRecent(reference: catalogue?.snapshotDateValue)
    }

    /// True unless the last full-flash read identified a newer chip and this
    /// firmware is explicitly first-generation-only.
    func fitsDetectedUnit(_ firmware: Firmware) -> Bool {
        guard let chip = detectedFlashID?.uppercased(), chip.contains("B36014") else {
            return true
        }
        return !firmware.hasChipCaveat
    }

    func toggleQuickFilter(_ filter: QuickFilter) {
        if quickFilters.contains(filter) {
            quickFilters.remove(filter)
        } else {
            quickFilters.insert(filter)
        }
    }

    func clearFilters() {
        selectedKind = nil
        quickFilters.removeAll()
        searchText = ""
    }

    var hasActiveFilters: Bool {
        selectedKind != nil || !quickFilters.isEmpty || !searchText.isEmpty
    }
}
