import XCTest

/// Keeps the macOS presentation layer on the native design system. These are
/// source checks, not pixel checks: they fail when a new view reintroduces the
/// old marketing-style primitives or a custom control that bypasses macOS.
final class DesignSystemTests: XCTestCase {
    private var viewsDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // FirmwareHubTests
            .deletingLastPathComponent() // repository root
            .appendingPathComponent("FirmwareHub/Views", isDirectory: true)
    }

    private var viewFiles: [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: viewsDirectory,
            includingPropertiesForKeys: nil
        ))?.filter { $0.pathExtension == "swift" } ?? []
    }

    func testViewsUseNativeTypographyAndControls() throws {
        let files = viewFiles
        XCTAssertFalse(files.isEmpty, "The view source directory was not found at \(viewsDirectory.path)")

        let forbidden = [
            ".system(size:",
            "LinearGradient",
            "RadialGradient",
            "Capsule(",
            ".shadow(",
            "PrimaryActionStyle",
            "QuietActionStyle",
            "AccentActionStyle",
            ".foregroundStyle(.tertiary)",
            "NSOpenPanel",
            "NSSavePanel",
            "NSViewRepresentable",
            "\"Queue",
            "\"Queued",
            "\"queue",
            "\"queued",
        ]

        for file in files {
            let lines = try String(contentsOf: file, encoding: .utf8)
                .components(separatedBy: .newlines)
            for (index, line) in lines.enumerated() {
                for token in forbidden where line.contains(token) {
                    XCTFail("\(file.lastPathComponent):\(index + 1) uses \(token). Use semantic fonts, native button styles, and SwiftUI presentation instead.")
                }
            }
        }
    }

    func testOfflineShelfUsesLazyRows() throws {
        let source = try String(
            contentsOf: viewsDirectory.appendingPathComponent("OfflineView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(source.contains("LazyVStack(spacing: 0)"), "Large offline shelves must be virtualized")
        XCTAssertNil(
            source.range(of: "(?<!Lazy)VStack\\(spacing: 0\\)", options: .regularExpression),
            "Eager row stacks caused a SwiftUI accessibility focus loop"
        )
    }


    func testTopBarIsOneStableBreadcrumb() throws {
        let root = try String(
            contentsOf: viewsDirectory.appendingPathComponent("RootView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(root.contains("private var breadcrumbTitle: String"), "The native title must form the breadcrumb")
        XCTAssertTrue(root.contains(".navigationTitle(breadcrumbTitle)"), "The breadcrumb must continue the window title")
        XCTAssertFalse(root.contains("ToolbarItem(placement: .principal)"), "The breadcrumb must not be a separate centered toolbar pill")
        XCTAssertFalse(root.contains("BreadcrumbBar"), "The old duplicated breadcrumb pill must stay removed")

        for file in viewFiles where file.lastPathComponent != "RootView.swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            XCTAssertFalse(
                source.contains(".navigationTitle("),
                "\(file.lastPathComponent) must not replace the shared breadcrumb with its own title"
            )
            XCTAssertFalse(
                source.contains(".navigationSubtitle("),
                "\(file.lastPathComponent) must not replace the shared breadcrumb context"
            )
        }
    }


    func testDownloadFailuresAreActionable() throws {
        let offline = try String(
            contentsOf: viewsDirectory.appendingPathComponent("OfflineView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(offline.contains("Needs Attention"))
        XCTAssertTrue(offline.contains("Retry All"))
        XCTAssertTrue(offline.contains("Dismiss All"))
        XCTAssertTrue(offline.contains("Release Page"))
        XCTAssertTrue(offline.contains("Dismiss"))

        let appModel = try String(
            contentsOf: viewsDirectory
                .deletingLastPathComponent()
                .appendingPathComponent("AppModel.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(appModel.contains("need attention"), "The dead-end toast copy must be gone")
        XCTAssertTrue(appModel.contains("actionTitle: \"Review\""), "Failed downloads must offer a Review action")
        XCTAssertTrue(appModel.contains("func dismissAllDownloadIssues()"))
    }


    func testAutomaticRetryClearsItsTimerBeforeStartingAPass() throws {
        let source = try String(
            contentsOf: viewsDirectory
                .deletingLastPathComponent()
                .appendingPathComponent("AppModel.swift"),
            encoding: .utf8
        )
        let schedule = try XCTUnwrap(source.range(of: "private func scheduleDownloadRetry"))
        let tail = source[schedule.lowerBound...]
        let clear = try XCTUnwrap(tail.range(of: "self.retryTask = nil"))
        let start = try XCTUnwrap(tail.range(of: "await self.startDownloads(announce: false)"))
        XCTAssertLessThan(clear.lowerBound, start.lowerBound, "The retry timer must clear itself before the pass starts")
    }

}

extension DesignSystemTests {
    func testToastKeepsItsActionInTheAccessibilityTree() throws {
        let root = try String(contentsOf: viewsDirectory.appendingPathComponent("RootView.swift"), encoding: .utf8)
        XCTAssertTrue(root.contains(".accessibilityElement(children: .contain)"))
        XCTAssertFalse(root.contains(".accessibilityLabel(toast.message)"), "The container label hides the Review button from VoiceOver")
    }

    func testLibraryRowAccessibilityIncludesChipFit() throws {
        let library = try String(contentsOf: viewsDirectory.appendingPathComponent("LibraryView.swift"), encoding: .utf8)
        XCTAssertTrue(library.contains(".accessibilityLabel(accessibilitySummary)"))
        XCTAssertTrue(library.contains("facts.append(chipFit.text)"))
        XCTAssertTrue(library.contains("if firmware.beta { facts.append(\"beta\") }"))
    }

    func testImportedRemovalIsConfirmedAndUsesTrash() throws {
        let offline = try String(contentsOf: viewsDirectory.appendingPathComponent("OfflineView.swift"), encoding: .utf8)
        XCTAssertTrue(offline.contains("Remove imported package?"))
        XCTAssertTrue(offline.contains("Move to Trash"))

        let store = try String(
            contentsOf: viewsDirectory
                .deletingLastPathComponent()
                .appendingPathComponent("Services/PackageStore.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(store.contains("trashItem(at: url"))
        XCTAssertFalse(store.contains("removeItem(at: importedURL"))
    }

    func testQuickStartDocumentIsBundled() throws {
        let url = try XCTUnwrap(
            Bundle.main.url(forResource: "QUICKSTART", withExtension: "txt"),
            "QUICKSTART.txt must be copied into the app bundle"
        )
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("BACK UP FIRST"))
        XCTAssertTrue(text.contains("Safety & Rescue"))

        let app = try String(
            contentsOf: viewsDirectory
                .deletingLastPathComponent()
                .appendingPathComponent("FirmwareHubApp.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(app.contains("Button(\"Quick Start\")"))

        let root = try String(contentsOf: viewsDirectory.appendingPathComponent("RootView.swift"), encoding: .utf8)
        XCTAssertTrue(root.contains("model.quickStartText"))
    }
}

extension DesignSystemTests {
    func testConnectionSurfacesUseTheSettledState() throws {
        let device = try String(contentsOf: viewsDirectory.appendingPathComponent("DeviceView.swift"), encoding: .utf8)
        XCTAssertTrue(device.contains("switch model.monitor.connectionStatus"))
        XCTAssertFalse(device.contains("model.monitor.status"), "The periodic scan must not swap the disconnected card")
        XCTAssertFalse(device.contains("isScanning"), "Background scans must not draw or disable controls")

        let install = try String(contentsOf: viewsDirectory.appendingPathComponent("InstallSheet.swift"), encoding: .utf8)
        XCTAssertFalse(install.contains("isScanning"), "Background scans must not flicker the install sheet")

        let settings = try String(contentsOf: viewsDirectory.appendingPathComponent("SettingsView.swift"), encoding: .utf8)
        XCTAssertTrue(settings.contains("switch model.monitor.connectionStatus"))

        let monitor = try String(
            contentsOf: viewsDirectory
                .deletingLastPathComponent()
                .appendingPathComponent("Services/DeviceMonitor.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(monitor.contains("case scanning"), "Scanning is a transient activity, not a settled connection state")
    }
}
