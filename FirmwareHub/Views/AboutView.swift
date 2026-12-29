import AppKit
import SwiftUI

struct AboutView: View {
    @Environment(AppModel.self) private var model
    @State private var showLicence = false
    @State private var showBundled = false
    @State private var showHelperLicence = false
    @State private var showHelperNotice = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                provenance
                licences
                bundled
                credits
                disclaimer
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 26)
            .padding(.bottom, 42)
            .frame(maxWidth: 800, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Theme.pageBackground())
        .sheet(isPresented: $showLicence) {
            DocumentSheet(
                title: "GNU General Public License v3.0",
                text: resourceText("LICENSE-GPL-3.0", fileExtension: "txt")
            )
        }
        .sheet(isPresented: $showBundled) {
            DocumentSheet(
                title: "Bundled firmware",
                text: resourceText("Bundled Firmware", fileExtension: "md")
            )
        }
        .sheet(isPresented: $showHelperLicence) {
            DocumentSheet(
                title: "M-Flasher — MIT",
                text: resourceText("M-FLASHER-LICENSE", fileExtension: "txt")
            )
        }
        .sheet(isPresented: $showHelperNotice) {
            DocumentSheet(
                title: "M-Flasher bundled loaders",
                text: resourceText("M-FLASHER-NOTICE", fileExtension: "md")
            )
        }
    }

    private var hero: some View {
        HStack(alignment: .center, spacing: 18) {
            Image(nsImage: NSApplication.shared.applicationIconImage ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: 66, height: 66)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(AppIdentity.displayName)
                        .font(.title.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Version \(model.appVersion)")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                Text("An unofficial, local companion for M-VAVE FM-1 firmware.")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                Text("Browse the community's instruments, keep their packages on your Mac, write one over USB MIDI, and keep a verified full-flash backup of the unit — with the makers, sources and licences in view.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 560, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(.bottom, 4)
    }

    private var provenance: some View {
        DetailPanel(title: "Catalogue data", icon: "books.vertical") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(model.libraryCount) firmwares")
                            .font(.title2.weight(.semibold))
                        Text(model.snapshotLabel)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Divider().frame(height: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("CC BY 4.0")
                            .font(.title2.weight(.semibold))
                        Text("The Firmware Hub's catalogue licence")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                Text("Firmware list: The Firmware Hub – https://thefirmwarehub.com. The catalogue starts as a bundled snapshot and can be refreshed at most once a day; the library still works offline. Card texts and pictures belong to their makers; every firmware links to its author, repository and source. The app does not bundle maker artwork: its list tiles are generated from firmware initials and the firmware kind's SF Symbol.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let url = model.catalogueURL {
                    Link(destination: url) {
                        Label("thefirmwarehub.com", systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private var licences: some View {
        DetailPanel(title: "Licences", icon: "doc.text") {
            VStack(alignment: .leading, spacing: 11) {
                licenceRow(
                    title: "This app — GPL-3.0",
                    detail: "The SysEx protocol behaviour is ported from The Firmware Hub's GPL-3.0 installer.",
                    actionTitle: "Read licence"
                ) {
                    showLicence = true
                }
                Hairline()
                licenceRow(
                    title: "Catalogue — CC BY 4.0",
                    detail: "Attribution to The Firmware Hub, as the catalogue asks.",
                    actionTitle: nil,
                    action: nil
                )
                Hairline()
                licenceRow(
                    title: "Bundled packages — each maker's licence",
                    detail: "Copied byte-for-byte from the makers' releases. GPL-3.0, MPL-2.0 and other licences are listed per package.",
                    actionTitle: "See list"
                ) {
                    showBundled = true
                }
                Hairline()
                licenceRow(
                    title: "M-Flasher helper — MIT",
                    detail: "The pinned download-mode backend used for full-flash backups. It runs as a separate process; the app never runs as root.",
                    actionTitle: "Read licence"
                ) {
                    showHelperLicence = true
                }
                Hairline()
                licenceRow(
                    title: "Flash loader / m-bootloader — MIT",
                    detail: "The RAM loader and bootloader builds bundled inside M-Flasher. See its notice for the source release.",
                    actionTitle: "Read notice"
                ) {
                    showHelperNotice = true
                }
            }
        }
    }

    private func licenceRow(
        title: String,
        detail: String,
        actionTitle: String?,
        action: (() -> Void)?
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(detail)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderless)
                    .font(.body)
            }
        }
    }

    private var bundled: some View {
        DetailPanel(title: "Bundled firmware", icon: "shippingbox") {
            VStack(spacing: 0) {
                ForEach(model.packages.seed.packages) { package in
                    HStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Color.primary.opacity(0.14))
                            .frame(width: 3, height: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(package.name) \(package.version)")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Text("\(package.author) · \(package.lic)")
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if let url = URL(string: package.sourceURL), !package.sourceURL.isEmpty {
                            Link("Source", destination: url)
                                .buttonStyle(.borderless)
                                .font(.body)
                        }
                    }
                    .padding(.vertical, 5)
                    if package.id != model.packages.seed.packages.last?.id {
                        Hairline()
                    }
                }
                if let stock = model.stockFirmware() {
                    Hairline()
                    HStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Theme.accent.opacity(0.7))
                            .frame(width: 3, height: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Official FM-1 \(stock.version)")
                                .font(.caption.weight(.medium))
                            Text("M-VAVE · \(stock.license)")
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let url = URL(string: stock.sourceURL) {
                            Link("Source", destination: url)
                                .buttonStyle(.borderless)
                                .font(.body)
                        }
                    }
                    .padding(.vertical, 5)
                }
            }
        }
    }

    private var credits: some View {
        DetailPanel(title: "Credits", icon: "hands.clap") {
            VStack(alignment: .leading, spacing: 9) {
                credit(
                    "The Firmware Hub",
                    "The catalogue, the maker-first policy and the reference installer this app's protocol follows."
                )
                credit(
                    "Leo Kuroshita · Hügelton Instruments",
                    "The FM-1 update protocol implementation in the hub's installer (GPL-3.0-only)."
                )
                credit(
                    "Every firmware maker",
                    "The instruments, the packages, their manuals and their licences. Links go to their repositories and pages."
                )
                credit(
                    "M-VAVE",
                    "The FM-1, the M-UPGRADE protocol and the official V15 image, bundled here under Apache-2.0."
                )
                credit(
                    "M-Flasher · jvitkauskas",
                    "The MIT-licensed full-flash download-mode backend, bundled as a separate helper for backup, chip detection and guarded restore."
                )
                credit(
                    "Julius Vitkauskas · m-bootloader",
                    "The MIT-licensed flash loader and m-bootloader builds that M-Flasher runs in RAM."
                )
                credit(
                    "libusb",
                    "The LGPL-2.1 USB library inside the M-Flasher helper. The helper is a separate program, not linked into this app."
                )
                credit(
                    "CoreMIDI + SwiftUI",
                    "The native transport and interface. No browser, no Web MIDI, no network required."
                )
            }
        }
    }

    private func credit(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("·")
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.link)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(detail)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var disclaimer: some View {
        Text("\(AppIdentity.displayName) is an independent, unofficial tool. It is not affiliated with M-VAVE or The Firmware Hub. Firmware changes what the instrument runs and can erase presets and patterns; keep a backup and use it at your own risk.")
            .font(.body)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
    }

    private func resourceText(_ name: String, fileExtension ext: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
            return "The bundled document could not be found."
        }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? "The bundled document could not be read."
    }
}

struct DocumentSheet: View {
    let title: String
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)
            Divider()
            ScrollView {
                Text(text)
                    .font(.body)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
            }
        }
        .frame(minWidth: 640, minHeight: 540)
        .background(Theme.pageBackground())
        .onExitCommand { dismiss() }
    }
}
