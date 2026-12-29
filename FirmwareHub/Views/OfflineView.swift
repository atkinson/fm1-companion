import SwiftUI

struct OfflineView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDropTargeted = false
    @State private var importedPendingRemoval: PackageStore.ImportedPackage?

    private var bundledCount: Int {
        model.packages.seed.packages.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                stats
                if let libraryError = model.packages.lastError {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.accent)
                        Text(libraryError)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.accent.opacity(0.08)))
                }
                if !model.downloadIssues.isEmpty {
                    downloadIssuesSection
                }
                if !model.downloadQueue.isEmpty || model.downloadQueue.isRunning {
                    downloadsSection
                }
                importZone
                stockRow
                bundledSection
                downloadedSection
                importedSection
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 24)
            .padding(.bottom, 42)
        }
        .background(Theme.pageBackground())
        .alert("Remove imported package?", isPresented: Binding(
            get: { importedPendingRemoval != nil },
            set: { if !$0 { importedPendingRemoval = nil } }
        ), presenting: importedPendingRemoval) { package in
            Button("Cancel", role: .cancel) { importedPendingRemoval = nil }
            Button("Move to Trash", role: .destructive) {
                model.packages.removeImported(package)
                importedPendingRemoval = nil
                if let error = model.packages.lastError {
                    model.showToast(error, icon: "exclamationmark.triangle.fill")
                } else {
                    model.showToast("Moved \(package.name) to the Trash.", icon: "trash")
                }
            }
        } message: { package in
            Text("\(package.name) will move to the Trash. It is not catalogue-verified, so you can only restore it from the Trash or by importing it again.")
        }
    }

    private var header: some View {
        PageTitle(
            title: "On this Mac",
            subtitle: "Bundled, downloaded, and imported firmware. Everything here installs without a network."
        )
    }

    private var stats: some View {
        HStack(spacing: 10) {
            MetricTile(
                value: "\(bundledCount)",
                label: "bundled packages",
                icon: "shippingbox.fill"
            )
            MetricTile(
                value: "\(model.packages.downloadedFirmwares.count)",
                label: "downloaded",
                icon: "arrow.down.circle.fill",
                tint: Theme.info
            )
            MetricTile(
                value: "\(model.packages.imports.count)",
                label: "imported",
                icon: "tray.and.arrow.down.fill",
                tint: .secondary
            )
            MetricTile(
                value: Formatters.bytes(model.packages.cacheBytes + model.packages.importsBytes + model.packages.bundledBytes),
                label: "on disk",
                icon: "internaldrive.fill",
                tint: Theme.success
            )
        }
    }

    private var downloadIssuesSection: some View {
        ShelfSection(
            title: "Needs Attention",
            subtitle: "These packages could not be fetched from their makers. Retry, open the release page, or dismiss the whole list.",
            count: model.downloadIssues.count
        ) {
            LazyVStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("\(model.downloadIssues.count) package\(model.downloadIssues.count == 1 ? "" : "s") could not be fetched.")
                        .font(.callout)
                    Spacer(minLength: 8)
                    Button("Retry All") {
                        model.retryAllDownloadIssues()
                    }
                    .buttonStyle(.bordered)

                    Button("Dismiss All") {
                        model.dismissAllDownloadIssues()
                    }
                    .buttonStyle(.bordered)
                    .help("Dismiss every failed download record without retrying")
                }
                .padding(12)

                Divider()

                ForEach(model.downloadIssues) { issue in
                    DownloadIssueRow(
                        issue: issue,
                        onRetry: { model.retryDownloadIssue(issue) },
                        onDismiss: { model.dismissDownloadIssue(issue) }
                    )
                    if issue.id != model.downloadIssues.last?.id {
                        Divider().padding(.leading, 52)
                    }
                }
            }
        }
    }

    private var downloadsSection: some View {
        DetailPanel(title: "Pending Downloads", icon: "arrow.down.circle") {
            VStack(alignment: .leading, spacing: 10) {
                if model.downloadQueue.isEmpty {
                    Text("No pending downloads. Use Download in the Library to fetch favorites or the current results. Downloaded packages install with the network off.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(model.downloadQueue.count) pending · \(Formatters.bytes(model.pendingDownloadBytes))")
                                .font(.callout.weight(.semibold))
                            if let activeID = model.downloadQueue.activeID,
                               let active = model.catalogue?.firmwares.first(where: { $0.id == activeID }) {
                                Text("Downloading \(active.name)…")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Ready when you choose Download.")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if model.downloadQueue.isRunning {
                            ProgressView().controlSize(.small)
                        } else {
                            Button(downloadButtonTitle) {
                                Task { await model.startDownloads() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        Button("Remove Pending Downloads") { model.clearPendingDownloads() }
                            .buttonStyle(.bordered)
                            .disabled(model.downloadQueue.isRunning)
                    }

                    if let error = model.downloadQueue.lastError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    let names = model.pendingDownloadFirmwares.prefix(5).map(\.name)
                    if !names.isEmpty {
                        Text(names.joined(separator: " · ") + (model.downloadQueue.count > 5 ? " · …" : ""))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    private var downloadButtonTitle: String {
        if model.downloadQueue.lastError != nil { return "Retry Downloads" }
        return model.downloadQueue.count == 1 ? "Download" : "Download All"
    }

    private var importZone: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.accent.opacity(isDropTargeted ? 0.18 : 0.10))
                Image(systemName: isDropTargeted ? "arrow.down.doc.fill" : "doc.badge.plus")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Theme.link)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(isDropTargeted ? "Drop to add it to the shelf" : "Add a firmware package")
                    .font(.body.weight(.semibold))
                Text("Drop a .fwsc file here, or choose one. Matching files are verified; unlisted ones are kept as unverified imports.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button("Choose file…") { model.importFile() }
                .buttonStyle(.bordered)
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? Theme.accent.opacity(0.7) : Color.primary.opacity(0.10),
                    style: StrokeStyle(lineWidth: isDropTargeted ? 1.4 : 0.8, dash: [6, 5])
                )
        )
        .accessibilityLabel("Add a firmware package")
        .accessibilityHint("Choose a .fwsc file or drop one here")
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            Task { await model.handleImport(url) }
            return true
        } isTargeted: { targeted in
            if reduceMotion {
                isDropTargeted = targeted
            } else {
                withAnimation(.easeOut(duration: 0.15)) { isDropTargeted = targeted }
            }
        }
    }

    @ViewBuilder
    private var stockRow: some View {
        if let stock = model.stockFirmware() {
            NavigationLink(value: AppModel.Route.stock) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.accent.opacity(0.13))
                        Image(systemName: "arrow.uturn.backward")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Theme.link)
                    }
                    .frame(width: 38, height: 38)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Official FM-1 \(stock.version)")
                                .font(.callout.weight(.semibold))
                                .accessibilityAddTraits(.isHeader)
                            MiniTag(text: "Rollback", tint: Theme.link)
                        }
                        Text("M-VAVE · \(stock.product) · \(Formatters.bytes(stock.size))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    DownloadStatusBadge(status: .bundled)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Theme.accent.opacity(0.055), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.16), lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var bundledSection: some View {
        ShelfSection(
            title: "Bundled with the app",
            subtitle: "Copied byte-for-byte from each maker's release and shipped inside the app.",
            count: model.packages.seed.packages.count
        ) {
            LazyVStack(spacing: 0) {
                ForEach(model.packages.bundledFirmwares) { firmware in
                    LocalFirmwareRow(
                        firmware: firmware,
                        availability: .bundled,
                        onInstall: { model.install(firmware) },
                        onDetails: { model.open(firmware) }
                    )
                    if firmware.id != model.packages.bundledFirmwares.last?.id {
                        Hairline().padding(.leading, 62)
                    }
                }
            }
        }
    }

    private var downloadedSection: some View {
        ShelfSection(
            title: "Downloaded",
            subtitle: "Packages fetched once and kept for offline installs.",
            count: model.packages.downloadedFirmwares.count
        ) {
            if model.packages.downloadedFirmwares.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle")
                    Text("Nothing downloaded yet. Open any firmware and choose Download.")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(14)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(model.packages.downloadedFirmwares) { firmware in
                        LocalFirmwareRow(
                            firmware: firmware,
                            availability: .downloaded,
                            onInstall: { model.install(firmware) },
                            onDetails: { model.open(firmware) },
                            onRemove: { model.clearDownload(firmware) }
                        )
                        if firmware.id != model.packages.downloadedFirmwares.last?.id {
                            Hairline().padding(.leading, 62)
                        }
                    }
                }
            }
        }
    }

    private var importedSection: some View {
        ShelfSection(
            title: "Imported",
            subtitle: "Files you added yourself. Only catalogue matches carry a published digest.",
            count: model.packages.imports.count
        ) {
            if model.packages.imports.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "tray")
                    Text("No imported packages. Drop a .fwsc file above to keep it here.")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(14)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(model.packages.imports) { package in
                        ImportedRow(package: package) {
                            model.install(imported: package)
                        } onRemove: {
                            importedPendingRemoval = package
                        }
                        if package.id != model.packages.imports.last?.id {
                            Hairline().padding(.leading, 62)
                        }
                    }
                }
            }
        }
    }
}

