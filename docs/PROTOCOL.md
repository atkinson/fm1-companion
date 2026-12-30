# FM-1 update protocol, as implemented here

This is a native implementation of the update protocol used by M-VAVE's
M-UPGRADE and by The Firmware Hub's browser installer. The framing, handshake
and install behaviour follow that installer (GPL-3.0-only, © 2026 Leo
Kuroshita / Hügelton Instruments). This note records what the Swift code does;
it is not a specification published by M-VAVE.

## Transport

The app opens a CoreMIDI input port with the MIDI 1.0 UMP protocol and an output
port to the matching destination. SysEx messages travel as SysEx7 UMP messages
(64 bits, six data bytes). CoreMIDI represents the `F0`/`F7` delimiters with the
SysEx7 start / continue / end status bits; the six-byte data fields **exclude**
the delimiters. On receive the app adds `F0` and `F7` back and splits complete
runs; on send it strips them and marks the chunks start / continue / end. A real
FM-1 reply captured over UMP is covered by the test suite.

A macOS MIDI port name is **not** evidence of the installed firmware: macOS can
keep the name from a previous enumeration (a SLOOP-running FM-1 can still appear
as “Felucca”). The app displays it as a port label and uses the handshake only
for the device identity.

The app probes only endpoints whose name, model, manufacturer or driver owner
looks like an FM-1, unless the visitor nominates a port explicitly.

## Frame layout

Every frame is:

```text
F0  <pack7(body)>  F7
```

The body is packed 8-to-7 bits: accumulate each byte's eight bits, emit seven
bits at a time, and flush the remaining bits at the end. `unpack7` reverses it.
The checksum is the complement of the body's byte sum from **offset 6 to the end
of the body (before the checksum byte)**:

```text
checksum = (~sum(body[6...])) & 0xFF
```

### Identity frame (device → app), command 0x11

```text
00 59 11  ?? ?? ??  <27 ASCII identity bytes>  <checksum>
```

The identity text is at offsets 6…32 and is null-padded; e.g. `FM-1_918` or
`ota-FM-1_900`. It parses as `name_version`, where the version is decimal.

### Read request (device → app), command 0x30

```text
00 59 30  len+8 lo  len+8 hi  00  flags  a0 a1 a2 a3  len lo  len hi  len hi2  checksum
```

Concretely the header is 14 bytes and the checksum follows it:

| offset | value |
| --- | --- |
| 0–2 | `00 59 30` |
| 3–4 | `requestLength + 8`, little-endian 16-bit |
| 5 | `00` |
| 6 | flags, echoed in the reply |
| 7–10 | image address, little-endian 32-bit |
| 11–13 | request length, little-endian 24-bit (≤ 512 in practice) |
| 14 | checksum |

### Reply (app → device), command 0x30

The header is the same through offset 12, but offset 13 is zero and the data
starts at offset 14:

| offset | value |
| --- | --- |
| 0–2 | `00 59 30` |
| 3–4 | `dataLength + 8`, little-endian 16-bit |
| 5 | `00` |
| 6 | flags (echoed from the request) |
| 7–10 | address, little-endian 32-bit |
| 11–12 | data length, little-endian 16-bit |
| 13 | `00` |
| 14… | data |
| 14+length | checksum |

At the end of each phase the device asks for `0xE0000000` (loader staged) or
`0xF0000000` (image written) with length 0. The app replies with the ASCII data
`success` followed by `00`, and the phase is complete.

## Constants

```text
handshake query    F0 00 32 45 00 00 00 40 7F F7
full identity      F0 00 32 45 08 00 00 40 00 7E 01 F7
start upgrade      F0 22 24 35 7F F7
```

The short identity query is followed by the full query only for fm1-base
firmwares that report a three-digit identity and are not M-VAVE's own
`FM-1_0dd` image.

## `.fwsc` package layout

A package is the logical flash image with 20 marker bytes inserted into its
first 20 blocks:

- block size `0x30` (48 bytes), data kept per block `0x2f` (47 bytes)
- marker for block `i` is at `i*0x30 + 0x2f`
- marker `0x7d` means "no character"
- otherwise `character = (marker - i - 1) & 0xFF`
- the first 20 characters are the package identity (`FM-1_918`)
- the logical image is the 20 × 47 data bytes followed by everything after
  byte `20*0x30 = 960`

The app verifies the file's SHA-256 and size against the catalogue, checks the
identity's hardware part against the connected device, and only then starts the
install. The package SHA-256 is checked again immediately before the write.

## Install sequence

1. Find a running (non-`ota-`) identity and compare its hardware model with the
   package product. `POCKET FM` is treated as the same hardware as `FM-1`.
2. Send `start upgrade`, wait about 2 seconds.
3. Serve the running firmware's reads from the logical image until it asks for
   `0xE0000000`. This stages the package's own update loader.
