# FM-1 Companion

<p align="left"><img src="docs/icon.png" alt="FM-1 Companion icon" width="96"></p>

A native macOS companion for the **M-VAVE FM-1**: browse community firmware,
install it over USB MIDI, and keep full-flash backups of your unit.

FM-1 Companion is an independent, unofficial project. It is not affiliated with
M-VAVE or [The Firmware Hub](https://thefirmwarehub.com/).

**[Download the latest release](https://github.com/atkinson/fm1-companion/releases/latest)**

![FM-1 Companion library](docs/screens/library-light.png)

## Download and install

The release is an **unsigned, ad-hoc-signed macOS app**. Apple has not notarized
it, so macOS will warn you the first time it opens. Only download it from this
repository, and check the SHA-256 published with the release.

1. Download `FM1Companion-1.3.1-macOS.zip` from the
   [releases page](https://github.com/atkinson/fm1-companion/releases/latest).
2. Unzip it and drag `FM1Companion.app` into **Applications**.
3. Control-click the app and choose **Open**, then **Open** again.
4. If macOS instead says the app is damaged, remove the download quarantine:

   ```sh
   xattr -dr com.apple.quarantine /Applications/FM1Companion.app
   ```

   Then open it normally.

The full-flash backup helper is a separate executable inside the app. If macOS
blocks it when you start a backup or restore, clear the quarantine on the whole
app once with the same command. Nothing else in the app needs this.

You can verify the download before opening it:

```sh
shasum -a 256 ~/Downloads/FM1Companion-1.3.1-macOS.zip
```

The release checksum is published in the release notes.

The zip also includes `README.md`, `QUICKSTART.txt`, `LICENSE` and
`THIRD_PARTY.md`. The same Quick Start is available inside the app from
**Help → Quick Start**.

Maker guide texts are bundled in the app where available, with their source URL
and licence recorded in each file. A manifest is included at
`FirmwareHub/Resources/Manuals/manifest.json`. Guides added after a release can
still be fetched with **Download Guide for Offline** and are cached under
`~/Library/Application Support/FM1Companion/Manuals/`.

Maker manuals are **not bundled or redistributed**. When you choose
**Download Guide for Offline** on a firmware page, the app fetches the maker's
guide and keeps a plain-text copy under
`~/Library/Application Support/FM1Companion/Manuals/`.

### Requirements

- macOS 15 or later.
- An M-VAVE FM-1 and a USB **data** cable.
- Full-flash backup and restore need the bundled M-Flasher helper, which is
  currently **Apple silicon only**. The app itself is a universal build.
- Full-flash backup and restore ask macOS for an administrator password. The app
  itself runs as your user and never sees that password.

## Quick start

1. Connect the FM-1. The app watches CoreMIDI ports that look like an FM-1.
2. Browse the **Library**, open a firmware, and read its compatibility notes.
3. Press **Install on FM-1**. The sheet shows the verified identity, size and
   SHA-256 before anything is written.
4. For a new unit, make a **Back Up full flash** first from the **FM-1** page.
5. If anything goes wrong, the bundled official M-VAVE V15 image is available
   under **Safe starting point** and **Safety & Rescue**.

The first launch creates
`~/Library/Application Support/FM1Companion/`. Downloads and imports are kept
there; full-flash backups contain presets, patterns and projects and should stay
private.

## What it does

- **Offline catalogue.** Browse 613 firmware entries with makers, versions,
  release links, licences, package identities and SHA-256 digests. Fourteen
  curated packages and the official V15 image are bundled.
- **Native USB-MIDI installer.** The FM-1 update handshake and two-phase write
  are implemented in Swift over CoreMIDI. Packages are verified against the
  catalogue before a byte is sent.
- **Full-flash backup and guarded restore.** Read the whole 1 MiB chip through
  the FM-1 ROM download mode. Restores are preflighted against the factory unit
  ID, model and flash chip, with a live diff and a pre-restore snapshot.
- **Maker guides.** Firmware details include the maker's guide, browser demo,
  editor and video links where listed. Available guides are bundled as
  searchable text, with source and licence headers; newly listed guides can be
  fetched and cached locally.
- **A way back.** The official V15 image is bundled, pinned and installable
  offline.
- **Import your own packages.** Drop a `.fwsc` file on the app. Catalogue
  matches are verified; unlisted files are kept as unverified imports.
- **Works offline.** Network access is only used when you choose to download a
  package or refresh the catalogue.

## Safety and current status

This is firmware-writing software. Back up first.

- **Hardware-tested, still safety-critical.** Firmware installation over USB
  MIDI has been exercised on a physical FM-1, and the full-flash backup and
  guarded restore paths are hardware-tested. Use the bundled official V15 as
  your recovery route and keep a full-flash backup.
- Restore is a full-chip operation. It replaces the current firmware, presets,
  patterns and projects with the contents of the backup.
- The app refuses packages that do not match the connected hardware identity,
  refuses foreign update loaders, and cannot detect the flash chip until a
  full-flash backup has been taken.
- No software can guarantee recovery from every interrupted write. Use a good
  USB cable, do not unplug during a write, and keep a full-flash backup.

See the in-app **Safety & Rescue** page for update-mode recovery and chip
details.

## Build from source

Requirements: **macOS 15 or later** and **Xcode 27 or later**. The project uses
Xcode's current `.xcproj` format. No Apple Developer team is required for a local
build.

```sh
git clone https://github.com/atkinson/fm1-companion.git
cd fm1-companion
open FirmwareHub.xcodeproj
```

Select **My Mac** and press Run.

Or build from the terminal:

```sh
xcodebuild -project FirmwareHub.xcodeproj \
           -scheme FM1Companion \
           -configuration Debug \
           -destination 'platform=macOS' \
           build
```

Run the tests with:

```sh
xcodebuild -project FirmwareHub.xcodeproj \
           -scheme FM1Companion \
           -destination 'platform=macOS' \
           test
```

For development notes, architecture, protocol details and hardware test status,
see [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Data and permissions

- Application support: `~/Library/Application Support/FM1Companion/`
- Backups: `~/Library/Application Support/FM1Companion/Backups/`
- The app is not sandboxed because the full-flash helper needs the FM-1 USB
  download device. MIDI, downloads and the UI run without administrator rights.
- The app has no telemetry and no updater. It reads the public Firmware Hub
  catalogue at most once a day when you ask it to refresh.

## Licence

FM-1 Companion is free software, licensed under
[GPL-3.0-only](LICENSE).

Third-party components and bundled firmware remain under their own licences.
See [THIRD_PARTY.md](THIRD_PARTY.md), the bundled notices in
`FirmwareHub/Resources/`, and the makers' linked source repositories.

The catalogue is a snapshot of The Firmware Hub's public data, licensed
CC BY 4.0. Card artwork is not bundled; maker and firmware names belong to their
owners.
