#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Validate reconversion and convert Mozc undo offsets to safe IMK replacements."""
from pathlib import Path
import subprocess
import sys


def apply(src: Path) -> None:
    src = src.resolve()
    if src.name != "src" or not (src / "mac/mozc_imk_input_controller.mm").is_file():
        raise SystemExit("Expected the prepared Mozc src directory")
    patch = Path(__file__).resolve().with_suffix(".patch")
    subprocess.run(["git", "apply", "--whitespace=error", str(patch)],
                   cwd=src.parent, check=True)


if __name__ == "__main__":
    apply(Path(sys.argv[1]))
