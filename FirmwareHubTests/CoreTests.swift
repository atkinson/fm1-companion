import XCTest
@testable import FM1Companion

// MARK: - Bundle helpers

enum TestResources {
    static var appBundle: Bundle? {
        if Bundle.main.url(forResource: "catalog", withExtension: "json") != nil {
            return Bundle.main
        }
        return Bundle.allBundles.first { bundle in
            bundle.bundleIdentifier == "local.fm1companion.FM1Companion"
        }
    }

    static func url(_ file: String) throws -> URL {
        guard let bundle = appBundle else {
            throw TestError.noBundle
        }
        let ns = file as NSString
        let name = ns.deletingPathExtension
        let ext = ns.pathExtension
        if let url = bundle.url(forResource: name, withExtension: ext) {
            return url
        }
        if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: "Packages") {
            return url
        }
        throw TestError.missingResource(file)
    }

    enum TestError: Error {
        case noBundle
        case missingResource(String)
    }
}

// MARK: - Catalogue and real packages

final class CatalogueTests: XCTestCase {
    func testCatalogueLoadsFromAppBundle() throws {
        let catalogue = try CatalogueLoader.load()
        XCTAssertEqual(catalogue.schema, 2)
        XCTAssertEqual(catalogue.firmwares.count, 613)
        XCTAssertEqual(catalogue.source.license, "CC-BY-4.0")
        XCTAssertTrue(catalogue.source.url.contains("thefirmwarehub.com"))
        XCTAssertEqual(catalogue.snapshotDate, "2026-12-27")

        let felucca = try XCTUnwrap(catalogue.firmwares.first { $0.id == "felucca" })
        XCTAssertEqual(felucca.name, "Felucca")
        XCTAssertEqual(felucca.product, "FM-1_918")
        XCTAssertEqual(felucca.sha256, "65e71cbb4c46e25f49673ab093e4f774cecce0b7f864b77b6a7f3f3f9765afd7")
        XCTAssertTrue(felucca.isForFM1)
        XCTAssertEqual(felucca.kindValue, .groove)
    }

    func testFlashChipSemantics() throws {
        let catalogue = try CatalogueLoader.load()

        let sloop = try XCTUnwrap(catalogue.firmwares.first {
            $0.id == "sloop" && $0.version == "2.8.5"
        })
        XCTAssertEqual(sloop.chip, "new")
        XCTAssertTrue(sloop.supportsNewChip)
        XCTAssertFalse(sloop.hasChipCaveat)
        XCTAssertFalse(sloop.hasChipUncertainty)
        XCTAssertEqual(sloop.chipBadge, "Newer-chip ready")
        XCTAssertNil(sloop.chipWarning)

        let orbit = try XCTUnwrap(catalogue.firmwares.first {
            $0.id == "orbit" && $0.version == "1.0.1B"
        })
        XCTAssertEqual(orbit.chip, "old")
        XCTAssertTrue(orbit.hasChipCaveat)
        XCTAssertFalse(orbit.supportsNewChip)
        XCTAssertEqual(orbit.chipBadge, "First FM-1s only")
        XCTAssertTrue(orbit.chipWarning?.contains("updates from it may fail") == true)

        let any = try XCTUnwrap(catalogue.firmwares.first {
            $0.chip.lowercased() == "any"
        })
        XCTAssertTrue(any.hasChipUncertainty)
        XCTAssertTrue(any.supportsNewChip)
        XCTAssertFalse(any.hasChipCaveat)
        XCTAssertTrue(any.chipWarning?.contains("0xB36014") == true)
    }

    func testOfficialStockIsPinned() throws {
        let catalogue = try CatalogueLoader.load()
        let stock = try XCTUnwrap(catalogue.stock)
        XCTAssertEqual(stock.product, "FM-1_015")
        XCTAssertEqual(stock.size, 699_956)
        XCTAssertEqual(stock.sha256, "db1642b2b6fa5c2cccb11ffd13878068bb28601678d3644049f99dc40e7edb8a")
        XCTAssertEqual(stock.license, "Apache-2.0")

        let url = try TestResources.url(stock.file)
        let package = try FirmwarePackage.load(contentsOf: url)
        try package.verify(expectedSHA256: stock.sha256, expectedSize: stock.size)
        XCTAssertEqual(package.product, stock.product)
        XCTAssertEqual(package.image.count, stock.size - 20)
    }

    func testEveryBundledSeedPackageVerifies() throws {
        let seed = try CatalogueLoader.loadSeed()
        XCTAssertEqual(seed.packages.count, 14)

        for seedPackage in seed.packages {
            let url = try TestResources.url(seedPackage.file)
            let data = try Data(contentsOf: url)
            XCTAssertEqual(data.count, seedPackage.size, "size for \(seedPackage.firmwareID)")
            XCTAssertEqual(FirmwarePackage.sha256Hex(data), seedPackage.sha256, "digest for \(seedPackage.firmwareID)")

            let package = try FirmwarePackage(data: data, url: url)
            try package.verify(expectedSHA256: seedPackage.sha256, expectedSize: seedPackage.size)
            XCTAssertEqual(package.product, seedPackage.product, "product for \(seedPackage.firmwareID)")
            XCTAssertEqual(package.image.count, seedPackage.size - 20)
        }
    }

    func testEveryFirmwareHasUsablePackageMetadata() throws {
        let catalogue = try CatalogueLoader.load()
        for firmware in catalogue.firmwares {
            XCTAssertFalse(firmware.id.isEmpty)
            XCTAssertFalse(firmware.name.isEmpty)
            XCTAssertFalse(firmware.author.isEmpty)
            XCTAssertFalse(firmware.product.isEmpty)
            XCTAssertEqual(firmware.sha256.count, 64, "digest length for \(firmware.id)")
            XCTAssertGreaterThan(firmware.size, 0, "size for \(firmware.id)")
            XCTAssertTrue(firmware.packageURL.hasPrefix("https://"), "package URL for \(firmware.id)")
        }
    }

    func testIdentityMatching() {
        XCTAssertEqual(FM1Identity.parse("FM-1_918")?.model, "FM-1")
        XCTAssertEqual(FM1Identity.parse("FM-1_918")?.version, 918)
        XCTAssertEqual(FM1Identity.parse("ota-FM-1_900")?.isUpdateLoader, true)
        XCTAssertEqual(FM1Identity.parse("ota-FM-1_900")?.hardwareModel, "FM-1")
        XCTAssertEqual(FM1Identity.parse("POCKET FM_015")?.normalizedHardwareModel, "FM-1")
        XCTAssertNil(FM1Identity.parse("nonsense"))
        XCTAssertTrue(FM1Identity.matches(expected: "FM-1_918", actual: "FM-1_918"))
        XCTAssertTrue(FM1Identity.matches(expected: "FM-1_7010303", actual: "FM-1_701"))
        XCTAssertFalse(FM1Identity.matches(expected: "FM-1_918", actual: "FM-1_901"))
        XCTAssertTrue(FM1Identity.parse("ota-FM-1_918")!.loaderIsKnownFamily)
        XCTAssertFalse(FM1Identity.parse("ota-FM-1_015")!.loaderIsKnownFamily)
    }
}

// MARK: - Framing

