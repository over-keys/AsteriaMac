#!/bin/bash
# Build on an Apple Silicon Mac. No global install of the IME occurs here.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
trap 'echo "ビルドが止まりました。上のメッセージを確認してください。"' ERR
if [[ "$(uname -s)-$(uname -m)" != Darwin-arm64 ]]; then
    echo 'Apple SiliconのMacで、Rosettaを使わずに実行してください。';exit 1
fi
if ! xcode-select -p >/dev/null 2>&1; then
    echo 'Command Line Tools のインストール後、もう一度実行してください。'
    xcode-select --install
    exit 1
fi
missing=()
if ! command -v cargo >/dev/null; then missing+=(rust); fi
if ! command -v cmake >/dev/null; then missing+=(cmake); fi
if ! command -v msiextract >/dev/null; then missing+=(msitools); fi
if ! command -v python3 >/dev/null; then missing+=(python); fi
if (( ${#missing[@]} )); then
    if ! command -v brew >/dev/null; then
        echo "先に https://brew.sh/ja/ の手順でHomebrewを導入してください。"
        exit 1
    fi
    brew install "${missing[@]}"
fi
bash Tools/build.sh "$@"
open "$PWD/dist"
