"""Enable the packaged arm64 Mitsume runtime and the upstream AI model selector.

Apply once to a clean, pinned macOS patch tree. Validate all edit anchors before
writing anything. The model choice already has a protobuf field, persistence and
live reload in upstream Mozc. Do not duplicate these settings in NSUserDefaults.
"""
from pathlib import Path
import sys


def patch(upstream, src):
    files = {}

    def replace(path, old, new, count=1):
        if path not in files:
            files[path] = path.read_text(encoding="utf-8")
        if files[path].count(old) != count:
            raise ValueError(f"Unexpected source in {path}: {old!r}")
        files[path] = files[path].replace(old, new)

    # The DLL's AVX requirement is unrelated to our baseline Apple Silicon build.
    mitsume = upstream / "crates/asteria-engine/src/mitsume.rs"
    replace(mitsume, 'runtime_dir.join("mitsume_ggml.dll")',
            'runtime_dir.join("libmitsume_ggml.dylib")')
    replace(mitsume, '''    #[cfg(not(target_arch = "x86_64"))]
    {
        false
    }''', '''    #[cfg(not(target_arch = "x86_64"))]
    {
        cfg!(all(target_os = "macos", target_arch = "aarch64"))
    }''')
    # On a broken light installation, report failure to Mozc instead of silently
    # loading genmai and TinySwallow on the CPU. Leave dictionary-only calls intact.
    replace(upstream / "crates/asteria-engine-ffi/src/lib.rs",
            "    let engine = match model_dir {", '''    if !gpu && model_dir.is_some() && cpu_mitsume.is_none() {
        anyhow::bail!("Mitsume is unavailable");
    }
    let engine = match model_dir {''')

    # The idle GPU worker can accept conversion jobs even with its scorer
    # unloaded. Expose residency separately so the first job can still wake it.
    worker = upstream / "crates/asteria-engine/src/worker.rs"
    replace(worker, "    status: Arc<Mutex<EngineStatus>>,",
            """    status: Arc<Mutex<EngineStatus>>,
    scorer_cold: Arc<AtomicBool>,""")
    replace(worker, "        let shared = Arc::clone(&status);",
            """        let shared = Arc::clone(&status);
        let scorer_cold = Arc::new(AtomicBool::new(false));
        let cold = Arc::clone(&scorer_cold);""")
    replace(worker, "            set(EngineStatus::Ready);",
            """            cold.store(managed.is_some() && !engine.has_scorer(), Ordering::Release);
            set(EngineStatus::Ready);""")
    replace(worker, "serve_managed(&mut engine, managed, prewarm, &rx, &gen)",
            "serve_managed(&mut engine, managed, prewarm, &rx, &gen, &cold)")
    replace(worker, "            status,\n            pending_idle_unload,",
            "            status,\n            scorer_cold,\n            pending_idle_unload,")
    replace(worker, "    pub fn status(&self) -> EngineStatus {",
            """    pub fn scorer_cold(&self) -> bool {
        self.scorer_cold.load(Ordering::Acquire)
    }

    pub fn status(&self) -> EngineStatus {""")
    replace(worker, "    generations: &Generation,\n) -> Result<(), String> {",
            "    generations: &Generation,\n    cold: &AtomicBool,\n) -> Result<(), String> {")
    replace(worker, "        let wait_timeout = managed.as_ref().and_then(|m| {",
            """        // Refresh after every job, including failures, proofreading and idle setting changes.
        cold.store(managed.is_some() && !engine.has_scorer(), Ordering::Release);
        let wait_timeout = managed.as_ref().and_then(|m| {""")
    for spaces in (20, 28):
        indent = " " * spaces
        replace(worker, "\n" + indent + "engine.drop_scorer();",
                "\n" + indent + "cold.store(true, Ordering::Release);\n" + indent + "engine.drop_scorer();")
    replace(upstream / "crates/asteria-engine-ffi/src/lib.rs",
            '#[no_mangle]\npub extern "C" fn asteria_engine_abi_version() -> u32 {',
            '''/// # Safety
/// The engine must be null or a live handle returned by asteria_engine_open.
#[no_mangle]
pub unsafe extern "C" fn asteria_engine_scorer_cold(engine: *const AsteriaEngine) -> c_int {
    // SAFETY: the caller holds the slot lock while reading the atomic flag.
    if !engine.is_null() && unsafe { &*engine }.handle.scorer_cold() { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn asteria_engine_abi_version() -> u32 {''')

    rw = src / "rewriter"
    lm = rw / "lm_rewriter.cc"
    replace(lm, 'FileUtil::JoinPath(runtime, "mitsume_ggml.dll")',
            'FileUtil::JoinPath(runtime, "libmitsume_ggml.dylib")', 2)
    replace(rw / "lm_rewriter_test.cc", '"mitsume_ggml.dll"', '"libmitsume_ggml.dylib"')

    # Windows can prewarm both engines as a latency hedge. Avoid doubling the
    # resident set on an 8 GB Mac. Keep the upstream experimental env override.
    replace(rw / "lm_rewriter.h", "  int bridge_ms_ = 400;", "  int bridge_ms_ = 0;")
    replace(lm, '''  gpu_available_.store(mode != DeviceMode::kCpu && EnsureLlamaRuntime(runtime_dir_) &&
                       LlamaHasGpu());''', '''  gpu_available_.store(mode != DeviceMode::kCpu && EnsureLlamaRuntime(runtime_dir_) &&
                       LlamaHasGpu());
  // A GPU-less runner still uses Mitsume, including when high accuracy is requested.
  if (gpu_available_.load() && bridge_ms_ <= 0) AsteriaEngineClient::Close(0);''')

    # Get() returns a borrowed pointer. Key processing outside the model lock
    # needs only a status snapshot: do not reopen or dereference a retiring slot.
    client = rw / "asteria_engine_client.cc"
    replace(rw / "asteria_engine_client.h", "  static bool AnyReady();",
            """  static bool AnyReady();
  // Does not start the runtime. An empty slot is unavailable.
  static State PeekState(int gpu);""")
    replace(client, "bool AsteriaEngineClient::AnyReady() {",
            """AsteriaEngineClient::State AsteriaEngineClient::PeekState(int gpu) {
  std::lock_guard<std::mutex> lock(g_mu);
  const AsteriaEngineClient* client = g_clients[gpu > 0 ? 1 : 0];
  return client ? client->state() : State::kFailed;
}

bool AsteriaEngineClient::AnyReady() {""")
    replace(client, '''  for (const AsteriaEngineClient* client : {g_clients[1], g_clients[0]}) {
    if (client != nullptr && client != g_no_ai &&
        client->state() != AsteriaEngineClient::State::kFailed) {
      return client;
    }
  }
  return nullptr;''', '''  const AsteriaEngineClient* client = g_clients[1];
  if (!client || client == g_no_ai ||
      client->state() == AsteriaEngineClient::State::kFailed) return nullptr;
  return client;''')
    # Slots may still be draining on another thread. Resolve into a local table
    # and publish the first successful one exactly once for the pinned dylib.
    replace(client, "    HMODULE module = ::dlopen(dll.c_str(), RTLD_NOW | RTLD_LOCAL);",
            "    static HMODULE module = ::dlopen(dll.c_str(), RTLD_NOW | RTLD_LOCAL);")
    replace(client, "    static Api api;", "    Api api;")
    replace(client, "    client = new AsteriaEngineClient(&api, engine);",
            """    static const Api loaded_api = api;
    client = new AsteriaEngineClient(&loaded_api, engine);""")
    replace(client, "    delete client;", """    const AsteriaEngineClient* retired = client;
    g_no_ai.compare_exchange_strong(retired, nullptr);
    delete client;""")
    line = "  const AsteriaEngineClient* engine = AsteriaEngineClient::Get(model_dir_, runtime_dir_, EngineGpu());\n"
    for condition, state in (("!=", "kFailed"), ("==", "kLoading")):
        ret = f" {condition} AsteriaEngineClient::State::{state};"
        code = line + "  return engine != nullptr && engine->state()" + ret
        replace(lm, code, "  if (!sync_load_) return AsteriaEngineClient::PeekState(EngineGpu())" + ret + "\n" + code)
    replace(lm, line + "  if (engine == nullptr || engine->state() != AsteriaEngineClient::State::kReady) return false;",
            """  if (AsteriaEngineClient::PeekState(EngineGpu()) != AsteriaEngineClient::State::kReady) return false;""")

    gui = src / "gui/asteria_mac"
    ui = gui / "settings_ui"
    items = ui / "SettingsItems.swift"
    replace(items, '''    "asteria_ai_model": "軽量(CPU)の AI。Mac には同梱していない(docs/adr/0128)",\n''', "")
    replace(items, '''        SettingItem(
          id: "asteria_think_preset",''', '''        SettingItem(
          id: "asteria_ai_model", title: "AI モデル",
          note: { state in
            if state.int("asteria_ai_model") == 1 { return "Mitsume を CPU で動かします。" }
            if state.noUsableGpu { return "Metal が使えないため、軽量モデルで変換します。" }
            return "Metal を使って文脈に合う候補を選びます。"
          },
          keys: ["asteria_ai_model"], control: .segments([Choice(0, "高精度"), Choice(1, "軽量（Mitsume）")]),
          get: { $0.int("asteria_ai_model") }, set: { value, _ in ["asteria_ai_model": value] },
          enabled: usesAi, keywords: "CPU GPU Metal Mitsume 高精度 軽量"),
        SettingItem(
          id: "asteria_think_preset",''')
    replace(items, '''          note: { $0.noUsableGpu ? "この Mac では、AI に使える GPU が見つかりません。" : "" },''',
            '''          note: { $0.usingLight ? "思考時間は高精度でのみ調整できます。" : "" },''')
    replace(items, "$0.aiRuns", "$0.usingAccurate", 2)
    replace(ui / "SettingsState.swift", '''  var aiRuns: Bool { bool("kotori_lm_enabled") && !noUsableGpu }''',
            '''  var usingLight: Bool { int("asteria_ai_model") == 1 || noUsableGpu }
  var usingAccurate: Bool { bool("kotori_lm_enabled") && !usingLight }''')
    replace(ui / "SettingsModelTest.swift", '  func testSavesOnlyWhatChanged() {',
            '''  func testLightModelSelection() {
    let selector = item("asteria_ai_model")
    var state = model.state
    XCTAssertEqual(selector.get(state), 0)
    XCTAssertTrue(item("asteria_think_preset").enabled(state))
    state.config.merge(selector.set(1, state)) { $1 }
    XCTAssertEqual(selector.get(state), 1)
    XCTAssertFalse(item("asteria_think_preset").enabled(state))
    XCTAssertFalse(item("asteria_release_idle_gpu").enabled(state))
    state.config.merge(selector.set(0, state)) { $1 }
    XCTAssertTrue(item("asteria_think_preset").enabled(state))
    state.status = ["gpuUsable": false]
    XCTAssertTrue(state.usingLight)
    XCTAssertEqual(selector.get(state), 0)
    model.choose(1, for: selector)
    XCTAssertEqual(saves().first?["asteria_ai_model"] as? Int, 1)
  }

  func testSavesOnlyWhatChanged() {''')

    # Keep the fallback Qt dialog and diagnostics consistent with SwiftUI.
    replace(gui / "settings.cc", '''  // mitsume を同梱していないので、GPU がなければ AI は動かない。
  if (name.empty()) return "AI に使える GPU が見つかりません。AI を使わずに変換します。";
  return "このMacのGPU: " + name + "。AI はこの GPU で動きます。";''',
            '''  if (name.empty()) return "Metal が使えないため、軽量モデルで変換します。";
  return "高精度モデルで使える GPU: " + name;''')
    replace(gui / "settings.cc", '''  // 軽量の AI(mitsume)は Mac に同梱していないので、選べないようにする。
  if (auto *model = qobject_cast<QStandardItemModel *>(ai_model->model())) {
    model->item(config::Config::ASTERIA_AI_LIGHT)->setEnabled(false);
  }''', '''  ai_model->setItemText(config::Config::ASTERIA_AI_ACCURATE, QString::fromUtf8("高精度"));
  ai_model->setItemText(config::Config::ASTERIA_AI_LIGHT, QString::fromUtf8("軽量（Mitsume）"));''')
    replace(gui / "settings.cc", "Mac では GPU の AI だけを使います。", "高精度は Metal、軽量は CPU を使います。")
    replace(gui / "settings_test.cc", "EXPECT_FALSE(items->item(config::Config::ASTERIA_AI_LIGHT)->isEnabled());",
            "EXPECT_TRUE(items->item(config::Config::ASTERIA_AI_LIGHT)->isEnabled());")
    for path, content in files.items():
        path.write_text(content, encoding="utf-8")


if __name__ == "__main__":
    patch(*map(Path, sys.argv[1:]))
