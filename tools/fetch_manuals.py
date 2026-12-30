#!/usr/bin/env python3
"""Fetch maker guides and cache readable text in the app bundle.

The firmware catalogue records a maker guide URL for a subset of firmware.
This script follows those links, converts HTML/PDF/Markdown to plain text,
preserves the source URL and licence, and writes a manifest for attribution.
The app also keeps an on-demand cache for guides added after a release.

Usage:
    python3 tools/fetch_manuals.py
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import re
import sys
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

from bs4 import BeautifulSoup
from pypdf import PdfReader

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "FirmwareHub" / "Resources" / "catalog.json"
OUTPUT = ROOT / "FirmwareHub" / "Resources" / "Manuals"
NOTICE = ROOT / "FirmwareHub" / "Resources" / "MANUALS-NOTICE.md"
MAX_BYTES = 12 * 1024 * 1024
MAX_TEXT = 600_000
USER_AGENT = "FM1Companion/1.3 (offline maker-guide bundle; +https://github.com/atkinson/fm1-companion)"


def safe_id(value: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]+", "-", value).strip("-") or "firmware"


def manual_filename(firmware_id: str) -> str:
    return f"MANUAL-{safe_id(firmware_id)}.txt"


def readable_url(url: str) -> str:
    if url.startswith("https://github.com/") and "/blob/" in url:
        url = url.replace("https://github.com/", "https://raw.githubusercontent.com/", 1)
        url = url.replace("/blob/", "/", 1)
    return url


def normalize_text(text: str) -> str:
    lines = [line.strip() for line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n")]
    output: list[str] = []
    blank = False
    for line in lines:
        if line:
            output.append(line)
            blank = False
        elif not blank and output:
            output.append("")
            blank = True
    return "\n".join(output).strip()[:MAX_TEXT]


def extract_text(data: bytes, content_type: str, url: str) -> tuple[str, str]:
    ext = Path(url.split("?", 1)[0]).suffix.lower()
    if content_type.startswith("image/") or ext in {".png", ".jpg", ".jpeg", ".gif", ".webp"}:
        raise ValueError("image guide")

    is_pdf = "pdf" in content_type or data.startswith(b"%PDF")
    if is_pdf:
        reader = PdfReader(io.BytesIO(data))
        text = "\n".join((page.extract_text() or "") for page in reader.pages)
        return normalize_text(text), "pdf"

    prefix = data[:512].decode("utf-8", "ignore").lower()
    if "html" in content_type or "<html" in prefix or ext in {".html", ".htm"}:
        soup = BeautifulSoup(data, "lxml")
        for tag in soup(["script", "style", "noscript", "svg"]):
            tag.decompose()
        return normalize_text(soup.get_text("\n")), "html"

    return normalize_text(data.decode("utf-8", "replace")), "text"


def fetch_one(firmware: dict) -> dict:
    source_url = firmware["manualURL"]
    url = readable_url(source_url)
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(request, timeout=25) as response:
            content_type = response.headers.get_content_type().lower()
            data = response.read(MAX_BYTES + 1)
        if len(data) > MAX_BYTES:
            raise ValueError("guide exceeds 12 MiB")
        text, format_name = extract_text(data, content_type, url)
        if len(text) < 20:
            raise ValueError("guide produced no readable text")
        return {
            "firmwareID": firmware["id"],
            "name": firmware["name"],
            "licence": firmware.get("lic") or "Not stated",
            "sourceURL": source_url,
            "format": format_name,
            "text": text,
        }
    except Exception as error:  # one bad maker page must not stop the bundle
        return {"firmwareID": firmware["id"], "sourceURL": source_url, "error": str(error)}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--workers", type=int, default=8)
    args = parser.parse_args()

    catalogue = json.loads(CATALOG.read_text())
    firmwares = [f for f in catalogue["firmwares"] if f.get("manualURL")]
    OUTPUT.mkdir(parents=True, exist_ok=True)

    results: list[dict] = []
    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        for index, result in enumerate(pool.map(fetch_one, firmwares), 1):
            results.append(result)
            status = "ok" if "text" in result else "FAIL"
            print(f"{index:03d}/{len(firmwares)} {status} {result['firmwareID']}", flush=True)

    manifest = {
        "generated": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "source": "Maker guide URLs from The Firmware Hub catalogue",
        "manuals": [],
        "failures": [],
    }
    for result in results:
        if "error" in result:
            manifest["failures"].append(result)
            continue
        filename = manual_filename(result["firmwareID"])
        header = (
            f"Source: {result['sourceURL']}\n"
            f"Firmware: {result['name']} ({result['firmwareID']})\n"
            f"Licence: {result['licence']}\n\n"
        )
        payload = header + result["text"] + "\n"
        (OUTPUT / filename).write_text(payload, encoding="utf-8")
        manifest["manuals"].append({
            "firmwareID": result["firmwareID"],
            "file": filename,
            "licence": result["licence"],
            "sourceURL": result["sourceURL"],
            "format": result["format"],
            "sha256": hashlib.sha256(payload.encode()).hexdigest(),
            "bytes": len(payload.encode()),
        })

    for stale in OUTPUT.glob("MANUAL-*.txt"):
        if not any(item["file"] == stale.name for item in manifest["manuals"]):
            stale.unlink()

    manifest["manuals"].sort(key=lambda item: item["firmwareID"])
    manifest["failures"].sort(key=lambda item: item["firmwareID"])
    (OUTPUT / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )

    by_licence: dict[str, int] = {}
    for item in manifest["manuals"]:
        by_licence[item["licence"]] = by_licence.get(item["licence"], 0) + 1
    NOTICE.write_text(
        "# Bundled maker guides\n\n"
        "These guides are converted from maker documentation linked by The "
        "Firmware Hub catalogue. Each text file keeps its source URL and licence "
        "header. The app also caches guides that are not bundled on demand.\n\n"
        + "\n".join(f"- {licence}: {count}" for licence, count in sorted(by_licence.items()))
        + "\n",
        encoding="utf-8",
    )

    print(f"\nbundled: {len(manifest['manuals'])} guides")
    print(f"failed:  {len(manifest['failures'])} guides (online fallback)")
    print(f"output:  {OUTPUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
