#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Run the patched load and Space paths with deterministic worker interleavings."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from test_warm import MOCK


def function(source, signature):
    start = source.index(signature)
    return source[start:source.index("\n}", start) + 2]


MODEL = r'''
#include <atomic>
#include <cassert>
#include <condition_variable>
#include <mutex>
#include <optional>
#include <string>
namespace config {
struct Config {
  enum { ASTERIA_AI_ACCURATE, ASTERIA_AI_LIGHT };
  int model = ASTERIA_AI_ACCURATE;
  bool kotori_lm_enabled() const { return true; }
  int asteria_ai_model() const { return model; }
  bool asteria_accurate_on_integrated_gpu() const { return false; }
};
struct ConfigHandler {
  static inline Config saved{};
  static Config GetCopiedConfig() { return saved; }
  static const Config* GetSharedConfig() { return &saved; }
};
}
bool cpu = false;
void LlamaForceCpu(bool value) { cpu = value; }
void LlamaAllowIntegratedGpu(bool) {}
bool LlamaHasGpu() { return !cpu; }
bool EnsureLlamaRuntime(const std::string&) { return true; }
struct AsteriaEngineClient { static void Close(int) {} };
struct LmRewriter {
  enum class DeviceMode { kBest, kDiscreteOnly, kCpu };
  mutable std::atomic<DeviceMode> device_mode_{DeviceMode::kDiscreteOnly};
  mutable std::atomic<bool> gpu_available_{true}, loading_{false};
  mutable std::optional<config::Config> load_job_;
  std::mutex job_mu_;
  std::condition_variable job_cv_;
  bool sync_load_ = false;
  int bridge_ms_ = 0;
  std::string runtime_dir_;
  static DeviceMode WantedDeviceMode(const config::Config&);
  bool ApplyDeviceMode(const config::Config&) const;
  bool Reload();
  void ResetModels() const {}
};
'''
SWITCHES = r'''
int main() {
  auto& saved = config::ConfigHandler::saved;
  for (int begin : {0, 1}) {
    for (int step : {0, 1, 2}) {
      LmRewriter rw;
      saved.model = begin;
      rw.ApplyDeviceMode(saved);
      rw.Reload();
      assert(!rw.load_job_);
      saved.model = 1 - begin;
      rw.Reload();
      assert(rw.load_job_ && rw.load_job_->model != begin);
      const auto stale = *rw.load_job_;
      if (step >= 1) {  // worker dequeued before the second Reload
        rw.load_job_.reset();
        rw.loading_ = true;
      }
      if (step == 2) rw.ApplyDeviceMode(stale);
      saved.model = begin;
      rw.Reload();
      assert(rw.load_job_ && rw.load_job_->model == begin);
      if (step == 1) rw.ApplyDeviceMode(stale);
      rw.ApplyDeviceMode(*rw.load_job_);
      rw.ApplyDeviceMode(stale);  // outstanding conversion retry
      assert(rw.device_mode_ == rw.WantedDeviceMode(saved));
      assert(rw.gpu_available_ == !begin);
    }
  }
}
'''
CLIENT = r'''
#include <mutex>
struct AsteriaEngine { bool cold; };
struct Api {
  int (*scorer_cold)(const AsteriaEngine*);
};
struct AsteriaEngineClient {
  enum class State { kReady, kFailed, kLoading };
  Api* api_;
  void* engine_;
  State current = State::kReady;
  State state() const { return current; }
  static State PeekState(int, bool check_scorer = false);
};
std::mutex g_mu;
AsteriaEngineClient* g_clients[2];
'''
IDLE = r'''
}
int main() {
  using State = AsteriaEngineClient::State;
  AsteriaEngine gpu{true};
  Api api{[](const AsteriaEngine* e) -> int { return e->cold; }};
  AsteriaEngineClient client{&api, &gpu};
  g_clients[1] = &client;
  pending_result = KotoriAiStatus::kPending;
  auto check = [&](bool expected) {
    requests = 0;
    space({}, {}, {false});
    assert(dictionary == expected);
    assert(requests == (expected ? 2 : 1));
    assert(AsteriaEngineClient::PeekState(1) == State::kReady);
  };
  check(true);  // initial deferred load
  gpu.cold = false;
  check(false);
  gpu.cold = true;
  check(true);  // after idle release
  prefs.fallback = false;
  check(false);
  prefs.fallback = true;
  api.scorer_cold = nullptr;
  check(false);  // a compatible engine without this optional export
}
'''


def test_models(src):
    lm = (src / "rewriter/lm_rewriter.cc").read_text(encoding="utf-8")
    client = (src / "rewriter/asteria_engine_client.cc").read_text(encoding="utf-8")
    engine = (src / "engine/engine_converter.cc").read_text(encoding="utf-8")
    assert "loading_ = true;\n        lock.unlock();" in lm
    switches = MODEL + "\n".join(function(lm, prefix) for prefix in (
        "LmRewriter::DeviceMode LmRewriter::WantedDeviceMode(",
        "bool LmRewriter::ApplyDeviceMode(", "bool LmRewriter::Reload(")) + SWITCHES
    mock = MOCK[:MOCK.index("struct AsteriaEngineClient {")] + CLIENT
    mock += function(client, "AsteriaEngineClient::State AsteriaEngineClient::PeekState(")
    mock += "\n" + MOCK[MOCK.index("struct Composer {"):]
    space = function(engine, "EngineConverter::KotoriPrepareConversion(")
    idle = mock + space[space.index("{") + 1:-1] + IDLE
    with tempfile.TemporaryDirectory() as tmp:
        for name, code in (("switches", switches), ("idle", idle)):
            exe = Path(tmp) / name
            subprocess.run([os.environ.get("CXX", "c++"), "-std=c++17", "-Wall", "-Wextra",
                            "-Werror", "-x", "c++", "-", "-o", exe],
                           input=code, text=True, check=True)
            subprocess.run([exe], check=True)


if __name__ == "__main__":
    test_models(Path(sys.argv[1]))
    print("Rapid model switching and idle dictionary fallback passed")
