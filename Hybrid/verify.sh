#!/bin/bash
# Install on a disposable hosted runner only. Never change the user's input sources.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$GITHUB_ACTIONS" == true && "$RUNNER_ENVIRONMENT" == github-hosted && "$(uname -m)" == arm64 ]]
pkg=AsteriaMac-$(cat Hybrid/VERSION)-preview-arm64.pkg
app="/Library/Input Methods/AsteriaPreview.app"
resources="$app/Contents/Resources"
models="/Library/Application Support/AsteriaPreview/Models"
id=org.asteriamac.preview.inputmethod.AsteriaPreview
(cd dist && shasum -a 256 -c "$pkg.sha256")
test ! -e "$app" && test ! -e "$models" || exit 1
# Protect the other input methods from packaging or naming mistakes.
expanded="$RUNNER_TEMP/preview-expanded"
pkgutil --expand "dist/$pkg" "$expanded"
for part in Asteria AsteriaModels; do
  lsbom -s "$expanded/$part.pkg/Bom"
done > "$RUNNER_TEMP/paths.txt"
grep -q 'Library/Input Methods/AsteriaPreview.app/Contents/Info.plist' "$RUNNER_TEMP/paths.txt"
grep -q 'Library/Application Support/AsteriaPreview/Models/genmai-310M-q8_0.gguf' "$RUNNER_TEMP/paths.txt"
rm -rf "$expanded"
if grep -E '(^|/)(Asteria(Mac)?(\.app)?(/|$)|dev\.stemstudio\.)' "$RUNNER_TEMP/paths.txt"; then
  echo 'Path shared with another project' >&2
  exit 1
fi
sudo installer -pkg "$PWD/dist/$pkg" -target /
for part in AsteriaPreview AsteriaPreviewModels; do
  pkgutil --pkg-info "org.asteriamac.preview.pkg.$part"
done
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" = "$id"
codesign --verify --deep --strict --verbose=2 "$app"
lipo "$app/Contents/MacOS/AsteriaPreview" -verify_arch arm64
for lib in "$resources"/*.dylib; do
  lipo "$lib" -verify_arch arm64
  codesign --verify --strict "$lib"
done
for service in Converter Renderer; do
  plist="/Library/LaunchAgents/$id.$service.plist"
  plutil -lint "$plist"
  exe=$(/usr/libexec/PlistBuddy -c 'Print :Program' "$plist")
  test -x "$exe"
  lipo "$exe" -verify_arch arm64
done
for model in AsteriaData/*.gguf; do cmp "$model" "$models/$(basename "$model")"; done
cmp AsteriaData/mitsume/model.safetensors "$models/mitsume/model.safetensors"
test -s "$models/KotoriEnglish.tsv"
test -e "/Applications/AsteriaPreview/UninstallAsteriaPreview.app/Contents/Info.plist"
test -x "/Applications/AsteriaPreview/ConfigDialog.app/Contents/MacOS/ConfigDialog"
test -x "/Applications/AsteriaPreview/DictionaryTool.app/Contents/MacOS/DictionaryTool"
python3 Hybrid/smoke.py "$resources" "$models"
env -i HOME="$HOME" PATH="/usr/bin:/bin" \
  .build/mozc/src/bazel-bin/rewriter/asteria_mac_installed "$resources" "$models"
cat "dist/$pkg.sha256"
