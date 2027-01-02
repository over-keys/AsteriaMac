#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
up="$PWD/.build/asteria"
src="$PWD/.build/mozc/src"
# The matching Rust modifications were compiled separately by runtime.sh.
for script in light warm proof menu; do
  python3 -B "Hybrid/$script.py" "$up" "$src"
done
python3 -B Hybrid/package.py "$src"
python3 -B Hybrid/test_warm.py
bash "$up/mozc/tools/mac/make_icons.sh" "$src"
python3 "$up/mozc/tools/set_msi_version.py" "$src/version.bzl" --version-file "$up/mozc/VERSION"
for p in "$src"/mac/{Japanese,English}.lproj/Config.xib; do
  ibtool --compile "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/$(basename "$(dirname "$p")").nib" "$p"
done
