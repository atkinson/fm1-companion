import Foundation

// MARK: - Phases

enum FM1InstallPhase: String, Sendable, CaseIterable {
    case locating
    case staging
    case waitingForLoader
    case writing
    case rebooting
    case verifying
    case done

    var title: String {
        switch self {
        case .locating: return "Find the FM-1"
        case .staging: return "Stage update loader"
        case .waitingForLoader: return "Restart into update mode"
        case .writing: return "Write firmware"
        case .rebooting: return "Restart FM-1"
        case .verifying: return "Verify identity"
        case .done: return "Done"
        }
    }

    var detail: String {
        switch self {
        case .locating: return "Looking for a running FM-1 on USB MIDI."
        case .staging: return "The running firmware reads the new update loader."
        case .waitingForLoader: return "The FM-1 restarts as its update loader."
        case .writing: return "The loader reads the whole image. Keep the cable connected."
        case .rebooting: return "The FM-1 restarts with its new firmware."
        case .verifying: return "Reading back the identity over USB MIDI."
        case .done: return "The FM-1 reports the new firmware."
        }
    }
}

enum FM1InstallEvent: Sendable {
    case phase(FM1InstallPhase, detail: String)
    case progress(phase: FM1InstallPhase, fraction: Double?, served: Int, totalBytes: Int)
    case log(String)
    case device(FM1Identity)
}

struct FM1InstallResult: Sendable {
    let identity: String
    let resumed: Bool
    let servedReads: Int
    let elapsed: TimeInterval
}

// MARK: - Timeouts

struct FM1Timeouts: Sendable {
    var handshake: TimeInterval = 0.8
    var handshakeAttempts: Int = 3
    var stageSettle: TimeInterval = 2.0
    var stageIdle: TimeInterval = 8.0
    var loaderDelay: TimeInterval = 3.0
    var loaderWait: TimeInterval = 30.0
    var writeSettle: TimeInterval = 2.0
    var writeIdle: TimeInterval = 180.0
    var rebootDelay: TimeInterval = 3.0
    var returnWait: TimeInterval = 40.0
    var returnMatchWait: TimeInterval = 20.0
    var retryInterval: TimeInterval = 1.0
    var readChunk: TimeInterval = 1.0
    var responseGap: TimeInterval = 0.010

    static let standard = FM1Timeouts()
}

protocol FM1Sleeping: Sendable {
    func sleep(_ seconds: TimeInterval) async throws
}