final class FM1ProtocolTests: XCTestCase {
    func testSevenBitPackingRoundTrips() {
        for length in [0, 1, 2, 6, 7, 8, 14, 15, 16, 100, 512, 620] {
            let bytes = (0..<length).map { UInt8(truncatingIfNeeded: $0 &* 17 &+ 3) }
            let packed = FM1Protocol.pack7(bytes)
            XCTAssertEqual(FM1Protocol.unpack7(packed[...]), bytes, "length \(length)")
            XCTAssertTrue(packed.allSatisfy { $0 < 0x80 }, "packed bytes must be 7-bit")
        }
    }

    func testIdentityFrameParses() throws {
        for text in ["FM-1_918", "ota-FM-1_900", "POCKET FM_015", "FM-1_9010301"] {
            let frame = TestFrames.identity(text)
            let identity = try XCTUnwrap(FM1Protocol.parseIdentity(frame))
            XCTAssertEqual(identity.text, text)
        }
        XCTAssertNil(FM1Protocol.parseIdentity([0x90, 0x40, 0x7f]))
    }

    func testReadRequestParses() throws {
        for address: UInt32 in [0, 512, 0x1234_5678, 0xe000_0000] {
            for length: UInt32 in [0, 1, 512] {
                let frame = TestFrames.readRequest(address: address, length: length, flags: 0x5a)
                let request = try XCTUnwrap(FM1Protocol.parseRequest(frame))
                XCTAssertEqual(request.address, address)
                XCTAssertEqual(request.length, length)
                XCTAssertEqual(request.flags, 0x5a)
            }
        }
        var broken = TestFrames.readRequest(address: 1, length: 1)
        broken[broken.count - 2] ^= 0xff
        XCTAssertNil(FM1Protocol.parseRequest(broken))
    }

    func testResponseRoundTrips() throws {
        let data = (0..<512).map { UInt8(truncatingIfNeeded: $0) }
        let frame = FM1Protocol.response(address: 0xF000_0000, data: data, flags: 7)
        let parsed = try XCTUnwrap(FM1Protocol.parseResponse(frame))
        XCTAssertEqual(parsed.address, 0xF000_0000)
        XCTAssertEqual(parsed.flags, 7)
        XCTAssertEqual(parsed.data, data)

        let ack = FM1Protocol.successResponse(address: 0xE000_0000)
        let parsedAck = try XCTUnwrap(FM1Protocol.parseResponse(ack))
        XCTAssertEqual(parsedAck.address, 0xE000_0000)
        XCTAssertEqual(String(bytes: parsedAck.data.dropLast(), encoding: .utf8), "success")
    }
}

final class MIDISysExTests: XCTestCase {
    func testSysExUMPRoundTrip() {
        for length in [2, 6, 7, 12, 13, 100, 512, 620, 650] {
            var bytes: [UInt8] = [0xf0]
            bytes.append(contentsOf: (0..<(length - 2)).map {
                UInt8(truncatingIfNeeded: ($0 &* 13 &+ 1) & 0x7f)
            })
            bytes.append(0xf7)

            let words = MIDISysEx.words(for: bytes)
            let payloadCount = length - 2
            XCTAssertEqual(words.count, (payloadCount == 0 ? 1 : (payloadCount + 5) / 6) * 2)
            XCTAssertEqual(MIDISysEx.sysExData(from: words), bytes, "length \(length)")
        }
    }

    func testQueryWordsStripDelimiters() {
        let words = MIDISysEx.words(for: FM1Protocol.handshakeQuery)
        XCTAssertEqual(words, [0x30160032, 0x45000000, 0x3032407f, 0x00000000])
    }

    /// A real reply captured from an FM-1 running Felucca, as CoreMIDI delivers
    /// it to a MIDI 1.0 UMP input port. The status bits carry the delimiters.
    func testRealFM1UMPReplyReassembles() throws {
        let words: [UInt32] = [
            0x30160032, 0x45580100,
            0x30260023, 0x4d5a4479,
            0x30261507, 0x0c180000,
            0x30260000, 0x00000000,
            0x30260000, 0x00000000,
            0x30260000, 0x00000000,
            0x30330040, 0x05000000,
        ]
        let message = MIDISysEx.sysExData(from: words)
        XCTAssertEqual(message.first, 0xf0)
        XCTAssertEqual(message.last, 0xf7)
        XCTAssertEqual(message.count, 41)
        let identity = try XCTUnwrap(FM1Protocol.parseIdentity(message))
        XCTAssertEqual(identity.text, "FM-1_900")
    }

    func testTakeMessagesHandlesPartialAndGarbage() {
        var stream: [UInt8] = [0x01, 0x02]
        stream += [0xf0, 0x7d, 0x01, 0xf7]
        stream += [0xf0, 0x7d, 0x02]
        var messages = MIDISysEx.takeMessages(from: &stream)
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages.first, [0xf0, 0x7d, 0x01, 0xf7])
        XCTAssertEqual(stream, [0xf0, 0x7d, 0x02])

        stream += [0x03, 0xf7]
        messages = MIDISysEx.takeMessages(from: &stream)
        XCTAssertEqual(messages, [[0xf0, 0x7d, 0x02, 0x03, 0xf7]])
        XCTAssertTrue(stream.isEmpty)
    }

    func testPackageExtractionIsExact() throws {
        let product = "FM-1_918"
        let imageSize = 20 * 47 + 1024
        let package = TestPackages.synthetic(product: product, imageSize: imageSize)
        XCTAssertEqual(package.product, product)
        XCTAssertEqual(package.image.count, imageSize)

        // Rebuild the expected image independently.
        let expected: [UInt8] = (0..<imageSize).map { UInt8(truncatingIfNeeded: UInt32($0) &* 37 &+ 11) }
        XCTAssertEqual(package.image, expected)
    }
}

final class CoreMIDIHostTests: XCTestCase {
    /// The test host is the sandboxed app. This catches a CoreMIDI client that
    /// cannot be created in the app's runtime, separately from protocol logic.
    func testCoreMIDIClientIsAvailableInAppHost() {
        let client = CoreMIDIClient.shared
        let ports = client.availablePorts()
        print("CoreMIDI diagnostic: \(client.diagnostic); paired ports: \(ports.count)")
        XCTAssertTrue(client.isAvailable, client.diagnostic)
    }
}

final class FM1BackupTests: XCTestCase {
    func testBundledMFlasherHelperRuns() async throws {
        // Proves the signed helper made it into the app bundle, its pinned hash
        // matches, and the CLI can be started from the app host.
        let backend = MFlasherBackend()
        _ = try await backend.find()
    }

    func testBackupMetadataAndDigestVerification() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubBackupTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let image = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        let imageURL = dir.appendingPathComponent("fm1-test.bin")
        let metadataURL = dir.appendingPathComponent("fm1-test.json")
        try image.write(to: imageURL)
        let sha = FirmwarePackage.sha256Hex(image)
        let metadata = """
        {
          "model": "FM-1",
          "bootloader": "stock (M-VAVE)",
          "firmware": "SLOOP 2.8.5",
          "app": "OK",
          "chip key": "0x1234",
          "flash": "0x856014",
          "unit id": "0011223344556677",
          "loader": "test loader",
          "sha256": "\(sha)",
          "saved": "20261227-183359",
          "tool": "test"
        }
        """
        try Data(metadata.utf8).write(to: metadataURL)

        let backup = try FM1Backup(imageURL: imageURL, metadataURL: metadataURL)
        XCTAssertEqual(backup.model, "FM-1")
        XCTAssertEqual(backup.firmware, "SLOOP 2.8.5")
        XCTAssertTrue(backup.isOriginalChip)
        XCTAssertFalse(backup.isNewerChip)
        XCTAssertEqual(backup.flashChipBadge, "Original chip")
        XCTAssertTrue(try backup.verify())

