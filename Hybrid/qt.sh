#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.build/mozc/src"
python3 build_tools/update_deps.py --nondk
map="-ffile-prefix-map=$PWD/third_party/qt_src=qt"
export CFLAGS="$map" CXXFLAGS="$map" OBJCFLAGS="$map" OBJCXXFLAGS="$map"
python3 -u build_tools/build_qt.py --release --confirm_license --macos_cpus=arm64
test -f third_party/qt/plugins/styles/libqmacstyle.dylib