struct TaskSleeper: FM1Sleeping {
    func sleep(_ seconds: TimeInterval) async throws {
        guard seconds > 0 else { return }
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

/// Used by previews and the simulator tests where the waits are not the point.
struct ImmediateSleeper: FM1Sleeping {
    func sleep(_ seconds: TimeInterval) async throws {
        try Task.checkCancellation()
    }
}

// MARK: - Errors

enum FM1InstallError: LocalizedError, Equatable {
    case cancelled
    case invalidPackage(String)
    case deviceNotFound(ports: [String])
    case wrongDevice(found: String, expected: String)
    case stageStopped(served: Int)
    case stageDisconnected(served: Int)
    case loaderNotFound(seen: String)
    case foreignLoader(String)
    case writeStopped(served: Int)
    case writeDisconnected(served: Int)
    case badRequest(String)
    case didNotReturn
    case identityMismatch(expected: String, actual: String)
    case ambiguousDevices(String)
    case linkUnavailable(String)

    var isResumable: Bool {
        switch self {
        case .stageStopped, .stageDisconnected, .writeStopped, .writeDisconnected, .badRequest:
            return true
        default:
            return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return "Install cancelled."
        case .invalidPackage(let detail):
            return "The package cannot be installed: \(detail)"
        case .deviceNotFound:
            return "No FM-1 answered over USB MIDI."
        case .wrongDevice(let found, let expected):
            return "The device connected is \(found); this package is for \(expected)."
        case .stageStopped(let served):
            return "The FM-1 stopped while staging the update loader after \(served) reads. Nothing was written."
        case .stageDisconnected(let served):
            return "The FM-1 disconnected while staging the update loader after \(served) reads. Nothing was written."
        case .loaderNotFound:
            return "The FM-1 did not restart into its update loader."
        case .foreignLoader(let identity):
            return "The FM-1 is in the update mode of another firmware (\(identity))."
        case .writeStopped(let served):
            return "The update loader stopped after \(served) reads. The FM-1 is still in update mode."
        case .writeDisconnected(let served):
            return "The update loader disconnected after \(served) reads. The FM-1 is still in update mode."
        case .badRequest(let detail):
            return "The FM-1 asked for something the package cannot provide (\(detail))."
        case .didNotReturn:
            return "The write finished, but the FM-1 did not come back over USB MIDI."
        case .identityMismatch(let expected, let actual):
            return "The write finished, but the FM-1 reports \(actual) instead of \(expected)."
        case .ambiguousDevices(let identities):
            return "More than one FM-1 answered after the write (\(identities)). This app cannot prove which unit received the image."
        case .linkUnavailable(let name):
            return "The MIDI port \(name) could not be opened."
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .cancelled:
            return "If the FM-1 is in update mode, plug it back in and choose Resume. Nothing further is written until you do."
        case .deviceNotFound:
            return "Use a USB data cable, close any other updater or MIDI app, then scan again. To check a device that is stuck, hold OCT− while switching it on to enter update mode."
        case .wrongDevice:
            return "Choose the package for the connected instrument. Nothing was sent."
        case .stageStopped, .stageDisconnected:
            return "Reconnect the FM-1 and try again. If it no longer appears, switch it on while holding OCT− to start its ROM update mode."
        case .loaderNotFound:
            return "Replug the USB cable and press Install again: the device stays in update mode until the write finishes. If it still does not appear, switch it on while holding OCT−."
        case .foreignLoader:
            return "Finish that update with the updater that started it, then come back. This app does not write through a loader it does not recognise."
        case .writeStopped, .writeDisconnected:
            return "Leave the FM-1 in update mode, reconnect the cable and press Resume. The write starts over from the beginning."
        case .badRequest:
            return "The package and the loader do not agree. Try the official V15 rollback, then install this firmware again."
        case .didNotReturn:
            return "Switch the FM-1 off and on. If it does not start, hold OCT− while switching on and install the official V15 rollback."
        case .identityMismatch:
            return "The firmware may have installed correctly but reports a different identity. Check the FM-1's display; if it is wrong, install the official V15 rollback."
        case .ambiguousDevices:
            return "Disconnect every other FM-1, identify the unit that was being written, and verify it before using it."
        case .linkUnavailable:
            return "Replug the FM-1 and scan again."
        case .invalidPackage:
            return "Choose a different .fwsc package."
        }
    }
}

// MARK: - Updater

/// Ported from The Firmware Hub's browser installer (GPL-3.0), which documents
/// the protocol and its failure modes. This app keeps the same two-phase
/// handshake and refusal rules.
///
/// 1. The running firmware is told UPGRADE, then serves reads from the image
///    until it has staged the package's update loader (finish 0xE0000000).
/// 2. It restarts as `ota-FM-1_9xx`; that loader is told UPGRADE and serves
///    reads of the whole image (finish 0xF0000000). It writes, reboots and
///    reports its new identity.
final class FM1Updater: @unchecked Sendable {
    private let source: FM1DeviceSource
    private let timeouts: FM1Timeouts
    private let sleeper: FM1Sleeping
    private let allowForeignLoader: Bool
    private let progress: @Sendable (FM1InstallEvent) -> Void

    init(
        source: FM1DeviceSource,
        timeouts: FM1Timeouts = .standard,
        sleeper: FM1Sleeping = TaskSleeper(),
        allowForeignLoader: Bool = false,
        progress: @escaping @Sendable (FM1InstallEvent) -> Void = { _ in }
    ) {
        self.source = source
        self.timeouts = timeouts
        self.sleeper = sleeper
        self.allowForeignLoader = allowForeignLoader
        self.progress = progress
    }

    func install(_ package: FirmwarePackage) async throws -> FM1InstallResult {
        let started = Date()
        do {
            return try await run(package, started: started)
        } catch is CancellationError {
            throw FM1InstallError.cancelled
        }
    }

    private func run(_ package: FirmwarePackage, started: Date) async throws -> FM1InstallResult {
        let expectedProduct = package.product
        guard let expectedModel = FM1Identity.hardwareModel(ofProduct: expectedProduct) else {
            throw FM1InstallError.invalidPackage("its identity (\(expectedProduct)) has no hardware model")
        }
        log("Package \(expectedProduct), image \(Formatters.bytes(package.image.count)).")

        try Task.checkCancellation()
        emit(.phase(.locating, detail: "Looking for the FM-1."))

        // A device already in update mode was probably left there by an
        // interrupted install. Resume it only through a loader we know.
        if let loader = await source.find(matching: { $0.isUpdateLoader }, probeAll: false) {
            return try await resume(loader, package: package, expectedModel: expectedModel, started: started)
        }

        guard let running = await source.find(matching: { !$0.isUpdateLoader }, probeAll: false) else {
            let seen = source.availablePorts().map(\.name)
            throw FM1InstallError.deviceNotFound(ports: seen)
        }
        guard running.identity.matchesHardware(ofProduct: expectedProduct) else {
            running.link.close()
            throw FM1InstallError.wrongDevice(found: running.identity.text, expected: expectedModel)
        }
        emit(.device(running.identity))
        log("Found \(running.identity.text) on MIDI port “\(running.port.name)”.")

        emit(.phase(.staging, detail: "Staging \(expectedProduct)'s update loader."))
        guard running.link.send(FM1Protocol.upgrade) else {
            running.link.close()
            throw FM1InstallError.stageDisconnected(served: 0)
        }
        try await sleeper.sleep(timeouts.stageSettle)

        let stage: ServeResult
        do {
            stage = try await serve(
                link: running.link,
                image: package.image,
                finishAddress: FM1Protocol.stageFinishAddress,
                idle: timeouts.stageIdle,
                phase: .staging
            )
        } catch {
            running.link.close()
            throw error
        }
        running.link.close()

        guard stage.finished else {
            throw stage.lost
                ? FM1InstallError.stageDisconnected(served: stage.served)
                : FM1InstallError.stageStopped(served: stage.served)
        }
        log("Update loader staged after \(stage.served) reads.")

        emit(.phase(.waitingForLoader, detail: "Waiting for the FM-1 to restart in update mode."))
        try await sleeper.sleep(timeouts.loaderDelay)

        guard let loader = try await waitForLoader(timeout: timeouts.loaderWait) else {
            let seen = source.availablePorts().map(\.name).joined(separator: ", ")
            throw FM1InstallError.loaderNotFound(seen: seen.isEmpty ? "no MIDI ports" : seen)
        }
        guard loader.identity.matchesHardware(ofProduct: expectedProduct) else {
            loader.link.close()
            throw FM1InstallError.wrongDevice(found: loader.identity.text, expected: expectedModel)
        }
        emit(.device(loader.identity))
        log("Update loader \(loader.identity.text) is ready.")

        try checkLoaderAllowed(loader.identity, product: package.product)
        return try await write(loader, package: package, started: started, resumed: false, stageServed: stage.served)
    }

    private func resume(
        _ loader: FM1Connection,
        package: FirmwarePackage,
        expectedModel: String,
        started: Date
    ) async throws -> FM1InstallResult {
        guard loader.identity.matchesHardware(ofProduct: package.product) else {
            loader.link.close()
            throw FM1InstallError.wrongDevice(found: loader.identity.text, expected: expectedModel)
        }
        try checkLoaderAllowed(loader.identity, product: package.product)
        emit(.device(loader.identity))
        emit(.phase(.writing, detail: "Resuming the interrupted install."))
        log("Found \(loader.identity.text) already in update mode; resuming.")
        return try await write(loader, package: package, started: started, resumed: true, stageServed: 0)
    }

    private func checkLoaderAllowed(_ identity: FM1Identity, product: String) throws {
        guard allowForeignLoader
            || identity.loaderIsKnownFamily
            || identity.isLoader(forProduct: product) else {
            throw FM1InstallError.foreignLoader(identity.text)
        }
    }

    private func write(
        _ loader: FM1Connection,
        package: FirmwarePackage,
        started: Date,
        resumed: Bool,
        stageServed: Int
    ) async throws -> FM1InstallResult {
        emit(.phase(.writing, detail: "Writing the firmware image."))
        guard loader.link.send(FM1Protocol.upgrade) else {
            loader.link.close()
            throw FM1InstallError.writeDisconnected(served: 0)
        }
        try await sleeper.sleep(timeouts.writeSettle)

        let write: ServeResult
        do {
            write = try await serve(
                link: loader.link,
                image: package.image,
                finishAddress: FM1Protocol.writeFinishAddress,
                idle: timeouts.writeIdle,
                phase: .writing
            )
        } catch {
            loader.link.close()
            throw error
        }
        loader.link.close()

        guard write.finished else {
            throw write.lost
                ? FM1InstallError.writeDisconnected(served: write.served)
                : FM1InstallError.writeStopped(served: write.served)
        }
        log("Image written after \(write.served) reads. Restarting.")

        emit(.phase(.rebooting, detail: "The FM-1 is restarting."))
        try await sleeper.sleep(timeouts.rebootDelay)

        emit(.phase(.verifying, detail: "Waiting for \(package.product) to answer."))
        let back = try await waitForReturn(product: package.product, timeout: timeouts.returnWait)

        guard let back else {
            throw FM1InstallError.didNotReturn
        }
        guard FM1Identity.matches(expected: package.product, actual: back.text) else {
            throw FM1InstallError.identityMismatch(expected: package.product, actual: back.text)
        }

        emit(.phase(.done, detail: "\(back.text) is running."))
        emit(.progress(phase: .done, fraction: 1, served: write.served, totalBytes: package.image.count))
        let elapsed = Date().timeIntervalSince(started)
        return FM1InstallResult(
            identity: back.text,
            resumed: resumed,
            servedReads: stageServed + write.served,
            elapsed: elapsed
        )
    }

    // MARK: Serving

    private struct ServeResult {
        let served: Int
        let finished: Bool
        let lost: Bool
    }

    private func serve(
        link: any FM1Link,
        image: [UInt8],
        finishAddress: UInt32,
        idle: TimeInterval,
        phase: FM1InstallPhase
    ) async throws -> ServeResult {
        var served = 0
        var lastHeard = Date()
        var lastReported = -1.0

        while true {
            try Task.checkCancellation()
            guard let packet = await link.read(timeout: timeouts.readChunk) else {
                if link.isLost {
                    return ServeResult(served: served, finished: false, lost: true)
                }
                if Date().timeIntervalSince(lastHeard) > idle {
                    return ServeResult(served: served, finished: false, lost: false)
                }
                continue
            }

            guard let request = FM1Protocol.parseRequest(packet) else { continue }
            lastHeard = Date()

            if request.address == FM1Protocol.stageFinishAddress
                || request.address == FM1Protocol.writeFinishAddress {
                _ = link.send(FM1Protocol.successResponse(address: request.address))
                if request.address == finishAddress {
                    return ServeResult(served: served, finished: true, lost: false)
                }
                continue
            }

            guard request.length <= UInt32(FM1Protocol.maxReadLength) else {
                throw FM1InstallError.badRequest("read of \(request.length) bytes")
            }
            let start = Int(request.address)
            let end = start + Int(request.length)
            guard start >= 0, end <= image.count else {
                throw FM1InstallError.badRequest(String(format: "0x%08x + %d beyond the image", start, request.length))
            }

            try await sleeper.sleep(timeouts.responseGap)

            let chunk = Array(image[start..<end])
            let reply = FM1Protocol.response(address: request.address, data: chunk, flags: request.flags)
            guard link.send(reply) else {
                return ServeResult(served: served, finished: false, lost: true)
            }
            served += 1

            let fraction = image.isEmpty ? nil : Double(end) / Double(image.count)
            if let fraction, fraction - lastReported >= 0.01 || served == 1 {
                lastReported = fraction ?? 0
                emit(.progress(phase: phase, fraction: fraction, served: served, totalBytes: image.count))
            }
        }
    }

    // MARK: Waiting

    private func waitForLoader(timeout: TimeInterval) async throws -> FM1Connection? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            try Task.checkCancellation()
            if let loader = await source.find(matching: { $0.isUpdateLoader }, probeAll: false) {
                return loader
            }
            try await sleeper.sleep(timeouts.retryInterval)
        }
        // A firmware whose port name this app does not know can still be the
        // FM-1 we just staged: try the remaining ports once.
        if let loader = await source.find(matching: { $0.isUpdateLoader }, probeAll: true) {
            return loader
        }
        return nil
    }

    private func waitForReturn(product: String, timeout: TimeInterval) async throws -> FM1Identity? {
        let deadline = Date().addingTimeInterval(timeout)
        var last: FM1Identity?

        while Date() < deadline {
            try Task.checkCancellation()
            // After a reboot the port name may change, so probe every port.
            // If two units answer with the product identity, do not guess.
            let devices = await source.scan(probeAll: true)
            let matches = devices.filter {
                !$0.isUpdateLoader
                    && FM1Identity.matches(expected: product, actual: $0.identity.text)
            }
            if matches.count > 1 {
                throw FM1InstallError.ambiguousDevices(
                    matches.map { $0.identity.text }.joined(separator: ", ")
                )
            }
            if let match = matches.first {
                return match.identity
            }
            for device in devices where !device.isUpdateLoader {
                last = device.identity
            }
            try await sleeper.sleep(timeouts.retryInterval)
        }

        if let last {
            log("The FM-1 came back as \(last.text).")
        }
        return last
    }

    // MARK: Events

    private func emit(_ event: FM1InstallEvent) {
        progress(event)
    }

    private func log(_ message: String) {
        progress(.log(message))
    }
}