        var changed = image
        changed[10] ^= 0xFF
        try changed.write(to: imageURL)
        XCTAssertFalse(try backup.verify())
    }
}

final class RestoreGuardTests: XCTestCase {
    private func makeBackup(unitID: String = "0011223344556677",
                            flashID: String = "0x856014",
                            model: String = "FM-1") throws -> (FM1Backup, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubRestoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let image = Data(repeating: 0xA5, count: 1_048_576)
        let imageURL = dir.appendingPathComponent("fm1-restore.bin")
        let jsonURL = dir.appendingPathComponent("fm1-restore.json")
        try image.write(to: imageURL)
        let sha = FirmwarePackage.sha256Hex(image)
        let json = """
        {"model":"\(model)","bootloader":"stock (M-VAVE)","firmware":"SLOOP 2.8.5","app":"OK",
         "chip key":"0x1234","flash":"\(flashID)","unit id":"\(unitID)","loader":"test",
         "sha256":"\(sha)","saved":"20261227-183359","tool":"test"}
        """
        try Data(json.utf8).write(to: jsonURL)
        return (try FM1Backup(imageURL: imageURL, metadataURL: jsonURL), dir)
    }

    func testMatchingUnitPasses() throws {
        let (backup, dir) = try makeBackup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let info = MFlasherDeviceInfo(
            model: "FM-1", bootloader: "stock (M-VAVE)", firmware: "SLOOP 2.8.5",
            appStatus: "OK", chipKey: "0x1234", flashID: "0x856014",
            unitID: "0011223344556677", loader: "test"
        )
        XCTAssertNoThrow(try RestoreGuard.validate(backup: backup, info: info))
    }

    func testDifferentUnitIsRefused() throws {
        let (backup, dir) = try makeBackup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let info = MFlasherDeviceInfo(
            model: "FM-1", bootloader: "stock (M-VAVE)", firmware: "SLOOP 2.8.5",
            appStatus: "OK", chipKey: "0x1234", flashID: "0x856014",
            unitID: "8899AABBCCDDEEFF", loader: "test"
        )
        XCTAssertThrowsError(try RestoreGuard.validate(backup: backup, info: info)) { error in
            guard case RestoreGuardError.differentUnit = error else {
                return XCTFail("Expected differentUnit, got \(error)")
            }
        }
    }

    func testDifferentChipIsRefused() throws {
        let (backup, dir) = try makeBackup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let info = MFlasherDeviceInfo(
            model: "FM-1", bootloader: "stock (M-VAVE)", firmware: "SLOOP 2.8.5",
            appStatus: "OK", chipKey: "0x1234", flashID: "0xB36014",
            unitID: "0011223344556677", loader: "test"
        )
        XCTAssertThrowsError(try RestoreGuard.validate(backup: backup, info: info)) { error in
            guard case RestoreGuardError.differentChip = error else {
                return XCTFail("Expected differentChip, got \(error)")
            }
        }
    }

    func testCorruptBackupIsRefused() throws {
        let (backup, dir) = try makeBackup()
        defer { try? FileManager.default.removeItem(at: dir) }
        var image = try Data(contentsOf: backup.imageURL)
        image[100] ^= 0xFF
        try image.write(to: backup.imageURL)
        let info = MFlasherDeviceInfo(
            model: "FM-1", bootloader: "stock (M-VAVE)", firmware: "SLOOP 2.8.5",
            appStatus: "OK", chipKey: "0x1234", flashID: "0x856014",
            unitID: "0011223344556677", loader: "test"
        )
        XCTAssertThrowsError(try RestoreGuard.validate(backup: backup, info: info)) { error in
            guard case RestoreGuardError.digestMismatch = error else {
                return XCTFail("Expected digestMismatch, got \(error)")
            }
        }
    }

    func testMissingImageIsReportedAsUnreadable() throws {
        let (backup, dir) = try makeBackup()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.removeItem(at: backup.imageURL)
        let info = MFlasherDeviceInfo(
            model: "FM-1", bootloader: "stock (M-VAVE)", firmware: "SLOOP 2.8.5",
            appStatus: "OK", chipKey: "0x1234", flashID: "0x856014",
            unitID: "0011223344556677", loader: "test"
        )
        XCTAssertThrowsError(try RestoreGuard.validate(backup: backup, info: info)) { error in
            guard case RestoreGuardError.unreadableBackup = error else {
                return XCTFail("Expected unreadableBackup, got \(error)")
            }
        }
    }

    func testDeviceInfoParsingAndRestoreArguments() throws {
        let output = """
        Connecting to usb:8-59
          model       FM-1
          bootloader  stock (M-VAVE)
          firmware    SLOOP 2.8.5
          app         OK
          chip key    0x980F
          flash       0x856014
          unit id     4150354433333610
          loader      M-Flasher 1.5, CPU at 96 MHz
        """
        let info = try XCTUnwrap(MFlasherDeviceInfo(output: output))
        XCTAssertEqual(info.model, "FM-1")
        XCTAssertEqual(info.flashID, "0x856014")
        XCTAssertEqual(info.unitID, "4150354433333610")
        XCTAssertEqual(info.bootloader, "stock (M-VAVE)")
        XCTAssertEqual(info.firmware, "SLOOP 2.8.5")

        let (backup, dir) = try makeBackup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let args = MFlasherBackend.restoreArguments(backup: backup, devicePath: "usb:8-59")
        XCTAssertEqual(args, [
            "restore", backup.imageURL.path,
            "--device", "usb:8-59",
            "--board", "fm1",
            "--yes",
        ])
        XCTAssertEqual(MFlasherBackend.restartArguments(devicePath: "usb:8-59"), [
            "restart", "--device", "usb:8-59",
        ])
    }
}

@MainActor
final class RestoreSessionMockTests: XCTestCase {
    private actor MockBackend: MFlasherBackendProtocol {
        let info: MFlasherDeviceInfo
        let currentImage: Data
        var restoreCalled = false

        init(info: MFlasherDeviceInfo, currentImage: Data) {
            self.info = info
            self.currentImage = currentImage
        }

        func find() async throws -> [MFlasherUnit] {
            [MFlasherUnit(path: "usb:test", description: "test download mode")]
        }
        func enterDownloadMode(portName: String) async throws -> String { "usb:test" }
        func backup(devicePath: String, directory: URL) async throws -> FM1Backup {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let imageURL = directory.appendingPathComponent("current.bin")
            let jsonURL = directory.appendingPathComponent("current.json")
            try currentImage.write(to: imageURL)
            let sha = FirmwarePackage.sha256Hex(currentImage)
            let json = """
            {"model":"FM-1","bootloader":"stock (M-VAVE)","firmware":"SLOOP 2.8.5","app":"OK",
             "chip key":"0x1234","flash":"0x856014","unit id":"0011223344556677","loader":"test",
             "sha256":"\(sha)","saved":"20261227-183400","tool":"test"}
            """
            try Data(json.utf8).write(to: jsonURL)
            return try FM1Backup(imageURL: imageURL, metadataURL: jsonURL)
        }
        func info(devicePath: String) async throws -> MFlasherDeviceInfo { info }
        func restore(backup: FM1Backup, devicePath: String) async throws -> MFlasherResult {
            restoreCalled = true
            return MFlasherResult(status: 0, stdout: "Restore verified", stderr: "")
        }
        func restart(devicePath: String) async throws -> MFlasherResult {
            MFlasherResult(status: 0, stdout: "", stderr: "")
        }
    }

