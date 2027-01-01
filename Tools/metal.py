"""Adapt the pinned Asteria static llama.cpp backend to Apple Silicon."""
from pathlib import Path
import sys

def edit(path, old, new):
    s = path.read_text(encoding='utf-8')
    if s.count(old) != 1:
        raise ValueError(f"Unexpected source: {path} ({old!r})")
    path.write_text(s.replace(old, new), encoding='utf-8')

def patch(root, arch="arm64"):
    assert arch in ("arm64","x86_64")
    lm = root / 'crates/asteria-lm'
    b = lm / 'build.rs'
    edit(b, '.define("GGML_NATIVE", "OFF")', '''.define("GGML_NATIVE", "OFF")
        .define("GGML_METAL", "ON")
        .define("GGML_METAL_EMBED_LIBRARY", "ON")
        .define("GGML_BLAS", "OFF")
        .define("GGML_ACCELERATE", "ON")
        .define("GGML_CPU_KLEIDIAI", "OFF")
        .define("CMAKE_OSX_ARCHITECTURES", "arm64")''')
    edit(b, '"CMAKE_OSX_ARCHITECTURES", "arm64"', f'"CMAKE_OSX_ARCHITECTURES", "{arch}"')
    edit(b, '"ggml-cpu", "ggml-base"', '"ggml-cpu", "ggml-metal", "ggml-base"')
    edit(b, '"macos" => println!("cargo:rustc-link-lib=dylib=c++"),', '''"macos" => {
            println!("cargo:rustc-link-lib=dylib=c++");
            for framework in ["Accelerate", "Foundation", "Metal", "MetalKit", "CoreGraphics"] {
                println!("cargo:rustc-link-lib=framework={framework}");
            }
        },''')
    # Keep g_dyn.active false. It selects the Windows function pointer table.
    c = lm / 'csrc/shim.c'
    # ggml's workers synchronize repeatedly. Avoid oversubscribing small VMs.
    edit(c, '#include <math.h>', '#include <math.h>\n#include <unistd.h>')
    edit(c, '    uint32_t batch_cap = n_ctx < 256 ? n_ctx : 256;', """    long cores = sysconf(_SC_NPROCESSORS_ONLN);
    if (cores > 0 && cores < n_threads)
        n_threads = cores > 1 ? (int32_t)cores - 1 : 1;
    uint32_t batch_cap = n_ctx < 256 ? n_ctx : 256;""")
    edit(c, '''        g_dyn.initialized_static = 1;
    }
    return 0;''', '''        g_dyn.initialized_static = 1;
    }
    const char * forced = getenv("ASTERIA_LM_DEVICE");
    if (use_gpu && !(forced && strcmp(forced, "cpu") == 0)) {
        ggml_backend_dev_t d = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_GPU);
        if (!d && allow_integrated)
            d = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_IGPU);
        if (d) {
            size_t free_mem = 0;
            ggml_backend_dev_memory(d, &free_mem, &g_dyn.gpu_vram);
            g_dyn.gpu_dev = d;
            g_dyn.has_gpu = g_dyn.use_gpu = g_dyn.is_integrated = 1;
            snprintf(g_dyn.gpu_name, sizeof(g_dyn.gpu_name), "Metal: %s",
                     ggml_backend_dev_description(d));
        }
    }
    return 0;''')
    for field in ['has_gpu', 'is_integrated']:
        edit(c, f'return g_dyn.active && g_dyn.{field};', f'return g_dyn.{field};')
    for field in ['gpu_vram','gpu_name']:
        edit(c, f'g_dyn.active ? g_dyn.{field}', f'g_dyn.has_gpu ? g_dyn.{field}')
    edit(c, '        model = llama_model_load_from_file(path, params);', '''        // Select the static backend inside upstream's lifecycle mutex.
        ggml_backend_dev_t metal_devices[2] = {g_dyn.gpu_dev, NULL};
        params.devices = metal_devices;
        if (g_dyn.has_gpu && !params.vocab_only) {
            params.n_gpu_layers = 999;
            params.load_mode = LLAMA_LOAD_MODE_NONE;
        }
        model = llama_model_load_from_file(path, params);''')
    # The upstream AVX2 check is for the packaged Windows DLL. Our dylib
    # is built from source for the baseline Apple Silicon instruction set.
    light = root/'crates/asteria-engine/src/mitsume.rs'
    edit(light, 'runtime_dir.join("mitsume_ggml.dll")', 'runtime_dir.join("libmitsume_ggml.dylib")')
    edit(light, '''    #[cfg(not(target_arch = "x86_64"))]
    {
        false
    }''', '''    #[cfg(not(target_arch = "x86_64"))]
    {
        cfg!(all(target_os = "macos", target_arch = "aarch64"))
    }''')
    # A missing light model must never silently launch the full models.
    edit(root/'crates/asteria-engine-ffi/src/lib.rs', '    let engine = match model_dir {',
         '''    if !gpu && model_dir.is_some() && cpu_mitsume.is_none() {
        anyhow::bail!("Mitsume is unavailable");
    }
    let engine = match model_dir {''')
    with (root/'crates/asteria-engine-ffi/src/lib.rs').open('a', encoding='utf-8') as out:
        out.write('''
#[no_mangle]
pub extern "C" fn asteria_mac_has_gpu() -> c_int {
    c_int::from(asteria_lm::RuntimeBackendInfo::current().has_gpu)
}
''')

        out.write(Path(__file__).with_name('MacPrediction.rs').read_text(encoding='utf-8'))

if __name__ == '__main__':
    patch(Path(sys.argv[1]), sys.argv[2] if len(sys.argv)>2 else "arm64")
