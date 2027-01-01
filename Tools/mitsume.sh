#!/bin/bash
# Build the native CPU runtime pinned by Asteria training/mitsume/build_dll.sh.
# Keep its ggml in a separate dylib from Asteria's llama.cpp.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo 'macOSが必要です。'; exit 1; }
export MACOSX_DEPLOYMENT_TARGET=13.0
export CARGO_TARGET_DIR="$PWD/.build/target"
src="$PWD/.build/mitsume-engine"
rev=2eb502377e1b4fcb04fdd3fa20f801dca2b86772
ggml=4b326040f9303c302abf1ab9703261be2286b167
target=aarch64-apple-darwin
cmake_file=crates/mitsume-ggml/cpp/CMakeLists.txt
if [[ ! -d "$src/.git" ]]; then
    git init -q "$src"
    git -C "$src" config core.autocrlf false
    git -C "$src" remote add origin https://github.com/sizumita/mitsume-engine.git
fi
if ! git -C "$src" cat-file -e "$rev^{commit}" 2>/dev/null; then
    git -C "$src" fetch --no-tags --depth=1 origin "$rev"
fi
git -C "$src" checkout -q --detach "$rev"
[[ "$(git -C "$src" rev-parse HEAD)" == "$rev" ]]
git -C "$src" submodule update --init --depth 1 third_party/ggml
[[ "$(git -C "$src/third_party/ggml" rev-parse HEAD)" == "$ggml" ]]
git -C "$src" restore --source="$rev" -- "$cmake_file"
# Do not target a newer runner's CPU or fetch SME2 kernels for M2.
python3 - "$src/$cmake_file" <<'PY'
from pathlib import Path
import sys
sys.path.insert(0,'Tools')
from metal import edit
cmake=Path(sys.argv[1])
edit(cmake, 'project(mitsume_ggml_bridge C CXX)',
     'set(CMAKE_OSX_ARCHITECTURES arm64 CACHE STRING "" FORCE)\nproject(mitsume_ggml_bridge C CXX)')
for flag in ('GGML_NATIVE','GGML_CPU_KLEIDIAI'):
    edit(cmake, f'set({flag} ON CACHE BOOL', f'set({flag} OFF CACHE BOOL')
PY
export MITSUME_GGML_METAL=0 MITSUME_GGML_CUDA=0 MITSUME_GGML_VULKAN=0
(cd "$src" && cargo build --locked --release --lib -p mitsume-ggml --target "$target")
lib=libmitsume_ggml.dylib
cp "$CARGO_TARGET_DIR/$target/release/$lib" ".build/$lib"
install_name_tool -id "@rpath/$lib" ".build/$lib"
lipo ".build/$lib" -verify_arch arm64
