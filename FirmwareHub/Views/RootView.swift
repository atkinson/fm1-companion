import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var model = model

        ZStack(alignment: .bottom) {
            NavigationSplitView {
                SidebarView()
            } detail: {
                NavigationStack(path: $model.path) {
                    Group {
                        if let error = model.loadError {
                            CatalogueErrorView(message: error)
                        } else {
                            content
                        }
                    }
                    .navigationDestination(for: AppModel.Route.self) { route in
                        destination(for: route)
                    }
                }
            }
            .navigationSplitViewStyle(.balanced)
            .navigationTitle(breadcrumbTitle)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        model.importFile()
                    } label: {
                        Label("Import firmware", systemImage: "square.and.arrow.down")
                    }
                    .help("Import a .fwsc package")

                    DeviceStatusPill(status: model.monitor.connectionStatus) {
                        model.showDevice()
                    }
                }
            }

            if let toast = model.toast {
                ToastBanner(toast: toast)
                    .padding(.bottom, 16)
                    .transition(.opacity)
                    .id(toast.id)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.toast?.id)
        .frame(minWidth: 960, minHeight: 640)
        .sheet(item: $model.installTarget) { target in
            InstallSheet(
                target: target,
                packages: model.packages,
                monitor: model.monitor,
                source: model.midiSource,
                hasFullBackup: model.hasFullFlashBackupForSelectedUnit,
                onSuccess: { result in
                    model.recordInstall(target: target, result: result)
                }
            )
        }
        .sheet(isPresented: $model.backupSheetPresented) {
            FullFlashBackupSheet()
        }
        .sheet(item: $model.restoreTarget) { backup in
            RestoreSheet(backup: backup)
        }
        .sheet(isPresented: $model.quickStartPresented) {
            DocumentSheet(title: "Quick Start", text: model.quickStartText)
        }
        .fileImporter(
            isPresented: $model.importerPresented,
            allowedContentTypes: [UTType(filenameExtension: "fwsc") ?? .data, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await model.handleImport(url) }
            case .failure(let error):
                model.showToast("Could not open the file: \(error.localizedDescription)", icon: "xmark.octagon.fill")
            }
        }
        .onAppear { model.start() }
    }

    private var breadcrumbTitle: String {
        var components = [AppIdentity.displayName, model.section.title]
        if let route = model.path.last {
            switch route {
            case .firmware(let id):
                if let firmware = model.firmware(id: id) {
                    components.append(firmware.name)
                }
            case .stock:
                if let stock = model.stockFirmware() {
                    components.append("Official \(stock.version)")
                }
            }
        }
        return components.joined(separator: " › ")
    }

    @ViewBuilder
    private var content: some View {
        switch model.section {
        case .library:
            LibraryView()
        case .offline:
            OfflineView()
        case .units:
            UnitsView()
        case .backups:
            BackupView()
        case .device:
            DeviceView()
        case .guide:
            GuideView()
        case .about:
            AboutView()
        }
    }

    @ViewBuilder
    private func destination(for route: AppModel.Route) -> some View {
        switch route {
        case .firmware(let id):
            if let firmware = model.firmware(id: id) {
                FirmwareDetailView(firmware: firmware)
            } else {
                ContentUnavailableView("Firmware not found", systemImage: "questionmark.folder")
            }
        case .stock:
            if let stock = model.stockFirmware() {
                StockDetailView(stock: stock)
            } else {
                ContentUnavailableView("Official package missing", systemImage: "exclamationmark.triangle")
            }
        }
    }
}

struct ToastBanner: View {
    let toast: AppModel.Toast

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: toast.icon)
                .foregroundStyle(Theme.link)
                .accessibilityHidden(true)
            Text(toast.message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle = toast.actionTitle, let action = toast.action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        )
        .frame(maxWidth: 520)
        .accessibilityElement(children: .contain)
    }
}

struct CatalogueErrorView: View {
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label("The catalogue did not load", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Text("The catalogue is generated by tools/prepare_data.py and shipped in the app bundle.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


#Preview("Library") {
    let model = AppModel()
    RootView()
        .environment(model)
        .preferredColorScheme(.light)
        .frame(width: 1320, height: 860)
}

#Preview("Library") {
    let model = AppModel()
    RootView()
        .environment(model)
        .preferredColorScheme(.dark)
        .frame(width: 1320, height: 860)
}
