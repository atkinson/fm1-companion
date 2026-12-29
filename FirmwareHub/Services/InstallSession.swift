import Foundation
import Observation

// MARK: - Target

enum InstallTarget: Identifiable, Hashable {
    case firmware(Firmware)
    case stock(StockFirmware)
    case imported(PackageStore.ImportedPackage)

    var id: String {
        switch self {
        case .firmware(let firmware): return "firmware:\(firmware.id)"
        case .stock: return "stock"
        case .imported(let package): return "imported:\(package.id)"
        }
    }

    var firmware: Firmware? {
        if case .firmware(let firmware) = self { return firmware }
        return nil
    }

    var title: String {
        switch self {
        case .firmware(let firmware): return firmware.name
        case .stock: return "Official FM-1 V15"
        case .imported(let package): return package.name
        }
    }

    var subtitle: String {
        switch self {
        case .firmware(let firmware): return firmware.author
        case .stock: return "M-VAVE"
        case .imported: return "Imported package"
        }
    }

    var version: String {
        switch self {
        case .firmware(let firmware): return firmware.displayVersion
        case .stock(let stock): return stock.version
        case .imported: return ""
        }
    }

    var product: String {
        switch self {
        case .firmware(let firmware): return firmware.product
        case .stock(let stock): return stock.product
        case .imported(let package): return package.product
        }
    }

    var sha256: String {
        switch self {
        case .firmware(let firmware): return firmware.sha256
        case .stock(let stock): return stock.sha256
        case .imported(let package): return package.sha256
        }
    }

    var size: Int {
        switch self {
        case .firmware(let firmware): return firmware.size
        case .stock(let stock): return stock.size
        case .imported(let package): return package.size
        }
    }

    var colorHex: String {
        switch self {
        case .firmware(let firmware): return firmware.color
        case .stock: return "#F5A300"
        case .imported: return ""
        }
    }

    var kindLabel: String {
        switch self {
        case .firmware(let firmware): return firmware.kindValue.label
        case .stock: return "Official"
        case .imported: return "Unlisted"
        }
    }

    var sourceURL: String {
        switch self {
        case .firmware(let firmware): return firmware.sourceURL
        case .stock(let stock): return stock.sourceURL
        case .imported: return ""
        }
    }

    var makerInstallerURL: String? {
        guard case .firmware(let firmware) = self, !firmware.installerURL.isEmpty else { return nil }
        return firmware.installerURL
    }

    var policy: InstallPolicy {
        if case .firmware(let firmware) = self { return firmware.policy }
        return .standard
    }

    var notice: String {
        switch self {
        case .firmware(let firmware): return firmware.notice
        case .stock(let stock): return stock.note
        case .imported: return "This package is not in the offline catalogue. Its identity was read from the file; its contents cannot be corroborated here."
        }
    }

    var installNote: String {
        if case .firmware(let firmware) = self { return firmware.installNote }
        return ""
    }

    var isStock: Bool {
        if case .stock = self { return true }
        return false
    }

    var isVerified: Bool {
        if case .imported = self { return false }
        return true
    }

    var requiresExtraConfirmation: Bool {
        !isVerified || policy == .maker
    }

    var extras: String {
        switch self {
        case .firmware(let firmware):
            var bits: [String] = []
            if firmware.beta { bits.append("beta") }
            if firmware.hasChipCaveat { bits.append("first FM-1s only") }
            else if firmware.hasChipUncertainty { bits.append("newer chip untested") }
            if !firmware.openSource { bits.append("closed source") }
            return bits.joined(separator: " · ")
        case .stock:
            return "bundled rollback image"
        case .imported:
            return "unlisted"
        }
    }
}

// MARK: - Session

/// Everything the install sheet needs, and the only place that talks to the
/// updater. The session keeps the UI state in one place so the sheet stays a
/// straightforward rendering of it.
@MainActor
@Observable
final class InstallSession {
    enum State: Equatable {
        case preparing
        case needsDownload
        case ready
        case installing
        case success
        case failed
    }

