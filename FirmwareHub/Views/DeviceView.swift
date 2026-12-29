import SwiftUI

struct DeviceView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                statusCard
                if !model.monitor.midiAvailable {
                    warning(model.monitor.midiDiagnostic, icon: "exclamationmark.triangle.fill")
                }
                portsSection
                fullFlashSection
                healthSection
                howItWorks
                safetyCard
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 24)
            .padding(.bottom, 42)
        }
        .background(Theme.pageBackground())
        .task {
            await model.monitor.refresh()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            PageTitle(
                title: "FM-1",
                subtitle: "Connection, MIDI ports, and device health."
            )
            Spacer()
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 16, height: 16)
                    .opacity(model.monitor.isScanning ? 1 : 0)
                    .accessibilityHidden(!model.monitor.isScanning)
                    .accessibilityLabel("Scanning for an FM-1")

                Button {
                    model.scanNow()
                } label: {
                    Label("Scan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(model.monitor.isScanning)

                Button {
                    model.scanNow(probeAll: true)
                } label: {
                    Label(model.hasScannedAllPorts ? "Scan all" : "Scan all ports", systemImage: "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(.bordered)
                .disabled(model.monitor.isScanning)
                .help("Probe every MIDI port on this Mac, not just the ones that look like an FM-1")
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var statusCard: some View {
        switch model.monitor.connectionStatus {
        case .connected(let device):
            connectedCard(device, isUpdateMode: false)
        case .updateMode(let device):
            connectedCard(device, isUpdateMode: true)
        case .noDevice, .idle:
            noDeviceCard
        }
    }

    private func connectedCard(_ device: FM1DiscoveredDevice, isUpdateMode: Bool) -> some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                Circle()
                    .fill((isUpdateMode ? Theme.accent : (Theme.success)).opacity(0.14))
                Image(systemName: isUpdateMode ? "arrow.clockwise.circle.fill" : "checkmark.seal.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(isUpdateMode ? Theme.accent : (Theme.success))
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(device.identity.text)
                        .font(.title2.weight(.semibold))
                        .monospaced()
                    if isUpdateMode {
                        MiniTag(text: "Update mode", tint: Theme.link)
                    } else {
                        MiniTag(text: "Connected", tint: Theme.success)
                    }
                }
                Text(isUpdateMode
                     ? "The running firmware has been replaced by its update loader. A write can be resumed."
                     : "The running firmware\u{2019}s update identity. It answers the handshake; it does not name the installed firmware.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Label {
                        Text("MIDI port name: \(device.port.name)")
                    } icon: {
                        Image(systemName: "cable.connector")
                    }
                    Label {
                        Text("USB name: \(device.port.detail)")
                    } icon: {
                        Image(systemName: "info.circle")
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, 2)

                Text(isUpdateMode
                     ? "The port name is assigned by macOS/USB and is not the firmware\u{2019}s name."
                     : "Port names are assigned by macOS/USB and can be left over from an earlier firmware. They are not the installed firmware. The update identity is all the handshake reports.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 7) {
                Button {
                    model.section = .library
                } label: {
                    Label("Choose firmware", systemImage: "square.grid.2x2")
                }
                .buttonStyle(.bordered)
                Button {
                    model.installStock()
                } label: {
                    Label("Restore official", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.borderless)
                .font(.body)
                .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .panelSurface(radius: 8)
    }

    private var noDeviceCard: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                Circle().fill(Color.primary.opacity(0.05))
                Image(systemName: "cable.connector.slash")
                    .font(.title2.weight(.light))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 5) {
                Text("No FM-1 detected")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Connect it with a USB data cable (not a charge-only one), and close any other updater or MIDI app.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                Text("No luck? Switch the FM-1 on while holding OCT−. That starts its update mode, which this app can write through.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button {
                model.scanNow(probeAll: true)
            } label: {
                Label("Probe all ports", systemImage: "magnifyingglass")
            }
            .buttonStyle(.bordered)
        }
        .padding(18)
        .panelSurface(radius: 16)
    }

    private var portsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("MIDI ports on this Mac")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("\(model.monitor.ports.count)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh ports") { model.monitor.refreshPorts() }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.link)
            }
            Text("Only ports that look like an FM-1 are probed automatically. Port names come from macOS/USB and can be stale; “Use as FM-1” lets you nominate a differently named port.")
                .font(.body)
                .foregroundStyle(.secondary)

            if model.monitor.ports.isEmpty {
                EmptyStateCard(
                    icon: "cable.connector",
                    title: "No MIDI inputs",
                    message: "CoreMIDI sees no sources. Reconnect the FM-1 and refresh. USB hubs can be the problem."
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(model.monitor.ports) { port in
                        portRow(port)
                        if port.id != model.monitor.ports.last?.id {
                            Hairline().padding(.leading, 46)
                        }
                    }
                }
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.075), lineWidth: 0.8)
                )
            }

            if let error = model.monitor.probeError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.body)
                    .foregroundStyle(Theme.link)
            }
        }
    }

    private func portRow(_ port: FM1Port) -> some View {
        let known = model.monitor.devices.first { $0.port.id == port.id }
        return HStack(spacing: 11) {
            Image(systemName: known != nil ? "checkmark.circle.fill" : "circle.dashed")
                .font(.body.weight(.medium))
                .foregroundStyle(known != nil ? (Theme.success) : Color.secondary.opacity(0.55))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(port.name)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .help("A MIDI port name is assigned at USB enumeration. macOS can keep it after a firmware change, so it is not the installed firmware\u{2019}s name.")
                    MiniTag(text: "MIDI name", tint: Color.secondary.opacity(0.7))
                    if known == nil && port.isLikelyFM1 {
                        MiniTag(text: "Likely FM-1", tint: Theme.link)
                    }
                }
                Text(port.detail + " · USB-MIDI port")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if known == nil {
                    Text("The name is not evidence of the installed firmware; it can lag behind a firmware change.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if let known {
                Text(known.identity.text)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    Task {
                        let identity = await model.monitor.useAsFM1(port)
                        if let identity {
                            model.showToast("\(identity.text) is on “\(port.name)”.", icon: "checkmark.seal.fill")
                        }
                    }
                } label: {
                    Text("Use as FM-1")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Use \(port.name) as the FM-1")
                .disabled(model.monitor.isScanning)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var fullFlashSection: some View {
        DetailPanel(title: "Full flash", icon: "externaldrive.fill") {
            VStack(alignment: .leading, spacing: 11) {
                Text("Save the whole 1 MiB chip — firmware, bootloader, presets, patterns and projects — through the FM-1's ROM download mode. The read is checked twice and does not write flash.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 14) {
                    if let chip = model.detectedChipLabel {
                        Label(chip, systemImage: "memorychip")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Chip not detected yet", systemImage: "memorychip")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    if let last = model.backupStore.backups.first {
                        Label("Last backup \(last.savedText)", systemImage: "clock.arrow.circlepath")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 9) {
                    Button {
                        model.beginFullFlashBackup()
                    } label: {
                        Label("Back up full flash", systemImage: "externaldrive.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        model.section = .backups
                    } label: {
                        Label("View backups", systemImage: "archivebox")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        model.restartDownloadMode()
                    } label: {
                        Label("Restart from download mode", systemImage: "power")
                    }
                    .buttonStyle(.bordered)
                    .help("Leave ROM download mode without writing flash. macOS may ask for an administrator password.")
                    .disabled(model.backupSession.isWorking || model.restoreSession.isWorking)
                }

                Text("The app asks for an administrator password through M-Flasher's MIT-licensed helper. The FM-1 screen freezes until you power-cycle it; no firmware is written.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var healthSection: some View {
        DetailPanel(title: "Device health", icon: "waveform.path.ecg") {
            if let last = model.backupStore.backups.first {
                VStack(alignment: .leading, spacing: 11) {
                    Text("From the most recent full-flash read. This is what the app actually saw, not a guess from the MIDI port name.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 7) {
                        GridRow {
                            healthFact("Model", last.model)
                            healthFact("Bootloader", last.bootloader)
                        }
                        GridRow {
                            healthFact("Firmware then", last.firmware)
                            healthFact("App status", last.appStatus)
                        }
                        GridRow {
                            healthFact("Flash chip", last.flashID)
                            healthFact("Unit ID", last.unitID)
                        }
                        GridRow {
                            healthFact("Loader", last.loader)
                            healthFact("Chip profile", last.flashChipBadge)
                        }
                    }

                    HStack(spacing: 9) {
                        Button {
                            Clipboard.copy(model.diagnosticReport)
                            model.showToast("Diagnostic report copied — no chip key or presets included.", icon: "doc.on.doc")
                        } label: {
                            Label("Copy diagnostic report", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            model.section = .backups
                        } label: {
                            Label("Open backups", systemImage: "archivebox")
                        }
                        .buttonStyle(.bordered)

                        Spacer(minLength: 0)
                    }

                    Text("Read-only device identity. A fresh live identity still requires download mode and an administrator prompt.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    Text("No full-flash read yet")
                        .font(.callout.weight(.semibold))
                    Text("Take a full-flash backup to learn the real flash chip, bootloader, factory unit ID and loader. The app deliberately does not guess those from the MIDI port name.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        model.beginFullFlashBackup()
                    } label: {
                        Label("Back up full flash", systemImage: "externaldrive.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func healthFact(_ label: String, _ value: String) -> some View {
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

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How an install works")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 10) {
                step(number: "1", title: "Stage", text: "The running firmware reads the package's update loader into memory.")
                step(number: "2", title: "Write", text: "The FM-1 restarts as the loader and reads the full image back from this app.")
                step(number: "3", title: "Verify", text: "The FM-1 restarts and reports its new identity. If it does not match the package, the app tells you.")
            }
        }
        .padding(16)
        .panelSurface(radius: 14)
    }

    private func step(number: String, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(number)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.link)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Theme.accent.opacity(0.12)))
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var safetyCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lifepreserver")
                .font(.title3.weight(.medium))
                .foregroundStyle(Theme.link)
            VStack(alignment: .leading, spacing: 3) {
                Text("If something goes wrong")
                    .font(.callout.weight(.semibold))
                Text("The FM-1's ROM bootloader cannot be overwritten. Hold OCT− while switching on to enter update mode, then install again; official V15 is bundled. If OCT− does not help, use the chip's USB download mode and the hub's rescue guide — don't reinstall repeatedly.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Open guide") { model.section = .guide }
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.link)
        }
        .padding(14)
        .panelSurface(radius: 12)
    }

    private func warning(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.link)
            .padding(11)
            .panelSurface(radius: 10)
    }
}
