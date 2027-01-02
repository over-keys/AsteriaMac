#!/bin/bash
# Build in a fresh checkout after preparing the sources, Qt, data and libraries.
set -euo pipefail
cd "$(dirname "$0")/.."
base=$PWD
up="$PWD/.build/asteria"
src="$PWD/.build/mozc/src"
rt="$src/data/asteria_mac"
data="$PWD/AsteriaData"
out="$PWD/dist"
test "$(uname -m)" = arm64
test -f "$src/third_party/qt/plugins/styles/libqmacstyle.dylib"
test -f "$up/target/mac/runtime/libmitsume_ggml.dylib"
(cd "$data" && shasum -a 256 -c data.sha256)
# The packaged 5.22.0 models are identical to the ones expected by this engine.
awk 'NF==2 {print $1 "  " $2}' "$up/training/mitsume/mitsume-v1-medium.sha256" \
    | (cd "$data/mitsume" && shasum -a 256 -c -)
cp "$up/LICENSE" "$rt/"
cp -R "$up/target/mac/runtime/." "$rt/"
cp "$data"/{asteria_system.dict,KotoriEnglish.tsv} "$rt/"
cp "$data"/*.gguf "$rt/"
cp "$data/mitsume/"{english.dat,LICENSE,NOTICE-mitsume.txt,lexicon.dict,config.json,vocab.json,model.safetensors} "$rt/mitsume/"
cat > "$rt/mitsume/NOTICE-Mac.txt" <<'NOTICE'
This unofficial build includes mitsume-v1-medium and the arm64 CPU runtime
from https://github.com/sizumita/mitsume-engine/tree/2eb502377e1b4fcb04fdd3fa20f801dca2b86772
with the model and notices from upstream Asteria v5.22.0.
See LICENSE, NOTICE-mitsume.txt, LICENSE-ggml.txt, single_kanji.LICENSE and signs.LICENSE.
Apple Silicon build changes and sources are provided at
https://github.com/over-keys/AsteriaMac/tree/feature/m2-hybrid.
NOTICE
python3 Hybrid/smoke.py "$rt" "$rt"
cd "$src"
flags=(--config release_build --define=asteria_name_lexicon=true --disk_cache="$HOME/m2-bazel")
bazelisk build "${flags[@]}" //gui/asteria_mac:settings_test //gui/asteria_mac:settings_service_test \
  //rewriter:asteria_mac_installed
for test in settings_test settings_service_test; do
  DYLD_FRAMEWORK_PATH="$PWD/third_party/qt/lib" QT_PLUGIN_PATH="$PWD/third_party/qt/plugins" \
    QT_QPA_PLATFORM=offscreen "bazel-bin/gui/asteria_mac/$test"
done
df -h .
bazelisk build "${flags[@]}" package
mkdir -p "$out"
cp -L bazel-bin/mac/Asteria.pkg "$out/AsteriaMac-0.3.0-preview-arm64.pkg"
cp "$base/Hybrid/Install.txt" "$out/"
(cd "$out" && shasum -a 256 AsteriaMac-0.3.0-preview-arm64.pkg > AsteriaMac-0.3.0-preview-arm64.pkg.sha256)
