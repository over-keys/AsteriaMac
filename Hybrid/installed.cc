// SPDX-License-Identifier: AGPL-3.0-only
// Use the packaged server's lookup paths, C++ client and actual model.
// No Asteria or Kotori environment overrides are needed on the hosted runner.
#include <chrono>
#include <cstdio>
#include <string>
#include <thread>

#include "base/system_util.h"
#include "rewriter/asteria_engine.h"
#include "rewriter/asteria_engine_client.h"

int main(int argc, char** argv) {
  using Client = mozc::AsteriaEngineClient;
  if (argc != 3 || mozc::SystemUtil::GetServerDirectory() != argv[1]) {
    std::fprintf(stderr, "Unexpected runtime directory: %s\n",
                 mozc::SystemUtil::GetServerDirectory().c_str());
    return 1;
  }
  for (int trial = 1; trial <= 2; ++trial) {
    if (Client::AnyReady() || Client::CanFindMiswritten()) return 2;
    const auto* client = Client::Get(argv[2], argv[1], 0);
    if (!client) return 3;
    for (int i = 0; i < 2400 && Client::PeekState(0) == Client::State::kLoading; ++i) {
      std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
    if (Client::PeekState(0) != Client::State::kReady || !Client::AnyReady() ||
        Client::CanFindMiswritten()) return 4;
    int ai = -1;
    const auto result = client->Choose("", "にほんご", "", "", {}, 30000, &ai);
    if (!result || result->empty() || ai != ASTERIA_ENGINE_AI_RANKED ||
        result->front().surface != "日本語") return 5;
    std::printf("Mozc client run %d: %s (AI), %zu choices\n",
                trial, result->front().surface.c_str(), result->size());
    Client::Close(0);
    if (Client::PeekState(0) != Client::State::kFailed) return 6;
  }
  return 0;
}
