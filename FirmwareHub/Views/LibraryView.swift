import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var isInspecting = false
    @State private var inspection: PackageInspection?

    var body: some View {
        @Bindable var model = model

        List {
            if let changes = model.catalogueChanges, !changes.isEmpty {
                catalogueChangesSection(changes)
            }

            Section("Safe starting point") {
                NavigationLink(value: AppModel.Route.stock) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Official FM-1 V15")
                            Text("Bundled M-VAVE image, byte-for-byte verified")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "arrow.uturn.backward.circle")
                    }
                }
                .accessibilityHint("Open details for the stock firmware")
            }

            if !model.hasFullFlashBackupForSelectedUnit {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Back Up Before You Install")
                                    .font(.headline)
                                Text("A full-flash backup makes it possible to restore the unit's firmware and settings if a trial does not work out.")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "externaldrive.badge.exclamationmark")
                                .foregroundStyle(.orange)
                        }
                        Spacer(minLength: 12)
                        Button("Back Up FM-1") {
                            model.beginFullFlashBackup()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            if !model.suggestedFirmwares.isEmpty {
                Section {
                    ForEach(model.suggestedFirmwares) { suggestion in
                        NavigationLink(value: AppModel.Route.firmware(suggestion.firmware.id)) {
                            SuggestedFirmwareRow(
                                suggestion: suggestion,
                                downloadStatus: model.downloadStatus(for: suggestion.firmware),
                                detectedFlashID: model.detectedFlashID
                            )
                        }
                    }
                } header: {
                    Label("Try Next", systemImage: "sparkles")
                } footer: {
                    Text("Suggested from your Favorites, offline shelf, flash chip and release dates. Change the filters or search to explore a different slice.")
                }
            }

            Section {
                ForEach(model.filteredFirmwares) { firmware in
                    NavigationLink(value: AppModel.Route.firmware(firmware.id)) {
                        FirmwareRow(
                            firmware: firmware,
                            downloadStatus: model.downloadStatus(for: firmware),
                            isFavorite: model.isFavorite(firmware),
                            isRecent: model.isRecent(firmware),
                            detectedFlashID: model.detectedFlashID
                        )
                    }
                    .contextMenu {
                        Button("Install…") { model.install(firmware) }
                        Button(model.isFavorite(firmware) ? "Remove from Favorites" : "Add to Favorites") {
                            model.toggleFavorite(firmware)
                        }
                        Button(model.isFavoriteAuthor(firmware.author) ? "Unwatch \(firmware.author)" : "Watch \(firmware.author)") {
                            model.toggleFavoriteAuthor(firmware.author)
                        }
                        if model.packages.isLocal(firmware) {
                            if model.packages.isDownloaded(firmware) {
                                Button("Remove downloaded copy") { model.clearDownload(firmware) }
                            }
                        } else {
                            Button("Download package") {
                                Task {
                                    do {
                                        _ = try await model.packages.download(firmware)
                                    } catch {
                                        model.showToast(
                                            (error as? LocalizedError)?.errorDescription ?? error.localizedDescription,
                                            icon: "xmark.octagon.fill"
                                        )
                                    }
                                }
                            }
                        }
                        if let localURL = model.packages.url(for: firmware) {
                            Button("Inspect package") {
                                do {
                                    inspection = try model.inspectPackage(at: localURL)
                                } catch {
                                    model.showToast(
                                        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription,
                                        icon: "xmark.octagon.fill"
                                    )
                                }
                            }
                        }
                        if !model.packages.isLocal(firmware) {
                            if case .failed = model.downloadStatus(for: firmware) {
                                Button("Retry Download") {
                                    model.retryDownload(firmware)
                                }
                            } else {
                                Button(model.hasPendingDownload(firmware) ? "Download Pending" : "Download") {
                                    model.downloadFirmware(firmware)
                                }
                                .disabled(model.hasPendingDownload(firmware))
                            }
                        }
                        Divider()
                        Button("Copy SHA-256") { Clipboard.copy(firmware.sha256) }
                        if let source = URL(string: firmware.sourceURL) {
                            Link("Open source", destination: source)
                        }
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Text(summary)
                    Spacer()
                    if model.hasActiveFilters {
                        Button("Clear Filters") { model.clearFilters() }
                            .buttonStyle(.borderless)
                    }
                }
            }

            if model.filteredFirmwares.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No Firmware Matches", systemImage: "magnifyingglass")
                    } description: {
                        Text("Try another search, or clear the current filters.")
                    } actions: {
                        Button("Clear Filters") { model.clearFilters() }
                            .buttonStyle(.borderedProminent)
                            .disabled(!model.hasActiveFilters)
                    }
                }
            }
        }
        .listStyle(.inset)
        .searchable(
            text: $model.searchText,
            placement: .toolbar,
            prompt: "Search name, maker, licence…"
        )
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                filterMenu
                sortMenu
                refreshButton
                downloadMenu
                Button {
                    isInspecting = true
                } label: {
                    Label("Inspect Package", systemImage: "doc.text.magnifyingglass")
                }
                .help("Inspect a .fwsc package before installing it")
                .accessibilityLabel("Inspect package")
            }
        }
        .fileImporter(
            isPresented: $isInspecting,
            allowedContentTypes: [UTType(filenameExtension: "fwsc") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    inspection = try model.inspectPackage(at: url)
                } catch {
                    model.showToast(
                        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription,
                        icon: "xmark.octagon.fill"
                    )
                }
            case .failure(let error):
                model.showToast("Could not open the package: \(error.localizedDescription)", icon: "xmark.octagon.fill")
            }
        }
        .sheet(item: $inspection) { inspection in
            PackageInspectorSheet(inspection: inspection)
        }
    }

    private var summary: String {
        if model.hasActiveFilters {
            return "\(model.filteredFirmwares.count) of \(model.libraryCount) firmwares"
        }
        return "\(model.filteredFirmwares.count) firmwares, sorted by \(model.sort.title.lowercased())"
    }

    private var filterMenu: some View {
        Menu {
            Picker("Kind", selection: Binding(
                get: { model.selectedKind },
                set: { model.selectedKind = $0 }
            )) {
                Text("All Kinds").tag(FirmwareKind?.none)
                ForEach(FirmwareKind.allCases) { kind in
                    Text(kind.pluralLabel).tag(Optional(kind))
                }
            }
            Divider()
            ForEach(AppModel.QuickFilter.allCases) { filter in
                Toggle(filter.title, isOn: Binding(
                    get: { model.quickFilters.contains(filter) },
                    set: { enabled in
                        if enabled != model.quickFilters.contains(filter) {
                            model.toggleQuickFilter(filter)
                        }
                    }
                ))
                .help(filter.help ?? "")
            }
            Divider()
            Button("Clear Filters") { model.clearFilters() }
                .disabled(!model.hasActiveFilters)
        } label: {
            Label(
                "Filter",
                systemImage: model.hasActiveFilters
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease.circle"
            )
        }
        .help("Filter by kind or firmware property")
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort", selection: Binding(
                get: { model.sort },
                set: { model.sort = $0 }
            )) {
                ForEach(AppModel.SortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
        .help("Change the library sort order")
    }

    private var refreshButton: some View {
        Button {
            Task { await model.refreshCatalogue() }
        } label: {
            if model.catalogueRefreshState == .refreshing {
                ProgressView()
                    .controlSize(.small)
            } else {
                Label("Refresh Catalogue", systemImage: "arrow.clockwise")
            }
        }
        .disabled(!model.canRefreshCatalogue || model.catalogueRefreshState == .refreshing)
        .help(model.catalogueRefreshHelp)
        .accessibilityLabel("Refresh catalogue")
    }

    private var downloadMenu: some View {
        Menu {
            Button("Download \(model.offlineFavoriteCandidates.count) Favorites") {
                model.downloadFavorites()
            }
            .disabled(model.offlineFavoriteCandidates.isEmpty)

            Button("Download \(model.offlineFilteredCandidates.count) Current Results") {
                model.downloadFilteredResults()
            }
            .disabled(model.offlineFilteredCandidates.isEmpty)

            if !model.downloadQueue.isEmpty {
                Divider()
                Button(model.downloadQueue.isRunning ? "Downloading…" : "Resume Downloads (\(model.downloadQueue.count))") {
                    Task { await model.startDownloads() }
                }
                .disabled(model.downloadQueue.isRunning)

                Button("Remove Pending Downloads") {
                    model.clearPendingDownloads()
                }
            }
        } label: {
            Label("Download", systemImage: "arrow.down.circle")
        }
        .help("Download packages so they install with the network off")
    }

    @ViewBuilder
    private func catalogueChangesSection(_ changes: CatalogueChanges) -> some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(Theme.link)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Catalogue Updated")
                        .font(.headline)
                    Text("\(changes.newIDs.count) new and \(changes.updatedIDs.count) updated since the last snapshot.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Show New") { model.showCatalogueChanges() }
                    .buttonStyle(.bordered)
                Button("Download Updates") { model.downloadCatalogueUpdates() }
                    .buttonStyle(.bordered)
                Button {
                    model.dismissCatalogueChanges()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Dismiss this notice")
                .accessibilityLabel("Dismiss catalogue update")
            }
        }
    }
}

