import SwiftUI

struct FirmwareDetailView: View {
    @Environment(AppModel.self) private var model
    let firmware: Firmware

    @State private var copiedSHA = false
    @State private var downloadError: String?
    @State private var manualText: String?
    @State private var showManual = false
    @State private var manualError: String?

    private var availability: PackageStore.Availability {
        _ = model.packages.revision
        return model.packages.availability(for: firmware)
    }

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 14) {
                    FirmwareGlyph(firmware: firmware, size: 64)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(firmware.name)
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text("by \(firmware.author)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Text(firmware.kindValue.label)
                            Text(firmware.displayVersion)
                            if firmware.beta { Text("Beta") }
                            DownloadStatusBadge(status: model.downloadStatus(for: firmware))
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    Button {
                        model.install(firmware)
                    } label: {
                        Label("Install on FM-1", systemImage: "bolt.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!firmware.isInstallable)

                    if !availability.isLocal {
                        Button {
                            Task { await download() }
                        } label: {
                            if case .downloading = model.packages.downloadState(for: firmware) {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("Downloading…")
                                }
                            } else {
                                Label("Download", systemImage: "arrow.down.circle")
                            }
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        model.toggleFavorite(firmware)
                    } label: {
                        Label(
                            model.isFavorite(firmware) ? "Unfavorite" : "Favorite",
                            systemImage: model.isFavorite(firmware) ? "star.fill" : "star"
                        )
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 8) {
                    Button {
                        Clipboard.copy(firmware.sha256)
                        copedFlash()
                    } label: {
                        Label(copiedSHA ? "Copied" : "Copy SHA-256", systemImage: copiedSHA ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        model.toggleFavoriteAuthor(firmware.author)
                    } label: {
                        Label(
                            model.isFavoriteAuthor(firmware.author) ? "Unwatch Maker" : "Watch Maker",
                            systemImage: model.isFavoriteAuthor(firmware.author) ? "eye.slash" : "eye"
                        )
                    }
                    .buttonStyle(.bordered)
                    .help(model.isFavoriteAuthor(firmware.author) ? "Stop watching \(firmware.author)" : "Watch \(firmware.author) for new releases")
                    .accessibilityLabel(model.isFavoriteAuthor(firmware.author) ? "Stop watching \(firmware.author)" : "Watch \(firmware.author)")
                }

                if let downloadError {
                    Label(downloadError, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !firmware.notice.isEmpty {
                Section {
                    Label(firmware.notice, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Getting Started") {
                Text(firmware.what)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                Label(
                    "Install it from the buttons above. After the FM-1 restarts, use the maker guide for controls, presets and MIDI setup.",
                    systemImage: "book.closed"
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    if firmware.manualIsImage {
                        Text("The maker guide is an image. Open it online below.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else if firmware.manualURLValue != nil {
                        switch model.manualCache.state(for: firmware) {
                        case .cached:
                            Button {
                                showCachedManual()
                            } label: {
                                Label("Read Offline Guide", systemImage: "book")
                            }
                            .buttonStyle(.bordered)
                        case .downloading:
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Downloading maker guide…")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        case .failed(let message):
                            Text(message)
                                .font(.callout)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                            Button {
                                Task { await downloadManual() }
                            } label: {
                                Label("Retry Guide Download", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered)
                        case .idle:
                            Button {
                                Task { await downloadManual() }
                            } label: {
                                Label("Download Guide for Offline", systemImage: "arrow.down.doc")
                            }
                            .buttonStyle(.bordered)
                        }
                    } else {
                        Text("No maker guide is listed in the catalogue. Use the maker's page or repository below for controls.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let manualURL = firmware.manualURLValue {
                        Link("Open Maker Guide Online", destination: manualURL)
                    }
                    if let playURL = URL(string: firmware.playURL), !firmware.playURL.isEmpty {
                        Link("Try It in the Browser", destination: playURL)
                    }
                    if let editorURL = URL(string: firmware.editorURL), !firmware.editorURL.isEmpty {
                        Link("Open the Editor", destination: editorURL)
                    }
                    if let videoURL = URL(string: firmware.videoURL), !firmware.videoURL.isEmpty {
                        Link("Watch a Demo", destination: videoURL)
                    }
                }

                if let manualError {
                    Label(manualError, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !firmware.installNote.isEmpty {
                Section("About") {
                    Label(firmware.installNote, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Package") {
                InfoRow(label: "Identity", value: firmware.product)
                InfoRow(label: "Released", value: Formatters.date(firmware.releaseDate))
                InfoRow(label: "Version", value: firmware.displayVersion)
                InfoRow(label: "Licence", value: firmware.licenseLabel)
                InfoRow(label: "Package size", value: firmware.sizeText)
                InfoRow(label: "Maker", value: firmware.author)
                InfoRow(label: "Flash chip", value: firmware.chipBadge)
                InfoRow(label: "Catalogue", value: model.snapshotDateText)
                LabeledContent("SHA-256") {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(firmware.sha256)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
            }

            Section("Find It") {
                linkRow("Repository", "chevron.left.forwardslash.chevron.right", firmware.repoURL)
                linkRow("Source", "doc.text", firmware.sourceURL)
                linkRow("Release", "tag", firmware.releaseURL)
                linkRow("Maker's Page", "globe", firmware.siteURL)
                linkRow("Maker's Installer", "bolt.horizontal", firmware.installerURL)
                linkRow("Questions", "bubble.left", firmware.talkURL)
            }

            Section("Before You Install") {
                safetyLine(
                    icon: "externaldrive.badge.exclamationmark",
                    text: "Installing replaces the firmware. Back up presets, patterns and projects on the FM-1 first."
                )
                safetyLine(
                    icon: "lock.shield",
                    text: "A firmware update does not touch the chip's ROM bootloader, but a firmware that refuses updates can hide the normal update path. Recovery may need the chip's USB download mode and a full-flash backup."
                )
                safetyLine(
                    icon: "arrow.uturn.backward.circle",
                    text: "Official V15 is bundled and is the normal way back if the FM-1 still accepts an update or starts in OCT− update mode. If it doesn't, use the hub's chip rescue guide."
                )
                if firmware.beta {
                    safetyLine(icon: "testtube.2", text: "This release is marked beta. Expect rough edges and keep a backup.")
                }
                if let chipWarning = firmware.chipWarning {
                    safetyLine(icon: "exclamationmark.triangle.fill", text: chipWarning)
                }
                if firmware.policy == .maker {
                    safetyLine(
                        icon: "person.crop.circle.badge.exclamationmark",
                        text: "The Firmware Hub recommends the maker's own installer for this one. This app can still write the mirrored package, but that path is experimental."
                    )
                }
                if firmware.requiresMbootloader {
                    safetyLine(
                        icon: "wrench.and.screwdriver.fill",
                        text: "This firmware needs m-bootloader, which this app does not install. Use the maker's installer and make a full-flash backup first."
                    )
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showManual) {
            DocumentSheet(title: "\(firmware.name) — Maker Guide", text: manualText ?? "")
        }
    }

    private func showCachedManual() {
        manualError = nil
        guard let cached = model.manualCache.cachedText(for: firmware) else {
            manualError = "The cached guide could not be read. Download it again."
            return
        }
        manualText = cached
        showManual = true
    }

    private func downloadManual() async {
        manualError = nil
        do {
            manualText = try await model.manualCache.fetch(firmware)
            showManual = true
        } catch {
            // ManualCache publishes the failure text in its state, which the
            // Getting Started section renders with a Retry button.
        }
    }

    @ViewBuilder
    private func linkRow(_ title: String, _ icon: String, _ urlString: String) -> some View {
        if let url = URL(string: urlString), !urlString.isEmpty {
            Link(destination: url) {
                Label(title, systemImage: icon)
            }
            .accessibilityHint(url.host ?? urlString)
        }
    }

    private func safetyLine(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func copedFlash() {
        copiedSHA = true
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            copiedSHA = false
        }
    }

    private func download() async {
        downloadError = nil
        do {
            _ = try await model.packages.download(firmware)
            model.showToast("Downloaded \(firmware.name). Ready to install offline.", icon: "arrow.down.circle.fill")
        } catch {
            downloadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            model.showToast(downloadError ?? "Download failed.", icon: "xmark.octagon.fill")
        }
    }
}

struct StockDetailView: View {
    @Environment(AppModel.self) private var model
    let stock: StockFirmware

    @State private var copied = false
    private var isBundled: Bool { model.packages.stockURL != nil }

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .font(.title.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 64, height: 64)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Official FM-1 Firmware")
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text("M-VAVE")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Text(stock.version)
                            Text(stock.product)
                            Text(isBundled ? "Bundled" : "Missing")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        model.installStock()
                    } label: {
                        Label("Restore Official V15", systemImage: "arrow.uturn.backward.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!isBundled)
                }
            }

            Section("About") {
                Text(stock.note + " Every firmware on the hub knows this image, so it is the safest landing place if a custom firmware does not suit you — provided the FM-1 still starts or accepts an update. Restoring it replaces the current firmware and its settings.")
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Package") {
                InfoRow(label: "Identity", value: stock.product)
                InfoRow(label: "Version", value: stock.version)
                InfoRow(label: "Licence", value: stock.license)
                InfoRow(label: "Size", value: Formatters.bytes(stock.size))
                InfoRow(label: "Source", value: "M-VAVE")
                InfoRow(label: "State", value: isBundled ? "Bundled" : "Missing")
                LabeledContent("SHA-256") {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(stock.sha256)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .multilineTextAlignment(.trailing)
                        Button(copied ? "Copied" : "Copy") {
                            Clipboard.copy(stock.sha256)
                            copied = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_600_000_000)
                                copied = false
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                }
                if let url = URL(string: stock.sourceURL) {
                    Link(destination: url) {
                        Label("M-VAVE's Published File", systemImage: "arrow.up.right")
                    }
                }
            }

            Section("Before You Restore") {
                safetyLine("externaldrive.badge.exclamationmark", "Stock V15 replaces the current firmware and its settings. Save anything you want to keep.")
                safetyLine("checkmark.seal", "The digest above pins every byte. The app verifies it before writing and refuses a different file.")
                safetyLine("lock.shield", "If the FM-1 is stuck, hold OCT− while switching it on to enter update mode, then restore this image. If OCT− does not help, use the chip's USB download mode after a full-flash backup — see the hub's chip rescue guide.")
                safetyLine("exclamationmark.triangle", "A first-generation-only firmware on a newer FM-1 (0xB36014) can refuse updates and hide the normal update path. V15 is the way back once an update path is open; it is not a substitute for the chip's download-mode rescue.")
            }
        }
        .formStyle(.grouped)
    }

    private func safetyLine(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct DetailPanel<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        GroupBox {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(title, systemImage: icon)
                .accessibilityAddTraits(.isHeader)
        }
    }
}


#Preview("Felucca") {
    let model = AppModel()
    if let firmware = model.firmware(id: "felucca") {
        NavigationStack {
            FirmwareDetailView(firmware: firmware)
        }
        .environment(model)
        .preferredColorScheme(.dark)
        .frame(width: 1180, height: 900)
    }
}