4. The FM-1 restarts. Wait up to 30 seconds for an identity beginning `ota-`.
5. Accept a loader whose identity is `ota-` plus the package product, or a
   loader in the older `ota-FM-1_9xx` family. Refuse every other loader (the
   stock rollback is the one exception: it may use any FM-1 loader).
6. Send `start upgrade`, wait about 2 seconds.
7. Serve the whole image until the loader asks for `0xF0000000`.
8. The FM-1 reboots; wait up to 40 seconds for a non-loader identity.
9. Check the returned identity against the package (exact, or a three-digit
   short identity that is a prefix). A mismatch is reported, not hidden.

The serving loop paces replies with a 10 ms gap, as the browser installer does.
It stops when the port disappears or the device goes quiet for the idle
timeout. Stage and write failures say whether the link was lost; both can be
resumed when the FM-1 is still in update mode.

## Resume and refusal rules

At the start of an install, the app looks for an update loader. If one exists:

- with an `ota-` identity matching the package product, or a known
  `ota-FM-1_9xx` identity, it writes the image directly;
- for the official V15 rollback, any FM-1 loader is accepted;
- otherwise it refuses and tells the visitor to finish that update with the
  updater that started it.

A device whose hardware model does not match the package is refused before
anything is written. The installer never probes ports that do not look like an
FM-1 unless the visitor asks it to.

The handshake does **not** expose the flash chip. The FM-1 has two: a Puya
`0x856014` in the first units and a UC25HQ80 `0xB36014` in units sold since
autumn 2026. The catalogue's `chip` field is the guide before a full-flash
backup; a backup through the ROM download mode reads the actual chip and the
app shows it. `old` packages are first-generation only: on a newer unit they
keep saves in RAM and updates from them may fail. The app requires an explicit
first-generation confirmation for those packages; `any` packages are untested
on the newer chip. The stock V15 path only works while the FM-1 still accepts
an update or starts in OCT− update mode.

## Full-flash backup

The update protocol above cannot read the whole flash. A full-flash backup uses
the AC791N mask ROM's USB download mode (USB `4C4A:8057`, `WL82 / UBOOT1.00`),
reached from running firmware with the soft key `F0 22 24 35 7D F7`. It is a USB
mass-storage/Bulk-Only transport, not USB MIDI:

- macOS gives the USB disk to its disk driver; a **root helper** must take it
  from the driver. The app launches a pinned, separate M-Flasher helper (MIT).
  The helper asks for the administrator password itself; the app never runs as
  root and never sees the password.
- The helper writes a small flash loader into RAM, reads all 1 MiB, and accepts
  the read only when the loader's CRC32 matches. If the loader lacks CRC32, it
  reads twice and compares.
- It saves a `.bin` image and a `.json` manifest (model, bootloader, firmware,
  flash ID, unit ID, chip key, loader, SHA-256). The app verifies the SHA-256
  again and stores the pair in its Backups library.
- Restore uses the same helper and download mode. Before writing, the app
  verifies the backup's SHA-256, its 1 MiB size, the connected unit's model,
  factory unit ID and flash chip; any mismatch refuses the write. The user must
  then confirm that the full flash, including the bootloader and saved data,
  will be replaced. The helper writes only differing sectors and reads every
  written sector back. The app does not auto-restart the unit.

Backend: M-Flasher v0.13.0, MIT,
<https://github.com/jvitkauskas/m-flasher>; the helper's notice and build
instructions are in `FirmwareHub/Resources/Helpers/`.

## Mid-frame and failure states

| failure | meaning |
| --- | --- |
| no device | no handshake answer on a candidate port |
| wrong device | identity model does not match the package |
| loader not found | staging finished but no `ota-` identity appeared |
| foreign loader | an update loader this app will not write through |
| stage stopped / lost | the running firmware stopped answering while staging |
| write stopped / lost | the loader stopped answering during the write |
| did not return | the write finished but no firmware identity came back |
| identity mismatch | the firmware came back but reports a different identity |

The UI turns these into recovery steps: resume, enter update mode with OCT−, or
restore the bundled official V15.

## Safety

The FM-1's chip has a bootloader in ROM that a firmware update does not
overwrite. That is why update mode and the stock image are always a way back.
This app writes the firmware area the package describes; it does not implement
the hub's low-level rescue script. Use the hub's rescue guide if update mode
cannot be reached at all.

## Credits

- The protocol implementation this app follows: The Firmware Hub installer,
  © 2026 Leo Kuroshita (@kurogedelic), Hügelton Instruments, GPL-3.0-only.
- The catalogue and the maker-first install policy: The Firmware Hub, CC BY 4.0.
- The FM-1 and its update tools: M-VAVE.
- CoreMIDI and SwiftUI: Apple.
