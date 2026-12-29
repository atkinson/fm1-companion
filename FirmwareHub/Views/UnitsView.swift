import SwiftUI

struct UnitsView: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: UnitProfile?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let error = model.unitRegistry.lastError {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.accent)
                        Text(error)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.accent.opacity(0.08)))
                }
                if model.units.isEmpty {
                    EmptyStateCard(
                        icon: "person.2",
                        title: "No FM-1s identified yet",
                        message: "A unit profile comes from a full-flash read, which is the only way to learn the factory unit ID. The MIDI port name is not a unit identity.",
                        actionTitle: "Back up the FM-1"
                    ) {
                        model.beginFullFlashBackup()
                    }
                } else {
                    ForEach(model.units) { unit in
                        UnitCard(
                            unit: unit,
                            isSelected: model.selectedUnit?.unitID == unit.unitID,
                            onRename: { renaming = unit }
                        )
                    }
                }
                identityNote
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 24)
            .padding(.bottom, 42)
        }
        .background(Theme.pageBackground())
        .sheet(item: $renaming) { unit in
            RenameUnitSheet(unit: unit)
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            PageTitle(
                title: "Units",
                subtitle: "Units are identified by their factory unit ID from a full-flash read."
            )
            Spacer()
            Button {
                model.beginFullFlashBackup()
            } label: {
                Label("Back up FM-1", systemImage: "externaldrive.badge.plus")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var identityNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "info.circle")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.link)
                .frame(width: 18)
            Text("Unit labels and activity are local to this Mac. Restoring a backup is still checked against the live unit ID and flash chip before anything is enabled; a backup from one FM-1 can never be offered as the current backup of another.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .panelSurface(radius: 12)
    }
}

private struct UnitCard: View {
    @Environment(AppModel.self) private var model
    let unit: UnitProfile
    let isSelected: Bool
    let onRename: () -> Void
    @State private var showAllActivity = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            metadata
            activity
            actions
        }
        .padding(16)
        .panelSurface(radius: 8)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isSelected ? Theme.accent.opacity(0.42) : .clear, lineWidth: 1)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "person.crop.square")
                .font(.title2.weight(.medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.accent.opacity(0.12)))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(unit.displayName)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    if isSelected {
                        MiniTag(text: "Current unit", systemImage: "checkmark.circle.fill", tint: Theme.success)
                    }
                    if !unit.isKnown {
                        MiniTag(text: "No unit ID", systemImage: "questionmark.circle", tint: Theme.link)
                    }
                }
                Text(unit.unitID)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Spacer()
            HStack(spacing: 8) {
                if !isSelected, unit.isKnown {
                    Button("Use") { model.selectUnit(unit.unitID) }
                        .buttonStyle(.bordered)
                }
                Button {
                    onRename()
                } label: {
                    Label("Rename", systemImage: "pencil")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 8) {
                GridRow {
                    fact("Model", unit.model)
                    fact("Flash chip", unit.flashChipLabel)
                }
                GridRow {
                    fact("Bootloader", unit.bootloader)
                    fact("Firmware at last read", unit.firmware)
                }
                GridRow {
                    fact("Last full read", unit.lastBackupText)
                    fact("Backups", "\(unit.backupCount) · \(unit.verifiedCount) verified")
                }
            }
            HStack(spacing: 8) {
                MiniTag(
                    text: unit.flashChipBadge,
                    systemImage: "memorychip",
                    tint: unit.latestBackup?.isNewerChip == true ? Theme.info : Theme.accent
                )
                if let latest = unit.latestBackup {
                    Text(latest.name)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var activity: some View {
        let entries = activityEntries
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("Activity")
                    .font(.callout.weight(.semibold))
                Spacer()
                if entries.count > 5 {
                    Button(showAllActivity ? "Show less" : "Show all \(entries.count)") {
                        showAllActivity.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.link)
                }
            }

            if entries.isEmpty {
                Text("No activity recorded yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(entries.prefix(showAllActivity ? entries.count : 5))) { entry in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: entry.icon)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(entry.tint)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.title)
                                .font(.caption.weight(.medium))
                            Text(entry.detail)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 9) {
            Button {
                if let backup = unit.latestVerifiedBackup {
                    model.beginRestore(backup)
                }
            } label: {
                Label("Restore latest", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.borderedProminent)
            .disabled(unit.latestVerifiedBackup == nil || !unit.isKnown)
            .help(unit.latestVerifiedBackup == nil ? "Verify a backup for this unit first." : "Open the guarded restore preview for this unit's latest verified backup.")

            Button {
                model.showBackups(for: unit.unitID)
            } label: {
                Label("Backups", systemImage: "archivebox")
            }
            .buttonStyle(.bordered)

            Button {
                model.installStock()
            } label: {
                Label("Roll back to V15", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(.bordered)
            .help("Install the bundled official V15 through the normal guarded installer. A full-flash backup is on file.")

            Spacer(minLength: 0)
        }
    }

    private var activityEntries: [UnitActivityEntry] {
        var entries: [UnitActivityEntry] = unit.events.map { event in
            UnitActivityEntry(
                id: event.id.uuidString,
                date: event.date,
                icon: event.kind == .install ? "arrow.up.circle" : "arrow.down.circle",
                tint: event.kind == .restore ? Theme.info : Theme.success,
                title: event.title,
                detail: event.detail
            )
        }
        for backup in unit.backups {
            let preRestore = backup.name.hasPrefix("pre-restore-")
            let backupDate = backup.savedAt ?? .distantPast
            entries.append(UnitActivityEntry(
                id: "backup-\(backup.id)",
                date: backupDate,
                icon: preRestore ? "lifepreserver" : "externaldrive",
                tint: preRestore ? Theme.info : Theme.accent,
                title: preRestore ? "Pre-restore safety snapshot" : "Full-flash read",
                detail: "\(backup.firmware) · \(backup.flashChipLabel) · \(backup.sizeText)"
            ))
        }
        return entries.sorted { $0.date > $1.date }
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

private struct UnitActivityEntry: Identifiable {
    let id: String
    let date: Date
    let icon: String
    let tint: Color
    let title: String
    let detail: String
}

private struct RenameUnitSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let unit: UnitProfile
    @State private var label: String

    init(unit: UnitProfile) {
        self.unit = unit
        _label = State(initialValue: unit.label)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Name this FM-1")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Stored only on this Mac. The factory unit ID stays the identity that guards restores.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            TextField("e.g. Studio FM-1", text: $label)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("FM-1 label")
                .onSubmit { save() }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(Theme.pageBackground())
    }

    private func save() {
        model.renameUnit(unit.unitID, to: label)
        dismiss()
    }
}
