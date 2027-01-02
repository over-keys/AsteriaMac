#!/bin/bash
# Pinned snapshot of the Mac port (stages 1–4) with matching Mozc patches.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD/.build"
up="$root/asteria"
tree="$root/mozc"
rev=3e643643ac736e35b0193ea0aaf37fb8c855283b
if [ ! -e "$up" ]; then
  git init -q "$up"
  git -C "$up" remote add origin https://github.com/aruiki/Asteria-Japanese-IME.git
fi
if ! git -C "$up" cat-file -e "$rev^{commit}" 2>/dev/null; then
  git -C "$up" fetch --no-tags --depth 1 origin "$rev" ||
    git -C "$up" fetch --no-tags --depth 1 https://github.com/ddd3h/Asteria-Japanese-IME.git "$rev"
fi
git -C "$up" checkout -q --detach "$rev"
test "$(git -C "$up" rev-parse HEAD)" = "$rev"
test ! -e "$tree" || { echo 'Use a fresh build directory.' >&2; exit 1; }
bash "$up/mozc/tools/mac/setup_mozc_tree.sh" --patches-only "$tree"
test "$(git -C "$tree" rev-parse HEAD^)" = a069a88d4cb5c011de0f9aebb6c149a1c808d904
