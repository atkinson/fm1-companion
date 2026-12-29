import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @Environment(AppModel.self) private var model
    @State private var pendingDelete: FM1Backup?
    @State private var actionError: String?
    @State private var isImporting = false
    @State private var isExporting = false
    @State private var exportTarget: FM1Backup?
    @State private var importReport: BackupImportReport?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let warning = backupLibraryWarning {
                    backupWarning(warning)
                }
                if model.filteredBackups.isEmpty {
                    EmptyStateCard(
                        icon: "archivebox",
                        title: model.backupUnitFilter == nil ? "No full-flash backups yet" : "No backups for this unit",
                        message: model.backupUnitFilter == nil
                            ? "A full-flash backup saves the whole 1 MiB chip — firmware, bootloader, presets, patterns and projects — through the FM-1's ROM download mode."
                            : "This unit has no backups in the library. Show all backups, or take a full-flash read of this FM-1.",
                        actionTitle: model.backupUnitFilter == nil ? "Back up the FM-1" : "Show all backups"
                    ) {
                        if model.backupUnitFilter == nil {
                            model.beginFullFlashBackup()
                        } else {
                            model.clearBackupUnitFilter()
                        }
                    }
                } else {
                    ForEach(model.filteredBackups) { backup in
                        card(backup)
                    }
                }
                privacyNote
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 24)
            .padding(.bottom, 42)
        }
        .background(Theme.pageBackground())
        .confirmationDialog(
            "Move this backup to the Trash?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Move to Trash", role: .destructive) {
                if let backup = pendingDelete {
                    do { try model.backupStore.delete(backup) }
                    catch { actionError = error.localizedDescription }
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("The image and its metadata leave the backup library. This does not touch the FM-1.")
        }
        .alert(
            "Backup action failed",
            isPresented: Binding(
                get: { actionError != nil },
                set: { if !$0 { actionError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.json, .data],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                importReport = model.backupStore.importBackups(from: urls)
            case .failure(let error):
                actionError = "Could not choose backup files: \(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $isExporting,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let directory = urls.first, let backup = exportTarget else { return }
                do {
                    let urls = try model.backupStore.export(backup, to: directory)
                    NSWorkspace.shared.activateFileViewerSelecting([urls[0]])
                    model.showToast("Exported the backup pair to \(directory.lastPathComponent).", icon: "square.and.arrow.up")
                } catch {
                    actionError = "Could not export the backup: \(error.localizedDescription)"
                }
            case .failure(let error):
                actionError = "Could not choose an export folder: \(error.localizedDescription)"
            }
            exportTarget = nil
        }
        .alert(
            importReport?.summary ?? "Backup import",
            isPresented: Binding(
                get: { importReport != nil },
                set: { if !$0 { importReport = nil } }
            )
        ) {
            Button("OK", role: .cancel) { importReport = nil }
        } message: {
            if let report = importReport {
                Text(importDetail(report))
            }
        }
    }

    private var backupLibraryWarning: String? {
        let failures = model.backupStore.loadFailures
        if !failures.isEmpty {
            let listed = failures.prefix(4).joined(separator: " · ")
            let more = failures.count > 4 ? " · …and \(failures.count - 4) more" : ""
            return "Some backup files were not loaded: \(listed)\(more)"
        }
        return model.backupStore.lastError
    }

    private func backupWarning(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 20)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent.opacity(0.22), lineWidth: 0.8))
    }

    private func importDetail(_ report: BackupImportReport) -> String {
        var lines: [String] = []
        if !report.imported.isEmpty {
            lines.append("Imported: " + report.imported.joined(separator: ", "))
        }
        if !report.duplicates.isEmpty {
            lines.append("Already in the library: " + report.duplicates.joined(separator: ", "))
        }
        if !report.failures.isEmpty {
            lines.append("Rejected: " + report.failures.joined(separator: " · "))
        }
        lines.append("Originals were not modified.")
        return lines.joined(separator: "\n\n")
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            PageTitle(
                title: "Backups",
                subtitle: "\(model.backupStore.backups.count) full-flash images · \(model.backupStore.totalSizeText) stored."
            )
            Spacer()
            Button {
                isImporting = true
            } label: {
                Label("Import backup…", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.bordered)
            .help("Import a matching M-Flasher .bin + .json pair. Originals are not modified.")

            Button {
                let result = model.backupStore.verifyAll()
                if result.failed == 0 {
                    model.showToast("Verified all \(result.verified) backups.", icon: "checkmark.seal.fill")
                } else {
                    model.showToast("Verified \(result.verified); \(result.failed) failed. Do not restore a failed backup.", icon: "exclamationmark.triangle.fill")
                }
            } label: {
                Label("Verify all", systemImage: "checkmark.seal")
            }
            .buttonStyle(.bordered)
            .disabled(model.backupStore.backups.isEmpty)
            .help("Re-read every image and compare it with its saved SHA-256.")

            if let filter = model.backupUnitFilter {
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Showing unit")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                        Text(model.units.first(where: { $0.unitID == filter })?.displayName ?? filter)
                            .font(.caption.weight(.medium))
                        Button("Show All") { model.clearBackupUnitFilter() }
                            .buttonStyle(.borderless)
                            .font(.callout)
                    }
                }
                .padding(.trailing, 4)
            }
            Button {
                model.beginFullFlashBackup()
            } label: {
                Label("Back up FM-1", systemImage: "externaldrive.badge.plus")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func card(_ backup: FM1Backup) -> some View {
        let isVerified = model.backupStore.verified.contains(backup.id)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "externaldrive.fill")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.accent.opacity(0.12)))

                VStack(alignment: .leading, spacing: 4) {
                    Text(backup.firmware)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(backup.name)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 5) {
                    MiniTag(
                        text: backup.flashChipBadge,
                        systemImage: "memorychip",
                        tint: backup.isNewerChip ? Theme.info : Theme.accent
                    )
                    if isVerified {
                        MiniTag(text: "SHA-256 verified", systemImage: "checkmark.seal.fill", tint: Theme.success)
                    } else {
                        MiniTag(text: "Not yet verified", systemImage: "questionmark.circle", tint: .secondary)
                    }
                    if model.backupStore.duplicateIDs.contains(backup.id) {
                        MiniTag(text: "Duplicate SHA-256", systemImage: "doc.on.doc", tint: Theme.info)
                            .help("Another backup has the same SHA-256. Nothing is deleted automatically.")
                    }
                }
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 9) {
                GridRow {
                    fact("Saved", backup.savedText)
                    fact("Size", backup.sizeText)
                }
                GridRow {
                    fact("Model", backup.model)
                    fact("Bootloader", backup.bootloader)
                }
                GridRow {
                    fact("Flash chip", backup.flashChipLabel)
                    fact("App status", backup.appStatus)
                }
                GridRow {
                    fact("Unit ID", backup.unitID)
                    fact("Loader", backup.loader)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("SHA-256")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    Text(backup.sha256)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if let verifiedAt = model.backupStore.verifiedAtText(for: backup) {
                    Text("Last verified \(verifiedAt)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 9) {
                Button {
                    if !model.backupStore.verify(backup) {
                        actionError = "The image does not match its saved SHA-256. Do not restore it."
                    }
                } label: {
                    Label("Verify SHA-256", systemImage: "checkmark.seal")
                }
                .buttonStyle(.bordered)

                Button {
                    model.backupStore.reveal(backup)
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }
                .buttonStyle(.bordered)

                Button {
                    export(backup)
                } label: {
                    Label("Export…", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                .help("Copy the .bin + .json pair to a folder without changing the library copy.")

                Button {
                    model.beginRestore(backup)
                } label: {
                    Label("Restore", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.bordered)
                .disabled(!isVerified)
                .help(isVerified ? "Write this full-flash backup back through the FM-1's download mode." : "Verify the backup first.")

                Spacer()

                Button(role: .destructive) {
                    pendingDelete = backup
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .buttonStyle(.bordered)
            }
            .font(.callout)
        }
        .padding(16)
        .panelSurface(radius: 16)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
                .lineLimit(2)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func export(_ backup: FM1Backup) {
        exportTarget = backup
        isExporting = true
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.shield")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.link)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text("These images contain your FM-1's presets, patterns and projects.")
                    .font(.caption.weight(.medium))
                Text("Keep them private. They are stored in \(model.backupStore.directory.path), readable only by your user account.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Nothing is deleted automatically. Duplicate images are labelled; moving one to the Trash is reversible.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .panelSurface(radius: 12)
    }
}
