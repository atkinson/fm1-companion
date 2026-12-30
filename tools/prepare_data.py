#!/usr/bin/env python3
"""Build the app's offline catalogue and bundled-package manifest.

The source snapshot is The Firmware Hub's public catalogue (CC BY 4.0):
https://thefirmwarehub.com/catalog.json

Usage:
    python3 tools/prepare_data.py \
        --catalog tools/source/catalog-2026-12-27.json \
        --packages /path/to/downloaded/fwsc/files

The normalized output deliberately drops fields the app does not use. Each
firmware keeps its attribution, source repository, package digest and install
metadata. Bundled packages are copied byte-for-byte and verified against the
catalogue's SHA-256 before they are accepted.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "FirmwareHub" / "Resources"
PACKAGES = RESOURCES / "Packages"
CATALOG_OUT = RESOURCES / "catalog.json"
SEED_OUT = RESOURCES / "seed.json"
ATTRIBUTION_OUT = RESOURCES / "Bundled Firmware.md"

HUB = "https://thefirmwarehub.com/"
CATALOG_SOURCE = HUB + "catalog.json"
SNAPSHOT_DATE = "2026-12-27"

# A deliberately small offline seed: one or two representative firmwares from
# each kind, plus the official rollback image. Everything else is a one-click
# download in the app and stays cached once fetched.
SEED_IDS = [
    "felucca",     # the base most custom firmwares build on
    "sloop",       # live groovebox
    "sloopdx",     # DX7 inside SLOOP
    "dinghy",      # the smallest open firmware / developer start
    "zp12",        # 12-bit sampler
    "x0x",         # 808/909 drums
    "choralroot",  # chord instrument
    "jangada",     # drones and ten engines
    "ghoulbox",    # dungeon synth
    "melodee",     # microtonal / CZ-1 / Dexed
    "orbit",       # four-track groovebox
    "amb",         # generative ambient
    "fm106",       # Juno-106
    "rainbow",     # children's music toy
]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def text(value, fallback: str = "") -> str:
    if value is None:
        return fallback
    if isinstance(value, str):
        return value.strip()
    return fallback


def kinds_of(firmware: dict) -> list[str]:
    kind = firmware.get("kind")
    if isinstance(kind, list):
        return [text(k) for k in kind if text(k)]
    out = [text(kind)] if text(kind) else []
    if not out:
        out = ["other"]
    return out


def absolute_package(pkg: str) -> str:
    if pkg.startswith("http://") or pkg.startswith("https://"):
        return pkg
    return HUB + pkg.lstrip("/")


def normalize_firmware(fw: dict, order: int) -> dict:
    kinds = kinds_of(fw)
    lic = text(fw.get("lic"))
    repo = text(fw.get("repo"))
    package = text(fw.get("pkg"))
    source = text(fw.get("source"))
    release = text(fw.get("release"))
    site = text(fw.get("site"))
    installer = text(fw.get("install"))
    loader = text(fw.get("loader"))
    external_install = bool(fw.get("externalInstall")) or bool(fw.get("linkOnly"))

    if loader == "mvave":
        policy = "maker"
        policy_note = ("Built with M-VAVE's SDK. The hub points to M-VAVE's own "
                       "Workbench for this one; installing the mirrored package "
                       "here is experimental.")
    elif external_install:
        policy = "maker"
        policy_note = ("Its maker publishes a dedicated installer. The hub lists "
                       "this as a link card; installing the mirrored package here "
                       "is experimental.")
    else:
        policy = "standard"
        policy_note = ""

    if external_install and installer:
        policy = "maker"

    return {
        "order": order,
        "id": text(fw.get("id")),
        "name": text(fw.get("name")),
        "author": text(fw.get("author")),
        "repo": repo,
        "repoURL": f"https://github.com/{repo}" if repo else "",
        "kind": kinds[0],
        "kinds": kinds,
        "what": text(fw.get("what")),
        "version": text(fw.get("version")),
        "date": text(fw.get("date")),
        "published": text(fw.get("published")),
        "added": text(fw.get("added")),
        "lic": lic or "Not stated",
        "openSource": bool(lic),
        "product": text(fw.get("product")),
        "ident": text(fw.get("ident")),
        "size": int(fw.get("size") or 0),
        "sha256": text(fw.get("sha256")),
        "packageFile": Path(package).name if package else "",
        "packageURL": absolute_package(package) if package else "",
        "siteURL": site,
        "releaseURL": release or site,
        "sourceURL": source or f"https://github.com/{repo}" if repo else source,
        "installerURL": installer,
        "editorURL": text(fw.get("editor")),
        "playURL": text(fw.get("play")),
        "videoURL": text(fw.get("video")),
        "manualURL": text(fw.get("cheat")),
        "talkURL": text(fw.get("talk")),
        "cardURL": absolute_package(text(fw.get("card"))) if fw.get("card") else "",
        "color": text(fw.get("color")),
        "beta": bool(fw.get("beta")),
        "chip": text(fw.get("chip"), "any"),
        "loader": loader,
        "installPolicy": policy,
        "installNote": policy_note,
        "requiresMbootloader": False,
        "devices": [text(d) for d in (fw.get("devices") or []) if text(d)],
        "stars": int(fw.get("stars") or 0),
        "installs": int(fw.get("installs") or 0),
        "installs7": int(fw.get("installs7") or 0),
        "commits": int(fw.get("commits") or 0),
        "flags": [k for k in ("vintage", "ambient", "generative") if fw.get(k)],
        "notice": text(fw.get("notice")),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--catalog", default=str(ROOT / "tools/source/catalog-2026-12-27.json"))
    ap.add_argument("--packages", required=True, help="directory holding the seed .fwsc files")
    ap.add_argument("--seed-out", default=str(ROOT))
    args = ap.parse_args()

    catalog_path = Path(args.catalog)
    package_dir = Path(args.packages)
    raw = json.loads(catalog_path.read_text())

    firmwares = [normalize_firmware(fw, i) for i, fw in enumerate(raw["firmwares"])]
    by_id = {fw["id"]: fw for fw in firmwares}
    missing = [seed for seed in SEED_IDS if seed not in by_id]
    if missing:
        print(f"seed ids missing from catalogue: {missing}", file=sys.stderr)
        return 2

    PACKAGES.mkdir(parents=True, exist_ok=True)
    # Clear only packages previously placed here by this script.
    for old in PACKAGES.glob("*.fwsc"):
        old.unlink()

    bundled = []
    for seed in SEED_IDS:
        fw = by_id[seed]
        filename = Path(fw["packageFile"]).name
        source = package_dir / filename
        if not source.exists():
            print(f"missing package for {seed}: {source}", file=sys.stderr)
            return 2
        digest = sha256(source)
        if digest != fw["sha256"]:
            print(f"digest mismatch for {seed}: {digest} != {fw['sha256']}", file=sys.stderr)
            return 3
        if source.stat().st_size != fw["size"]:
            print(f"size mismatch for {seed}", file=sys.stderr)
            return 3
        dest = PACKAGES / filename
        shutil.copyfile(source, dest)
        bundled.append({
            "firmwareID": fw["id"],
            "file": filename,
            "sha256": digest,
            "size": fw["size"],
            "product": fw["product"],
            "name": fw["name"],
            "version": fw["version"],
            "author": fw["author"],
            "lic": fw["lic"],
            "sourceURL": fw["sourceURL"],
        })

    stock_raw = raw.get("stock") or {}
    stock_pkg = text(stock_raw.get("pkg"))
    stock_file = Path(stock_pkg).name
    stock_src = package_dir / stock_file
    stock = None
    if stock_src.exists():
        digest = sha256(stock_src)
        if digest != text(stock_raw.get("sha256")):
            print(f"official package digest mismatch: {digest}", file=sys.stderr)
            return 3
        shutil.copyfile(stock_src, PACKAGES / stock_file)
        stock = {
            "name": "Official FM-1 firmware",
            "version": "V15",
            "product": text(stock_raw.get("product"), "FM-1_015"),
            "file": stock_file,
            "sha256": digest,
            "size": stock_src.stat().st_size,
            "license": "Apache-2.0",
            "sourceURL": text(stock_raw.get("source")),
            "note": ("M-VAVE's own V15, served unchanged by The Firmware Hub. "
                     "The digest pins every byte."),
        }
        for name, out in (("LICENSE-Apache-2.0.txt", "M-VAVE-LICENSE-Apache-2.0.txt"),
                          ("NOTICE.txt", "M-VAVE-NOTICE.txt"),
                          ("THIRD_PARTY.md", "M-VAVE-THIRD_PARTY.md")):
            extra = package_dir / name
            if extra.exists():
                shutil.copyfile(extra, PACKAGES / out)

    devices = {}
    for key, value in (raw.get("devices") or {}).items():
        devices[key] = {
            "name": text(value.get("name")),
            "maker": text(value.get("maker")),
        }

    catalogue = {
        "schema": 2,
        "snapshotDate": SNAPSHOT_DATE,
        "catalogUpdated": text(raw.get("updated")),
        "source": {
            "name": "The Firmware Hub",
            "url": HUB,
            "catalogURL": CATALOG_SOURCE,
            "license": "CC-BY-4.0",
            "attribution": "Firmware list: The Firmware Hub – https://thefirmwarehub.com",
            "note": ("Catalogue snapshot bundled for offline browsing. Card texts "
                     "and pictures belong to their makers; each firmware links to "
                     "its maker and repository."),
            "readAtMost": "once a day",
        },
        "devices": devices,
        "stock": stock,
        "firmwares": firmwares,
    }

    CATALOG_OUT.write_text(json.dumps(catalogue, ensure_ascii=False, separators=(",", ":")) + "\n")
    SEED_OUT.write_text(json.dumps({
        "generated": SNAPSHOT_DATE,
        "packages": bundled,
    }, indent=2, ensure_ascii=False) + "\n")

    lines = [
        "# Bundled firmware packages",
        "",
        "These packages are copied byte-for-byte from the releases published by",
        "their makers and mirrored by [The Firmware Hub](https://thefirmwarehub.com/).",
        "Each package's SHA-256 is checked against the catalogue before every install.",
        "",
        "| Firmware | Maker | Licence | Source |",
        "| --- | --- | --- | --- |",
    ]
    for item in bundled:
        lines.append(
            f"| {item['name']} {item['version']} | {item['author']} | "
            f"{item['lic']} | {item['sourceURL'] or item['repo']} |"
        )
    if stock:
        lines += [
            "",
            "## Official rollback image",
            "",
            f"M-VAVE FM-1 V15 (`{stock['product']}`), Apache-2.0, from "
            f"[M-VAVE's public repository]({stock['sourceURL']}).",
            "The licence and notice are bundled alongside it.",
            "",
            "## Catalogue data",
            "",
            "Firmware metadata is a snapshot of The Firmware Hub's catalogue,",
            "licensed CC BY 4.0. The catalogue file names its source and attribution.",
        ]
    ATTRIBUTION_OUT.write_text("\n".join(lines) + "\n")

    total = sum(item["size"] for item in bundled) + (stock["size"] if stock else 0)
    print(f"catalogue: {len(firmwares)} firmwares -> {CATALOG_OUT}")
    print(f"bundled:   {len(bundled)} packages + {'stock' if stock else 'no stock'} = {total/1e6:.1f} MB")
    for item in bundled:
        print(f"  {item['firmwareID']:<12} {item['product']:<14} {item['file']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
