import AppKit
import SwiftUI

/// macOS semantic tokens. The app follows System Settings for appearance,
/// accent colour, contrast and text size; no product palette is applied to
/// controls or body text.
enum Theme {
    static let accent = Color.accentColor
    static let link = Color.accentColor
    static let success = Color.green
    static let info = Color.blue

    static let pagePadding: CGFloat = 20
    static let cardRadius: CGFloat = 8

    static func pageBackground() -> some View {
        Color(nsColor: .windowBackgroundColor)
    }
}

// MARK: - Controls

struct MiniTag: View {
    var text: String
    var systemImage: String?
    var tint: Color = .secondary
    var filled: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
            }
            Text(text)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.primary)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct DownloadStatusBadge: View {
    let status: FirmwareDownloadStatus

    private var tint: Color {
        switch status {
        case .bundled, .downloaded: return .green
        case .imported: return .blue
        case .pending: return .orange
        case .downloading: return .accentColor
        case .failed: return .red
        case .notDownloaded: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.icon)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(status.title)
                .font(.callout.weight(.medium))
                .foregroundStyle(status.needsAttention ? .primary : .secondary)
            if status.isDownloading {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Download status: \(status.title)")
        .help(status.help ?? status.title)
    }
}

struct FirmwareGlyph: View {
    let firmware: Firmware
    var size: CGFloat = 40

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Text(firmware.initials)
                .font(size > 50 ? .title3.weight(.semibold) : .callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .frame(width: size, height: size)

            Image(systemName: firmware.kindValue.icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .padding(3)
                .background(Color(nsColor: .windowBackgroundColor), in: Circle())
                .offset(x: 2, y: 2)
        }
        .frame(width: size, height: size)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - Surfaces

extension View {
    func panelSurface(radius: CGFloat = Theme.cardRadius) -> some View {
        background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
            )
    }
}

struct Hairline: View {
    var body: some View { Divider() }
}

// MARK: - Typography

struct Eyebrow: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

struct PageTitle: View {
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct InfoRow: View {
    var label: String
    var value: String
    var monospaced: Bool = false
    var valueColor: Color = .primary

    var body: some View {
        LabeledContent {
            Text(value)
                .font(monospaced ? .system(.body, design: .monospaced) : .body)
                .foregroundStyle(valueColor)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        } label: {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

struct MetricTile: View {
    var value: String
    var label: String
    var icon: String
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.headline)
                    .monospacedDigit()
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        )
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Device status

struct DeviceStatusPill: View {
    let status: DeviceMonitor.Status
    var action: () -> Void

    private var tint: Color {
        switch status {
        case .connected: return .green
        case .updateMode: return .orange
        case .noDevice, .idle: return .secondary
        }
    }

    private var title: String {
        switch status {
        case .connected(let device): return device.identity.text
        case .updateMode(let device): return "\(device.identity.text) · update mode"
        case .noDevice, .idle: return "No FM-1"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(tint)
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.caption)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("FM-1 connection")
        .accessibilityValue(title)
        .help("Show the FM-1 connection")
    }
}

// MARK: - Empty state

struct EmptyStateCard: View {
    var icon: String
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            Text(message)
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