struct ShelfSection<Content: View>: View {
    let title: String
    let subtitle: String
    let count: Int
    let content: Content

    init(title: String, subtitle: String, count: Int, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.count = count
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("\(count)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
            content
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.075), lineWidth: 0.8)
                )
        }
        .padding(.top, 4)
    }
}

private struct DownloadIssueRow: View {
    let issue: DownloadIssue
    var onRetry: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(issue.name)
                        .font(.callout.weight(.semibold))
                    Text(issue.version)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Text(issue.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .help(issue.message)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 5) {
                Button("Retry", action: onRetry)
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Retry downloading \(issue.name)")

                if let url = issue.releaseURL {
                    Link("Release Page", destination: url)
                        .font(.caption)
                        .buttonStyle(.borderless)
                        .help("Open the maker's release page")
                }

                Button("Dismiss", action: onDismiss)
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Dismiss download failure for \(issue.name)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

struct LocalFirmwareRow: View {
    let firmware: Firmware
    let availability: PackageStore.Availability
    var onInstall: () -> Void
    var onDetails: () -> Void
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 11) {
            FirmwareGlyph(firmware: firmware, size: 38)
            Button(action: onDetails) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(firmware.name)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                        if firmware.beta {
                            MiniTag(text: "Beta", tint: Theme.link)
                        }
                    }
                    Text("\(firmware.author) · \(firmware.displayVersion) · \(firmware.product)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            DownloadStatusBadge(status: availability == .bundled ? .bundled : .downloaded)

            Button(action: onInstall) {
                Label("Install", systemImage: "bolt.fill")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Install \(firmware.name)")

            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "trash")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Remove the downloaded copy")
                .accessibilityLabel("Remove downloaded copy of \(firmware.name)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

struct ImportedRow: View {
    let package: PackageStore.ImportedPackage
    var onInstall: () -> Void
    var onRemove: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: "tray.and.arrow.down")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 38, height: 38)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(package.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    MiniTag(text: "Unlisted", tint: Theme.link)
                }
                Text("\(package.product) · \(Formatters.bytes(package.size)) · \(String(package.sha256.prefix(12)))…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            DownloadStatusBadge(status: .imported)

            Button(action: onInstall) {
                Label("Install", systemImage: "bolt.fill")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Install \(package.name)")

            Button(action: onRemove) {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Remove this imported package")
            .accessibilityLabel("Remove imported package \(package.name)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}
