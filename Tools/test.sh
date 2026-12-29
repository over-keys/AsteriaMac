#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
c++ -std=c++17 -O1 -Wall -Wextra -Werror -Wno-deprecated-declarations -ISources Tests/input.cpp Sources/Input.cpp -o .build/test-input
.build/test-input
c++ -std=c++17 -Wall -Wextra -Werror -Wno-deprecated-declarations -pthread -ITests/Headers -ISources \
    Tests/bridge.cpp Sources/Engine.cpp Sources/Input.cpp -o .build/test-bridge
fixture="$(mktemp -d "$PWD/.build/fixture.XXXXXXXX")"
trap 'rm -rf "$fixture"' EXIT
touch "$fixture/genmai-310M-q8_0.gguf"
.build/test-bridge "$fixture"
python3 Tests/packaging.py
