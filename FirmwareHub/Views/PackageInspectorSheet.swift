import AppKit
import SwiftUI

struct PackageInspectorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let inspection: PackageInspection

    private var tint: Color {
        switch inspection.compatibility {
        case .compatible: return Theme.success
        case .caution: return Theme.accent
        case .blocked: return Theme.link
        case .unlisted: return Theme.info
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    compatibilityPanel
                    packagePanel
                    if let firmware = inspection.firmware {
                        cataloguePanel(firmware)
                    }
                    if let stock = inspection.stock {
                        stockPanel(stock)
                    }
                    if inspection.imported != nil {
                        Text("This package is already imported into the local library.")
                            .font(.callout)
                            .foregroundStyle(Theme.info)
                    }
                }
                .padding(22)
            }
            Divider()
            footer
        }
        .frame(minWidth: 640, minHeight: 560)
        .background(Theme.pageBackground())
    }

    private var header: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.14))
                Image(systemName: inspection.compatibility.icon)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text(inspection.title)
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Package inspector · \(inspection.url.lastPathComponent)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var compatibilityPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: inspection.compatibility.icon)
                    .foregroundStyle(tint)
                Text(inspection.compatibility.title)
                    .font(.callout.weight(.semibold))
            }
            Text(inspection.compatibility.message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Unit chip: \(inspection.detectedChipText)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.07))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var packagePanel: some View {
        DetailPanel(title: "Package", icon: "shippingbox") {
            VStack(alignment: .leading, spacing: 9) {
                Grid(alignment: .leading, horizontalSpacing: 26, verticalSpacing: 8) {
                    GridRow {
                        fact("Identity", inspection.package.product)
                        fact("File size", inspection.package.sizeText)
                    }
                    GridRow {
                        fact("Catalogue match", inspection.isCatalogueMatched ? "Yes" : "No")
                        fact("Image size", Formatters.bytes(inspection.package.image.count))
                    }
                    GridRow {
                        fact("SHA-256", inspection.package.sha256)
                        fact("Source", inspection.url.deletingLastPathComponent().lastPathComponent)
                    }
                }
                Text("The SHA-256 is computed from the package file you selected. It is not modified by inspection.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func cataloguePanel(_ firmware: Firmware) -> some View {
        DetailPanel(title: "Catalogue match", icon: "checkmark.seal") {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Text(firmware.name)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    MiniTag(text: firmware.displayVersion, tint: Theme.accent)
                    if firmware.isRecent(reference: model.catalogue?.snapshotDateValue) {
                        MiniTag(text: "New", systemImage: "sparkles", tint: Theme.info)
                    }
                }
                Text("by \(firmware.author) · \(firmware.kindValue.label)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 26, verticalSpacing: 8) {
                    GridRow {
                        fact("Chip requirement", firmware.chipLabel)
                        fact("Loader", firmware.loader.isEmpty ? "Not specified" : firmware.loader)
                    }
                    GridRow {
                        fact("m-bootloader", firmware.requiresMbootloader ? "Expected" : "Not expected")
                        fact("Licence", firmware.licenseLabel)
                    }
                }
            }
        }
    }

    private func stockPanel(_ stock: StockFirmware) -> some View {
        DetailPanel(title: "Official stock image", icon: "arrow.uturn.backward") {
            VStack(alignment: .leading, spacing: 6) {
                Text(stock.name)
                    .font(.body.weight(.semibold))
                Text(stock.note)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 9) {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([inspection.url])
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
            }
            .buttonStyle(.bordered)

            Spacer()

            Button("Close") { dismiss() }
                .buttonStyle(.bordered)

            if inspection.imported != nil {
                Button {
                    dismiss()
                    model.section = .offline
                } label: {
                    Label("Open imported packages", systemImage: "internaldrive")
                }
                .buttonStyle(.borderedProminent)
            } else if let firmware = inspection.firmware {
                Button {
                    dismiss()
                    model.section = .library
                    model.open(firmware)
                } label: {
                    Label("Open in Library", systemImage: "arrow.up.right")
                }
                .buttonStyle(.borderedProminent)
                .disabled(inspection.compatibility.isBlocked)
            } else if let stock = inspection.stock {
                Button {
                    dismiss()
                    model.section = .library
                    model.openStock()
                } label: {
                    Label("Open official V15", systemImage: "arrow.up.right")
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button {
                    Task {
                        await model.handleImport(inspection.url)
                    }
                    dismiss()
                } label: {
                    Label("Add to library", systemImage: "tray.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
