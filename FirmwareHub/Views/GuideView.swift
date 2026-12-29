import SwiftUI

struct GuideView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                reassurance
                hardware
                steps
                recovery
                technical
                credits
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 24)
            .padding(.bottom, 42)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Theme.pageBackground())
    }

    private var header: some View {
        PageTitle(
            title: "Safety & Rescue",
            subtitle: "Recovery steps for an FM-1 that will not start or will not accept an update."
        )
    }

    private var reassurance: some View {
        HStack(alignment: .top, spacing: 13) {
            ZStack {
                Circle().fill((Theme.success).opacity(0.14))
                Image(systemName: "lock.shield.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.success)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 4) {
                Text("A firmware cannot take the rescue route away — but it can hide it.")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("The ROM bootloader is what accepts firmware over USB. Even a firmware that will not start leaves that route intact. Switch the FM-1 on while holding OCT− to start its update mode, then install again — or restore the bundled official V15. If OCT− does not help either, the chip's USB download mode and a full-flash tool are the next step.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .panelSurface(radius: 8)
    }

    private var hardware: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Image(systemName: "memorychip")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.link)
                Text("Two flash chips — the newer one is the trap")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }

            Text("FM-1s sold since autumn 2026 carry a UC25HQ80 flash chip (ID 0xB36014). The first units have a Puya (0x856014). A firmware written only for the old chip keeps saves in RAM on a newer unit — gone when it powers off — and often refuses updates too. That is not a brick, but it is a trap: reinstalling does not fix it.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 5) {
                bullet("First FM-1s only", "Newer unit: saves in RAM only; updates from it may fail.")
                bullet("Newer-chip ready", "Works on every FM-1, including the 0xB36014 chip.")
                bullet("Chip-agnostic", "Does not check the chip; the hub has not tested it on the newer one.")
            }

            Text("The app cannot read the flash chip over the update handshake. It marks first-generation packages “First FM-1s only” and requires a separate confirmation in the install sheet; do not check that box on a newer unit. A full-flash backup reads the real chip and the Backups page shows it. Restore refuses a backup from another unit or another flash chip. If a newer FM-1 is already stuck on old-chip firmware, put a newer-chip firmware on through the chip's USB download mode after a full backup. Do not keep installing.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("m-bootloader is a deeper change and is not proven on the newer chip. This app does not install it; use the maker's installer and a full-flash backup first.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let rescue = URL(string: "https://thefirmwarehub.com/tools/rescue/#chip") {
                Link(destination: rescue) {
                    Label("Chip-specific rescue steps", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .panelSurface(radius: 14)
    }

    private func bullet(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(Theme.link)
                .frame(width: 5, height: 5)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(detail)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("If an install does not finish")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            GuideStep(
                number: 1,
                title: "Leave it in update mode",
                bodyText: "If the FM-1 says it is in update mode, keep the USB cable connected and press Resume install in this app. The device stays there until a write finishes."
            )
            GuideStep(
                number: 2,
                title: "Reconnect, then scan",
                bodyText: "Unplug and replug the USB cable, open the FM-1 page and scan. The updater can open a fresh connection without losing anything already written."
            )
            GuideStep(
                number: 3,
                title: "Start update mode by hand",
                bodyText: "Switch the FM-1 off. Hold OCT−, switch it on, then release. The computer should see an update port. Install the firmware again."
            )
            GuideStep(
                number: 4,
                title: "Restore the official image",
                bodyText: "Use Restore official V15 on the FM-1 page or the stock card in the library. It is bundled, verified byte-for-byte, and needs no network."
            )
        }
        .padding(16)
        .panelSurface(radius: 14)
    }

    private var recovery: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("If no installer can see it")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("A USB cable that only charges, a hub, or a port left in another firmware's update mode can all hide the FM-1. Try a direct cable and another port first. If the device never shows an update port at all, the hub's rescue guide covers the next steps on macOS, Windows and Linux.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if let rescue = URL(string: "https://thefirmwarehub.com/#rescue") {
                    Link(destination: rescue) {
                        Label("Open the hub's rescue guide", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.bordered)
                }
                if let downloads = URL(string: "https://www.m-vave.com/download") {
                    Link(destination: downloads) {
                        Label("M-VAVE downloads", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.bordered)
                }
            }

            Text("This app writes the same update protocol as M-VAVE's M-UPGRADE and the hub's browser installer. It does not run the hub's low-level rescue script; use the guide if update mode is unreachable.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .panelSurface(radius: 14)
    }

    private var technical: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "terminal")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.link)
                Text("What this app writes")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            Text("An install is two phases. The running firmware first reads the package's update loader and stages it. The FM-1 restarts as that loader, which reads the whole firmware image back over USB MIDI and writes it. The package's SHA-256 is checked against the catalogue before the first byte is sent; the app then reads the new identity back to confirm the firmware started.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                bullet("Nothing is downloaded during an install. A missing package is fetched first, then written from disk.")
                bullet("A foreign update loader is never written through. Finish that update with the updater that started it.")
                bullet("The stock image is pinned to a published digest and cannot be replaced by a different file with the same name.")
            }
        }
        .padding(16)
        .panelSurface(radius: 14)
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("The protocol")
                .font(.callout.weight(.semibold))
            Text("The SysEx framing, handshake and two-phase install behaviour follow The Firmware Hub's browser installer, © 2026 Leo Kuroshita (@kurogedelic), Hügelton Instruments, GPL-3.0-only. This app is an independent native implementation of the same protocol.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .panelSurface(radius: 12)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(Theme.accent.opacity(0.55))
                .frame(width: 3.5, height: 3.5)
                .padding(.top, 5)
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct GuideStep: View {
    let number: Int
    let title: String
    let bodyText: String

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.link)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Theme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(bodyText)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
    }
}
