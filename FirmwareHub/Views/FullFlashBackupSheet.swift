import SwiftUI

struct FullFlashBackupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var localError: String?
    @State private var downloadModePath: String?

    private var session: BackupSession { model.backupSession }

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
            if !session.isWorking { session.reset() }
        }
        .task {
            do {
                downloadModePath = try await model.backupBackend.find()
                    .first(where: \.isUSBDownloadMode)?.path
            } catch {
                downloadModePath = nil
                localError = "Could not check for a unit already in download mode: \(error.localizedDescription)"
            }
        }
        .onChange(of: session.stage) { _, stage in
            if stage == .success, let backup = session.backup {
                model.backupDidComplete(backup)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.accent.opacity(0.14))
                Image(systemName: "externaldrive.fill")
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
            .help(session.isWorking ? "The read has to finish" : "Close")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var content: some View {
        switch session.stage {
        case .idle:
            intro
        case .enteringDownloadMode, .waitingForAdmin, .backingUp:
            progress
        case .success:
            success
        case .failed:
            failure
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.success)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.success.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Read-only full-flash backup")
                        .font(.body.weight(.semibold))
                    Text("This is the same download-mode backup M-Flasher and the rescue tools use. It reads the flash; it does not write it.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                step("1", "The FM-1 restarts into its ROM download mode", "Its screen freezes and the USB MIDI port disappears. Power-cycling brings the firmware back unchanged.")
                step("2", "macOS asks for an administrator password", "M-Flasher's MIT-licensed helper needs it to take the USB download disk from macOS's disk driver. The app never sees the password.")
                step("3", "The helper reads all 1 MiB and checks it", "The chip’s CRC32 and a second read are compared. The image and metadata are saved in your Backups folder.")
                step("4", "Power-cycle the FM-1", "That returns it to SLOOP. The backup remains in the app.")
            }

            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 18)
                Text("The image contains your presets, patterns and projects. Keep the backup private. Do not unplug the USB cable while the helper is reading.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .panelSurface(radius: 11)

            if let downloadModePath {
                Label("FM-1 already in ROM download mode at \(downloadModePath)", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
            } else if let connected = model.monitor.connectedDevice {
                Label("FM-1 ready on “\(connected.port.name)”", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
            } else {
                Label("No running FM-1 is detected. Connect it first, or put it in ROM download mode and try again.", systemImage: "cable.connector")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let localError {
                Label(localError, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Theme.link)
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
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

            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(Theme.link)
                    .frame(width: 18)
                Text("If macOS is showing a password dialog, approve it. The app does not run as root and cannot read or store your password.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .panelSurface(radius: 11)

            VStack(alignment: .leading, spacing: 6) {
                Text("Helper output")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    ScrollView {
                    Text(session.log.isEmpty ? "Waiting for the helper…" : session.log)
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

            HStack(spacing: 7) {
                Image(systemName: "cable.connector")
                    .font(.callout)
                Text("Keep the FM-1 connected. The sheet stays open until the read finishes.")
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(.secondary)
        }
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
                    Text("Full flash saved and verified")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("The image matches its SHA-256. Power-cycle the FM-1 now to return it to SLOOP.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let backup = session.backup {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 7) {
                        Text(backup.firmware)
                            .font(.title3.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        MiniTag(text: backup.flashChipBadge, systemImage: "memorychip", tint: backup.isNewerChip ? Theme.info : Theme.accent)
                    }
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                        GridRow {
                            fact("Saved", backup.savedText)
                            fact("Size", backup.sizeText)
                        }
                        GridRow {
                            fact("Flash chip", backup.flashChipLabel)
                            fact("Model", backup.model)
                        }
                        GridRow {
                            fact("Bootloader", backup.bootloader)
                            fact("Unit ID", backup.unitID)
                        }
                    }
                    Text(backup.imageURL.path)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .padding(14)
                .panelSurface(radius: 12)
            }

            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "power")
                    .font(.callout)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 18)
                Text("Power-cycle the FM-1 before using it again. Its screen is showing the backup helper; the firmware and settings are unchanged.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .panelSurface(radius: 11)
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
                    Text(session.errorTitle ?? "The backup did not finish")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(session.errorMessage ?? "No backup was saved.")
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
            Text("No firmware was written. If the FM-1's screen is frozen, switch it off and on; it will return to SLOOP. You can retry with a different USB cable or port.")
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
                    start()
                } label: {
                    Label("Start full flash backup", systemImage: "arrow.down.to.line")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)

            case .enteringDownloadMode, .waitingForAdmin, .backingUp:
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text("Working — do not unplug")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { }
                    .buttonStyle(.bordered)
                    .disabled(true)

            case .success:
                Button("Done") { dismiss() }
                    .buttonStyle(.bordered)
                Spacer()
                Button {
                    model.section = .backups
                    dismiss()
                } label: {
                    Label("Show in Backups", systemImage: "archivebox")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)

            case .failed:
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }

    private func start() {
        localError = nil
        let portName = model.monitor.connectedDevice?.port.name
        session.start(portName: portName, directory: model.backupStore.directory)
    }

    private func step(_ number: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Theme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(body)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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
}
