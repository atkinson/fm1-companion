import XCTest
@testable import FM1Companion

final class FM1InstallerSimulationTests: XCTestCase {
    private func fastTimeouts() -> FM1Timeouts {
        var timeouts = FM1Timeouts()
        timeouts.handshake = 0.05
        timeouts.handshakeAttempts = 1
        timeouts.stageSettle = 0
        timeouts.stageIdle = 0.4
        timeouts.loaderDelay = 0
        timeouts.loaderWait = 0.6
        timeouts.writeSettle = 0
        timeouts.writeIdle = 0.6
        timeouts.rebootDelay = 0
        timeouts.returnWait = 0.6
        timeouts.returnMatchWait = 0.15
        timeouts.retryInterval = 0.01
        timeouts.readChunk = 0.03
        timeouts.responseGap = 0
        return timeouts
    }

    private func makePackage(product: String = "FM-1_918") -> FirmwarePackage {
        TestPackages.synthetic(product: product)
    }

    private func install(
        _ source: SimulatedFM1DeviceSource,
        _ package: FirmwarePackage,
        allowForeignLoader: Bool = false
    ) async throws -> FM1InstallResult {
        let updater = FM1Updater(
            source: source,
            timeouts: fastTimeouts(),
            sleeper: ImmediateSleeper(),
            allowForeignLoader: allowForeignLoader
        )
        return try await updater.install(package)
    }

    func testFullInstallStagesThenWritesExactImage() async throws {
        let package = makePackage()
        let source = SimulatedFM1DeviceSource(package: package)

        let result = try await install(source, package)

        XCTAssertEqual(result.identity, "FM-1_918")
        XCTAssertFalse(result.resumed)
        XCTAssertEqual(result.servedReads, 12 + 32)
        XCTAssertEqual(source.upgradeCount, 2)
        XCTAssertEqual(source.stageRequests, 12)
        XCTAssertEqual(source.stagingFinishCount, 1)
        XCTAssertEqual(source.writeRequests, 32)
        XCTAssertEqual(source.writeFinishCount, 1)
        XCTAssertEqual(source.writtenImage, package.image)
    }

    func testResumeWritesThroughKnownLoaderWithoutStaging() async throws {
        let package = makePackage()
        let source = SimulatedFM1DeviceSource(
            package: package,
            state: .loader(FM1Identity.parse("ota-FM-1_900")!)
        )

        let result = try await install(source, package)

        XCTAssertTrue(result.resumed)
        XCTAssertEqual(result.identity, "FM-1_918")
        XCTAssertEqual(source.upgradeCount, 1)
        XCTAssertEqual(source.stageRequests, 0)
        XCTAssertEqual(source.writtenImage, package.image)
    }

    func testResumeWritesThroughThePackagesOwnLoader() async throws {
        let package = makePackage(product: "FM-1_728")
        let source = SimulatedFM1DeviceSource(
            package: package,
            finalIdentity: "FM-1_728",
            state: .loader(FM1Identity.parse("ota-FM-1_728")!)
        )

        let result = try await install(source, package)

        XCTAssertTrue(result.resumed)
        XCTAssertEqual(result.identity, "FM-1_728")
        XCTAssertEqual(source.stageRequests, 0)
        XCTAssertEqual(source.writtenImage, package.image)
    }

    func testStockRollbackMayUseItsOwnLoader() async throws {
        let package = makePackage(product: "FM-1_015")
        let source = SimulatedFM1DeviceSource(
            package: package,
            initialIdentity: "FM-1_015",
            finalIdentity: "FM-1_015",
            state: .loader(FM1Identity.parse("ota-FM-1_015")!)
        )

        let result = try await install(source, package, allowForeignLoader: true)
        XCTAssertTrue(result.resumed)
        XCTAssertEqual(result.identity, "FM-1_015")
        XCTAssertEqual(source.writtenImage, package.image)
    }

    func testUnknownLoaderIsRefused() async throws {
        let package = makePackage()
        let source = SimulatedFM1DeviceSource(
            package: package,
            state: .loader(FM1Identity.parse("ota-FM-1_015")!)
        )

        do {
            _ = try await install(source, package)
            XCTFail("Expected foreign loader refusal")
        } catch let error as FM1InstallError {
            guard case .foreignLoader = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(source.writtenImage, nil)
            XCTAssertEqual(source.upgradeCount, 0)
        }
    }

    func testNoDeviceFails() async throws {
        let package = makePackage()
        let source = SimulatedFM1DeviceSource(package: package)
        source.initialState(.none)

        do {
            _ = try await install(source, package)
            XCTFail("Expected not found")
        } catch let error as FM1InstallError {
            guard case .deviceNotFound = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testWrongHardwareIsRefusedBeforeWriting() async throws {
        let package = makePackage()
        let source = SimulatedFM1DeviceSource(package: package, initialIdentity: "SMK-37 Pro_100")

        do {
            _ = try await install(source, package)
            XCTFail("Expected wrong device")
        } catch let error as FM1InstallError {
            guard case .wrongDevice(let found, let expected) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(found, "SMK-37 Pro_100")
            XCTAssertEqual(expected, "FM-1")
            XCTAssertEqual(source.writtenImage, nil)
        }
    }

    func testLoaderThatNeverAppearsFailsAfterStaging() async throws {
        let package = makePackage()
        let source = SimulatedFM1DeviceSource(package: package)
        source.failure.loaderNeverAppears = true

        do {
            _ = try await install(source, package)
            XCTFail("Expected loader not found")
        } catch let error as FM1InstallError {
            guard case .loaderNotFound = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(source.stagingFinishCount, 1)
            XCTAssertEqual(source.writtenImage, nil)
        }
    }

    func testDisconnectDuringWriteIsReportedAndResumable() async throws {
        let package = makePackage()
        let source = SimulatedFM1DeviceSource(package: package)
        source.failure.stopWriteAfter = 5

        do {
            _ = try await install(source, package)
            XCTFail("Expected write failure")
        } catch let error as FM1InstallError {
            guard case .writeDisconnected = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertTrue(error.isResumable)
            XCTAssertEqual(source.writtenImage, nil)
        }
    }

    func testIdentityMismatchAfterWrite() async throws {
        let package = makePackage()
        let source = SimulatedFM1DeviceSource(package: package)
        source.failure.finalIdentityOverride = "FM-1_901"

        do {
            _ = try await install(source, package)
            XCTFail("Expected identity mismatch")
        } catch let error as FM1InstallError {
            guard case .identityMismatch(let expected, let actual) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(expected, "FM-1_918")
            XCTAssertEqual(actual, "FM-1_901")
            XCTAssertEqual(source.writtenImage, package.image)
        }
    }

    func testSyntheticPackagesProduceExactLogicalImage() throws {
        for product in ["FM-1_900", "FM-1_918", "FM-1_7010303"] {
            let package = makePackage(product: product)
            XCTAssertEqual(package.product, product)
            XCTAssertEqual(package.image.count, 16 * 1024)
            XCTAssertEqual(package.image.count, package.size - 20)
        }
    }
}
