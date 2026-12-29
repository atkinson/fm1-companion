# FM-1 Companion — companion roadmap

Status: 27 December 2026. This is the working plan for the next iterations of
FM-1 Companion after the first companion release.

The app already covers the catalogue and installer, read-only full-flash
backup, flash-chip detection and a guarded full-flash restore. This roadmap is
about making those features trustworthy day to day, then making the app a
proper companion for the unit rather than a one-shot flasher.

## Principles

- **Nothing writes without a verified image and an explicit confirmation.**
  The restore guard (SHA-256, 1 MiB size, model, unit ID and flash chip) stays.
- **The unit’s identity is authoritative.** A stale macOS MIDI port name is a
  label, not the installed firmware. The factory unit ID and flash chip come
  from the ROM download mode.
- **Recovery is part of the feature.** A backup that cannot be restored, or a
  restore with no way out of download mode, is not finished.
- **A full-flash backup is the unit’s safety net.** The app should make it easy
  before any write, and should never imply that a preset backup replaces it.
- **No silent background writes.** No auto-flash on connect, no automatic
  package installs, no catalogue refresh without the user’s action.
- **Prefer the maker’s tools for firmware-specific data.** A universal preset
  editor for 613 firmwares is not a goal; link to the maker’s editor instead.

## Phase 0 — Validate the real restore

This is the gate before marketing restore as ready.

- Restore the same verified backup to the FM-1 in download mode, with the
  administrator prompt. Because the image matches the current flash, the
  helper should have no changed sectors; record whether it writes anything.
- Confirm the FM-1 returns to SLOOP and the flash still matches the backup.
- Record the result in the roadmap and the README hardware status.
- Only then move the restore button from “implemented” to “hardware-verified”.

Acceptance: a real restore finishes, the unit boots, the backup still verifies,
and the unit/chip guard refused nothing unexpectedly. This is user-gated: it
needs an administrator password and explicit consent for a flash-write test.

**Status (28 Dec 2026):** complete. The live preview found 0/256 sectors
different and offered no write. A controlled changed-sector test then restored a
temporary copy with one byte changed in an erased saved-data sector at
`0x93000`; exactly that 4 KiB sector was written and CRC-verified. The untouched
original backup was restored, the sector was written back and verified, and the
FM-1 restarted on SLOOP over MIDI. M-Flasher kept its own pre-restore backups.

## Iteration 1 — Restore trust and recovery

1. **Restore preview / flash map**
   - Show the regions in a backup and in the connected unit: boot area,
     factory/calibration data, application, saved projects.
   - Show which sectors differ before the user confirms.
   - If nothing differs, offer a “no changes” finish without a write.
2. **Restart from download mode**
   - Expose M-Flasher’s `restart` command in the app after a backup or restore.
   - Label it as RAM-only: no flash write.
   - Add a download-mode card on the FM-1 page when a USB download device is
     present, with Restart and Back up actions.
3. **Device health card**
   - Surface the helper’s `info`: model, bootloader, app status, flash chip,
     unit ID, loader version and last backup.
   - Add “Copy diagnostic report” for support; never include the chip key.
4. **Backup-before-write gate**
   - Make a verified full-flash backup the default prerequisite for install and
     restore, with an explicit “I already have a backup” escape for the stock
     V15 rollback.
5. **Tests**
   - Mock restore session: pre-flight writes nothing; only confirmation calls
     restore.
   - Restart command and no-write path.
   - Flash-map/diff logic with synthetic images.
   - UI smoke test for the guarded restore sheet.

Acceptance: a restore can be inspected before writing, a successful backup can
return the unit to firmware without a power-cycle, and a failed restore has a
clear next action.

**Status (27 Dec 2026):**
- [x] Live read-only pre-restore snapshot and sector/region diff (mock-tested;
  live hardware run still pending).
- [x] No-write finish when the live flash matches the backup.
- [x] Pre-restore snapshot preserved in the Backups library before a write.
- [x] Restart from download mode on the FM-1 page (`restart`, no flash write;
  hardware run still pending).
- [x] Device health card and copyable diagnostic report from the last real read.
- [x] Install sheet requires an explicit acknowledgement when no verified
  full-flash backup exists; stock V15 is exempt.
- [x] 38 tests, including flash diff, mock preview/confirmed restore, no-write
  identical restore, and restart arguments.
- [x] Hardware live preview: 0/256 sectors differ; no-write finish offered.
- [x] Hardware same-backup restore command: exit 0, “Nothing to write”, no
  sectors written.
- [ ] Restart hardware prompt approved (the app and helper commands are tested;
  the unit currently needs a power-cycle).

## Iteration 2 — Unit profiles and history

- **Per-unit profiles** keyed by the factory unit ID: label, flash chip,
  bootloader, last firmware, last backup, last install/restore.
- **Install history** with package name, digest, result, previous identity and
  timestamp.
- **One-click rollback** to the previous verified backup or stock V15.
- **Multiple FM-1s**: one window, multiple unit profiles; never mix backups.
- **Port aliases**: let the user name a stale MIDI port; keep the identity and
  the label separate.
- Migration for existing backups and manifests in
  `~/Library/Application Support/FM1Companion/Backups`.

Acceptance: two units or two firmware histories can be told apart; a user can
answer “what was on this unit before?” without reading filenames.

**Status (27 Dec 2026):**
- [x] Backups grouped into profiles by factory unit ID; existing library
  migrates without file changes.
- [x] Persistent local labels, selected unit, and a Units page with chip,
  bootloader, firmware, backup and verification counts.
