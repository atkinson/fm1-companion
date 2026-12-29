# macOS UX review — FM-1 Companion

Review date: 28 December 2026  
Build: `FM1Companion`, macOS 26 / Xcode 27  
Method: source census, light and dark window captures, a 960 × 640 minimum-window pass, and the full test suite. This was a UX and accessibility review, not a visual-regression or screen-reader certification.

## The diagnosis

The app read as a Dribbble concept rather than a Mac utility: giant gradient cover
art, a custom orange brand palette, capsules everywhere, 9–10.5 pt metadata, and
custom buttons with no native focus treatment. The navigation was already
SwiftUI, but the presentation layer had its own design language.

The measured census made the problem concrete:

| Measure | Before | After |
|---|---:|---:|
| Fixed `.system(size:)` text declarations | 415 | **0** |
| Distinct fixed text sizes | 29 | **0** |
| Declarations below 11 pt | 192 | **0** |
| Semantic text-style declarations | 1 | **339** |
| Custom button-style applications | 73 | **0** |
| Native bordered/prominent/borderless buttons | 0 | **88** |
| Gradients in views | 4 | **0** |
| Shadows in views | 4 | **0** |
| `Capsule` shapes in views | 10+ | **0** |
| Accessibility modifiers | 7 | **78** |
| Explicit accessibility labels | 3 | **18** |
| Heading traits | 0 | **38** |
| Reduce Motion checks | 0 | **2** |
| Hex colour literals | 17 | **0** |
| AppKit presentation panels in views | `NSOpenPanel` | **0** |

## Surface purposes

| Surface | Purpose | Decision |
|---|---|---|
| Library | Scan, compare and choose firmware | Native `List`, toolbar search/filter/sort, a transparent “Try Next” shortlist, initials/kind identity tiles |
| On this Mac | Manage the offline shelf | Metric summary, GroupBox downloads, local rows |
| FM-1 | Diagnose connection and health | Form-like grouped sections, explicit status text |
| Units | Identify a unit and its history | Grouped unit card, activity, actions |
| Backups | Decide which image to verify or restore | Grouped backup cards, native destructive confirmation |
| Safety & Rescue | Recover when an install goes wrong | Readable prose column with grouped steps |
| About | Provenance, licences, credits | Actual app icon, native About panel, grouped content |
| Settings | Administrative choices | Native `Form` (kept; it was already correct) |
| Firmware detail | Decide whether to install | Native `Form` with Actions, About, Package, Links, Safety |
| Sheets | Commit an install, backup or restore | Native controls, resizable sheets, Escape-to-close |

## Confirmed failures, now fixed

1. **Typography did not scale.**  
   415 fixed font declarations, 29 sizes and 192 uses below 11 pt. Replaced
   with semantic styles from `.caption` through `.title`. Only two monospaced
   declarations remain, both for SHA-256 values.

2. **The controls were a private visual language.**  
   73 custom capsule button applications and 0 native ones. Replaced with
   `.borderedProminent`, `.bordered` and `.borderless`; primary actions now use
   the system accent and native focus rings.

3. **The Library optimised for a screenshot, not a 624-item task.**  
   Three oversized, gradient-covered cards per row. Replaced with a native inset
   `List`: a compact glyph, name/version, maker, two-line description, availability
   and package facts. Filtering and sorting moved into native toolbar menus.

4. **The sidebar was branded content.**  
   A logo header and catalogue-marketing footer sat above a native sidebar list.
   Removed; the sidebar is now a source list with counts and a one-line device
   status. Provenance lives in About.

5. **The hierarchy opened with marketing copy.**  
   “624 ways to wake it up”, “Your FM-1, over USB MIDI” and “Stuck? Start here.”
   became Library, FM-1 and Safety & Rescue, with descriptive subtitles.

