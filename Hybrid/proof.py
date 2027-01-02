#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Add the explicit macOS AI proofreading command and delayed-client safeguards."""
from pathlib import Path
import subprocess
import sys
import xml.etree.ElementTree as ET


def apply(src: Path) -> None:
    src = src.resolve()
    if src.name != "src" or not (src / "mac/asteria_proofread.mm").is_file():
        raise SystemExit("Expected the Mozc src directory after Asteria stage 4")
    patch = Path(__file__).resolve().with_suffix(".patch")
    # git apply fails atomically if an upstream hunk no longer matches.
    subprocess.run(["git", "apply", "--whitespace=error", str(patch)],
                   cwd=src.parent, check=True)
    for locale in ("Japanese", "English"):
        tree = ET.parse(src / f"mac/{locale}.lproj/Config.xib")
        items = tree.findall(".//action[@selector='hybridProofreadClicked:']")
        if len(items) != 1 or items[0].get("target") != "-2":
            raise SystemExit(f"AI proofreading action missing from {locale} IMK menu")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: proof.py UPSTREAM_ROOT MOZC_SRC")
    apply(Path(sys.argv[2]))