    struct LogLine: Identifiable, Hashable {
        let id = UUID()
        let time: Date
        let text: String
    }

    let target: InstallTarget
    let packages: PackageStore
    let monitor: DeviceMonitor
    let source: CoreMIDIDeviceSource

    private(set) var state: State = .preparing
    private(set) var package: FirmwarePackage?
    private(set) var packageURL: URL?
    private(set) var phase: FM1InstallPhase = .locating
    private(set) var progress: Double?
    private(set) var servedReads = 0
    private(set) var totalBytes = 0
    private(set) var detail = ""
    private(set) var logs: [LogLine] = []
    private(set) var errorTitle: String?
    private(set) var errorMessage: String?
    private(set) var errorRecovery: String?
    private(set) var isResumable = false
    private(set) var result: FM1InstallResult?
    private(set) var deviceAtStart: FM1DiscoveredDevice?
    private(set) var elapsed: TimeInterval = 0
    private(set) var downloadBusy = false
    private(set) var downloadError: String?
    var acknowledgedRisk = false
    var confirmedExperimental = false
    var confirmedOriginalChip = false
    var confirmedNoFullBackup = false
    let hasFullBackup: Bool
    @ObservationIgnored var onSuccess: ((FM1InstallResult) -> Void)?

    private var installTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var startedAt: Date?

    init(
        target: InstallTarget,
        packages: PackageStore,
        monitor: DeviceMonitor,
        source: CoreMIDIDeviceSource,
        hasFullBackup: Bool = true,
        onSuccess: ((FM1InstallResult) -> Void)? = nil
    ) {
        self.target = target
        self.packages = packages
        self.monitor = monitor
        self.source = source
        self.hasFullBackup = hasFullBackup
        self.onSuccess = onSuccess
    }

    var isInstalling: Bool { state == .installing }

    var canInstall: Bool {
        guard state == .ready || state == .failed else { return false }
        guard package != nil, acknowledgedRisk, deviceCompatible, !deviceIsAmbiguous else { return false }
        if !hasFullBackup && !target.isStock && !confirmedNoFullBackup { return false }
        if target.requiresExtraConfirmation && !confirmedExperimental { return false }
        if needsOriginalChipConfirmation && !confirmedOriginalChip { return false }
        return true
    }

    /// The package needs the first-generation flash chip. The app cannot read
    /// the chip over the update handshake, so this is an explicit user assertion.
    var chipWarningTarget: Firmware? {
        if case .firmware(let firmware) = target, firmware.hasChipCaveat {
            return firmware
        }
        return nil
    }

    var needsOriginalChipConfirmation: Bool { chipWarningTarget != nil }

    var needsNoBackupConfirmation: Bool { !hasFullBackup && !target.isStock }

    var chipUncertaintyTarget: Firmware? {
        if case .firmware(let firmware) = target, firmware.hasChipUncertainty {
            return firmware
        }
        return nil
    }

    var needsExperimentalConfirmation: Bool {
        target.requiresExtraConfirmation
    }

    var experimentalActionTitle: String {
        target.isVerified
            ? "Write the mirrored package anyway"
            : "Install this unlisted package anyway"
    }

    var experimentalLabel: String {
        if !target.isVerified {
            return "I understand this package is not in the catalogue and cannot be verified against a published digest."
        }
        return "I understand the hub recommends the maker's own installer for this firmware, and want to write the mirrored package anyway."
    }

    /// False when the connected instrument reports a different hardware model.
    /// The installer would refuse it; disabling the button says so earlier.
    var deviceIsAmbiguous: Bool {
        monitor.devices.count > 1
    }

    var deviceCompatible: Bool {
        if let update = monitor.updateLoaderDevice,
           !update.identity.matchesHardware(ofProduct: target.product) {
            return false
        }
        if let connected = monitor.connectedDevice,
           !connected.identity.matchesHardware(ofProduct: target.product) {
            return false
        }
        return true
    }

