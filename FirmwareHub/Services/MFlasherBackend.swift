import Foundation

/// A unit seen by the M-Flasher helper.
struct MFlasherUnit: Hashable, Sendable {
    let path: String
    let description: String
    var isUSBDownloadMode: Bool { path.hasPrefix("usb:") }
}

struct MFlasherResult: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String
    var combined: String {
        [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// The identity fields M-Flasher reads from a unit in download mode.
struct MFlasherDeviceInfo: Hashable, Sendable {
    let model: String
    let bootloader: String
    let firmware: String
    let appStatus: String
    let chipKey: String
    let flashID: String
    let unitID: String
    let loader: String

    /// Parses the summary block M-Flasher prints after reading the flash.
    init?(output: String) {
        func value(_ key: String) -> String? {
            for line in output.split(separator: "\n") {
                guard line.hasPrefix("  \(key)") else { continue }
                let rest = line.dropFirst(2 + key.count).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { return rest }
            }
            return nil
        }
        guard let model = value("model"),
              let flashID = value("flash"),
              let unitID = value("unit id") else { return nil }
        self.model = model
        self.bootloader = value("bootloader") ?? "Unknown"
        self.firmware = value("firmware") ?? "Unknown"
        self.appStatus = value("app") ?? "Unknown"
        self.chipKey = value("chip key") ?? "—"
        self.flashID = flashID
        self.unitID = unitID
        self.loader = value("loader") ?? "Unknown"
    }

    init(model: String, bootloader: String, firmware: String, appStatus: String,
         chipKey: String, flashID: String, unitID: String, loader: String) {
        self.model = model
        self.bootloader = bootloader
        self.firmware = firmware
        self.appStatus = appStatus
        self.chipKey = chipKey
        self.flashID = flashID
        self.unitID = unitID
        self.loader = loader
    }
}

enum MFlasherError: LocalizedError {
    case helperMissing
    case helperHashMismatch
    case commandFailed(String)
    case noDownloadMode(String)
    case noBackup(String)
    case timedOut(TimeInterval)

    var errorDescription: String? {
        switch self {
        case .helperMissing:
            return "The M-Flasher backup helper is missing from the app bundle."
        case .helperHashMismatch:
            return "The bundled M-Flasher helper does not match the pinned SHA-256. Refusing to run it."
        case .commandFailed(let message):
            return message
        case .noDownloadMode(let message):
            return "The FM-1 did not appear in download mode. \(message)"
        case .noBackup(let message):
            return "The backup did not produce a readable image. \(message)"
        case .timedOut(let seconds):
            return "M-Flasher did not finish within \(Int(seconds)) seconds. It was stopped; if it was writing, the FM-1 may be incomplete."
        }
    }
}

protocol MFlasherBackendProtocol: Sendable {
    func find() async throws -> [MFlasherUnit]
    func enterDownloadMode(portName: String) async throws -> String
    func backup(devicePath: String, directory: URL) async throws -> FM1Backup
    func info(devicePath: String) async throws -> MFlasherDeviceInfo
    func restore(backup: FM1Backup, devicePath: String) async throws -> MFlasherResult
    func restart(devicePath: String) async throws -> MFlasherResult
}

/// Runs the bundled, MIT-licensed M-Flasher CLI for the ROM download mode.
///
/// The helper is a separate process and asks macOS for an administrator
/// password itself when it captures the USB download device. The app never
/// runs as root and never handles the password.
actor MFlasherBackend: MFlasherBackendProtocol {
    private static let expectedSHA256 = "29c296323b55469b4ac8fc794775f16417676193c07d7e6c0ec414ed624227fb"
    private static let activityLock = NSLock()
    nonisolated(unsafe) private static var activeHelpers = 0
    private var cachedHelper: URL?

    nonisolated static var hasActiveHelper: Bool {
        activityLock.lock()
        defer { activityLock.unlock() }
        return activeHelpers > 0
    }

    private nonisolated static func beginHelper() {
        activityLock.lock()
        activeHelpers += 1
        activityLock.unlock()
    }

    private nonisolated static func endHelper() {
        activityLock.lock()
        activeHelpers = max(0, activeHelpers - 1)
        activityLock.unlock()
    }

    // MARK: Helper location

    private func helperURL() throws -> URL {
        if let cachedHelper { return cachedHelper }
        let fm = FileManager.default
        var candidates: [URL] = []
        if let url = Bundle.main.url(forResource: "m-flasher", withExtension: nil) {
            candidates.append(url)
        }
        if let resources = Bundle.main.resourceURL {
            candidates.append(resources.appendingPathComponent("m-flasher"))
            candidates.append(resources.appendingPathComponent("Helpers/m-flasher"))
        }
        for candidate in candidates where fm.fileExists(atPath: candidate.path) {
            let url = try ensureExecutable(candidate)
            try verify(url)
            cachedHelper = url
            return url
        }
        throw MFlasherError.helperMissing
    }

    /// Xcode copies resources with their permissions, but a development or
    /// copied app can lose the executable bit. In that case make a private
    /// 0700 copy in Application Support and run that.
    private func ensureExecutable(_ url: URL) throws -> URL {
        let fm = FileManager.default
        if fm.isExecutableFile(atPath: url.path) { return url }

        let dir = AppIdentity.supportRoot.appendingPathComponent("Helpers", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let destination = dir.appendingPathComponent("m-flasher")
        if !fm.fileExists(atPath: destination.path) {
            try fm.copyItem(at: url, to: destination)
        }
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: destination.path)
        return destination
    }

    private func verify(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        let digest = FirmwarePackage.sha256Hex(data)
        guard digest.caseInsensitiveCompare(Self.expectedSHA256) == .orderedSame else {
            throw MFlasherError.helperHashMismatch
        }
    }

    // MARK: Commands

    private func run(_ arguments: [String], timeout: TimeInterval = 300) async throws -> MFlasherResult {
        let process = Process()
        process.executableURL = try helperURL()
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        try process.run()
        Self.beginHelper()
        defer { Self.endHelper() }

        // Drain both pipes concurrently; reading one to EOF first can deadlock
        // when the helper fills the other pipe.
        async let outData = Self.readAll(stdout.fileHandleForReading)
        async let errData = Self.readAll(stderr.fileHandleForReading)
        let status = try await Self.wait(for: process, timeout: timeout)
        let out = String(decoding: await outData, as: UTF8.self)
        let err = String(decoding: await errData, as: UTF8.self)
        let result = MFlasherResult(status: status, stdout: out, stderr: err)
        if status != 0 {
            let message = result.combined.trimmingCharacters(in: .whitespacesAndNewlines)
            throw MFlasherError.commandFailed(
                message.isEmpty
                    ? "M-Flasher stopped with status \(status)."
                    : message
            )
        }
        return result
    }

    private nonisolated static func readAll(_ handle: FileHandle) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: handle.readDataToEndOfFile())
            }
        }
    }

    private nonisolated static func wait(for process: Process, timeout: TimeInterval) async throws -> Int32 {
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning {
            if Task.isCancelled {
                stop(process)
                throw CancellationError()
            }
            if Date() >= deadline {
                stop(process)
                // Give the helper a moment to exit, then force it.
                try? await Task.sleep(for: .milliseconds(300))
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
                throw MFlasherError.timedOut(timeout)
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        return process.terminationStatus
    }

    private nonisolated static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
    }

    func find() async throws -> [MFlasherUnit] {
        let result = try await run(["find"], timeout: 30)
        return result.stdout
            .split(separator: "\n")
            .compactMap { line -> MFlasherUnit? in
                let parts = line.split(separator: "\t", maxSplits: 1)
                guard parts.count == 2 else { return nil }
                return MFlasherUnit(path: String(parts[0]), description: String(parts[1]))
            }
    }

    /// Sends the soft key and waits for the ROM download-mode disk.
    func enterDownloadMode(portName: String) async throws -> String {
        let result = try await run(["download-mode", "--port", portName], timeout: 120)
        if let path = Self.downloadPath(in: result.stdout) { return path }
        if let unit = try await find().first(where: \.isUSBDownloadMode) {
            return unit.path
        }
        throw MFlasherError.noDownloadMode(
            "The helper said:\n\(result.combined.trimmingCharacters(in: .whitespacesAndNewlines))"
        )
    }

    /// Reads the whole flash and returns the saved backup. This is read-only on
    /// the flash; the helper writes only its loader into RAM.
    func backup(devicePath: String, directory: URL) async throws -> FM1Backup {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let result = try await run([
            "backup",
            directory.path,
            "--device", devicePath,
            "--board", "fm1",
            "--yes",
        ], timeout: 180)

        guard let path = Self.backupPath(in: result.stdout) else {
            throw MFlasherError.noBackup(
                "The helper did not report the backup path. Output: " +
                result.combined.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        let imageURL = URL(fileURLWithPath: path)

        let metadataURL = imageURL.deletingPathExtension().appendingPathExtension("json")
        guard fm.fileExists(atPath: metadataURL.path) else {
            throw MFlasherError.noBackup("The image was written but its metadata is missing.")
        }
        let backup = try FM1Backup(imageURL: imageURL, metadataURL: metadataURL)
        for url in [imageURL, metadataURL] {
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        return backup
    }

    /// Reads the unit identity and chip, without writing flash. This still
    /// needs the administrator prompt because it takes the USB disk.
    func info(devicePath: String) async throws -> MFlasherDeviceInfo {
        let result = try await run(["info", "--device", devicePath, "--board", "fm1"], timeout: 30)
        guard let info = MFlasherDeviceInfo(output: result.combined) else {
            throw MFlasherError.commandFailed(
                "The helper did not print a readable unit identity.\n\(result.combined)"
            )
        }
        return info
    }

    /// Writes a full backup back. The caller must have validated the backup
    /// against this unit first; this method deliberately has no UI confirmation.
    func restore(backup: FM1Backup, devicePath: String) async throws -> MFlasherResult {
        try await run(Self.restoreArguments(backup: backup, devicePath: devicePath), timeout: 600)
    }

    static func restoreArguments(backup: FM1Backup, devicePath: String) -> [String] {
        [
            "restore", backup.imageURL.path,
            "--device", devicePath,
            "--board", "fm1",
            "--yes",
        ]
    }

    /// Returns the unit to its firmware from download mode. No flash write.
    func restart(devicePath: String) async throws -> MFlasherResult {
        try await run(Self.restartArguments(devicePath: devicePath), timeout: 60)
    }

    static func restartArguments(devicePath: String) -> [String] {
        ["restart", "--device", devicePath]
    }

    // MARK: Output parsing

    private static func downloadPath(in text: String) -> String? {
        for line in text.split(separator: "\n") {
            guard let range = line.range(of: "In download mode:") else { continue }
            let rest = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if let path = rest.split(whereSeparator: \.isWhitespace).first, path.hasPrefix("usb:") {
                return String(path)
            }
        }
        return nil
    }

    private static func backupPath(in text: String) -> String? {
        for line in text.split(separator: "\n") {
            guard let range = line.range(of: "Backup saved:") else { continue }
            let path = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if !path.isEmpty { return path }
        }
        return nil
    }

}
