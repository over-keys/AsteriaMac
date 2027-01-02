#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Keep asynchronous model loads aligned with the latest macOS preferences."""
from pathlib import Path
import sys


def patch(src):
    files = {}

    def replace(name, before, after):
        path = src / name
        if path not in files:
            files[path] = path.read_text(encoding="utf-8")
        if files[path].count(before) != 1:
            raise ValueError(f"Unexpected source in {name}: {before!r}")
        files[path] = files[path].replace(before, after)

    lm = "rewriter/lm_rewriter.cc"
    # A -> B -> A can leave B queued or already dequeued but not applied.
    # Make that transition visible under the same lock used by Reload.
    replace(lm, """        sleeping_ = false;
        lock.unlock();
        loading_ = true;""", """        sleeping_ = false;
        loading_ = true;
        lock.unlock();""")
    replace(lm, """  if (!sync_load_ && config.kotori_lm_enabled() &&
      WantedDeviceMode(config) != device_mode_.load()) {
    RequestLoad(config);
  }""", """  if (!sync_load_ && config.kotori_lm_enabled()) {
    std::lock_guard<std::mutex> lock(job_mu_);
    if (load_job_ || loading_.load() || WantedDeviceMode(config) != device_mode_.load()) {
      load_job_ = config;
      job_cv_.notify_one();
    }
  }""")
    # Previews and retries can carry a config copied before the user switched.
    # Recheck on a worker load or a mode change, not on every key.
    replace(lm, "  const DeviceMode mode = WantedDeviceMode(config);",
            """  DeviceMode mode = WantedDeviceMode(config);
  if (!sync_load_ && (loading_.load() || mode != device_mode_.load())) {
    const auto current = config::ConfigHandler::GetSharedConfig();
    if (current->kotori_lm_enabled()) mode = WantedDeviceMode(*current);
  }""")

    # The normal engine state must remain Ready to let conversion/proofreading
    # wake the scorer. Only the Space fallback needs the extra residency bit.
    client = "rewriter/asteria_engine_client.cc"
    replace("rewriter/asteria_engine_client.h", "  static State PeekState(int gpu);",
            "  static State PeekState(int gpu, bool check_scorer = false);")
    replace(client, "  decltype(&asteria_engine_status) status = nullptr;",
            """  decltype(&asteria_engine_status) status = nullptr;
  int (*scorer_cold)(const AsteriaEngine*) = nullptr;""")
    replace(client, '    load(api.status, "asteria_engine_status");',
            '''    load(api.status, "asteria_engine_status");
    api.scorer_cold = reinterpret_cast<decltype(api.scorer_cold)>(
        ::GetProcAddress(module, "asteria_engine_scorer_cold"));''')
    replace(client, "AsteriaEngineClient::State AsteriaEngineClient::PeekState(int gpu) {",
            "AsteriaEngineClient::State AsteriaEngineClient::PeekState(int gpu, bool check_scorer) {")
    replace(client, "  return client ? client->state() : State::kFailed;",
            """  if (client == nullptr) return State::kFailed;
  const State status = client->state();
  if (check_scorer && status == State::kReady && client->api_->scorer_cold &&
      client->api_->scorer_cold(static_cast<const AsteriaEngine*>(client->engine_))) {
    return State::kLoading;
  }
  return status;""")
    replace("engine/engine_converter.cc", "AsteriaEngineClient::PeekState(light ? 0 : 1);",
            "AsteriaEngineClient::PeekState(light ? 0 : 1, true);")
    for path, text in files.items():
        path.write_text(text, encoding="utf-8")


if __name__ == "__main__":
    patch(Path(sys.argv[1]))
