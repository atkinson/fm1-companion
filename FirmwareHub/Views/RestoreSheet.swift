import SwiftUI

struct RestoreSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let backup: FM1Backup

    @State private var writeConfirmed = false
    @State private var localError: String?

    private var session: RestoreSession { model.restoreSession }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                content
                    .padding(22)
            }
            Divider()
            footer
        }
        .frame(minWidth: 640, minHeight: 560)
        .background(Theme.pageBackground())
        .interactiveDismissDisabled(session.isWorking)
        .onAppear {
            session.reset()
            writeConfirmed = false
            localError = nil
        }
        .onDisappear {
            if !session.isWorking { session.abort() }
        }
    }

    private var header: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.accent.opacity(0.14))
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(session.subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .frame(minWidth: 24, minHeight: 24)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Close")
            .keyboardShortcut(.cancelAction)
            .disabled(session.isWorking)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var content: some View {
        switch session.stage {
        case .idle:
            intro
        case .enteringDownloadMode, .checking, .writing:
            progress
        case .ready:
            ready
        case .success:
            success
        case .failed:
            failure
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            backupCard

            VStack(alignment: .leading, spacing: 9) {
                warning("exclamationmark.triangle.fill", "This writes the whole 1 MiB flash, including the bootloader.")
                warning("arrow.uturn.backward", "It replaces the current firmware and **all** presets, patterns and projects with the ones in this image.")
                warning("checkmark.shield", "The app first proves the image’s SHA-256 and that the connected FM-1 is the same unit with the same flash chip. Then it reads a fresh, read-only snapshot of the current flash and shows exactly which sectors would change. A mismatch disables the write.")
                warning("archivebox", "If you confirm the write, that fresh snapshot is kept in the Backups library first, as a safety copy of the pre-restore state.")
                warning("power", "Do not unplug or power off the FM-1 until the write finishes. The ROM bootloader remains recoverable, but an interrupted write can leave download mode needing another restore.")
            }

            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(Theme.link)
                    .frame(width: 18)
                Text("The FM-1 enters its ROM download mode. macOS may ask for an administrator password twice: once to read the current flash for the preview, once to write. The app never sees the password.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .panelSurface(radius: 11)

            if let connected = model.monitor.connectedDevice {
                Label("FM-1 ready on “\(connected.port.name)”", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
            } else if model.backupStore.verified.contains(backup.id) {
                Label("If the FM-1 is already in ROM download mode, the app can use it directly.", systemImage: "cable.connector")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let localError {
                Label(localError, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(session.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !session.log.isEmpty {
                ScrollView {
                    Text(session.log)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 190)
                .padding(10)
                .background(Color.primary.opacity(0.035))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            Text(session.stage == .writing
                 ? "Keep the cable connected. The helper writes only the sectors that differ and reads them back."
                 : "This step is read-only. It reads the unit identity and flash chip so the app can refuse another unit’s backup.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: session.diff?.isIdentical == true ? "checkmark.circle.fill" : "checkmark.shield.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.success)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.success.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.diff?.isIdentical == true
                         ? "This FM-1 already matches the backup"
                         : "This backup belongs to this FM-1")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(session.diff?.isIdentical == true
                         ? "The live flash and the backup are identical. Nothing will be written."
                         : "The unit ID and flash chip match. Nothing has been written yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            if let info = session.deviceInfo {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                    GridRow {
                        fact("Unit ID", info.unitID)
                        fact("Flash chip", info.flashID)
                    }
                    GridRow {
                        fact("Model", info.model)
                        fact("Bootloader now", info.bootloader)
                    }
                    GridRow {
                        fact("Firmware now", info.firmware)
                        fact("Backup bootloader", backup.bootloader)
                    }
                }
                .padding(14)
                .panelSurface(radius: 12)
            }

            if let diff = session.diff {
                diffCard(diff)
            }

            if session.diff?.isIdentical == true {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "checkmark.seal")
                        .font(.callout)
                        .foregroundStyle(Theme.success)
                        .frame(width: 18)
                    Text("A restore is unnecessary. Close the sheet without writing. If you want a fresh safety backup, take one from the Backups page first.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .panelSurface(radius: 11)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    warning("exclamationmark.triangle.fill", "The factory data, bootloader and every application byte come from the backup. Presets and projects currently on the FM-1 are overwritten.")
                    warning("archivebox", "The live snapshot from the preview is saved in the library before the first write, as a pre-restore safety copy.")
                    warning("clock.arrow.circlepath", "If power or USB fails during the write, reconnect and restore the same backup again. The ROM bootloader is not overwritten by the helper.")
                }

                Toggle(isOn: $writeConfirmed) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("I understand this is a full-flash write")
                            .font(.caption.weight(.medium))
                        Text("It restores the bootloader and replaces the current firmware, presets, patterns and projects with the backup.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.checkbox)
            }
        }
    }

    private func diffCard(_ diff: FlashDiff) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("What would change")
                    .font(.callout.weight(.semibold))
                Spacer()
                Text(diff.isIdentical ? "No changes" : "\(diff.changedSectorCount) of \(diff.sectorCount) sectors")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(diff.isIdentical ? Theme.success : Theme.accent)
            }

            HStack(spacing: 14) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(10), spacing: 2), count: 16), spacing: 2) {
                    ForEach(0..<diff.sectorCount, id: \.self) { sector in
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(diff.changedSectors.contains(sector)
                                  ? Theme.accent.opacity(0.9)
                                  : Color.primary.opacity(0.075))
                            .frame(width: 10, height: 10)
                    }
                }
                .frame(width: 190, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(diff.regionDiffs) { region in
                        HStack(spacing: 7) {
                            Circle()
                                .fill(region.isChanged ? Theme.accent : Color.secondary.opacity(0.28))
                                .frame(width: 5, height: 5)
                            Text(region.region.name)
                                .font(.caption.weight(.medium))
                            Spacer(minLength: 6)
                            Text(region.isChanged ? "\(region.changedSectors)/\(region.totalSectors)" : "—")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(region.isChanged ? Theme.accent : Color.secondary.opacity(0.55))
                        }
                        .help(region.region.detail)
                    }
                }
            }
        }
        .padding(14)
        .panelSurface(radius: 12)
    }

    private var success: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.success)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.success.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Restore reported success")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("The helper read the written sectors back and verified them. Power-cycle the FM-1 to start the restored firmware.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !session.log.isEmpty {
                ScrollView {
                    Text(session.log)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 180)
                .padding(10)
                .background(Color.primary.opacity(0.035))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            warning("power", "Power-cycle the FM-1 now. If it does not start, put it back in download mode and restore this backup again; do not install over it repeatedly.")
        }
    }

    private var failure: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.accent.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.errorTitle ?? "The restore did not finish")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(session.errorMessage ?? "Nothing further was written.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !session.log.isEmpty {
                ScrollView {
                    Text(session.log)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 190)
                .padding(10)
                .background(Color.primary.opacity(0.035))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            Text("If the FM-1 screen is frozen, it is still in download mode. Reconnect it, verify this backup again, and retry. If it does not start after a successful restore, power-cycle and restore the official V15 or the backup again.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            switch session.stage {
            case .idle:
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                Spacer()
                Button {
                    check()
                } label: {
                    Label("Check this FM-1", systemImage: "checkmark.shield")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.backupStore.verified.contains(backup.id))
                .keyboardShortcut(.defaultAction)

            case .enteringDownloadMode, .checking, .writing:
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text(session.stage == .writing ? "Writing — do not unplug" : "Checking — read-only")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .disabled(true)

            case .ready:
                if session.diff?.isIdentical == true {
                    Spacer()
                    Button("Done — no write") {
                        session.abort()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel") {
                        session.abort()
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button {
                        session.confirmRestore()
                    } label: {
                        Label("Restore full flash", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!writeConfirmed)
                    .keyboardShortcut(.defaultAction)
                }

            case .success:
                Spacer()
                Button("Done") {
                    session.abort()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)

            case .failed:
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                Spacer()
                Button("Try again") {
                    check()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }

    private var backupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(backup.firmware)
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                MiniTag(text: backup.flashChipBadge, systemImage: "memorychip", tint: backup.isNewerChip ? Theme.info : Theme.accent)
                Spacer()
                Text(backup.savedText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 7) {
                GridRow {
                    fact("Model", backup.model)
                    fact("Bootloader", backup.bootloader)
                }
                GridRow {
                    fact("Flash chip", backup.flashChipLabel)
                    fact("Size", backup.sizeText)
                }
                GridRow {
                    fact("Unit ID", backup.unitID)
                    fact("App status", backup.appStatus)
                }
            }
            Text(backup.imageURL.lastPathComponent)
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(14)
        .panelSurface(radius: 14)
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

    private func warning(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.link)
                .frame(width: 18)
            Text(.init(text))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func check() {
        localError = nil
        guard model.backupStore.verified.contains(backup.id) else {
            localError = "Verify the backup's SHA-256 before restoring it."
            return
        }
        session.start(
            backup: backup,
            portName: model.monitor.connectedDevice?.port.name
        )
    }
}
