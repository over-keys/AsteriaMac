#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Check real arm64 Mitsume conversion from the staged or installed package."""
import ctypes as ct
import os
from pathlib import Path
import sys
import time


def check(resources, models):
    for name in ("ASTERIA_MITSUME_DLL", "ASTERIA_MITSUME_MODEL"):
        os.environ.pop(name, None)  # never use an external model in this test
    for path in [resources / "libmitsume_ggml.dylib", resources / "asteria_system.dict",
                 models / "mitsume/lexicon.dict", models / "mitsume/model.safetensors"]:
        if not path.is_file():
            raise FileNotFoundError(path)

    lib = ct.CDLL(str(resources / "asteria_engine.dylib"))

    def bind(name, result_type, *arguments):
        func = getattr(lib, "asteria_engine_" + name)
        func.argtypes, func.restype = arguments, result_type
        return func

    pointer, string, integer, size = ct.c_void_p, ct.c_char_p, ct.c_int, ct.c_size_t
    if bind("abi_version", ct.c_uint32)() != 1:
        raise RuntimeError("Asteria engine ABI mismatch")
    start = bind("open", pointer, string, string, string, string, integer, string, integer)
    status = bind("status", integer, pointer)
    choose = bind("choose", integer, pointer, pointer, size, string, string, string,
                  pointer, size, ct.c_uint32, ct.POINTER(pointer))
    count = bind("result_count", size, pointer)
    ranking = bind("result_ai", integer, pointer)
    surface = bind("result_surface", string, pointer, size)
    free = bind("result_free", None, pointer)
    close = bind("close", None, pointer)

    begin = time.monotonic()
    engine = start(os.fsencode(resources / "asteria_system.dict"), os.fsencode(models),
                   os.fsencode(resources), b"standard", 0, None, 1)
    if not engine:
        raise RuntimeError("Failed to create Mitsume engine")
    result = pointer()
    try:
        while status(engine) == 0 and time.monotonic() - begin < 120:
            time.sleep(0.05)
        if status(engine) != 1:
            raise RuntimeError("Mitsume was not ready within 120 seconds")
        if bind("scorer_cold", integer, pointer)(engine) != 0:
            raise RuntimeError("Loaded Mitsume scorer incorrectly reported as idle")
        ready = time.monotonic()
        rc = choose(engine, None, 0, "にほんご".encode(), b"", b"", None, 0, 30000, ct.byref(result))
        if rc != 0 or not result or count(result) == 0:
            raise RuntimeError(f"Mitsume conversion failed (status {rc})")
        first = (surface(result, 0) or b"").decode()
        print(f"Mitsume CPU: load={ready-begin:.3f}s conversion={time.monotonic()-ready:.3f}s "
              f"first={first} candidates={count(result)} ai={ranking(result)}", flush=True)
        if ranking(result) != 0 or first != "日本語":
            raise RuntimeError("Expected AI-ranked 日本語, with no dictionary fallback")
    finally:
        if result:
            free(result)
        close(engine)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: smoke.py RESOURCES MODELS")
    check(*map(Path, sys.argv[1:]))
