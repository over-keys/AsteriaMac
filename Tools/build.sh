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
if [[ "$arch" == arm64 && "$#" == 0 ]]; then bash Tools/mitsume.sh; fi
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
if [[ "$arch" == arm64 && "$#" == 0 ]]; then
    cp .build/libmitsume_ggml.dylib "$contents/Frameworks/"
    codesign --force --sign - "$contents/Frameworks/libmitsume_ggml.dylib"
fi
clang -fobjc-arc -arch "$host" Tools/icons.m -framework AppKit -o .build/make-icons
.build/make-icons "$res"
flags=(-arch "$arch" -std=c++17 -stdlib=libc++ -O2 -Wall -Wextra -Wno-deprecated-declarations
       -ISources -I.build/upstream-v5.22.0/crates/asteria-engine-ffi/include -L"$contents/Frameworks" -lasteria_engine_ffi)
clang++ "${flags[@]}" -fobjc-arc -fblocks Sources/*.mm Sources/*.cpp -framework Cocoa -framework InputMethodKit \
    -framework Carbon -framework CoreServices -framework QuartzCore -Wl,-rpath,@executable_path/../Frameworks -o "$bin"
clang++ "${flags[@]}" Tests/engine.cpp Sources/Engine.cpp Sources/Input.cpp -Wl,-rpath,"$contents/Frameworks" -o .build/test-engine
clang++ "${flags[@]}" Tests/multitype.cpp Sources/MultiType.cpp Sources/Input.cpp -Wl,-rpath,"$contents/Frameworks" -o .build/test-multitype
if [[ -n "${ASTERIA_PREPARED_DATA:-}" ]]; then
    mkdir "$res/Data"
    cp -R "$ASTERIA_PREPARED_DATA/." "$res/Data/"
    rm -f "$res/Data/data.sha256"
    if [[ "$#" != 0 ]]; then
        rm -f "$res/Data/"*.gguf "$res/Data/mitsume/"{config.json,vocab.json,model.safetensors,lexicon.dict}
    fi
else
    python3 Tools/assets.py "$res/Data" "$@"
fi
if [[ "$arch" == arm64 && "$#" == 0 ]]; then
    # Verify the portable model files against Asteria's own pinned manifest.
    awk 'NF==2 {print $1 "  " $2}' .build/upstream-v5.22.0/training/mitsume/mitsume-v1-medium.sha256 \
        | (cd "$res/Data/mitsume" && shasum -a 256 -c -)
    cp .build/mitsume-engine/crates/mitsume-core/data/{single_kanji,signs}.LICENSE "$res/Data/mitsume/"
    cat >"$res/Data/mitsume/NOTICE-Mac.txt" <<'NOTICE'
Mac 版では Windows 用の DLL を同梱せず、mitsume-engine
（2eb502377e1b4fcb04fdd3fa20f801dca2b86772）を arm64 用にビルドしました。
libmitsume_ggml.dylib では GGML_NATIVE、KleidiAI、Metal を無効にしています。
変更内容は Tools/mitsume.sh、ライセンスは LICENSE と NOTICE-mitsume.txt、
付属データの表示は single_kanji.LICENSE と signs.LICENSE にあります。
NOTICE
fi
suffix=$arch
if [[ "$#" != 0 ]]; then suffix=$arch-dictionary; fi
if [[ "$arch" == "$host" ]]; then
    .build/test-engine "$res/Data" --dictionary
    .build/test-multitype "$res/Data" "$res"
    if [[ "$arch" == arm64 && "$#" == 0 ]]; then
        ASTERIA_TEST_FRAMEWORKS="$contents/Frameworks" .build/test-engine "$res/Data" --light
    fi
    if [[ "$#" == 0 ]]; then .build/test-engine "$res/Data" --ai; fi
else
    lipo .build/test-engine -verify_arch "$arch"
    lipo .build/test-multitype -verify_arch "$arch"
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
if [[ "$#" == 0 ]]; then
    grep -q 'genmai-310M-q8_0.gguf$' .build/payload.txt
    grep -q 'Contents/Frameworks/libmitsume_ggml.dylib$' .build/payload.txt
    grep -q 'Contents/Resources/Data/mitsume/model.safetensors$' .build/payload.txt
    grep -q 'Contents/Resources/Data/mitsume/lexicon.dict$' .build/payload.txt
fi
(cd dist && shasum -a 256 "$pkg" > "$pkg.sha256")
cp Resources/Install.txt dist/
cat "dist/$pkg.sha256"
echo "作成完了  $PWD/dist/$pkg"