    private func makeBackup() throws -> (FM1Backup, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubSessionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let image = Data(repeating: 0x5A, count: 1_048_576)
        let imageURL = dir.appendingPathComponent("restore.bin")
        let jsonURL = dir.appendingPathComponent("restore.json")
        try image.write(to: imageURL)
        let sha = FirmwarePackage.sha256Hex(image)
        let json = """
        {"model":"FM-1","bootloader":"stock (M-VAVE)","firmware":"SLOOP 2.8.5","app":"OK",
         "chip key":"0x1234","flash":"0x856014","unit id":"0011223344556677","loader":"test",
         "sha256":"\(sha)","saved":"20261227-183359","tool":"test"}
        """
        try Data(json.utf8).write(to: jsonURL)
        return (try FM1Backup(imageURL: imageURL, metadataURL: jsonURL), dir)
    }

    private func makeStore() throws -> (FM1BackupStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubStoreTests-\(UUID().uuidString)", isDirectory: true)
        let store = FM1BackupStore(directory: dir)
        return (store, dir)
    }

    private var matchingInfo: MFlasherDeviceInfo {
        MFlasherDeviceInfo(
            model: "FM-1", bootloader: "stock (M-VAVE)", firmware: "SLOOP 2.8.5",
            appStatus: "OK", chipKey: "0x1234", flashID: "0x856014",
            unitID: "0011223344556677", loader: "test"
        )
    }

    func testReadOnlyPreflightThenConfirmedRestore() async throws {
        let (backup, dir) = try makeBackup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (store, storeDir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }

        // The live unit differs from the backup by every sector.
        let backend = MockBackend(info: matchingInfo, currentImage: Data(repeating: 0x6B, count: 1_048_576))
        let monitor = DeviceMonitor(source: CoreMIDIDeviceSource())
        let session = RestoreSession(backend: backend, monitor: monitor, store: store)

        session.start(backup: backup, portName: nil)
        try await waitUntil { session.stage == .ready || session.stage == .failed }
        XCTAssertEqual(session.stage, .ready)
        XCTAssertEqual(session.diff?.isIdentical, false)
        XCTAssertEqual(session.diff?.changedSectorCount, 256)
        let wroteDuringPreflight = await backend.restoreCalled
        XCTAssertFalse(wroteDuringPreflight, "a pre-flight must not write")

        session.confirmRestore()
        try await waitUntil { session.stage == .success || session.stage == .failed }
        XCTAssertEqual(session.stage, .success)
        let wroteAfterConfirmation = await backend.restoreCalled
        XCTAssertTrue(wroteAfterConfirmation)
        XCTAssertEqual(store.backups.count, 1, "the pre-restore snapshot must be preserved")
        XCTAssertTrue(store.verified.contains(store.backups[0].id))
        session.abort()
    }

    func testIdenticalFlashOffersNoWrite() async throws {
        let (backup, dir) = try makeBackup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (store, storeDir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let current = try Data(contentsOf: backup.imageURL)

        let backend = MockBackend(info: matchingInfo, currentImage: current)
        let monitor = DeviceMonitor(source: CoreMIDIDeviceSource())
        let session = RestoreSession(backend: backend, monitor: monitor, store: store)

        session.start(backup: backup, portName: nil)
        try await waitUntil { session.stage == .ready || session.stage == .failed }
        XCTAssertEqual(session.stage, .ready)
        XCTAssertEqual(session.diff?.isIdentical, true)
        XCTAssertEqual(session.diff?.changedSectorCount, 0)
        let wrote = await backend.restoreCalled
        XCTAssertFalse(wrote)
        XCTAssertTrue(store.backups.isEmpty, "an identical preview must not create a snapshot")
        session.abort()
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<150 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("timed out waiting for the restore session")
    }
}

final class FlashDiffTests: XCTestCase {
    func testIdenticalImagesHaveNoChanges() {
        let image = Data(repeating: 0, count: 1_048_576)
        let diff = FlashDiff(current: image, target: image)
        XCTAssertTrue(diff.isIdentical)
        XCTAssertEqual(diff.changedSectorCount, 0)
        XCTAssertEqual(diff.sectorCount, 256)
    }

    func testChangedSectorsAndRegions() {
        var current = Data(repeating: 0, count: 1_048_576)
        var target = current
        // Sector 4 is the first firmware sector; sector 255 is factory/MAC.
        current[4 * 4096 + 10] = 0x11
        target[4 * 4096 + 10] = 0x22
        current[255 * 4096 + 1] = 0x33
        target[255 * 4096 + 1] = 0x44

        let diff = FlashDiff(current: current, target: target)
        XCTAssertFalse(diff.isIdentical)
        XCTAssertEqual(diff.changedSectors, [4, 255])
        XCTAssertEqual(diff.changedSectorCount, 2)

        let regions = Dictionary(uniqueKeysWithValues: diff.regionDiffs.map { ($0.region.name, $0) })
        XCTAssertEqual(regions["Firmware application"]?.changedSectors, 1)
        XCTAssertEqual(regions["Factory / MAC"]?.changedSectors, 1)
        XCTAssertEqual(regions["Boot area"]?.changedSectors, 0)
        XCTAssertEqual(regions["Saved data"]?.changedSectors, 0)
    }

    func testRegionsCoverTheWholeFlash() {
        let diff = FlashDiff(current: Data(count: 1_048_576), target: Data(count: 1_048_576))
        XCTAssertEqual(diff.regionDiffs.reduce(0) { $0 + $1.totalSectors }, 256)
        XCTAssertEqual(diff.regionDiffs.reduce(0) { $0 + $1.region.range.count }, 1_048_576)
    }
}

@MainActor
final class UnitTests: XCTestCase {
    private func makeBackup(in parent: URL, unitID: String, saved: String, flashID: String = "0x856014", fill: UInt8 = 0x5A) throws -> FM1Backup {
        let dir = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let image = Data(repeating: fill, count: 1_048_576)
        let imageURL = dir.appendingPathComponent("unit-\(saved).bin")
        let jsonURL = dir.appendingPathComponent("unit-\(saved).json")
        try image.write(to: imageURL)
        let sha = FirmwarePackage.sha256Hex(image)
        let json = """
        {"model":"FM-1","bootloader":"stock (M-VAVE)","firmware":"SLOOP 2.8.5","app":"OK",
         "chip key":"0x1234","flash":"\(flashID)","unit id":"\(unitID)","loader":"test",
         "sha256":"\(sha)","saved":"\(saved)","tool":"test"}
        """
        try Data(json.utf8).write(to: jsonURL)
        return try FM1Backup(imageURL: imageURL, metadataURL: jsonURL)
    }

    func testUnitRegistryPersistsLabelsAndEvents() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubUnitRegistry-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("units.json")

        let first = UnitRegistry(fileURL: file)
        first.setLabel("Studio FM-1", for: "0011223344556677")
        first.record(UnitEvent(
            unitID: "0011223344556677",
            kind: .install,
            title: "Installed SLOOP",
            detail: "FM-1 · 1.5.0"
        ))
        XCTAssertEqual(first.label(for: "0011223344556677"), "Studio FM-1")
        XCTAssertEqual(first.events(for: "0011223344556677").count, 1)