    var primaryButtonTitle: String {
        if state == .needsDownload { return "Download package" }
        if state == .installing { return "Installing…" }
        if state == .success { return "Done" }
        if state == .failed { return isResumable ? "Resume install" : "Try again" }
        if monitor.updateLoaderDevice != nil { return "Resume install" }
        return "Install on FM-1"
    }

    var deviceLine: String {
        if deviceIsAmbiguous {
            return "Multiple FM-1 units detected — disconnect all but one."
        }
        if let update = monitor.updateLoaderDevice {
            return "\(update.identity.text) · update mode"
        }
        if let connected = monitor.connectedDevice {
            return "\(connected.identity.text) · port \(connected.port.name)"
        }
        return monitor.isScanning ? "Looking for an FM-1…" : "No FM-1 detected"
    }

    // MARK: Prepare

    func prepare() async {
        guard state != .installing else { return }
        state = .preparing
        errorTitle = nil
        errorMessage = nil
        errorRecovery = nil
        isResumable = false
        downloadError = nil

        let url: URL?
        switch target {
        case .firmware(let firmware):
            url = packages.url(for: firmware)
        case .stock:
            url = packages.stockURL
        case .imported(let imported):
            url = packages.url(forImported: imported)
        }

        guard let url else {
            package = nil
            packageURL = nil
            state = switchTargetIsDownloadable() ? .needsDownload : .failed
            if state == .failed {
                fail(with: "The package is missing.",
                     recovery: target.isStock
                        ? "The bundled rollback image is missing from the app. Rebuild the app from the project."
                        : "Import the .fwsc file again, or download it from the catalogue.")
            }
            return
        }

        packageURL = url
        do {
            let loaded = try FirmwarePackage.load(contentsOf: url)
            try loaded.verify(expectedSHA256: target.sha256, expectedSize: target.size)
            guard loaded.product.caseInsensitiveCompare(target.product) == .orderedSame else {
                throw FM1InstallError.invalidPackage("the package is \(loaded.product), the catalogue says \(target.product)")
            }
            package = loaded
            totalBytes = loaded.image.count
            state = .ready
            detail = "Package verified against SHA-256."
            appendLog("Verified \(loaded.product), \(loaded.sizeText), SHA-256 \(String(loaded.sha256.prefix(12)))…")
        } catch {
            package = nil
            state = .failed
            fail(with: friendly(error), recovery: (error as? LocalizedError)?.recoverySuggestion)
        }

        if monitor.lastScan == nil, !monitor.isPaused {
            await monitor.refresh()
        }
    }

    private func switchTargetIsDownloadable() -> Bool {
        if case .firmware = target { return true }
        return false
    }

    // MARK: Download

    func download() async {
        guard case .firmware(let firmware) = target else { return }
        downloadBusy = true
        downloadError = nil
        defer { downloadBusy = false }
        do {
            _ = try await packages.download(firmware)
            await prepare()
        } catch {
            downloadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            state = .needsDownload
        }
    }

    // MARK: Install

