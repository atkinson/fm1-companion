import Foundation
import Observation

@MainActor
@Observable
final class BackupSession {
    enum Stage: Equatable {
        case idle
        case enteringDownloadMode
        case waitingForAdmin
        case backingUp
        case success
        case failed
    }

    private(set) var stage: Stage = .idle
    private(set) var detail = ""
    private(set) var log = ""
    private(set) var backup: FM1Backup?
    private(set) var errorTitle: String?
    private(set) var errorMessage: String?
    private(set) var downloadDevicePath: String?

    private let backend: any MFlasherBackendProtocol
    private let store: FM1BackupStore
    private let monitor: DeviceMonitor
    private var task: Task<Void, Never>?

    init(backend: any MFlasherBackendProtocol, store: FM1BackupStore, monitor: DeviceMonitor) {
        self.backend = backend
        self.store = store
        self.monitor = monitor
    }

    var isWorking: Bool {
        switch stage {
        case .enteringDownloadMode, .waitingForAdmin, .backingUp: return true
        default: return false
        }
    }

    var title: String {
        switch stage {
        case .idle: return "Full flash backup"
        case .enteringDownloadMode: return "Sending the download-mode key"
        case .waitingForAdmin: return "Approve the administrator prompt"
        case .backingUp: return "Reading the full flash"
        case .success: return "Backup complete"
        case .failed: return "Backup stopped"
        }
    }

    var subtitle: String {
        switch stage {
        case .idle:
            return "Save the whole 1 MiB flash through the FM-1's ROM download mode."
        case .enteringDownloadMode:
            return "The FM-1's screen will freeze. Nothing is written to flash."
        case .waitingForAdmin:
            return "macOS needs an administrator password for the USB download device."
        case .backingUp:
            return "Keep the USB cable connected. This takes about two seconds after the prompt."
        case .success:
            return "The image and its SHA-256 were saved. Power-cycle the FM-1 to leave download mode."
        case .failed:
            return "No firmware was written. If the screen is frozen, power-cycle the FM-1."
        }
    }

    func reset() {
        guard !isWorking else { return }
        stage = .idle
        detail = ""
        log = ""
        backup = nil
        errorTitle = nil
        errorMessage = nil
        downloadDevicePath = nil
        task = nil
    }

    func start(portName: String?, directory: URL) {
        guard !isWorking, stage != .backingUp else { return }
        task = Task { [weak self] in
            await self?.run(portName: portName, directory: directory)
        }
    }

    private func run(portName: String?, directory: URL) async {
        stage = .enteringDownloadMode
        detail = portName.map { "Sending download mode to “\($0)”…" }
            ?? "Looking for an FM-1 already in download mode…"
        log = ""
        errorTitle = nil
        errorMessage = nil

        await monitor.pauseForInstall()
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
            stage = .waitingForAdmin
            detail = "Download mode connected at \(path). macOS will ask for an administrator password; enter it in the system prompt. The read starts as soon as you approve."
            log = "Download mode: \(path)\nWaiting for the administrator prompt…"

            let saved = try await backend.backup(devicePath: path, directory: directory)
            guard saved.isFullFlashSize else {
                throw MFlasherError.noBackup("The helper wrote \(saved.sizeText), not a full 1 MiB image.")
            }
            log = "Backup saved: \(saved.imageURL.path)"
            store.refresh()
            let verified = store.verify(saved)
            backup = saved
            if verified {
                stage = .success
                detail = "SHA-256 matches. \(saved.sizeText) saved."
            } else {
                stage = .failed
                errorTitle = "The backup did not verify"
                errorMessage = "The image does not match the SHA-256 in its metadata. Do not restore it; back up again with a different cable or port."
            }
        } catch {
            stage = .failed
            errorTitle = "Full flash backup did not finish"
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if log.isEmpty { log = errorMessage ?? "" }
        }
        monitor.resumeAfterInstall()
        task = nil
    }

    /// The M-Flasher helper asks for the password itself. The app cannot
    /// dismiss that prompt; this only stops waiting for the process when a
    /// sheet is closed after the fact.
    func cancel() {
        task?.cancel()
    }
}
