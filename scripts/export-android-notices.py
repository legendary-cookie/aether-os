#!/usr/bin/env python3
"""Export AOSP partition NOTICE.xml.gz license notices for AetherOS distributions."""
from __future__ import annotations

import argparse
import gzip
import html
import xml.etree.ElementTree as ET
from pathlib import Path

PARTITIONS = (
    "system",
    "system_ext",
    "product",
    "vendor",
    "odm",
    "system_dlkm",
    "vendor_dlkm",
    "odm_dlkm",
)


def render_notice_text(notice_gz: Path) -> str:
    with gzip.open(notice_gz, "rb") as fh:
        # Strip form-feed characters occasionally embedded in GPL texts.
        root = ET.fromstring(fh.read().replace(b"\x0c", b"\n"))
    if root.tag != "licenses":
        raise ValueError(f"Unexpected root element in {notice_gz}: {root.tag}")

    file_groups: dict[str, set[str]] = {}
    license_texts: dict[str, str] = {}

    for node in root:
        cid = node.get("contentId")
        if node.tag == "file-name":
            if not cid:
                raise ValueError(f"file-name missing contentId in {notice_gz}")
            label = "".join(node.itertext()).strip()
            lib = node.get("lib")
            if lib:
                label = f"{label} [{lib}]"
            file_groups.setdefault(cid, set()).add(label)
        elif node.tag == "file-content":
            if not cid or cid in license_texts:
                raise ValueError(f"Missing or duplicate contentId in {notice_gz}")
            license_texts[cid] = "".join(node.itertext()).strip()

    if not license_texts or (file_groups.keys() - license_texts.keys()):
        raise ValueError(f"Incomplete license table in {notice_gz}")

    blocks = []
    for cid, text in license_texts.items():
        files = "\n".join(sorted(file_groups.get(cid, ())))
        blocks.append(f"Files:\n{files}\n\n{text}")
    return ("\n\n" + "=" * 72 + "\n\n").join(blocks) + "\n"


def export_all(product_dir: Path, out_dir: Path) -> int:
    if not (product_dir / "system/etc/NOTICE.xml.gz").is_file():
        raise ValueError(f"Missing system/etc/NOTICE.xml.gz under {product_dir}")

    out_dir.mkdir(parents=True, exist_ok=True)
    exported: list[str] = []

    for part in PARTITIONS:
        src = product_dir / part / "etc/NOTICE.xml.gz"
        if src.is_file():
            (out_dir / f"{part}.xml.gz").write_bytes(src.read_bytes())
            (out_dir / f"{part}.txt").write_text(render_notice_text(src), encoding="utf-8")
            exported.append(part)
        else:
            for ext in (".xml.gz", ".txt"):
                (out_dir / f"{part}{ext}").unlink(missing_ok=True)

    items = "\n".join(
        f'  <li><a href="{html.escape(p)}.txt">{html.escape(p)}</a> '
        f'(<a href="{html.escape(p)}.xml.gz">NOTICE.xml.gz</a>)</li>'
        for p in exported
    )
    (out_dir / "index.html").write_text(
        "<!doctype html>\n"
        '<html lang="en"><head><meta charset="utf-8">'
        "<title>AetherOS 16 — Android Open Source Notices</title></head><body>\n"
        "<h1>AetherOS 16 — Android Open Source License Notices</h1>\n"
        "<p>Copyright and license notices generated directly from the reproducible AOSP 16 QPR2 + Digitalis build.</p>\n"
        f"<ul>\n{items}\n</ul>\n"
        "<p>Android is a trademark of Google LLC. AetherOS is an independent AOSP-based build.</p>\n"
        "</body></html>\n",
        encoding="utf-8",
    )
    return len(exported)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("product_dir", type=Path)
    parser.add_argument("out_dir", type=Path)
    args = parser.parse_args()
    count = export_all(args.product_dir, args.out_dir)
    print(f"[aether-os] Exported license notices for {count} Android partitions into {args.out_dir}")


if __name__ == "__main__":
    main()
