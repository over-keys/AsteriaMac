#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the real Space dispatch code against deterministic engine states."""

import os
from pathlib import Path
import subprocess
import tempfile

from warm import SPACE

MOCK = r'''
#include <cassert>

enum class KotoriAiStatus { kPending, kReady, kUnavailable };
struct ConversionPreferences { bool use_history; };
namespace commands {
struct Context { enum Type { TEXT, PASSWORD }; };
}
namespace config {
struct Config {
  enum Model { ASTERIA_AI_LIGHT, ASTERIA_AI_ACCURATE };
  Model selected = ASTERIA_AI_ACCURATE;
  bool fallback = true;
  bool asteria_mac_dictionary_on_startup() const { return fallback; }
  Model asteria_ai_model() const { return selected; }
};
}
struct AsteriaEngineClient {
  enum class State { kReady, kFailed, kLoading };
  static inline State slots[2];
  static State PeekState(int gpu) { return slots[gpu]; }
};
struct Composer {
  commands::Context::Type kind = commands::Context::TEXT;
  auto GetInputFieldType() const { return kind; }
};
config::Config prefs;
const auto* config_ = &prefs;
bool ai = true;
bool AsteriaUsesAi() { return ai; }
KotoriAiStatus pending_result;
int requests;
bool dictionary;
KotoriAiStatus KotoriPrepareConversionImpl(
    const Composer&, const commands::Context&, const ConversionPreferences& preferences,
    bool cached_only, bool user_waiting, bool without_ai=false) {
  assert(!cached_only && user_waiting && !preferences.use_history);
  ++requests;
  dictionary = without_ai;
  return without_ai ? KotoriAiStatus::kUnavailable : pending_result;
}
KotoriAiStatus space(const Composer& composer, const commands::Context& context,
                     const ConversionPreferences& preferences) {
'''
CASES = r'''
}
int main() {
  using State = AsteriaEngineClient::State;
  using Status = KotoriAiStatus;
  Composer c;
  auto check = [&](State gpu, State cpu, Status pending, bool expected) {
    requests = 0;
    AsteriaEngineClient::slots[0] = cpu;
    AsteriaEngineClient::slots[1] = gpu;
    pending_result = pending;
    const auto result = space(c, {}, {false});
    assert(requests == (expected ? 2 : 1));
    assert(result == (expected ? Status::kUnavailable : pending));
    assert(dictionary == expected);
  };
  check(State::kLoading, State::kFailed, Status::kPending, true);
  check(State::kLoading, State::kReady, Status::kPending, true);
  check(State::kFailed, State::kLoading, Status::kPending, true);
  check(State::kReady, State::kLoading, Status::kPending, false);
  check(State::kFailed, State::kFailed, Status::kPending, false);
  check(State::kLoading, State::kFailed, Status::kReady, false);
  check(State::kLoading, State::kFailed, Status::kUnavailable, false);
  prefs.selected = config::Config::ASTERIA_AI_LIGHT;
  check(State::kLoading, State::kReady, Status::kPending, false);
  check(State::kReady, State::kLoading, Status::kPending, true);
  prefs.fallback = false;
  check(State::kReady, State::kLoading, Status::kPending, false);
  prefs.fallback = true;
  ai = false;
  check(State::kReady, State::kLoading, Status::kPending, false);
  ai = true;
  c.kind = commands::Context::PASSWORD;
  check(State::kReady, State::kLoading, Status::kPending, false);
}
'''


def test_warm_path():
    with tempfile.TemporaryDirectory() as d:
        exe = Path(d) / 'test-warm'
        subprocess.run([os.environ.get('CXX', 'c++'), '-std=c++17', '-Wall', '-Wextra',
                        '-Werror', '-x', 'c++', '-', '-o', exe],
                       input=MOCK + SPACE + CASES, text=True, check=True)
        subprocess.run([exe], check=True)


if __name__ == '__main__':
    test_warm_path()
    print('Cold conversion policy passed')
