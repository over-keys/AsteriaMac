#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo 'macOSが必要です。'; exit 1; }
export MACOSX_DEPLOYMENT_TARGET=13.0
arch=${1:-arm64}
case "$arch" in
    arm64) target=aarch64-apple-darwin ;;
    x86_64) target=x86_64-apple-darwin ;;
    *) exit 2 ;;
esac
mkdir -p .build
src=$PWD/.build/upstream-v5.22.0
rev=4c88c8d55c34265ad50f03f42a309d74acd5ca9a
if [[ ! -d "$src/.git" ]]; then
    git init -q "$src"
    git -C "$src" config core.autocrlf false
    git -C "$src" remote add origin https://github.com/aruiki/Asteria-Japanese-IME.git
fi
if ! git -C "$src" cat-file -e "$rev^{commit}" 2>/dev/null; then
    git -C "$src" fetch --no-tags --depth=1 origin "$rev"
fi
git -C "$src" checkout -q --detach "$rev"
[[ "$(git -C "$src" rev-parse HEAD)" == "$rev" ]]
git -C "$src" submodule update --init --depth 1 third_party/llama.cpp
[[ "$(git -C "$src/third_party/llama.cpp" rev-parse HEAD)" == 7fe450e19305b828c199d602c23a8337aaa1f03b ]]
git -C "$src" restore --source="$rev" -- crates/asteria-lm/{build.rs,csrc/shim.c} crates/asteria-engine-ffi/src/lib.rs crates/asteria-engine/src/mitsume.rs
python3 Tools/metal.py "$src" "$arch"
python3 - "$src" <<'PY_CHECK'
import sys
from pathlib import Path
a=Path('Tests/Headers/asteria_engine.h').read_text().strip()
b=(Path(sys.argv[1])/'crates/asteria-engine-ffi/include/asteria_engine.h').read_text().strip()
if [x.rstrip() for x in a.splitlines()]!=[x.rstrip() for x in b.splitlines()]:
    raise SystemExit('Asteria engine header mismatch')
PY_CHECK
export CARGO_TARGET_DIR="$PWD/.build/target"
export CMAKE_BUILD_PARALLEL_LEVEL=4
unset ASTERIA_LM_NO_NATIVE
(cd "$src" && cargo build --locked --release -p asteria-engine-ffi --target "$target")
lib="$CARGO_TARGET_DIR/$target/release/libasteria_engine_ffi.dylib"
cp "$lib" .build/libasteria_engine_ffi.dylib
install_name_tool -id '@rpath/libasteria_engine_ffi.dylib' .build/libasteria_engine_ffi.dylib
lipo .build/libasteria_engine_ffi.dylib -verify_arch "$arch"