        let second = UnitRegistry(fileURL: file)
        XCTAssertEqual(second.label(for: "0011223344556677"), "Studio FM-1")
        XCTAssertEqual(second.events(for: "0011223344556677").first?.title, "Installed SLOOP")
    }

    func testBackupsAreGroupedByFactoryUnitID() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubUnits-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let a1 = try makeBackup(in: root, unitID: "AAAA000000000001", saved: "20261227-100000", fill: 0x11)
        let a2 = try makeBackup(in: root, unitID: "AAAA000000000001", saved: "20261227-110000", fill: 0x12)
        let b1 = try makeBackup(in: root, unitID: "BBBB000000000002", saved: "20261227-120000", fill: 0x21)

        let profiles = UnitProfile.group(
            backups: [a2, b1, a1],
            labels: ["AAAA000000000001": "Studio FM-1"],
            events: [
                UnitEvent(unitID: "AAAA000000000001", kind: .restore, title: "Restored", detail: "test"),
            ],
            verifiedIDs: [a2.id, a1.id, b1.id]
        )

        XCTAssertEqual(profiles.count, 2)
        let a = try XCTUnwrap(profiles.first(where: { $0.unitID == "AAAA000000000001" }))
        XCTAssertEqual(a.displayName, "Studio FM-1")
        XCTAssertEqual(a.backupCount, 2)
        XCTAssertEqual(a.verifiedCount, 2)
        XCTAssertEqual(a.firmware, "SLOOP 2.8.5")
        XCTAssertEqual(a.events.first?.title, "Restored")
        XCTAssertEqual(a.latestBackup?.imageURL, a2.imageURL)

        let b = try XCTUnwrap(profiles.first(where: { $0.unitID == "BBBB000000000002" }))
        XCTAssertEqual(b.displayName, "FM-1 000002")
        XCTAssertEqual(b.backupCount, 1)
    }

    func testUnitGroupExcludesUnknownIDsFromKnownProfiles() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubUnitsUnknown-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let unknown = try makeBackup(in: root, unitID: "—", saved: "20261227-090000")

        let profiles = UnitProfile.group(
            backups: [unknown],
            labels: [:],
            events: [],
            verifiedIDs: [unknown.id]
        )
        XCTAssertEqual(profiles.count, 1)
        XCTAssertEqual(profiles[0].unitID, "unknown")
        XCTAssertFalse(profiles[0].isKnown)
        XCTAssertFalse(profiles[0].displayName == "Studio FM-1")
    }
}

