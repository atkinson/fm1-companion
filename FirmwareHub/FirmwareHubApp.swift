import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the application menu in step with the product name even when
        // macOS has cached an older CFBundleName.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NSApp.mainMenu?.items.first?.title = AppIdentity.displayName
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard MFlasherBackend.hasActiveHelper else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "An FM-1 helper is still running"
        alert.informativeText = "Let the backup or restore finish before quitting. Quitting now can leave the FM-1 in download mode or interrupt a flash write."
        alert.addButton(withTitle: "Keep Running")
        alert.runModal()
        return .terminateCancel
    }
}

@main
struct FM1CompanionApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup(AppIdentity.displayName) {
            RootView()
                .environment(model)
        }
        .defaultSize(width: 1320, height: 860)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(AppIdentity.displayName)") {
                    NSApplication.shared.orderFrontStandardAboutPanel(nil)
                }
            }
            CommandGroup(replacing: .help) {
                Button("Quick Start") {
                    model.showQuickStart()
                }
                Button("FM-1 Companion Help") {
                    model.navigate(to: .guide)
                }
            }
            FM1CompanionCommands(model: model)
            SidebarCommands()
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}

struct FM1CompanionCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Import Firmware…") {
                model.importFile()
            }
            .keyboardShortcut("o", modifiers: .command)
        }

        CommandMenu("Firmware") {
            Button("Scan for FM-1") {
                Task { await model.monitor.refresh() }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])

            Button("Scan All MIDI Ports") {
                model.scanNow(probeAll: true)
            }
            .keyboardShortcut("r", modifiers: [.command, .option])

            Divider()

            Button("Restore Official V15…") {
                model.installStock()
            }
            .disabled(model.stockFirmware() == nil)

            Button("Open Safety & Rescue") {
                model.section = .guide
            }
        }

        CommandMenu("Go") {
            Button("Library") { model.navigate(to: .library) }
                .keyboardShortcut("1", modifiers: .command)
            Button("On this Mac") { model.navigate(to: .offline) }
                .keyboardShortcut("2", modifiers: .command)
            Button("FM-1") { model.navigate(to: .device) }
                .keyboardShortcut("3", modifiers: .command)
            Button("Units") { model.navigate(to: .units) }
                .keyboardShortcut("4", modifiers: .command)
            Button("Backups") { model.navigate(to: .backups) }
                .keyboardShortcut("5", modifiers: .command)
            Button("Safety & Rescue") { model.navigate(to: .guide) }
                .keyboardShortcut("6", modifiers: .command)
            Button("About") { model.navigate(to: .about) }
                .keyboardShortcut("7", modifiers: .command)
            Divider()
            Button("Clear Filters") {
                model.clearFilters()
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            .disabled(!model.hasActiveFilters)
        }
    }
}
