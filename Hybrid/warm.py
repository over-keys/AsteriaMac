#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Patch the Mac Mozc tree after light.py. Keep normal AI ranking once ready."""

from pathlib import Path
import re
import sys


# Only EngineConverter::KotoriPrepareConversion is specific to Space and its
# retries. The shared implementation is also used by previews and Tab.
SPACE = """  const auto result = KotoriPrepareConversionImpl(composer, context, preferences, false, true);
  if (result != KotoriAiStatus::kPending || !AsteriaUsesAi() ||
      !config_->asteria_mac_dictionary_on_startup() ||
      composer.GetInputFieldType() == commands::Context::PASSWORD) {
    return result;
  }

  // The Rust engine loads on its own thread. PeekState only inspects an
  // existing client. A CPU fallback on a Mac without Metal uses slot 0.
  using State = AsteriaEngineClient::State;
  const bool light = config_->asteria_ai_model() == config::Config::ASTERIA_AI_LIGHT;
  State state = AsteriaEngineClient::PeekState(light ? 0 : 1);
  if (!light && state == State::kFailed) state = AsteriaEngineClient::PeekState(0);
  if (state != State::kLoading) return result;

  // Reuse the explicit no-AI conversion path. This keeps candidate selection
  // editable, suppresses a rerank by Convert, and never commits text here.
  return KotoriPrepareConversionImpl(composer, context, preferences, false, true, true);"""

# Outside the range currently used by Mozc and Asteria. Old saved settings
# inherit the default, and disabling it restores upstream behaviour.
FIELD = '  optional bool asteria_mac_dictionary_on_startup = 16001 [default = true];'
SETTING = '''        toggle(
          "asteria_mac_dictionary_on_startup", "AI の準備中は辞書で変換する",
          note: "準備中にスペースキーを押すと、AI を待たずに変換します。準備が済むと自動で AI を使います。",
          keywords: "起動 読み込み 待ち時間", enabled: usesAi),
'''


def apply(src: Path) -> None:
    pending = {}

    def replace(name: str, before: str, after: str) -> None:
        path = src / name
        text = path.read_text(encoding='utf-8')
        if text.count(before) != 1 or 'asteria_mac_dictionary_on_startup' in text:
            raise SystemExit(f"unexpected Mozc revision or duplicate warm-up patch in {path}")
        pending[path] = text.replace(before, after)

    proto = 'protocol/config.proto'
    if re.search(r'=\s*16001\b', (src / proto).read_text(encoding='utf-8')):
        raise SystemExit('Mozc field 16001 already assigned')
    anchor = '  optional bool asteria_release_idle_gpu = 241 [default = false];'
    replace(proto, anchor, anchor + '\n' + FIELD)

    anchor = '    {"asteria_release_idle_gpu", 0, 0},'
    replace('gui/config_dialog/kotori_settings_bridge.cc', anchor,
            anchor + '\n    {"asteria_mac_dictionary_on_startup", 0, 0},')
    anchor = '        SettingItem(\n          id: "asteria_think_preset", title: "思考時間",'
    replace('gui/asteria_mac/settings_ui/SettingsItems.swift', anchor, SETTING + anchor)

    replace('gui/config_dialog/kotori_settings_data.cc',
            'モデルを読み込んでいます。終わるまで、変換は AI の結果を待ちます',
            'モデルを読み込んでいます')
    header = (src / 'rewriter/asteria_engine_client.h').read_text(encoding='utf-8')
    if 'PeekState(' not in header:
        raise SystemExit('apply light.py before warm.py')
    replace('engine/engine_converter.cc',
            '  return KotoriPrepareConversionImpl(composer, context, preferences, false, true);',
            SPACE)
    for path, text in pending.items():
        path.write_text(text, encoding='utf-8')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit('usage: warm.py UPSTREAM_ROOT MOZC_SRC')
    apply(Path(sys.argv[2]))