- [x] Install and restore events recorded per unit with timestamp and digest;
  backup and pre-restore snapshots appear as activity from the library.
- [x] One-click **Restore latest** (guarded preview) and **Roll back to V15**.
- [x] Backups page filtering by unit and “Show all”.
- [x] 41 tests, including unit-registry persistence and grouping.
- [ ] Port aliases: not implemented in this slice; unit labels cover the
  identity distinction for now.
- [ ] Install failure and previous-firmware fields: successes carry the package
  digest and identity, not a full before/after firmware record.

## Iteration 3 — Backup vault

- Import existing M-Flasher `.bin` + `.json` pairs; export selected backups.
- Deduplicate by SHA-256; verify all; show verification timestamps.
- Retention rules and storage size; “move to Trash” remains reversible.
- A manifest that records what the user was told at restore time.
- No automatic deletion of the user’s only backup.

Acceptance: a backup made by M-Flasher or a previous app version can be imported,
verified and guarded-restored without touching the original files.

**Status (28 Dec 2026):**
- [x] Import matching `.bin` + `.json` pairs; selecting one half finds its
  sibling. Originals are copied, never modified.
- [x] Import validation: exactly 1 MiB and SHA-256 must verify; bad pairs are
  rejected before they enter the library.
- [x] Deduplicate by verified SHA-256; duplicates are skipped on import and
  existing identical images are labelled, never deleted automatically.
- [x] Export a pair to a chosen folder without changing the library copy.
- [x] Verify all, with per-backup verification timestamps and library size.
- [x] Restore record: the unit activity event plus the retained pre-restore
  snapshot; manual Trash remains reversible. No separate restore-manifest file.
- [x] 46 tests, including vault import, conflict/reject, dedupe, export and
  verify-all.

## Iteration 4 — Firmware lifecycle

- **Manual** catalogue refresh from The Firmware Hub, respecting its
  read-at-most-once-a-day rule; keep the bundled snapshot as the offline floor.
- Favorites and watchlists for makers and firmwares.
- New-release notices with changelog and source links.
- Package inspector: drop a `.fwsc` and see product, loader, size, SHA-256,
  hardware/chip requirements and whether the connected profile can use it.
- Compatibility filtering against the detected chip and current firmware.
- Pending offline downloads and storage management; no all-package bundle.

Acceptance: the library can be brought up to date without a browser, and the
user can see why a package is or is not safe for *this* unit.

**Status (28 Dec 2026, offline slice):**
- [x] Persistent firmware favorites and maker watchlists; Favorites filter.
- [x] Package inspector for `.fwsc`: identity, SHA-256, size, catalogue match,
  loader, m-bootloader and detected-chip compatibility.
- [x] Compatibility filter using the flash chip from the last full-flash read.
- [x] “New” indicator using the bundled snapshot's recent window.
- [x] 48 tests, including favorites persistence and compatibility logic.
- [x] Manual once-a-day catalogue refresh with an identifying User-Agent,
  normalized cache and CC BY attribution.
- [x] Package downloads resolve from makers' release assets; the hub's `/fw`
  mirror is not used as the app's package CDN.
- [x] Product identity renamed to **FM-1 Companion** (display, bundle, About,
  menus, docs) with a copy migration from the old support folder.
- [x] Persistent pending downloads for favorites/current results, with
  download/retry/remove controls and local-shelf behavior.
- [x] In-app new-release notification from the persisted catalogue diff.
- [x] Maker release alias resolution when the hub's mirror filename differs
  from the actual GitHub asset name. One deterministic source: the maker's
  release-assets page, selected by exact SHA-256. No fallback chain.
- [x] Internal Xcode target and scheme renamed to FM1Companion /
  FM1CompanionTests; project filename and source-folder paths remain legacy
  internal names.

## Iteration 5 — Diagnostics and MIDI

- MIDI monitor: handshake, identity and read-request trace, with timestamps.
- Port diagnostics for stale names, missing ports, hubs and update loaders.
- Device report export for troubleshooting; no secrets.
- Clear distinction between “running firmware”, “update loader”, “ROM download
  mode” and “no device”.

Acceptance: a user can explain why the app sees (or does not see) the FM-1
without reading the source.

## Iteration 6 — Expert hardware maintenance

- Stock bootloader / m-bootloader install and removal, only after a verified
  full-flash backup.
- Flash-map aware region operations; factory data protected.
- Old/new flash-chip warnings; m-bootloader not proven on the newer chip.
- Separate expert UI; not part of the normal install path.

Acceptance: expert operations are possible, reversible with a full backup, and
cannot be reached by accident.

## Continuous work

- Code signing and notarization for distribution; the helper is a separate
  signed executable.
- App update feed and release notes.
- Crash/log export and privacy-preserving diagnostics.
- Accessibility (keyboard, VoiceOver, contrast) and light/dark checks.
- Hardware validation matrix: original/newer flash chip, stock V15/V16,
  stock/m-bootloader, interrupted restore, unplug during write.

## Non-goals

- A generic preset or project editor for every community firmware.
- Auto-flashing or background installs on connection.
- Inferring the installed firmware from the macOS MIDI port name.
- Bundling all 613 packages.
- A restore that bypasses the unit-ID and flash-chip guard.
- Any “unbrick anything” claim that skips the ROM download mode or a full
  backup.

## Immediate next work

1. Run the Phase 0 restore validation with the user present.
2. Implement the restore preview/diff and the no-write finish.
3. Expose restart from download mode.
4. Add the device health card and diagnostic copy.
5. Add the backup-before-write gate and the Iteration 1 tests.
6. Then start unit profiles/history.
