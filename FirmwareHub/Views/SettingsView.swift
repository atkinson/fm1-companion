import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section("Connection") {
                Toggle("Watch for an FM-1 automatically", isOn: Binding(
                    get: { model.monitor.autoScan },
                    set: { model.monitor.autoScan = $0 }
                ))
                LabeledContent("Status", value: statusText)
                LabeledContent("MIDI", value: model.monitor.midiAvailable ? "CoreMIDI available" : model.monitor.midiDiagnostic)
            }

            Section("Offline library") {
                LabeledContent("Bundled", value: "\(model.packages.seed.packages.count) packages")
                LabeledContent("Stock image", value: model.packages.stockURL == nil ? "Missing" : "Bundled")
                LabeledContent("Downloaded", value: "\(model.packages.downloadedFirmwares.count) packages · \(Formatters.bytes(model.packages.cacheBytes))")
                LabeledContent("Imported", value: model.packages.imports.isEmpty ? "None" : "\(model.packages.imports.count) packages · \(Formatters.bytes(model.packages.importsBytes))")

                HStack {
                    Button("Reveal in Finder") {
                        model.packages.revealStorageInFinder()
                    }
                    Spacer()
                    Button("Clear downloads") { confirmClear = true }
                        .disabled(model.packages.downloadedFirmwares.isEmpty)
                }
            }

            Section("Catalogue") {
                LabeledContent("Snapshot", value: model.snapshotLabel)
                LabeledContent("Firmwares", value: "\(model.libraryCount)")
                if let url = model.catalogueURL {
                    Link("The Firmware Hub", destination: url)
                }
                Text("The catalogue is bundled with the app so browsing works offline. Packages are downloaded only when you ask for one.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("About") {
                LabeledContent(AppIdentity.displayName, value: "v\(model.appVersion)")
                LabeledContent("Licence", value: "GPL-3.0")
                LabeledContent("Catalogue licence", value: "CC BY 4.0")
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 500)
        .alert("Remove downloaded packages?", isPresented: $confirmClear) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                model.packages.clearDownloads()
                model.showToast("Removed downloaded packages. Bundled and imported files are untouched.", icon: "trash")
            }
        } message: {
            Text("Bundled and imported firmware stays. Anything else will need downloading again before it can be installed.")
        }
    }

    private var statusText: String {
        switch model.monitor.connectionStatus {
        case .connected(let device): return "\(device.identity.text) connected"
        case .updateMode(let device): return "\(device.identity.text) in update mode"
        case .noDevice, .idle: return "No FM-1"
        }
    }
}