6. **Accessibility was effectively unmanaged.**  
   Seven accessibility modifiers, three labels, no heading traits, no focus
   handling and no Reduce Motion handling. Added:
   - text labels on every icon-only close/trash action;
   - heading traits on page, group and section titles;
   - selected/value state for sidebar and device status;
   - combined row labels that state firmware, maker, kind and availability;
   - Reduce Motion support for the toast and drop-target animation;
   - Escape shortcuts for the task sheets;
   - 24 pt minimum close targets;
   - resizable sheets so larger text is not trapped in a fixed frame.

7. **Long-form text was too small and too wide.**  
   Guide and About prose now use body text in a constrained reading column;
   normal paragraphs are no longer caption-sized or stretched across the window.
   The 960 × 640 minimum-window pass showed no clipped rows or controls.

8. **AppKit was used for a presentation concern.**  
   Backup export used `NSOpenPanel`; it now uses SwiftUI’s `.fileImporter` with a
   folder content type. AppKit remains only where there is no SwiftUI equivalent:
   pasteboard, Finder reveal, CoreMIDI, and the standard About panel/menu bridge.

9. **The toolbar twitched during the three-second device watch.**
   The toolbar observed `DeviceMonitor.status`, which changes when
   `isScanning` toggles even when the connected unit has not changed. Each
   observation rebuilt the toolbar and re-measured the device/filter group.
   The toolbar now observes a settled `connectionStatus` that only changes when
   the actual device state changes. Ten window captures at 400 ms intervals
   across a scan showed zero pixel difference in the toolbar strip.

## Rejected candidate findings

- **“Search is missing.”** It was already `.searchable`; it only needed to move
  into the native toolbar presentation. No new search system was built.
- **“Settings is custom.”** It was already a native `Form`; it was left alone.
- **“Replace every AppKit use.”** Not desirable. CoreMIDI, the pasteboard and
  Finder reveal are service boundaries, not view construction.
- **“The stock recovery banner must go.”** The function is important. It became a
  native row in the Library rather than a dark gradient billboard.

## Design calls

- **List, not grid.** With 624 items, scanning name, maker and status is faster in
  a list. A grid could return later as an optional browse mode.
- **No maker artwork was bundled.** The catalogue's own note reserves card
  pictures to makers, so identity is generated from firmware initials and the
  kind's SF Symbol. This gives a distinct visual without redistribution risk.
- **System accent, not brand orange.** The app now follows System Settings. The
  app icon carries the product identity; controls do not.
- **Grouped cards remain for Units and Backups.** These are decision surfaces
  with activity, verification and destructive actions, not uniform table data.
  They use standard GroupBox-style containers and native controls.
- **In-app About remains.** The native About menu opens the standard panel; the
  in-app page remains because it carries catalogue provenance and licence texts.

## Sidebar navigation and the large shelf

Clicking Library could appear to do nothing. The actual failure was in the
On this Mac shelf: it rendered every downloaded package in an eager `VStack`
(500+ rows, each with buttons, accessibility elements and a download badge).
Entering that screen left SwiftUI in a 100% CPU accessibility-focus responder
loop, so subsequent sidebar clicks were never processed.

The shelf now uses `LazyVStack` for bundled, downloaded and imported rows. The
sidebar keeps native `List(selection:)` with an optional binding. Library,
On this Mac, Units and FM-1 all switch on the first click, and the app returns
to idle CPU after switching. A regression test requires lazy shelf rows.

## HIG pass

- The Device page and Settings use the settled connection state, not the
  transient scan state, so a disconnected FM-1 no longer swaps the status card
  for a scanning card every three seconds.
- Needs Attention has one **Dismiss All** action, and dismissing a failure also
  clears its stale failed badge.
- Toast banners keep their action button in the accessibility tree and are no
  longer collapsed into a single label.
- Library rows announce the chip-fit warning, beta state and download state;
  the safety fact is no longer visual-only.
- The firmware detail actions are split into two rows, so a long maker name
  cannot push the row past the 960 pt minimum. The duplicate SHA copy button
  in the package table is gone.
- Imported packages now require confirmation and move to the Trash instead of
  being deleted outright.
- Duplicate header traits were removed, the decorative arrow no longer claims
  to be a heading, and the invalid `information.circle` symbol is now
  `info.circle`.
