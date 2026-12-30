# FM-1 Companion

<p align="right"><img src="icon.png" alt="FM-1 Companion app icon" width="104"></p>

A native, offline-first **FM-1 desktop companion**: catalogue, USB-MIDI installer
and full-flash backup library for the **M-VAVE FM-1**.

The web [Firmware Hub](https://thefirmwarehub.com/) collates community firmware, its
metadata and a browser flasher. FM-1 Companion is the Mac counterpart: the catalogue and 14
curated packages ship inside the app, flashing is done over CoreMIDI, and the
whole library keeps working with the network off.

The product is **FM-1 Companion** (app bundle `FM1Companion.app`, bundle ID
`local.fm1companion.FM1Companion`). On first launch it copies the old
`~/Library/Application Support/FirmwareHub` folder into
`~/Library/Application Support/FM1Companion`; the old folder is left in place.
The Xcode targets and scheme are now `FM1Companion` and
`FM1CompanionTests`; only the `.xcodeproj` filename and source-folder names
remain as internal legacy paths.

![FM-1 Companion library, light](screens/library-light.png)

## What it does

- **Browse 613 firmwares offline.** Makers, versions, descriptions, licences,
  repositories, releases, package identities, SHA-256 digests, flash-chip
  caveats and install notes are all in the bundled catalogue.
- **Install over USB MIDI.** A native Swift port of the FM-1 two-phase update
  protocol (stage the update loader, then write the image) using CoreMIDI, not
  Web MIDI and not a browser.
- **Back up the whole chip — read-only.** A full-flash backup through the
  FM-1's ROM download mode saves firmware, bootloader, presets, patterns and
  projects as a 1 MiB image with a SHA-256 and a metadata manifest. The app
  detects the real flash chip from the backup.
- **Keep packages offline.** 14 packages are bundled: Felucca, SLOOP, sloopDX,
  Dinghy, zp12, X0X, ChoralRoot, Jangada, GHOULBOX, Melodee, ORBIT, AMB-1,
  FM-106 and Rainbow Mode. Any other package can be downloaded once and kept.
- **A way back — with a caveat.** M-VAVE's official FM-1 V15 is bundled and
  pinned byte-for-byte (`FM-1_015`, Apache-2.0), and installs without a network.
  It is the normal recovery when the FM-1 still accepts an update or starts in
  OCT− update mode. If an old-chip firmware has closed that path, use the
  chip's USB download mode and a full-flash tool — see the hardware section.
- **Import what you already have.** Drop a `.fwsc` file on the app; a catalogue
  match is verified by digest, an unlisted file is kept as unverified.
- **Refuse unsafe writes.** Every package is verified against the catalogue
  before a byte is sent. The app checks the instrument's hardware identity,
  refuses a foreign update loader, and can resume an interrupted write. It
  cannot see the flash chip, so first-generation-only packages require an
  explicit “this FM-1 has the original chip” confirmation.
- **Explain the recovery route.** Update mode (hold OCT− while switching on),
  the ROM bootloader, the two flash chips and the chip-specific rescue path are
  documented in the app.

## Screens

| | |
| --- | --- |
| ![Library](screens/library-light.png) | ![Firmware detail](screens/detail-dark.png) |
| Library, light | Firmware detail, dark |

## Native macOS interface

The SwiftUI presentation layer follows macOS semantic typography, colour,
controls, navigation and accessibility conventions. The Library is a native
list with toolbar search, filter and sort; firmware and stock details use native
forms; the sidebar is a source list; primary actions use standard bordered
buttons; sheets are resizable and close with Escape. A design-system test keeps
fixed font sizes, custom button styles, gradients, capsules and AppKit
presentation panels out of the views. Library identity tiles are generated from
firmware initials and SF Symbols; the app does not bundle maker card artwork,
whose rights the catalogue reserves to the makers.

See [UX-REVIEW.md](UX-REVIEW.md) for the measured before/after review,
census and screenshots.

## Build

Requirements: macOS 15 or later and Xcode 27 (the project uses the current
JSON project format and the Swift 5 language mode). No signing team is required
for a local ad-hoc build.

```sh
open FirmwareHub.xcodeproj
# Select My Mac, then Run
```

Or from a terminal:

```sh
xcodebuild -project FirmwareHub.xcodeproj \
           -scheme FM1Companion \
           -configuration Debug \
           -destination 'platform=macOS' \
           build
```

Tests:

```sh
xcodebuild -project FirmwareHub.xcodeproj \
           -scheme FM1Companion \
           -destination 'platform=macOS' \
           test
```

Build and package a release, including the docs beside the app:

```sh
tools/package_release.sh 1.3.0
```

The app version in `MARKETING_VERSION` must match the script argument. The
script builds, ad-hoc signs, verifies, copies `README.md`, `LICENSE`,
`THIRD_PARTY.md`, `MANUALS-NOTICE.md` and `QUICKSTART.txt` beside the app, and
writes the zip and SHA-256 to `dist/`.

Refresh bundled maker manuals before packaging when the catalogue changes:

```sh
python3 tools/fetch_manuals.py
```

The script records each source URL, licence and digest in
`FirmwareHub/Resources/Manuals/manifest.json`. Failures stay available through
the online maker-guide link and the on-demand cache.

The app is **not sandboxed**, because a full-flash backup needs the FM-1's USB
download disk, which macOS only releases to a root-owned helper. The app itself
runs as your user; the bundled MIT-licensed M-Flasher helper asks macOS for an
administrator password when it takes the download device. The app never sees
the password. Optional downloads and MIDI work as before.

## Using it

1. Connect the FM-1 with a USB **data** cable. The app watches the MIDI ports
   whose names or USB identity look like an FM-1; the FM-1 page can probe a
   differently named port explicitly.
2. Pick a firmware and press **Install on FM-1**. The sheet shows the verified
   product, size and SHA-256, and what will happen.
3. Confirm you have backed up presets/patterns, then install. A full install is
   two phases and takes about a minute; keep the cable connected.
4. If the FM-1 is already in update mode, the app resumes the write through its
   known `ota-FM-1_9xx` loader. A foreign loader is refused.
5. Stuck? **Safety & Rescue** covers update mode and the bundled official V15.

Offline library locations:

- Bundled: `FM1Companion.app/Contents/Resources/*.fwsc` (and the stock image)
- Downloads: `~/Library/Application Support/FM1Companion/Packages/`
- Imports: `~/Library/Application Support/FM1Companion/Imported/`
- Full-flash backups: `~/Library/Application Support/FM1Companion/Backups/`

### Full flash backups

On the **FM-1** page, **Back up full flash** switches the unit into its ROM
download mode, asks macOS for the administrator password, and reads the whole
1 MiB flash twice; the chip's CRC32 must match before the image is accepted.
The read is checked again against the saved SHA-256 in the app.

- The image contains **your presets, patterns and projects**. It is saved with
  `0600` permissions and should stay private.
- The FM-1's screen freezes during the read. Power-cycle it afterwards; no
  firmware or settings are written.
- The **Backups** section lists each image with its firmware, bootloader, flash
  chip, factory unit ID, digest and verification state.
- The backup also detects the flash chip automatically: the app shows
  **Original 0x856014** or **Newer 0xB36014** once it has a backup.
- **Restore** is enabled from the Backups section, behind a read-only pre-flight.
  The app proves the image SHA-256, then reads a fresh snapshot of the connected
  flash and refuses unless the model, factory unit ID and flash chip match the
  backup. It shows a sector map and which regions would change; if the live
  flash already matches, it offers a **no-write finish**. A second checkbox
  confirms the full-flash write, including the bootloader. The helper writes and
  reads every written sector back.
- Confirming the write first saves the **live pre-restore snapshot** to the
  Backups library, so the pre-write state is recoverable even if the target
  image is wrong.
- Restore is a full-chip operation. The image replaces the current firmware,
  presets, patterns and projects with the ones in the backup. The app does not
  auto-restart the unit; after a success, use **FM-1 → Restart from download
  mode** (no flash write) or power-cycle it.
- The **FM-1** page includes a **Device health** card built from the last real
  read — chip, bootloader, firmware, unit ID, loader and app status — with a
  copyable diagnostic report that omits the chip key.
- Live restore preview and same-backup restore have now been exercised on the
  physical FM-1: the app entered download mode, read all 1 MiB, confirmed the
  unit ID, chip and bootloader, and found **0 of 256 sectors different**. The
  app offered its no-write finish, and M-Flasher's restore command returned
  exit 0 with **“Nothing to write: the flash already holds this.”** No sectors
  were written.

### Backup vault

The Backups page imports and exports M-Flasher pairs without changing the
originals:

- **Import backup…** accepts a `.bin` + `.json` pair (select both, or just one
  half and the app finds its sibling). The image must be exactly 1 MiB and match
  its saved SHA-256. Duplicate digests are skipped; bad pairs are rejected.
- **Export…** copies the pair to a folder you choose. The library copy is left
  untouched.
- **Verify all** re-reads every image and compares it with its saved digest.
  Each card shows the last verification time.
- Identical images are marked **Duplicate SHA-256**; nothing is deleted
  automatically. Moving a backup to the Trash remains reversible.
- The header shows the library size. Restore events in the unit activity are the
  record of what was restored, alongside the automatic pre-restore snapshot.

### Favorites, watchlists and package inspection

- Star a firmware, or watch a maker, from the firmware detail page or the
  library context menu. The **Favorites** filter shows both, and the choices
  persist in `UserDefaults` on this Mac.
- **Fits this FM-1** uses the flash chip from the last full-flash read. On a
  unit identified as the newer `0xB36014` chip, firmware marked first-generation
  only is hidden. Without a full-flash read the filter cannot judge the unit.
- **Inspect package…** opens a `.fwsc` without copying or installing it.
  It shows the product identity, package SHA-256, size, catalogue match, loader,
  m-bootloader expectation and the detected unit's chip, with one of
  compatible / caution / blocked / unlisted. The inspector only opens the
  normal Library or On this Mac flow; it never writes flash.
- New catalogue entries (within the hub's recent window) carry a **New** tag.

The catalogue can be refreshed manually at most once a day. The bundled
snapshot remains usable offline.

### Offline downloads and release notices

- **Download → Download Favorites / Download Current Results** starts a
  persistent set of pending downloads. Each package is fetched from its maker;
  once finished, it is in the local shelf and installs with the network off.
- The **On this Mac** page shows pending downloads, their size, the active
  download and any error, with Download/Retry and Remove Pending controls.
  Nothing downloads until you choose a download action.
- Failed downloads are kept as a reviewable list. The completion toast offers
  **Review**, and On this Mac shows **Needs Attention** with **Retry All**,
  per-item **Retry**, **Release Page** and **Dismiss**. Failures persist across
  launches instead of disappearing with the toast.
- Pending downloads resume automatically at launch. A transient failure is
  retried in place, then the queue continues with the remaining packages and
  retries the failure later with backoff. Only permanent failures (for example,
  a maker release page that returns 404) stop being retried; they remain
  visible as failed and can be retried manually.
- Every firmware row shows its download state with an icon and text: green
  **Bundled** / **On this Mac**, blue **Imported**, orange **Download Pending**,
  a spinner and **Downloading…**, red **Download Failed**, or grey
  **Not Downloaded**. Colour is never the only signal.
- A catalogue refresh produces an in-app **Catalogue updated** notice with new
  and updated release counts. **Show new** filters to those releases, and
  **Download Updates** fetches them. The summary is stored locally; it is not a
  remote push notification.
- The bundled 14 packages and official V15 are immediately offline. Other
  firmware needs one online fetch first; that is the only network dependency.

### Units

The **Units** section groups every full-flash backup by the factory unit ID read
from the chip. Existing backups are grouped automatically.

- Each unit has a local label, last read, flash chip, bootloader, firmware,
  backup count and verification count.
- Install and restore events are recorded per unit with a timestamp and digest.
  Backup and pre-restore-snapshot events are shown from the library itself.
- **Restore latest** opens the normal guarded preview using only that unit's
  verified backup.
- **Backups** filters the library to that unit; **Roll back to V15** runs the
  normal official-installer flow.
- Unit labels and activity live in
  `~/Library/Application Support/FM1Companion/units.json`, readable only by your
  user account.

The download-mode backend is a pinned build of
[M-Flasher](https://github.com/jvitkauskas/m-flasher) (`v0.13.0`, MIT), bundled
as a separate helper. Its licence, source commit and build instructions are in
`FirmwareHub/Resources/Helpers/`.

The catalogue is a snapshot of The Firmware Hub's public feed from
27 December 2026. **Refresh catalogue** reads `catalog.json` at most once a day,
with an identifying User-Agent, and keeps the normalized result for offline
launches. The app does not read the hub's HTML pages.

Packages are downloaded from the makers' release assets, not from The Firmware
Hub's `/fw/` mirror. The catalogue's SHA-256 and size are still checked before a
download is accepted. When the hub's mirror filename differs from the maker's
release asset name — for example `felucca8-1.9.3.fwsc` versus
`argo-1.9.3.fwsc` — the app reads the maker's public release-assets page and
selects only the asset whose `sha256:` digest exactly matches the catalogue.
There is no direct-URL, API or size fallback; a missing or mismatched digest is
a visible error that links to the maker's release page. Resolved URLs are cached.
If a maker has no resolvable GitHub release page, the app links out instead of
falling back to the hub's mirror.

## Hardware revisions: the flash chip

There are two FM-1 flash chips:

- **Original** Puya, ID `0x856014` — the first units.
- **Newer** UC25HQ80, ID `0xB36014` — FM-1s sold since autumn 2026.

The chip is **not** exposed by the USB update identity (`FM-1_900` etc.), so
neither this app nor the hub's installer can detect it from the handshake. A
**full-flash backup** does read the chip ID and the app shows it afterwards;
until you make one, use the package labels and the chip confirmation. The
catalogue's `chip` field classifies each package:

- `new` — saves on the newer chip and works on every FM-1.
- `any` — does not check the chip; the hub has not tested it on the newer chip.
- `old` — first FM-1s only. On a newer unit it keeps saves in RAM (lost when
  powered off) and updates from it may fail.

The app tags `old` packages **First-gen chip**, warns on the detail page, and
requires an explicit **“This FM-1 has the original 0x856014 flash chip”**
checkbox in the install sheet. Do not tick it on a newer unit. The **Saves on
newer FM-1s** filter includes `new` and `any`; read the detail warning for `any`.

If a newer FM-1 is already running an old-chip firmware:

- Don't reinstall again and again.
- The ROM bootloader is intact, but OCT− update mode may not help.
- Put a newer-chip firmware on through the chip's USB download mode
  (`WL82 UBOOT1.00`) after a full-flash backup. The hub's chip rescue page has
  the current tools: <https://thefirmwarehub.com/tools/rescue/#chip>.
- V15 is the normal way back once an update path is open; it is not a substitute
  for the download-mode rescue.

m-bootloader is a deeper change and is not proven on the newer chip. This app
does not install it; packages that need it are flagged as maker-installer /
experimental and require the extra confirmation.

## How the firmware data was prepared

`tools/prepare_data.py` normalizes the hub's CC BY 4.0 catalogue, copies the
seed packages out of the makers' releases, verifies every size and SHA-256, and
generates the bundled attribution. To regenerate:

```sh
python3 tools/prepare_data.py \
    --catalog tools/source/catalog-2026-12-27.json \
    --packages /path/to/downloaded/fwsc-files
```

The seed set is deliberately small (14 + stock) so the app stays a reasonable
size. Everything else is one click away and becomes offline-ready once fetched.

## Tests

The suite covers the parts that can be checked without an FM-1:

- catalogue loading and the 613 entry schema;
- flash-chip compatibility semantics (`new` / `any` / `old`);
- backup metadata parsing and SHA-256 verification;
- the bundled M-Flasher helper starting from the app host;
- restore pre-flight: matching unit/chip passes; another unit, another chip, a
  corrupt image and an invalid unit ID are refused;
- M-Flasher info parsing and the exact restore and restart command arguments;
- unit grouping by factory unit ID, including unknown IDs, and persistence of
  unit labels and install/restore events;
- backup-vault import of valid pairs, sibling discovery, duplicate skipping,
  corrupt-pair rejection, export without changing the library copy, and
  verify-all/storage/duplicate reporting;
- persistent firmware and maker favorites, and package compatibility against
  the detected flash chip, including newer-chip refusal and product mismatches;
- persistent pending-download state and catalogue-change summaries, plus the
  new/updated diff;
- maker release-asset resolution from release HTML by exact SHA-256 only, with
  all 43 of the test download set's assets validated and no fallback chain;
- flash-map sector/region diffing: identical images, changed application and
  factory sectors, and full coverage of the 1 MiB chip;
- the full restore session with a mock helper: a live read-only preview reaches
  ready without writing; a confirmed action preserves the pre-restore snapshot
  and then calls restore; an identical image offers no write;
- every bundled seed package (size, digest, identity, extracted image length);
- the stock V15 digest and package layout;
- 8→7 packing, response frames, identity frames and device read requests;
- UMP SysEx7 send/receive delimiters and a real FM-1 reply captured over
  CoreMIDI, including 650-byte messages;
- a virtual FM-1 that runs the complete two-phase install, resume, stock
  rollback, foreign-loader refusal, wrong-hardware refusal, loader timeout,
  mid-write disconnect and post-write identity mismatch;
- CoreMIDI client creation and endpoint discovery inside the sandboxed app host.

```text
84 tests, 0 failures
```

**Hardware status.** CoreMIDI detection, handshake, identity parsing and
**read-only full-flash backup** have been verified against a physical FM-1
running **SLOOP 2.8.5**. The backup reports the original **0x856014** flash
chip, stock M-VAVE bootloader, a 1 MiB image and a matching CRC32/SHA-256. Its
update identity is `FM-1_900` (SLOOP's catalogue product; Felucca 1.8.6 is
`FM-1_918`), while the macOS MIDI port name still says “Felucca” from an earlier
firmware — a useful reminder that a port name is a label, not the installed
firmware. The full-flash restore path is now hardware-verified in two ways. A same-backup
restore found 0 of 256 sectors different and wrote nothing. A controlled
changed-sector test then restored a copy with one byte changed in an erased
saved-data sector at `0x93000`; M-Flasher wrote exactly that 4 KiB sector,
verified the chip CRC, and saved its own pre-restore backup. The untouched
original backup was then restored, the same sector was written back and
verified, and the FM-1 restarted on SLOOP over MIDI. The changed-sector backup
was a temporary test copy, not a library backup. The app's firmware **install
over CoreMIDI** has also been exercised on this physical FM-1. It is still
safety-critical software: use the bundled official V15 as the way back and keep
a full-flash backup before flashing.

## Roadmap

The companion roadmap is in [docs/ROADMAP.md](ROADMAP.md): restore
preview and recovery, per-unit history, a backup vault, catalogue refresh and
favorites, diagnostics, and only then expert bootloader maintenance. Iteration 1
(restore preview/diff, restart and device health) is complete; Iteration 2
(unit profiles, labels, activity and per-unit backup filtering), Iteration 3
(backup vault import/export, dedupe, verify-all and storage visibility), and the
favorites/package-inspection/no-network half of Iteration 4 are implemented.
The download and release-notice work is implemented. A focused safety review
tightened install identity matching, multi-unit install refusal, per-unit
full-backup gating, helper timeouts, and corrupt-catalogue recovery. The
changed-sector restore test, the firmware install test and the native
UX/accessibility pass are complete. The remaining verification work is a full
VoiceOver/large-text pass.

## Protocol notes

See [PROTOCOL.md](PROTOCOL.md) for the SysEx frame format, the
`0x30` read handshake, the two finish addresses, the `.fwsc` marker layout and
the UMP SysEx7 mapping.

The SysEx framing, handshake and install behaviour are ported from
The Firmware Hub's browser installer, © 2026 Leo Kuroshita (@kurogedelic),
Hügelton Instruments, GPL-3.0-only. This app is an independent native
implementation and is released under the same licence.

## Layout

```text
FirmwareHub/
  AppModel.swift            navigation, filtering and actions
  Models/                   catalogue, .fwsc packages, FM-1 identity
  Services/
    MIDI/                   CoreMIDI transport, protocol frames, updater
    PackageStore.swift      bundled, downloaded and imported packages
    DeviceMonitor.swift     endpoint discovery and identity scanning
    InstallSession.swift    install sheet state machine
  Views/                    SwiftUI screens
  Resources/                catalogue, seed manifest, packages, licences
FirmwareHubTests/           protocol, catalogue and virtual-device tests
tools/                      catalogue snapshot and data preparation
docs/                       protocol notes and screenshots
```

## Licences

- **This app**: GPL-3.0-only. See [LICENSE](../LICENSE).
- **Catalogue data**: CC BY 4.0, The Firmware Hub. The bundled file carries the
  attribution in `catalogue.json` and in the About screen.
- **Bundled firmware**: each maker's licence, copied byte-for-byte. The list,
  makers, licences and source links are in
  `FirmwareHub/Resources/Bundled Firmware.md` and on the About screen.
- **Official FM-1 V15**: M-VAVE, Apache-2.0. The licence, NOTICE and third-party
  notices are bundled alongside the image.

FM-1 Companion is an independent, unofficial tool and is not affiliated
with M-VAVE or The Firmware Hub. A firmware changes what the instrument runs and can
erase presets and patterns. Back up first and use it at your own risk.
