# Third-party notices

FM-1 Companion is an independent, unofficial tool. It is not affiliated
with M-VAVE or The Firmware Hub.

## Catalogue data

- Source: **The Firmware Hub**, <https://thefirmwarehub.com/>
- File: `catalog.json` (snapshot read 27 December 2026)
- Licence: **CC BY 4.0**
- Attribution: "Firmware list: The Firmware Hub – https://thefirmwarehub.com"
- The bundled `catalog.json` records this attribution and the catalogue URL.
  Card texts and pictures belong to their makers; every firmware links to its
  maker, repository and source.

## Update protocol

The SysEx framing, handshake, two-phase install and failure handling follow
The Firmware Hub's browser installer:

- © 2026 Leo Kuroshita (@kurogedelic), Hügelton Instruments
- Licence: **GPL-3.0-only**
- The native Swift implementation in this project is released under
  GPL-3.0-only as a derivative of that protocol work.

## Bundled firmware packages

The seed packages in `FirmwareHub/Resources/Packages/` are copied byte-for-byte
from their makers' releases (the hub's mirror was used only to obtain the seed
files at build time). Every package is verified against the catalogue's SHA-256
before it is bundled and again before each install. Makers, versions, licences
and source links are listed in `FirmwareHub/Resources/Bundled Firmware.md` and
on the app's About screen. At runtime, packages are fetched from the makers'
release assets, not from The Firmware Hub's package mirror.

The packages are not relicensed by this project. Each remains under its maker's
licence, including GPL-3.0, MPL-2.0 and others.

## Official FM-1 V15 image

`FM-1_015.fwsc` is M-VAVE's published official image:

- Source: <https://github.com/m-vave/fm1_open>
- Licence: **Apache-2.0**
- The bundled `M-VAVE-LICENSE-Apache-2.0.txt`, `M-VAVE-NOTICE.txt` and
  `M-VAVE-THIRD_PARTY.md` travel with it.
- Digest: `db1642b2b6fa5c2cccb11ffd13878068bb28601678d3644049f99dc40e7edb8a`

## Full-flash backup helper

The download-mode backup backend is a separate executable built from
[M-Flasher](https://github.com/jvitkauskas/m-flasher) by jvitkauskas:

- Version: **v0.13.0**, source commit `018e3de02f7395f576a5b49f183102e045d09535`
- Licence: **MIT** (`FirmwareHub/Resources/Helpers/M-FLASHER-LICENSE.txt`)
- Build: `cargo build --release`, ad-hoc signed; SHA-256 and instructions in
  `FirmwareHub/Resources/Helpers/M-FLASHER-BUILD.md`
- M-Flasher is not linked into the app. It is a separate helper that asks macOS
  for administrator rights through `AuthorizationExecuteWithPrivileges` when it
  captures the USB download disk. The app never runs as root and does not see
  the password.

The helper contains the MIT-licensed flash loader and m-bootloader builds from
[m-bootloader](https://github.com/jvitkauskas/m-bootloader) (© 2026 Julius
Vitkauskas). Their notices are in
`FirmwareHub/Resources/Helpers/M-FLASHER-NOTICE.md`.

The helper's USB stack includes [libusb](https://github.com/libusb/libusb),
licensed **LGPL-2.1**. It is inside the separate helper executable; the source
is available from the libusb project and from the M-Flasher source tree's
`rusb`/`libusb1-sys` dependencies.

## Apple frameworks

CoreMIDI, CryptoKit, SwiftUI, AppKit and Foundation are used under the Apple
SDK licence. No third-party Swift packages are linked. The only third-party
executable is the separate M-Flasher helper described above.

## Bundled maker guides

The app bundles plain-text conversions of maker guides linked by The Firmware
Hub catalogue:

- The source URL and licence are included at the top of every guide file.
- Source URLs, licences, formats and SHA-256 digests are recorded in
  `FirmwareHub/Resources/Manuals/manifest.json`.
- Images and guides that could not be fetched remain available through the
  online maker link and the app's on-demand cache.
- The catalogue's maker licences are recorded in `catalog.json`; the app does
  not relicense the guides.
