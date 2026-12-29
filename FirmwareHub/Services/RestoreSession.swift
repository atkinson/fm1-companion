import Foundation
import Observation

@MainActor
@Observable
final class RestoreSession {
    enum Stage: Equatable {
        case idle
        case enteringDownloadMode
        case checking
        case ready
        case writing
        case success
        case failed
    }

    private(set) var stage: Stage = .idle
    private(set) var detail = ""
    private(set) var log = ""
    private(set) var backup: FM1Backup?
    private(set) var deviceInfo: MFlasherDeviceInfo?
    private(set) var currentBackup: FM1Backup?
    private(set) var diff: FlashDiff?
    private(set) var errorTitle: String?
    private(set) var errorMessage: String?
    private(set) var downloadDevicePath: String?
    @ObservationIgnored var onRestore: ((FM1Backup) -> Void)?

    private let backend: any MFlasherBackendProtocol
    private let monitor: DeviceMonitor
    private let store: FM1BackupStore
    private var task: Task<Void, Never>?
    private var pausedMonitor = false
    private var snapshotDirectory: URL?

    init(backend: any MFlasherBackendProtocol, monitor: DeviceMonitor, store: FM1BackupStore) {
        self.backend = backend
        self.monitor = monitor
        self.store = store
    }

    var isWorking: Bool {
        switch stage {
        case .enteringDownloadMode, .checking, .writing: return true
        default: return false
        }
    }

    var title: String {
        switch stage {
        case .idle: return "Restore full flash"
        case .enteringDownloadMode: return "Entering download mode"
        case .checking: return "Reading the current flash"
        case .ready: return diff?.isIdentical == true ? "No changes to write" : "Ready to restore"
        case .writing: return "Writing the flash"
        case .success: return "Restore complete"
        case .failed: return "Restore stopped"
        }
    }

    var subtitle: String {
        switch stage {
        case .idle:
            return "Write a verified full-flash backup back to this FM-1."
        case .enteringDownloadMode:
            return "The FM-1's screen will freeze. Nothing has been written yet."
        case .checking:
            return "Reading a fresh, read-only snapshot of the current flash so the app can show exactly what would change."
        case .ready:
            if diff?.isIdentical == true {
                return "The live flash already matches this backup. Restoring would write nothing."
            }
            return "The live pre-restore snapshot has been saved in memory; confirm the write below."
        case .writing:
            return "Keep the USB cable connected. Do not power off the FM-1."
        case .success:
            return "The helper wrote and verified the image. Power-cycle the FM-1."
        case .failed:
            return "Nothing more will be written. If the screen is frozen, power-cycle the FM-1."
        }
    }

    func reset() {
        guard !isWorking else { return }
        finish()
        stage = .idle
        detail = ""
        log = ""
        backup = nil
        deviceInfo = nil
        currentBackup = nil
        diff = nil
        errorTitle = nil
        errorMessage = nil
        downloadDevicePath = nil
        task = nil
    }

    func start(backup: FM1Backup, portName: String?) {
        reset()
        self.backup = backup
        task = Task { [weak self] in
            await self?.prepare(backup: backup, portName: portName)
        }
    }

    private func prepare(backup: FM1Backup, portName: String?) async {
        stage = .enteringDownloadMode
        detail = portName.map { "Sending download mode to “\($0)”…" }
            ?? "Looking for an FM-1 already in download mode…"
        log = ""
        errorTitle = nil
        errorMessage = nil

        await monitor.pauseForInstall()
        pausedMonitor = true
        do {
            let existing = try await backend.find()
            let path: String
            if let usb = existing.first(where: \.isUSBDownloadMode) {
                path = usb.path
            } else if let portName {
                path = try await backend.enterDownloadMode(portName: portName)
            } else {
                throw MFlasherError.noDownloadMode("Connect the FM-1 and wait for it to be detected, then try again.")
            }
            downloadDevicePath = path

            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("FirmwareHubRestore-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
            snapshotDirectory = temp

            stage = .checking
            detail = "Connected at \(path). Reading a fresh read-only snapshot — approve the administrator prompt if macOS shows it."
            log = "Download mode: \(path)\nReading the current flash (no flash write)…"
            let current = try await backend.backup(devicePath: path, directory: temp)
            currentBackup = current
            deviceInfo = current.deviceInfo
            try RestoreGuard.validate(backup: backup, info: current.deviceInfo)

            let currentData = try Data(contentsOf: current.imageURL)
            let targetData = try Data(contentsOf: backup.imageURL)
            let comparison = FlashDiff(current: currentData, target: targetData)
            diff = comparison
            stage = .ready
            if comparison.isIdentical {
                detail = "The live flash matches the backup exactly. No flash write is needed."
                log += "\nThe live flash and this backup are identical (0 of \(comparison.sectorCount) sectors differ)."
            } else {
                detail = "\(comparison.changedSectorCount) of \(comparison.sectorCount) sectors differ. Nothing has been written yet."
                log += "\nPreview: \(comparison.changedSectorCount) of \(comparison.sectorCount) sectors differ."
            }
        } catch {
            stage = .failed
            errorTitle = "Restore pre-flight failed"
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if log.isEmpty { log = errorMessage ?? "" }
            finish()
        }
        task = nil
    }

    func confirmRestore() {
        guard stage == .ready, let backup, let path = downloadDevicePath else { return }
        guard diff?.isIdentical != true else { return }

        // The live snapshot is the safety net for the write. Preserve it in the
        // library before the helper erases anything; if this copy fails, stop.
        if let currentBackup {
            do {
                let preserved = try store.adoptSnapshot(currentBackup, prefix: "pre-restore")
                store.refresh()
                log += "\nPre-restore snapshot saved: \(preserved.imageURL.lastPathComponent)"
            } catch {
                stage = .failed
                errorTitle = "Could not save the pre-restore safety snapshot"
                errorMessage = "The app stopped before writing. \(error.localizedDescription)"
                finish()
                return
            }
        }

        stage = .writing
        detail = "Writing the verified image. Approve the administrator prompt if macOS shows it again."
        log += "\nWriting \(backup.imageURL.lastPathComponent)…"
        errorTitle = nil
        errorMessage = nil
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await backend.restore(backup: backup, devicePath: path)
                log = result.combined
                stage = .success
                detail = "The restore command reported success and verified the written bytes. Power-cycle the FM-1 now."
                onRestore?(backup)
            } catch {
                stage = .failed
                errorTitle = "The restore did not complete"
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                if log.isEmpty { log = errorMessage ?? "" }
            }
            finish()
            task = nil
        }
    }

    /// Leaves download mode as-is and resumes normal scanning. The caller must
    /// power-cycle the FM-1; no flash write is undone.
    func abort() {
        guard !isWorking else { return }
        finish()
    }

    private func finish() {
        if let snapshotDirectory {
            try? FileManager.default.removeItem(at: snapshotDirectory)
            self.snapshotDirectory = nil
        }
        guard pausedMonitor else { return }
        pausedMonitor = false
        monitor.resumeAfterInstall()
    }
}