    func start() {
        guard canInstall, let package else { return }
        guard state != .installing else { return }

        state = .installing
        phase = .locating
        progress = nil
        servedReads = 0
        detail = "Starting."
        logs.removeAll(keepingCapacity: true)
        errorTitle = nil
        errorMessage = nil
        errorRecovery = nil
        isResumable = false
        result = nil
        elapsed = 0
        startedAt = Date()
        deviceAtStart = monitor.connectedDevice ?? monitor.updateLoaderDevice
        appendLog("Installing \(target.title) \(target.version) (\(target.product)) on the FM-1.")

        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, self.state == .installing else { break }
                if let startedAt = self.startedAt {
                    self.elapsed = Date().timeIntervalSince(startedAt)
                }
            }
        }

        let sink: @Sendable (FM1InstallEvent) -> Void = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.consume(event)
            }
        }
        let updater = FM1Updater(
            source: source,
            allowForeignLoader: target.isStock,
            progress: sink
        )

        // Hold the session strongly: if the sheet is dismissed while the
        // device is writing, the task must still finish (or cancel) and resume
        // the device monitor. The task breaks the cycle when it completes.
        installTask = Task {
            await monitor.pauseForInstall()
            do {
                let done = try await updater.install(package)
                await MainActor.run { self.finish(done) }
            } catch {
                await MainActor.run { self.fail(with: error) }
            }
        }
    }

    func cancel() {
        guard state == .installing else { return }
        detail = "Cancelling…"
        installTask?.cancel()
    }

    private func finish(_ result: FM1InstallResult) {
        self.result = result
        state = .success
        phase = .done
        progress = 1
        elapsed = result.elapsed
        detail = result.resumed ? "Install resumed and completed." : "Install completed."
        appendLog("Done: \(result.identity) after \(Formatters.elapsed(result.elapsed)).")
        timerTask?.cancel()
        monitor.resumeAfterInstall()
        onSuccess?(result)
    }

    private func fail(with error: Error) {
        timerTask?.cancel()
        monitor.resumeAfterInstall()

        if error is CancellationError {
            state = .failed
            errorTitle = "Install cancelled"
            errorMessage = "Nothing more was written to the FM-1."
            errorRecovery = "If the FM-1 is showing its update mode, press Resume install. Otherwise it still has the firmware it started with."
            isResumable = true
            appendLog("Cancelled.")
            return
        }

        if let fmError = error as? FM1InstallError {
            state = .failed
            errorTitle = errorTitle(for: fmError)
            errorMessage = fmError.errorDescription
            errorRecovery = fmError.recoverySuggestion
            isResumable = fmError.isResumable || fmError == .cancelled
            appendLog("Failed: \(fmError.errorDescription ?? "unknown error")")
            return
        }

        state = .failed
        errorTitle = "Install failed"
        errorMessage = friendly(error)
        errorRecovery = (error as? LocalizedError)?.recoverySuggestion
        isResumable = false
        appendLog("Failed: \(friendly(error))")
    }

    private func errorTitle(for error: FM1InstallError) -> String {
        switch error {
        case .cancelled: return "Install cancelled"
        case .deviceNotFound: return "FM-1 not found"
        case .wrongDevice: return "Wrong instrument"
        case .loaderNotFound: return "Update loader did not appear"
        case .foreignLoader: return "Another updater is in charge"
        case .didNotReturn: return "FM-1 did not come back"
        case .identityMismatch: return "Installed, but the identity differs"
        case .ambiguousDevices: return "More than one FM-1 answered"
        case .stageStopped, .stageDisconnected: return "Stopped while staging"
        case .writeStopped, .writeDisconnected: return "Stopped while writing"
        case .badRequest: return "The loader made a bad request"
        case .invalidPackage: return "Package problem"
        case .linkUnavailable: return "MIDI port unavailable"
        }
    }

    private func friendly(_ error: Error) -> String {
        if let packageError = error as? FirmwarePackageError {
            return packageError.errorDescription ?? error.localizedDescription
        }
        if let installError = error as? FM1InstallError {
            return installError.errorDescription ?? error.localizedDescription
        }
        return error.localizedDescription
    }

    private func fail(with message: String, recovery: String?) {
        state = .failed
        errorTitle = "Cannot install this package"
        errorMessage = message
        errorRecovery = recovery
        isResumable = false
    }

    // MARK: Events

    private func consume(_ event: FM1InstallEvent) {
        guard state == .installing else { return }
        switch event {
        case .phase(let phase, let detail):
            self.phase = phase
            self.detail = detail
            if phase == .writing { self.progress = self.progress ?? 0 }
            appendLog(detail)
        case .progress(let phase, let fraction, let served, let total):
            self.phase = phase
            if let fraction { self.progress = fraction }
            self.servedReads = served
            self.totalBytes = total
        case .log(let message):
            appendLog(message)
        case .device(let identity):
            appendLog("Device: \(identity.text)")
        }
    }

    private func appendLog(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        logs.append(LogLine(time: Date(), text: trimmed))
        if logs.count > 400 {
            logs.removeFirst(logs.count - 400)
        }
    }
}