- Bundled counts agree (14 maker packages, with the stock image listed
  separately), and the empty Pending Downloads panel no longer occupies a card.
- Download status text uses a legible size and error text uses the error colour;
  success states keep their checkmark without relying on low-contrast green
  text.

## Safety fixes from the whole-project review

- Install success now requires an exact, non-prefix identity match.
- More than one visible FM-1 blocks install instead of guessing a unit.
- Only a verified **1 MiB** backup for the selected unit satisfies the
  full-flash safety gate.
- M-Flasher commands have bounded runtime, drain both pipes concurrently, and
  refuse app termination while a helper is active.
- Catalogue refreshes validate IDs, never poison the cache before construction,
  fall back to the bundled snapshot when the cache is unreadable, and cannot
  run during pending downloads.

## Download failures are a list, not a toast

The old completion toast said “21 need attention” and offered nowhere to go.
Failures are now persisted as `DownloadIssue` records. The toast has a
**Review** action that opens On this Mac, where **Needs Attention** lists each
package with its actual error, **Retry**, **Release Page**, **Dismiss**, and a
**Retry All** command. The list survives relaunches.

## One stable top row

The native window title itself is the breadcrumb:

**FM-1 Companion › Library › SLOOP**

It continues from the app name instead of repeating “Companion” in a separate
toolbar pill. The same title slot is used on every tab and pushed firmware or
stock detail. Section views no longer set their own navigation titles or
subtitles; page context stays in the content and sidebar, and the device
status remains at the trailing edge. A source test enforces the native
breadcrumb and rejects a centered principal toolbar item.

## Choosing what to try next

The Library now adds decision data rather than decorative covers:

- **Try Next** — up to three transparent suggestions, ranked by favorites,
  watched makers, local readiness, release recency, installs and diversity of
  kind. Newer-chip units never see first-generation-only suggestions.
- **Outcome language** — the UI says Download, Download Pending, Resume
  Downloads and Remove Pending Downloads. The internal scheduler is no longer
  exposed as a “queue”.
- **Chip fit** — “Fits this FM-1”, “Newer chip untested” or “Not for this chip”
  when the app knows the flash chip from a backup.
- **Facts in the row** — chip fit, beta/new state, install count, licence and
  size, plus a dedicated download-status badge.
- **Download states** — Bundled/On this Mac (green), Imported (blue), Pending
  (orange), Downloading (blue spinner), Failed (red) and Not Downloaded (grey).
  Each pairs its hue with an icon and a text label.
- **Automatic progress** — the pending set resumes at launch. A failed item no
  longer halts the queue: transient errors are retried in place, other items
  continue, and the failure is retried later with backoff. Permanent failures
  remain red and actionable instead of looking pending forever.
- **Back Up Before You Install** — an inline prompt when no verified full-flash
  backup exists.
- **Initials + kind symbol** — a distinct, non-infringing identity tile instead
  of generic artwork.

## Machine enforcement

`FirmwareHubTests/DesignSystemTests.swift` scans every view source and fails if a
fixed font size, custom button style, gradient, capsule, shadow, tertiary text or
AppKit presentation panel reappears. Current suite: **79 tests, 79 passing**.

## Evidence

| Before | After |
|---|---|
| ![Before Library dark](before-library-dark.png) | ![After Library dark](after-library-dark.png) |
| ![Before Library light](before-library-light.png) | ![After Library light](after-library-light.png) |

- [After — firmware detail](after-detail-dark.png)
- [After — FM-1 connection](after-device-dark.png)
- [After — Safety & Rescue](after-guide-dark.png)
- [After — About](after-about-dark.png)
- [After — Units, light](after-units-light.png)
- [After — 960 × 640 minimum window](after-min-window.png)

## Remaining verification

The source and rendered passes cover the visual, semantic-colour, minimum-window,
dynamic-type-ready and focus-control requirements. I did **not** complete a
full VoiceOver traversal or a system large-text screenshot pass; those are the
next accessibility verification steps, not unresolved layout work.