private struct FirmwareRow: View {
    let firmware: Firmware
    let downloadStatus: FirmwareDownloadStatus
    let isFavorite: Bool
    let isRecent: Bool
    let detectedFlashID: String?


    private var chipFit: (text: String, icon: String, warning: Bool)? {
        guard let detectedFlashID, !detectedFlashID.isEmpty else { return nil }
        if detectedFlashID.uppercased().contains("B36014") {
            if firmware.hasChipCaveat {
                return ("Not for this chip", "exclamationmark.triangle", true)
            }
            if firmware.hasChipUncertainty {
                return ("Newer chip untested", "questionmark.circle", false)
            }
            return ("Fits this FM-1", "checkmark.circle", false)
        }
        return ("Fits this FM-1", "checkmark.circle", false)
    }

    private var accessibilitySummary: String {
        var facts = ["\(firmware.name), version \(firmware.displayVersion)", "by \(firmware.author)", firmware.kindValue.label]
        if firmware.beta { facts.append("beta") }
        if let chipFit {
            facts.append(chipFit.text)
        } else if firmware.hasChipCaveat {
            facts.append("first-generation flash chip only")
        }
        if isFavorite { facts.append("favorite") }
        if isRecent { facts.append("new") }
        facts.append(downloadStatus.title)
        if firmware.installs > 0 { facts.append("\(firmware.installsText) installs") }
        facts.append(firmware.licenseLabel)
        facts.append(firmware.sizeText)
        return facts.joined(separator: ". ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            FirmwareGlyph(firmware: firmware, size: 36)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(firmware.name)
                        .font(.headline)
                    Text(firmware.displayVersion)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if firmware.beta {
                        Text("Beta")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text("by \(firmware.author)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(firmware.what)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    if let chipFit {
                        Label(chipFit.text, systemImage: chipFit.icon)
                            .font(.caption)
                            .foregroundStyle(chipFit.warning ? .primary : .secondary)
                            .help(chipFit.warning ? (firmware.chipWarning ?? "") : "This package declares support for this FM-1's flash chip.")
                    } else if firmware.hasChipCaveat {
                        Label("First-generation flash chip only", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help(firmware.chipWarning ?? "")
                    }
                    if isFavorite {
                        Label("Favorite", systemImage: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if isRecent {
                        Label("New", systemImage: "sparkles")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if firmware.installs > 0 {
                        Label("\(firmware.installsText) installs", systemImage: "arrow.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(firmware.licenseLabel)
                        .font(.caption)
                    Text(firmware.sizeText)
                        .font(.caption)
                        .monospacedDigit()
                }
            }

            Spacer(minLength: 8)

            DownloadStatusBadge(status: downloadStatus)
                .frame(minWidth: 112, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityHint("Open firmware details")
    }
}


private struct SuggestedFirmwareRow: View {
    let suggestion: FirmwareSuggestion
    let downloadStatus: FirmwareDownloadStatus
    let detectedFlashID: String?

    private var chipText: String? {
        guard let detectedFlashID, detectedFlashID.uppercased().contains("B36014") else { return nil }
        if suggestion.firmware.hasChipCaveat { return "Not for this chip" }
        if suggestion.firmware.hasChipUncertainty { return "Newer chip untested" }
        return "Fits this FM-1"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            FirmwareGlyph(firmware: suggestion.firmware, size: 36)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(suggestion.firmware.name)
                        .font(.headline)
                    Text(suggestion.firmware.displayVersion)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Text(suggestion.reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    if let chipText { Text(chipText) }
                    Text(suggestion.firmware.kindValue.label)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            DownloadStatusBadge(status: downloadStatus)
                .frame(minWidth: 112, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(suggestion.firmware.name + ", version " + suggestion.firmware.displayVersion + ", by " + suggestion.firmware.author + ". " + suggestion.firmware.kindValue.label + (chipText.map { ". " + $0 } ?? "") + ". " + suggestion.reason + ". " + downloadStatus.title + ".")
    }
}
