#!/bin/bash
# Run in a fresh clone. Reuse the same pinned build stages as GitHub Actions.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -sm)" != "Darwin arm64" ]]; then
  echo 'Apple Silicon の Mac で実行してください。' >&2
  exit 1
fi
for tool in git xcodebuild ibtool bazelisk python3.12 cargo cmake msiextract; do
  command -v "$tool" >/dev/null || { echo "$tool が見つかりません。" >&2; exit 1; }
done
xcodebuild -version
for folder in .build/mozc .build/asteria AsteriaData; do
  if [[ -e "$folder" ]]; then
    echo "$folder がすでにあります。新しく clone したフォルダで実行してください。" >&2
    exit 1
  fi
done
export USE_BAZEL_VERSION=9.0.2
python3.12 -m venv .build/hybrid-python
export PATH="$PWD/.build/hybrid-python/bin:$PATH"
bash Hybrid/checkout.sh
bash Hybrid/lexicon.sh
bash Hybrid/qt.sh
python3 Tools/assets.py AsteriaData
(cd AsteriaData && find . -type f -exec shasum -a 256 {} +) > .build/data.sha256
mv .build/data.sha256 AsteriaData/
bash Hybrid/runtime.sh
bash Hybrid/prepare.sh --after-runtime
bash Hybrid/check.sh
bash Hybrid/build.sh
echo "完成しました。$PWD/dist/AsteriaMac-$(cat Hybrid/VERSION)-preview-arm64.pkg"
