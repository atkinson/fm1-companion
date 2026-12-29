import SwiftUI

struct InstallSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: InstallSession
    @State private var showLog = false

    init(
        target: InstallTarget,
        packages: PackageStore,
        monitor: DeviceMonitor,
        source: CoreMIDIDeviceSource,
        hasFullBackup: Bool = true,
        onSuccess: ((FM1InstallResult) -> Void)? = nil
    ) {
        _session = State(initialValue: InstallSession(
            target: target,
            packages: packages,
            monitor: monitor,
            source: source,
            hasFullBackup: hasFullBackup,
            onSuccess: onSuccess
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch session.state {
                    case .preparing:
                        preparing
                    case .success:
                        success
                    case .installing:
                        progressContent(session)
                    case .failed:
                        failure
                        packageCard
                        deviceCard
                    case .needsDownload:
                        downloadContent
                        packageCard
                        deviceCard
                    case .ready:
                        packageCard
                        deviceCard
                        confirmations
                        whatHappens
                    }
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(minWidth: 640, minHeight: 600)
        .background(Theme.pageBackground())
        .interactiveDismissDisabled(session.isInstalling)
        .task { await session.prepare() }
        .onDisappear {
            if session.isInstalling { session.cancel() }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(iconTint.opacity(0.14))
                Image(systemName: iconName)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(iconTint)
            }
            .frame(width: 46, height: 46)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(iconTint.opacity(0.22), lineWidth: 0.8)
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(session.target.title)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    if !session.target.version.isEmpty {
                        MiniTag(text: session.target.version, tint: iconTint)
                    }
                    if session.target.isStock {
                        MiniTag(text: "Official", tint: Theme.link)
                    }
                    if !session.target.isVerified {
                        MiniTag(text: "Unverified", tint: Theme.link)
                    }
                }
                Text("\(session.target.subtitle) · \(session.target.product) · \(Formatters.bytes(session.target.size))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !session.isInstalling {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .frame(minWidth: 24, minHeight: 24)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Close")
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var iconTint: Color {
        switch session.state {
        case .success: return Theme.success
        case .failed: return Theme.accent
        default:
            return Theme.accent
        }
    }

    private var iconName: String {
        switch session.state {
        case .success: return "checkmark.seal.fill"
        case .failed: return "exclamationmark.triangle.fill"
        default:
            if session.target.isStock { return "arrow.uturn.backward" }
            if case .imported = session.target { return "tray.and.arrow.down" }
            return "bolt.fill"
        }
    }

    // MARK: States

    private var preparing: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.regular)
            Text("Verifying the package…")
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
            Text("Its SHA-256 is checked against the catalogue before anything else happens.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

    private var downloadContent: some View {
        DetailPanel(title: "Not on this Mac yet", icon: "arrow.down.circle") {
            VStack(alignment: .leading, spacing: 10) {
                Text("This package is in the catalogue but has not been downloaded. It stays on this Mac afterwards, so future installs work offline.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let url = session.target.firmware?.makerReleasePage {
                    HStack(spacing: 6) {
                        Image(systemName: "link")
                            .font(.callout)
                        Text(url.host ?? url.absoluteString)
                            .font(.callout)
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                }
                if let error = session.downloadError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(Theme.link)
                }
            }
        }
    }

    private var packageCard: some View {
        DetailPanel(title: "Package", icon: "shippingbox") {
            VStack(alignment: .leading, spacing: 11) {
                Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 8) {
                    GridRow {
                        packageFact("Identity", session.target.product)
                        packageFact("Size", Formatters.bytes(session.package?.size ?? session.target.size))
                    }
                    GridRow {
                        packageFact("Kind", session.target.kindLabel)
                        packageFact("Extras", session.target.extras.isEmpty ? "—" : session.target.extras)
                    }
                }

                HStack(spacing: 7) {
                    Image(systemName: verificationIcon)
                        .font(.caption.weight(.semibold))
                    Text(verificationText)
                        .font(.caption.weight(.medium))
                    Spacer()
                    if let package = session.package {
                        Button("Copy SHA-256") { Clipboard.copy(package.sha256) }
                            .buttonStyle(.plain)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.link)
                    }
                }
                .foregroundStyle(verificationTint)

                Text(String(session.target.sha256.prefix(32)) + "…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)

                if let url = URL(string: session.target.sourceURL), !session.target.sourceURL.isEmpty {
                    Link(destination: url) {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.bold))
                            Text("Source · \(url.host ?? url.absoluteString)")
                                .font(.caption.weight(.medium))
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.link)
                }
            }
        }
    }

    private func packageFact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var verificationIcon: String {
        if session.state == .failed && session.package == nil { return "exclamationmark.triangle.fill" }
        return session.package == nil ? "clock" : "checkmark.seal.fill"
    }

    private var verificationTint: Color {
        if session.state == .failed && session.package == nil { return Theme.accent }
        return session.package == nil ? Color.secondary : (Theme.success)
    }

    private var verificationText: String {
        if session.state == .failed && session.package == nil {
            return "Package could not be verified."
        }
        if session.package == nil {
            return session.state == .needsDownload ? "Waiting for the download." : "Verifying…"
        }
        return session.target.isVerified
            ? "Verified against the catalogue SHA-256."
            : "Imported file. Its identity was read, but its contents are not catalogue-verified."
    }

    private var deviceCard: some View {
        DetailPanel(title: "FM-1", icon: "cable.connector") {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 9) {
                    Circle()
                        .fill(deviceTint)
                        .frame(width: 7, height: 7)
                    Text(session.deviceLine)
                        .font(.caption.weight(.medium))
                    Spacer()
                    Button {
                        Task { await session.monitor.refresh() }
                    } label: {
                        Label("Rescan", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.link)
                    .disabled(session.monitor.isScanning)
                }

                if session.deviceIsAmbiguous {
                    Label("Disconnect all but one FM-1 before installing.", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if session.monitor.isScanning {
                    ProgressView().controlSize(.small)
                }

                if session.monitor.connectedDevice != nil,
                   session.monitor.updateLoaderDevice == nil {
                    Text("The port name comes from macOS/USB and can be stale after a firmware change. The identity is what the running firmware reports; it does not name the installed firmware.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let update = session.monitor.updateLoaderDevice {
                    Text("The FM-1 is already in update mode. Installing will resume the write rather than starting over.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if update.identity.isUpdateLoader,
                       !update.identity.loaderIsKnownFamily,
                       !session.target.isStock {
                        Label("This is another firmware's update loader. Finish that update with its own updater first.", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(Theme.link)
                    }
                } else if session.monitor.connectedDevice == nil {
                    Text("No FM-1 has answered yet. Leave it connected: the installer will keep looking when you press Install.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !deviceMatchesTarget {
                    Label("The connected instrument does not match this package's hardware. Nothing will be written.", systemImage: "exclamationmark.octagon.fill")
                        .font(.callout)
                        .foregroundStyle(Theme.link)
                }
            }
        }
    }

    private var deviceTint: Color {
        if session.monitor.updateLoaderDevice != nil { return Theme.accent }
        if session.monitor.connectedDevice != nil { return Theme.success }
        return .secondary
    }

    private var deviceMatchesTarget: Bool {
        guard let device = session.monitor.connectedDevice else { return true }
        return device.identity.matchesHardware(ofProduct: session.target.product)
    }

    private var confirmations: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let firmware = session.chipWarningTarget {
                VStack(alignment: .leading, spacing: 4) {
                    Label("First-generation FM-1 only", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.link)
                    Text(firmware.chipWarning ?? "")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let firmware = session.chipUncertaintyTarget {
                Label {
                    Text("The hub has not tested this firmware on the newer 0xB36014 flash chip.")
                } icon: {
                    Image(systemName: "questionmark.circle")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }

            Toggle(isOn: Binding(
                get: { session.acknowledgedRisk },
                set: { session.acknowledgedRisk = $0 }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("I have backed up anything on the FM-1 I want to keep")
                        .font(.callout.weight(.medium))
                    Text("Installing replaces the running firmware and can erase presets, patterns and projects.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.checkbox)

            if session.needsNoBackupConfirmation {
                Toggle(isOn: Binding(
                    get: { session.confirmedNoFullBackup },
                    set: { session.confirmedNoFullBackup = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("No full-flash backup is recorded — install anyway")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Theme.link)
                        Text("A firmware install can erase presets and projects. Without a full-flash backup there is no exact copy to restore. Back up on the FM-1 page first if you want that safety net.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.checkbox)
            }

            if session.needsOriginalChipConfirmation {
                Toggle(isOn: Binding(
                    get: { session.confirmedOriginalChip },
                    set: { session.confirmedOriginalChip = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("This FM-1 has the original 0x856014 flash chip")
                            .font(.callout.weight(.medium))
                        Text("First-generation hardware only. Leave this off if you are not sure; choose a firmware marked “Saves on newer FM-1s” instead.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.checkbox)
            }

            if session.needsExperimentalConfirmation {
                Toggle(isOn: Binding(
                    get: { session.confirmedExperimental },
                    set: { session.confirmedExperimental = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(session.experimentalActionTitle)
                            .font(.callout.weight(.medium))
                        Text(session.experimentalLabel)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.checkbox)
            }
        }
        .padding(14)
        .panelSurface(radius: 12)
    }

    private var whatHappens: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.callout)
                    .foregroundStyle(Theme.link)
                Text("Two phases: the running firmware stages the update loader, then the loader writes the image. About a minute — keep the USB cable connected.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "arrow.uturn.backward.circle")
                    .font(.callout)
                    .foregroundStyle(Theme.link)
                Text("The official V15 rollback is bundled. Restore it if the FM-1 still accepts an update or starts in OCT− update mode; if it does not, use the hub's chip rescue guide.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .panelSurface(radius: 11)
    }

    private func progressContent(_ session: InstallSession) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(session.phase.title)
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(Formatters.progressPercent(session.progress))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.link)
                }
                if let fraction = session.progress {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .tint(Theme.accent)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
                Text(session.detail.isEmpty ? session.phase.detail : session.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    Label(Formatters.elapsed(session.elapsed), systemImage: "clock")
                    if session.servedReads > 0 {
                        Label("\(session.servedReads) reads", systemImage: "arrow.left.arrow.right")
                    }
                    Label(session.deviceLine, systemImage: "cable.connector")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            }
            .padding(16)
            .panelSurface(radius: 14)

            phaseChecklist(session)

            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(Theme.link)
                Text("Keep the FM-1 connected. If the write stops, the app can resume it without starting the firmware again.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(11)
            .panelSurface(radius: 10)

            logView(session)
        }
    }

    private func phaseChecklist(_ session: InstallSession) -> some View {
        let phases: [FM1InstallPhase] = [.locating, .staging, .waitingForLoader, .writing, .rebooting, .verifying]
        let current = phases.firstIndex(of: session.phase) ?? phases.count
        return VStack(spacing: 0) {
            ForEach(phases.indices, id: \.self) { index in
                let phase = phases[index]
                let done = index < current || session.phase == .done
                let active = index == current && session.phase != .done
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(done ? (Theme.success).opacity(0.14) : (active ? Theme.accent.opacity(0.14) : Color.primary.opacity(0.04)))
                        if done {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.success)
                        } else if active {
                            ProgressView().controlSize(.mini)
                        } else {
                            Circle().fill(Color.primary.opacity(0.15)).frame(width: 4, height: 4)
                        }
                    }
                    .frame(width: 21, height: 21)
                    Text(phase.title)
                        .font(.caption.weight(active ? .semibold : .regular))
                        .foregroundStyle(done || active ? .primary : .secondary)
                    Spacer()
                    if phase == .writing, let fraction = session.progress {
                        Text(Formatters.progressPercent(fraction))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                if index < phases.count - 1 {
                    Hairline().padding(.leading, 31)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .panelSurface(radius: 12)
    }

    private func logView(_ session: InstallSession) -> some View {
        DisclosureGroup(isExpanded: $showLog) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(session.logs) { line in
                        HStack(alignment: .top, spacing: 8) {
                            Text(DateFormatters.time.string(from: line.time))
                                .foregroundStyle(.secondary)
                            Text(line.text)
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
            .frame(height: 150)
            .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        } label: {
            Text("Install log · \(session.logs.count) lines")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .panelSurface(radius: 12)
    }

    private var success: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill((Theme.success).opacity(0.14))
                        Image(systemName: "checkmark")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Theme.success)
                    }
                    .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(session.target.title) is on the FM-1.")
                            .font(.title3.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text("The device reports \(session.result?.identity ?? session.target.product).")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 14) {
                    Label(Formatters.elapsed(session.result?.elapsed ?? session.elapsed), systemImage: "clock")
                    Label("\(session.result?.servedReads ?? session.servedReads) reads", systemImage: "arrow.left.arrow.right")
                    Label(session.result?.resumed == true ? "resumed write" : "full install", systemImage: "arrow.triangle.2.circlepath")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            }
            .padding(18)
            .panelSurface(radius: 14)

            HStack(spacing: 9) {
                Image(systemName: "arrow.uturn.backward.circle")
                    .foregroundStyle(Theme.link)
                Text("The official V15 rollback is still bundled, so you can change your mind at any time.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .panelSurface(radius: 11)

            if !session.logs.isEmpty {
                DisclosureGroup(isExpanded: $showLog) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(session.logs) { line in
                                Text(line.text)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(10)
                    }
                    .frame(height: 120)
                } label: {
                    Text("Install log")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .panelSurface(radius: 10)
            }
        }
    }

    private var failure: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().fill(Theme.accent.opacity(0.14))
                    Image(systemName: "exclamationmark")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.link)
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.errorTitle ?? "Install failed")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    if let message = session.errorMessage {
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let recovery = session.errorRecovery {
                Text(recovery)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            if session.isResumable {
                Label("The FM-1 may still be in update mode. Press Resume install when it is connected again.", systemImage: "arrow.clockwise")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.link)
            }
        }
        .padding(16)
        .panelSurface(radius: 14)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if session.isInstalling {
                Button("Cancel install") { session.cancel() }
                    .buttonStyle(.bordered)
                Spacer()
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text("Writing…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            } else if session.state == .success {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            } else if session.state == .failed {
                Button("Close") { dismiss() }
                    .buttonStyle(.bordered)
                Spacer()
                if session.package == nil {
                    Button("Try again") {
                        Task { await session.prepare() }
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button(session.primaryButtonTitle) { session.start() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!session.canInstall)
                }
            } else {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                Spacer()
                if session.state == .needsDownload {
                    if session.downloadBusy {
                        HStack(spacing: 7) {
                            ProgressView().controlSize(.small)
                            Text("Downloading…")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Button(session.primaryButtonTitle) {
                            Task { await session.download() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    Button(session.primaryButtonTitle) {
                        session.start()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!session.canInstall)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }
}
