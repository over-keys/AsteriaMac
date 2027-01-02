#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
up="$PWD/.build/asteria"
src="$PWD/.build/mozc/src"
# Actions builds the runtime in another checkout. Local builds use the
# same checkout, where runtime.sh has already applied light.py.
if [[ "${1:-}" == --after-runtime ]]; then
  test -f "$up/target/mac/runtime/libmitsume_ggml.dylib"
  grep -q PeekState "$src/rewriter/asteria_engine_client.h"
else
  python3 -B Hybrid/light.py "$up" "$src"
fi
for script in warm proof menu; do
  python3 -B "Hybrid/$script.py" "$up" "$src"
done
python3 -B Hybrid/timing.py "$src"
python3 -B Hybrid/package.py "$src"
for script in ranges guard models; do
  python3 -B "Hybrid/$script.py" "$src"
done
python3 -B Hybrid/test_warm.py
python3 -B Hybrid/test_models.py "$src"
python3 -B Hybrid/test_package.py "$src"
bash "$up/mozc/tools/mac/make_icons.sh" "$src"
python3 "$up/mozc/tools/set_msi_version.py" "$src/version.bzl" --version-file "$up/mozc/VERSION"
for p in "$src"/mac/{Japanese,English}.lproj/Config.xib; do
  ibtool --compile "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/$(basename "$(dirname "$p")").nib" "$p"
done

# Keep this client out of the installer itself.
cp Hybrid/installed.cc "$src/rewriter/asteria_mac_installed.cc"
cat >> "$src/rewriter/BUILD.bazel" <<'BZL'

mozc_cc_binary(
    name = "asteria_mac_installed",
    srcs = ["asteria_mac_installed.cc"],
    deps = [
        ":asteria_engine_client",
        ":asteria_engine_header",
        "//base:system_util",
    ],
)
BZL