@MainActor
final class BackupVaultTests: XCTestCase {
    private func makePair(in directory: URL, name: String, fill: UInt8 = 0x5A, unitID: String = "0011223344556677") throws -> (URL, URL) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let image = Data(repeating: fill, count: 1_048_576)
        let bin = directory.appendingPathComponent(name + ".bin")
        let json = directory.appendingPathComponent(name + ".json")
        try image.write(to: bin)
        let sha = FirmwarePackage.sha256Hex(image)
        let metadata = """
        {"model":"FM-1","bootloader":"stock (M-VAVE)","firmware":"SLOOP 2.8.5","app":"OK",
         "chip key":"0x1234","flash":"0x856014","unit id":"\(unitID)","loader":"test",
         "sha256":"\(sha)","saved":"20261227-183359","tool":"test"}
        """
        try Data(metadata.utf8).write(to: json)
        return (bin, json)
    }

    private func makeStore() throws -> (FM1BackupStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubVaultStore-\(UUID().uuidString)", isDirectory: true)
        return (FM1BackupStore(directory: dir), dir)
    }

    private func makeSource() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubVaultSource-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testImportPairCopiesVerifiesAndSkipsDuplicate() throws {
        let source = try makeSource()
        defer { try? FileManager.default.removeItem(at: source) }
        let (store, storeDir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let (bin, json) = try makePair(in: source, name: "fm1-import")

        let first = store.importBackups(from: [bin, json])
        XCTAssertEqual(first.imported.count, 1)
        XCTAssertTrue(first.failures.isEmpty)
        XCTAssertEqual(store.backups.count, 1)
        XCTAssertTrue(store.verified.contains(store.backups[0].id))
        XCTAssertEqual(store.backups[0].unitID, "0011223344556677")
        XCTAssertTrue(FileManager.default.fileExists(atPath: bin.path), "the source must remain")

        let second = store.importBackups(from: [bin, json])
        XCTAssertEqual(second.imported.count, 0)
        XCTAssertEqual(second.duplicates.count, 1)
        XCTAssertEqual(store.backups.count, 1)
    }

    func testImportSingleJSONFindsItsSibling() throws {
        let source = try makeSource()
        defer { try? FileManager.default.removeItem(at: source) }
        let (store, storeDir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let (_, json) = try makePair(in: source, name: "fm1-sibling")

        let report = store.importBackups(from: [json])
        XCTAssertEqual(report.imported.count, 1)
        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertEqual(store.backups.count, 1)
    }

    func testCorruptPairIsRejectedAndNotCopied() throws {
        let source = try makeSource()
        defer { try? FileManager.default.removeItem(at: source) }
        let (store, storeDir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let (bin, json) = try makePair(in: source, name: "fm1-corrupt")
        var data = try Data(contentsOf: bin)
        data[10] ^= 0xFF
        try data.write(to: bin)

        let report = store.importBackups(from: [bin, json])
        XCTAssertEqual(report.imported.count, 0)
        XCTAssertEqual(report.failures.count, 1)
        XCTAssertTrue(store.backups.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: storeDir.path).filter { $0.hasSuffix(".bin") }.count, 0)
    }

    func testExportCopiesPairAndLeavesLibraryUntouched() throws {
        let source = try makeSource()
        defer { try? FileManager.default.removeItem(at: source) }
        let (store, storeDir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let (bin, json) = try makePair(in: source, name: "fm1-export")
        XCTAssertEqual(store.importBackups(from: [bin, json]).imported.count, 1)
        let libraryBackup = try XCTUnwrap(store.backups.first)
        let originalBin = try Data(contentsOf: libraryBackup.imageURL)

        let destination = source.appendingPathComponent("exported", isDirectory: true)
        let exported = try store.export(libraryBackup, to: destination)
        XCTAssertEqual(exported.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: exported[0].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: exported[1].path))
        XCTAssertEqual(try Data(contentsOf: exported[0]), originalBin)
        XCTAssertEqual(try Data(contentsOf: libraryBackup.imageURL), originalBin)
    }

    func testVerifyAllReportsFailuresAndDuplicateIDs() throws {
        let source = try makeSource()
        defer { try? FileManager.default.removeItem(at: source) }
        let (store, storeDir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let (bin1, json1) = try makePair(in: source, name: "fm1-a", fill: 0x11)
        let (bin2, json2) = try makePair(in: source, name: "fm1-b", fill: 0x22)
        _ = store.importBackups(from: [bin1, json1, bin2, json2])
        XCTAssertEqual(store.backups.count, 2)
        XCTAssertTrue(store.duplicateIDs.isEmpty)

        // Make the two library images identical without changing their metadata:
        // this is only a duplicate/storage test, not an import path.
        let data = try Data(contentsOf: store.backups[0].imageURL)
        try data.write(to: store.backups[1].imageURL)
        let result = store.verifyAll()
        XCTAssertEqual(result.verified, 1)
        XCTAssertEqual(result.failed, 1)

        // Duplicate detection is based on metadata digest. Copy a good pair
        // directly in the library to simulate an older duplicated vault.
        let good = try XCTUnwrap(store.backups.first(where: { store.verified.contains($0.id) }))
        let duplicateBin = store.directory.appendingPathComponent("duplicate-a.bin")
        let duplicateJSON = store.directory.appendingPathComponent("duplicate-a.json")
        try FileManager.default.copyItem(at: good.imageURL, to: duplicateBin)
        try FileManager.default.copyItem(at: good.metadataURL, to: duplicateJSON)
        store.refresh()
        XCTAssertEqual(store.duplicateIDs.count, 2)
        XCTAssertGreaterThan(store.totalSize, 0)
    }
}

@MainActor
final class FavoritesAndCompatibilityTests: XCTestCase {
    func testFavoritesPersistFirmwareAndMaker() throws {
        let catalogue = try CatalogueLoader.load()
        let firmware = try XCTUnwrap(catalogue.firmwares.first(where: { !$0.author.isEmpty }))
        let suite = "FirmwareHubFavoritesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = FavoritesStore(defaults: defaults)
        XCTAssertFalse(first.isFavorite(firmware))
        first.toggle(firmware)
        XCTAssertTrue(first.isFavorite(firmware))
        first.toggleAuthor(firmware.author)
        XCTAssertTrue(first.isFavoriteAuthor(firmware.author))

        let second = FavoritesStore(defaults: defaults)
        XCTAssertTrue(second.isFavorite(firmware))
        XCTAssertTrue(second.isFavoriteAuthor(firmware.author))

        second.toggle(firmware)
        XCTAssertTrue(second.isFavoriteAuthor(firmware.author))
        XCTAssertTrue(second.isFavorite(firmware), "watching the maker still includes this firmware")
    }

    func testCompatibilityUsesDetectedChip() {
        let oldOnNewer = PackageCompatibility.forCatalogue(
            chip: "old",
            product: "FM-1_900",
            packageProduct: "FM-1_900",
            requiresMbootloader: false,
            detectedFlashID: "0xB36014"
        )
        guard case .blocked = oldOnNewer else {
            return XCTFail("old-only firmware on a newer chip must be blocked")
        }

        let oldUnknown = PackageCompatibility.forCatalogue(
            chip: "old",
            product: "FM-1_900",
            packageProduct: "FM-1_900",
            requiresMbootloader: false,
            detectedFlashID: nil
        )
        guard case .caution = oldUnknown else {
            return XCTFail("old-only firmware with an unknown chip must be a caution")
        }

        let newOnNewer = PackageCompatibility.forCatalogue(
            chip: "new",
            product: "FM-1_918",
            packageProduct: "FM-1_918",
            requiresMbootloader: false,
            detectedFlashID: "0xB36014"
        )
        guard case .compatible = newOnNewer else {
            return XCTFail("newer-chip firmware must be compatible")
        }

        let productMismatch = PackageCompatibility.forCatalogue(
            chip: "new",
            product: "FM-1_900",
            packageProduct: "FM-1_918",
            requiresMbootloader: false,
            detectedFlashID: "0x856014"
        )
        guard case .blocked = productMismatch else {
            return XCTFail("a product mismatch must be blocked")
        }

        let mboot = PackageCompatibility.forCatalogue(
            chip: "new",
            product: "FM-1_900",
            packageProduct: "FM-1_900",
            requiresMbootloader: true,
            detectedFlashID: "0x856014"
        )
        guard case .caution = mboot else {
            return XCTFail("m-bootloader requirement must be a caution")
        }
    }
}

final class CatalogueRefreshTests: XCTestCase {
    private var rawCatalogueURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("tools/source/catalog-2026-12-27.json")
    }

    func testRawHubCatalogueNormalizes() throws {
        let data = try Data(contentsOf: rawCatalogueURL)
        let (catalogue, normalized) = try CatalogueRemoteNormalizer.normalize(data, snapshotOverride: "2026-12-27")
        XCTAssertEqual(catalogue.firmwares.count, 613)
        XCTAssertEqual(catalogue.firmwares.filter { $0.manualURLValue != nil }.count, 305)
        XCTAssertEqual(catalogue.source.name, "The Firmware Hub")
        XCTAssertEqual(catalogue.source.license, "CC-BY-4.0")
        XCTAssertEqual(catalogue.firmwares.first?.id, "zp12")
        XCTAssertFalse(catalogue.source.attribution.isEmpty)
        XCTAssertNotNil(catalogue.stock)
        XCTAssertNoThrow(try JSONDecoder().decode(Catalogue.self, from: normalized))
    }

    func testBundledCatalogueIncludesMakerGuides() throws {
        let catalogue = try CatalogueLoader.load()
        let withGuides = catalogue.firmwares.filter { $0.manualURLValue != nil }
        XCTAssertEqual(withGuides.count, 305)
        XCTAssertNotNil(catalogue.firmwares.first(where: { $0.id == "jekyllhyde" })?.manualURLValue)
    }

    func testDuplicateFirmwareIDsAreRejected() throws {
        var root = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(contentsOf: rawCatalogueURL)) as? [String: Any]
        )
        var firmwares = try XCTUnwrap(root["firmwares"] as? [[String: Any]])
        firmwares.append(firmwares[0])
        root["firmwares"] = firmwares
        let data = try JSONSerialization.data(withJSONObject: root)

        XCTAssertThrowsError(
            try CatalogueRemoteNormalizer.normalize(data, snapshotOverride: "2026-12-27")
        )
    }

    func testMakerReleasePagesNeverUseHub() throws {
        let catalogue = try CatalogueLoader.load()
        let felucca = try XCTUnwrap(catalogue.firmwares.first(where: { $0.id == "felucca" }))
        XCTAssertTrue(felucca.hasResolvableMakerRelease)
        XCTAssertEqual(felucca.makerReleasePage?.host, "github.com")

        let zp12 = try XCTUnwrap(catalogue.firmwares.first(where: { $0.id == "zp12" }))
        XCTAssertFalse(zp12.hasResolvableMakerRelease, "a non-GitHub maker must not be guessed")
        XCTAssertEqual(zp12.makerReleasePage?.host, "zp12.designburgapps.com")

        let pages = catalogue.firmwares.compactMap(\.makerReleasePage)
        XCTAssertGreaterThan(pages.count, 500)
        for url in pages {
            XCTAssertFalse(url.host?.contains("thefirmwarehub.com") == true)
        }
    }

    func testAppIdentityCopyPreservesSourceAndExistingDestination() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FM1CompanionIdentity-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appendingPathComponent("old", isDirectory: true)
        let new = root.appendingPathComponent("new", isDirectory: true)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("backup".utf8).write(to: old.appendingPathComponent("backup.bin"))
        try Data("new".utf8).write(to: new.appendingPathComponent("existing.txt"))

        try AppIdentity.copyMissingItems(from: old, to: new)
        XCTAssertTrue(FileManager.default.fileExists(atPath: new.appendingPathComponent("backup.bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.appendingPathComponent("backup.bin").path))
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("existing.txt")), "new")
    }
}

@MainActor
final class OfflineQueueAndChangesTests: XCTestCase {
    func testOfflineQueuePersistsAndCompletes() throws {
        let suite = "FM1CompanionQueueTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let queue = OfflineDownloadQueue(defaults: defaults)
        XCTAssertEqual(queue.enqueue(["a", "b", "a"]), 2)
        XCTAssertEqual(queue.count, 2)
        queue.markActive("a")
        queue.complete("a")
        XCTAssertEqual(queue.count, 1)
        XCTAssertNil(queue.activeID)

        let reloaded = OfflineDownloadQueue(defaults: defaults)
        XCTAssertEqual(reloaded.ids, ["b"])
        reloaded.clear()
        XCTAssertTrue(reloaded.isEmpty)
    }

