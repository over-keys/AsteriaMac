#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.build/asteria"
src="$(cd ../mozc/src && pwd)"
data="$src/data/kotori"
out="$PWD/target/kotori/fast-collocations-v1"
python3 training/collocations/stage.py --baseline "$src/data/dictionary_oss/collocation.txt" --out "$out"
cp "$out"/{fast_collocations.txt,fast_collocations.json,NOTICE-fast-collocations.txt} "$data/"
python3 training/lexicon/stage_package.py --out "$data"
python3 mozc/tools/stage_ut_lexicon.py --mozc-src "$src" --out "$data"
python3 mozc/tools/gen_single_kanji_extra.py --mozc-src "$src"
