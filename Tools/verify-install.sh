#!/bin/bash
# Only run on a new, disposable GitHub-hosted Apple Silicon runner.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${RUNNER_ENVIRONMENT:-}" == github-hosted && "$(uname -m)" == arm64 ]] || exit 1
app="/Library/Input Methods/AsteriaMac.app"
[[ ! -e "$app" ]]
(cd dist && shasum -a 256 -c ./*.pkg.sha256)
packages=(dist/*.pkg)
[[ ${#packages[@]} == 1 ]]
sudo /usr/sbin/installer -pkg "${packages[0]}" -target /
pkgutil --pkg-info org.asteriamac.pkg
codesign --verify --deep --strict --verbose=2 "$app"
bin="$app/Contents/MacOS/AsteriaMac"
lipo "$bin" -verify_arch arm64
lipo "$app/Contents/Frameworks/libasteria_engine_ffi.dylib" -verify_arch arm64
"$bin" --check
bash Tools/controller-test.sh "$app"
clang -fobjc-arc -Wno-deprecated-declarations Tests/Registration.m -framework Cocoa -framework Carbon -o .build/registration
defaults write org.asteriamac.inputmethod.Asteria Kotoeri -bool true
"$bin" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 4
kill -0 "$pid"
.build/registration "$app"
rc=0
"$bin" --setup || rc=$?
case "$rc" in
    0) .build/registration "$app" --text-view ;;
    2) echo "::warning::System Settings confirmation pending. System-wide key delivery remains unverified." ;;
    *) exit "$rc" ;;
esac
kill -0 "$pid"