    func testCatalogueChangesPersist() throws {
        let suite = "FM1CompanionChangesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let changes = CatalogueChanges(
            newIDs: ["new-a"],
            updatedIDs: ["updated-b"],
            checkedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        changes.save(to: defaults)
        let loaded = try XCTUnwrap(CatalogueChanges.load(from: defaults))
        XCTAssertEqual(loaded.newIDs, ["new-a"])
        XCTAssertEqual(loaded.updatedIDs, ["updated-b"])
        XCTAssertEqual(loaded.total, 2)
        CatalogueChanges.clear(from: defaults)
        XCTAssertNil(CatalogueChanges.load(from: defaults))
    }

    func testCatalogueDiffFindsNewAndUpdated() throws {
        let old = try CatalogueLoader.load()
        let oldURL = try TestResources.url("catalog.json")
        let data = try Data(contentsOf: oldURL)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var firmwares = try XCTUnwrap(root["firmwares"] as? [[String: Any]])
        let firstID = try XCTUnwrap(firmwares.first?["id"] as? String)
        firmwares[0]["sha256"] = "0000000000000000000000000000000000000000000000000000000000000000"
        firmwares[0]["version"] = "changed-version"
        var added = firmwares[0]
        added["id"] = "new-test-firmware"
        added["name"] = "New test firmware"
        firmwares.append(added)
        root["firmwares"] = firmwares
        let newData = try JSONSerialization.data(withJSONObject: root)
        let new = try JSONDecoder().decode(Catalogue.self, from: newData)

        let changes = CatalogueChanges.compare(old: old, new: new)
        XCTAssertTrue(changes.newIDs.contains("new-test-firmware"))
        XCTAssertTrue(changes.updatedIDs.contains(firstID))
        XCTAssertEqual(changes.checkedAt.timeIntervalSinceNow, 0, accuracy: 5)
    }
}

final class PackageReleaseResolverTests: XCTestCase {
    func testReleaseHTMLParsesExactDigestAndURL() throws {
        let html = """
        <a href="/echoe/argo_fm1/releases/download/v1.9.3/argo-1.9.3.fwsc">argo-1.9.3.fwsc</a>
        <span>sha256:d008bfdff7754b117bb767cb2552f09edcb0a970162bc90ffaf3d52efb8557c2</span>
        <a href="/echoe/argo_fm1/releases/download/v1.9.3/SHA256SUMS">SHA256SUMS</a>
        """
        let assets = try PackageReleaseResolver.parseAssets(
            from: Data(html.utf8),
            pageURL: URL(string: "https://github.com/echoe/argo_fm1/releases/expanded_assets/v1.9.3")!
        )
        XCTAssertEqual(assets.count, 1)
        XCTAssertEqual(assets.first?.url.lastPathComponent, "argo-1.9.3.fwsc")
        XCTAssertEqual(assets.first?.sha256, "d008bfdff7754b117bb767cb2552f09edcb0a970162bc90ffaf3d52efb8557c2")
    }

    func testReleaseHTMLWithoutDigestIsNotAccepted() throws {
        let html = """
        <a href="/maker/repo/releases/download/v1/a.fwsc">a.fwsc</a>
        """
        let assets = try PackageReleaseResolver.parseAssets(
            from: Data(html.utf8),
            pageURL: URL(string: "https://github.com/maker/repo/releases/expanded_assets/v1")!
        )
        XCTAssertTrue(assets.isEmpty)
    }

    func testReleaseHTMLKeepsSeveralAssetsForExplicitMatching() throws {
        let html = """
        <a href="/maker/repo/releases/download/v1/a.fwsc">a.fwsc</a>
        <span>sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa</span>
        <a href="/maker/repo/releases/download/v1/b.fwsc">b.fwsc</a>
        <span>sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb</span>
        """
        let assets = try PackageReleaseResolver.parseAssets(
            from: Data(html.utf8),
            pageURL: URL(string: "https://github.com/maker/repo/releases/expanded_assets/v1")!
        )
        XCTAssertEqual(assets.map(\.url.lastPathComponent), ["a.fwsc", "b.fwsc"])
    }
}

final class FirmwareSuggestionTests: XCTestCase {
    func testSuggestionsRespectNewerChipAndFavorites() throws {
        let catalogue = try CatalogueLoader.load()
        let favorite = try XCTUnwrap(
            catalogue.firmwares.first(where: { $0.isInstallable && $0.supportsNewChip && !$0.hasChipUncertainty })
        )
        let oldChipOnly = try XCTUnwrap(catalogue.firmwares.first(where: { $0.hasChipCaveat && $0.isInstallable }))

        let suggestions = FirmwareSuggestions.make(
            firmwares: catalogue.firmwares,
            favoriteIDs: [favorite.id],
            favoriteAuthors: [],
            localIDs: [favorite.id],
            detectedFlashID: "0xB36014",
            referenceDate: Date()
        )

        XCTAssertTrue(suggestions.contains(where: { $0.firmware.id == favorite.id }))
        XCTAssertFalse(suggestions.contains(where: { $0.firmware.id == oldChipOnly.id }))
        XCTAssertFalse(suggestions.contains(where: { $0.firmware.hasChipCaveat }))
        XCTAssertTrue(suggestions.allSatisfy { !$0.reason.isEmpty })
        XCTAssertLessThanOrEqual(suggestions.count, 3)
        XCTAssertEqual(Set(suggestions.map(\.id)).count, suggestions.count)
    }

    func testSuggestionsAreLimitedAndDiverseWhenPossible() throws {
        let catalogue = try CatalogueLoader.load()
        let suggestions = FirmwareSuggestions.make(
            firmwares: catalogue.firmwares,
            favoriteIDs: [],
            favoriteAuthors: [],
            localIDs: Set(catalogue.firmwares.filter(\.isInstallable).prefix(30).map(\.id)),
            detectedFlashID: nil,
            referenceDate: Date(),
            limit: 3
        )
        XCTAssertEqual(suggestions.count, 3)
        XCTAssertEqual(Set(suggestions.map(\.id)).count, 3)
        XCTAssertGreaterThanOrEqual(Set(suggestions.map { $0.firmware.kind }).count, 2)
    }

    func testSuggestionsEmptyWhenNoCandidatesFit() {
        XCTAssertTrue(
            FirmwareSuggestions.make(
                firmwares: [],
                favoriteIDs: [],
                favoriteAuthors: [],
                localIDs: [],
                detectedFlashID: nil,
                referenceDate: nil
            ).isEmpty
        )
    }
}

final class FirmwareDownloadStatusTests: XCTestCase {
    func testEveryDownloadStateHasADistinctTitleAndIcon() {
        let states: [FirmwareDownloadStatus] = [
            .bundled, .downloaded, .imported, .notDownloaded, .pending, .downloading, .failed("network")
        ]
        XCTAssertEqual(Set(states.map(\.title)).count, states.count)
        XCTAssertEqual(Set(states.map(\.icon)).count, states.count)
        XCTAssertTrue(states.allSatisfy { !$0.title.isEmpty && !$0.icon.isEmpty })
    }

