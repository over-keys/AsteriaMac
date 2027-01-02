#!/bin/bash
# Build upstream's Metal stack and the lightweight native CPU runtime.
set -euo pipefail
cd "$(dirname "$0")/.."
up="$PWD/.build/asteria"
src="$PWD/.build/mozc/src"
out="$up/target/mac/runtime"
git -C "$up" submodule update --init --depth 1 third_party/llama.cpp
python3 Hybrid/light.py "$up" "$src"
bash Tools/mitsume.sh
mkdir -p "$out/mitsume"
cp .build/libmitsume_ggml.dylib "$out/"
codesign -f -s - "$out/libmitsume_ggml.dylib"
cp .build/mitsume-engine/crates/mitsume-core/data/{signs,single_kanji}.LICENSE "$out/mitsume/"
cp .build/mitsume-engine/third_party/ggml/LICENSE "$out/mitsume/LICENSE-ggml.txt"
bash "$up/mozc/tools/mac/build_llama.sh"
bash "$up/mozc/tools/mac/build_engine.sh"
for lib in "$out"/*.dylib; do lipo "$lib" -verify_arch arm64; done
