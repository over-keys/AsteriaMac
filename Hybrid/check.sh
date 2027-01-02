#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.build/mozc/src"
flags=(--config release_build --define=asteria_name_lexicon=true --disk_cache="$HOME/m2-bazel")
mkdir -p "$HOME/m2-empty-models"
tests=(//session:session_test //engine:engine_converter_test //request:conversion_request_test
  //rewriter:lm_rewriter_test //engine:asteria_miswritten_finder_test //rewriter:asteria_proofread_test
  //mac:mozc_imk_input_controller_test //mac:asteria_proofread_test //mac:asteria_multi_type_test
  //mac:asteria_text_area_test //mac:asteria_mistake_mark_test //mac:asteria_mark_window_test
  //mac:keycode_map_test //mac:renderer_receiver_test //renderer:asteria_window_position_macos_test
  //renderer:candidate_view_macos_test //gui/asteria_mac/settings_ui:settings_model_test)
bazelisk test "${flags[@]}" --nocache_test_results --test_env=KOTORI_MODEL_DIR="$HOME/m2-empty-models" \
  --test_timeout=300,600,900,3600 --local_test_jobs=1 --test_output=errors --keep_going "${tests[@]}"