    func testFailureAndPendingCarryUsefulHelp() {
        XCTAssertEqual(FirmwareDownloadStatus.failed("network").help, "network")
        XCTAssertNotNil(FirmwareDownloadStatus.pending.help)
        XCTAssertNotNil(FirmwareDownloadStatus.notDownloaded.help)
        XCTAssertTrue(FirmwareDownloadStatus.downloading.isDownloading)
    }
}

final class DownloadRetryPolicyTests: XCTestCase {
    func testTransientErrorsAreRetryable() {
        XCTAssertTrue(DownloadRetryPolicy.shouldRetry(URLError(.timedOut)))
        XCTAssertTrue(DownloadRetryPolicy.shouldRetry(PackageStoreError.httpStatus(429, "Test")))
        XCTAssertTrue(DownloadRetryPolicy.shouldRetry(PackageStoreError.httpStatus(503, "Test")))
        XCTAssertTrue(DownloadRetryPolicy.shouldRetry(PackageReleaseError.releasePageUnavailable("timed out")))
        XCTAssertEqual(FM1Identity.matches(expected: "FM-1_918", actual: "FM-1_918"), true)
        XCTAssertEqual(FM1Identity.matches(expected: "FM-1_910", actual: "FM-1_91061"), false)
        XCTAssertTrue(DownloadRetryPolicy.shouldRetry(PackageReleaseError.releasePageUnavailable("HTTP 503")))
    }

    func testPermanentErrorsAreNotRetryable() {
        XCTAssertFalse(DownloadRetryPolicy.shouldRetry(PackageStoreError.noMakerRelease("Test", nil)))
        XCTAssertFalse(DownloadRetryPolicy.shouldRetry(PackageStoreError.httpStatus(404, "Test")))
        XCTAssertFalse(DownloadRetryPolicy.shouldRetry(PackageReleaseError.releasePageUnavailable("HTTP 404 from the maker")))
        XCTAssertFalse(DownloadRetryPolicy.shouldRetry(PackageReleaseError.noGitHubRelease))
        XCTAssertFalse(DownloadRetryPolicy.shouldRetry(URLError(.unsupportedURL)))
        XCTAssertFalse(DownloadRetryPolicy.shouldRetry(CancellationError()))
        XCTAssertFalse(DownloadRetryPolicy.shouldRetry(URLError(.cancelled)))
        XCTAssertFalse(DownloadRetryPolicy.shouldRetry(FirmwarePackageError.digestMismatch(expected: "a", actual: "b")))
    }
}

@MainActor
final class DownloadQueueRotationTests: XCTestCase {
    func testTransientFailureMovesToTheBack() {
        let defaults = UserDefaults(suiteName: "DownloadQueueRotationTests-\(UUID().uuidString)")!
        let queue = OfflineDownloadQueue(defaults: defaults)
        queue.enqueue(["one", "two", "three"])
        queue.markActive("one")
        queue.fail("timed out")
        queue.moveToEnd("one")
        XCTAssertEqual(queue.ids, ["two", "three", "one"])
        XCTAssertNil(queue.activeID)
    }
}

final class DownloadIssueTests: XCTestCase {
    func testIssueRoundTripsForPersistence() throws {
        let issue = DownloadIssue(
            firmwareID: "demo",
            name: "Demo",
            version: "1.0",
            message: "HTTP 404",
            releasePage: "https://example.com/releases/tag/v1.0",
            attemptedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let data = try JSONEncoder().encode([issue])
        let decoded = try JSONDecoder().decode([DownloadIssue].self, from: data)
        XCTAssertEqual(decoded, [issue])
        XCTAssertEqual(decoded[0].releaseURL?.absoluteString, issue.releasePage)
    }
}

@MainActor
final class FullFlashBackupGateTests: XCTestCase {
    func testShortVerifiedDigestIsNotACountedFullFlashBackup() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubShortBackup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let image = Data(repeating: 0xA5, count: 4_096)
        let imageURL = dir.appendingPathComponent("short.bin")
        let jsonURL = dir.appendingPathComponent("short.json")
        try image.write(to: imageURL)
        let sha = FirmwarePackage.sha256Hex(image)
        let json = """
        {"model":"FM-1","bootloader":"stock","firmware":"SLOOP","app":"OK",
         "chip key":"0x1234","flash":"0x856014","unit id":"0011223344556677",
         "loader":"test","sha256":"\(sha)","saved":"20261227-183359"}
        """
        try Data(json.utf8).write(to: jsonURL)

        let store = FM1BackupStore(directory: dir)
        let backup = try XCTUnwrap(store.backups.first)
        XCTAssertFalse(backup.isFullFlashSize)
        XCTAssertTrue(store.verifiedFullFlashBackups.isEmpty)
        XCTAssertFalse(store.hasVerifiedFullFlashBackup(for: "0011223344556677"))
        XCTAssertFalse(store.verify(backup))
        XCTAssertTrue(store.verifiedFullFlashBackups.isEmpty)
    }

    func testFullBackupOnlyProtectsItsOwnUnit() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirmwareHubUnitBackup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let image = Data(repeating: 0x5A, count: 1_048_576)
        let imageURL = dir.appendingPathComponent("unit-a.bin")
        let jsonURL = dir.appendingPathComponent("unit-a.json")
        try image.write(to: imageURL)
        let sha = FirmwarePackage.sha256Hex(image)
        let json = """
        {"model":"FM-1","bootloader":"stock","firmware":"SLOOP","app":"OK",
         "chip key":"0x1234","flash":"0x856014","unit id":"0011223344556677",
         "loader":"test","sha256":"\(sha)","saved":"20261227-183359"}
        """
        try Data(json.utf8).write(to: jsonURL)

        let store = FM1BackupStore(directory: dir)
        XCTAssertEqual(store.verifiedFullFlashBackups.count, 1)
        XCTAssertTrue(store.hasVerifiedFullFlashBackup(for: "0011223344556677"))
        XCTAssertFalse(store.hasVerifiedFullFlashBackup(for: "8899AABBCCDDEEFF"))
    }
}

@MainActor
final class ManualCacheTests: XCTestCase {
    func testHTMLExtractionKeepsGuideText() throws {
        let html = "<html><body><h1>Getting started</h1><p>Hold OCT and turn the encoder.</p></body></html>"
        let text = try ManualCache.extractedText(
            from: Data(html.utf8),
            contentType: "text/html; charset=utf-8",
            url: URL(string: "https://example.com/guide")!
        )
        XCTAssertTrue(text.contains("Getting started"))
        XCTAssertTrue(text.contains("Hold OCT"))
    }

    func testGitHubBlobLinksUseRawContent() {
        let blob = URL(string: "https://github.com/maker/repo/blob/main/docs/GUIDE.md")!
        let raw = ManualCache.readableURL(blob)
        XCTAssertEqual(raw.host, "raw.githubusercontent.com")
        XCTAssertEqual(raw.path, "/maker/repo/main/docs/GUIDE.md")
    }

    func testBundledMakerGuideIsReadableOffline() throws {
        let catalogue = try CatalogueLoader.load()
        let firmware = try XCTUnwrap(catalogue.firmwares.first(where: { $0.id == "bubba" }))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FM1BundledManual-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let cache = ManualCache(directory: directory)
        let text = try XCTUnwrap(cache.cachedText(for: firmware))
        XCTAssertTrue(text.contains("Source: https://erbubar23.github.io/bubba-machine/"))
        XCTAssertTrue(text.localizedCaseInsensitiveContains("Bubba"))
        XCTAssertEqual(cache.state(for: firmware), .cached)
    }
}
