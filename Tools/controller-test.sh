#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
root="$(mktemp -d "$PWD/.build/test.XXXXXXXX")"
trap 'rm -rf "$root"' EXIT
probe="$root/Probe.app/Contents"
mkdir -p "$probe/MacOS" "$probe/Resources/Data"
cp Info.plist "$probe/"
flags=()
id=org.asteriamac.EventProbe
if [[ $# == 1 ]]; then
    contents="$1/Contents"
    cp "$contents/Resources/"*.tsv "$probe/Resources/"
    rmdir "$probe/Resources/Data"
    ln -s "$contents/Resources/Data" "$probe/Resources/Data"
    ln -s "$contents/Frameworks" "$probe/Frameworks"
    flags+=(-DINSTALLED_DICTIONARY Sources/Engine.cpp Sources/MultiType.cpp -L"$contents/Frameworks" -lasteria_engine_ffi -Wl,-rpath,"$contents/Frameworks")
    id=org.asteriamac.DictionaryProbe
else
    cp Resources/*.tsv "$probe/Resources/"
fi
plutil -replace CFBundleExecutable -string Probe "$probe/Info.plist"
plutil -replace CFBundleIdentifier -string "$id" "$probe/Info.plist"
clang++ -std=c++17 -fobjc-arc -fblocks -Wno-deprecated-declarations -ISources -ITests/Headers \
    Tests/Events.mm Sources/Input.cpp Sources/Panel.mm ${flags[@]+"${flags[@]}"} \
    -framework InputMethodKit -framework Cocoa -framework Carbon -framework QuartzCore -o "$probe/MacOS/Probe"
"$probe/MacOS/Probe"
