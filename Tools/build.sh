#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=13.0
[[ "$(uname -s)" == Darwin ]] || { echo 'Macで実行してください。'; exit 1; }
if [[ "$#" -gt 1 || ( "$#" == 1 && "${1:-}" != "--dictionary-only" ) ]]; then exit 2; fi
bash Tools/test.sh
host="$(uname -m)"
arch="${ASTERIA_BUILD_ARCH:-arm64}"
bash Tools/engine.sh "$arch"
mkdir -p dist
stage="$(mktemp -d "$PWD/.build/stage.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/AsteriaMac.app"
contents="$app/Contents"
res="$contents/Resources"
bin="$contents/MacOS/AsteriaMac"
lib="$contents/Frameworks/libasteria_engine_ffi.dylib"
mkdir -p "$contents/MacOS" "$contents/Frameworks" "$res"
cp Info.plist "$contents/"
plutil -lint "$contents/Info.plist"
cp -R Resources/. "$res/"
cp LICENSE docs/licenses.md "$res/"
cp .build/libasteria_engine_ffi.dylib "$lib"
codesign --force --sign - "$lib"
clang -fobjc-arc -arch "$host" Tools/icons.m -framework AppKit -o .build/make-icons
.build/make-icons "$res"
flags=(-arch "$arch" -std=c++17 -stdlib=libc++ -O2 -Wall -Wextra -Wno-deprecated-declarations
       -ISources -I.build/upstream/crates/asteria-engine-ffi/include -L"$contents/Frameworks" -lasteria_engine_ffi)
clang++ "${flags[@]}" -fobjc-arc -fblocks Sources/*.mm Sources/*.cpp -framework Cocoa -framework InputMethodKit \
    -framework Carbon -framework CoreServices -framework QuartzCore -Wl,-rpath,@executable_path/../Frameworks -o "$bin"
clang++ "${flags[@]}" Tests/engine.cpp Sources/Engine.cpp Sources/Input.cpp -Wl,-rpath,"$contents/Frameworks" -o .build/test-engine
if [[ -n "${ASTERIA_PREPARED_DATA:-}" ]]; then
    mkdir "$res/Data"
    cp -R "$ASTERIA_PREPARED_DATA/." "$res/Data/"
    rm -f "$res/Data/data.sha256"
    if [[ "$#" != 0 ]]; then rm -f "$res/Data/"*.gguf; fi
else
    python3 Tools/assets.py "$res/Data" "$@"
fi
suffix=$arch
if [[ "$#" != 0 ]]; then suffix=$arch-dictionary; fi
if [[ "$arch" == "$host" ]]; then
    .build/test-engine "$res/Data" --dictionary
    if [[ "$#" == 0 ]]; then .build/test-engine "$res/Data" --ai; fi
else
    lipo .build/test-engine -verify_arch "$arch"
    plutil -lint "$contents/Info.plist"
    echo "Cross-compiled for $arch. Native model tests are run in the host step."
fi
lipo "$bin" -verify_arch "$arch"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
if [[ "$arch" == "$host" ]]; then "$bin" --check; fi
if [[ "$arch" != arm64 ]]; then exit 0; fi
otool -L "$bin" "$lib"
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
pkg="AsteriaMac-$version-$suffix.pkg"
pkgbuild --root "$stage" --identifier org.asteriamac.pkg --version "$version" \
    --install-location "/Library/Input Methods" --ownership recommended "dist/$pkg"
pkgutil --payload-files "dist/$pkg" >.build/payload.txt
grep -q 'AsteriaMac.app/Contents/MacOS/AsteriaMac$' .build/payload.txt
grep -q 'AsteriaMac.app/Contents/Resources/Data/asteria_system.dict$' .build/payload.txt
if [[ "$#" == 0 ]]; then grep -q 'genmai-310M-q8_0.gguf$' .build/payload.txt; fi
(cd dist && shasum -a 256 "$pkg" > "$pkg.sha256")
cp Resources/Install.txt dist/
cat "dist/$pkg.sha256"
echo "作成完了  $PWD/dist/$pkg"
