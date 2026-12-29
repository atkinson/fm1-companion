# M-Flasher helper

This app bundles a command-line build of M-Flasher as its privileged
download-mode backend. M-Flasher is MIT-licensed; its licence and notices are
next to this file.

- Source: https://github.com/jvitkauskas/m-flasher
- Commit: `018e3de02f7395f576a5b49f183102e045d09535` (v0.13.0)
- Build: `cargo build --release` on macOS, then `codesign --force --sign -`
- SHA-256: `29c296323b55469b4ac8fc794775f16417676193c07d7e6c0ec414ed624227fb`
- Size: 6,100,000-ish bytes

The helper is used for `find`, `download-mode`, `info`, `restart`, a read-only
`backup`, and a guarded `restore`. For restore the app verifies the image
SHA-256 and the connected unit's model, factory unit ID and flash chip before
it runs `restore`; the helper's own root helper is started through macOS's
administrator prompt and the app does not run as root.

The bundled flash loader and m-bootloader builds are covered by
`M-FLASHER-NOTICE.md`.
