import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(selection: Binding<AppModel.Section?>(
            get: { model.section },
            set: { newSection in
                guard let newSection else { return }
                model.section = newSection
            }
        )) {
            Section("Browse") {
                row(.library, count: model.libraryCount)
                row(.offline, count: model.offlineCount)
            }

            Section("Device") {
                deviceRow
            }

            Section("Collection") {
                row(.units, count: model.unitCount)
                row(.backups, count: model.backupStore.backups.count)
            }

            Section("Help") {
                row(.guide)
                row(.about)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
    }

    @ViewBuilder
    private func row(_ section: AppModel.Section, count: Int? = nil) -> some View {
        Group {
            if let count {
                Label(section.title, systemImage: section.icon)
                    .badge(count)
            } else {
                Label(section.title, systemImage: section.icon)
            }
        }
        .tag(section)
        .accessibilityLabel(section.title)
        .accessibilityValue(count.map { "\($0)" } ?? "")
    }

    private var deviceRow: some View {
        let status = model.monitor.connectionStatus
        let title: String = {
            switch status {
            case .connected(let device): return device.identity.text
            case .updateMode(let device): return "\(device.identity.text), update mode"
            case .noDevice, .idle: return "Not connected"
            }
        }()
        let connected: Bool = {
            if case .connected = status { return true }
            return false
        }()
        let symbol: String = {
            switch status {
            case .connected: return "checkmark.circle.fill"
            case .updateMode: return "arrow.triangle.2.circlepath.circle.fill"
            case .noDevice, .idle: return "cable.connector.slash"
            }
        }()

        return HStack(spacing: 6) {
            Label("FM-1", systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .foregroundStyle(connected ? .primary : .secondary)
            Spacer(minLength: 4)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .tag(AppModel.Section.device)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("FM-1")
        .accessibilityValue(title)
    }
}
