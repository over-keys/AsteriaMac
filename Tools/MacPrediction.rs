// SPDX-License-Identifier: AGPL-3.0-only
// Included at the end of the pinned FFI crate. Reuse its result ownership API
// and the upstream prefix predictor without changing workspace dependencies.
#[path = "../../asteria-predict/src/prediction.rs"]
mod mac_prediction;

#[no_mangle]
pub unsafe extern "C" fn asteria_mac_predict(
    data: *const c_char,
    prefix: *const c_char,
) -> *mut AsteriaEngineResult {
    use asteria_dict::EnglishLexicon;
    use std::sync::OnceLock;
    static INDEX: OnceLock<(PathBuf, Dictionary, EnglishLexicon)> = OnceLock::new();
    let run = || -> Option<AsteriaEngineResult> {
        // SAFETY: callers pass NUL-terminated UTF-8 for the duration of this call.
        let (path, prefix) = unsafe { (Path::new(opt_str(data)?), opt_str(prefix)?) };
        if prefix.is_empty() || prefix.chars().count() > 128 { return None; }
        if INDEX.get().is_none() {
            let dict = Dictionary::open(&path.join("asteria_system.dict")).ok()?;
            let english = std::fs::read_to_string(path.join("KotoriEnglish.tsv")).unwrap_or_default();
            let _ = INDEX.set((path.to_owned(), dict, EnglishLexicon::parse_tsv(&english)));
        }
        let (loaded, dict, eng) = INDEX.get()?;
        if loaded != path { return None; }
        let mut choices = Vec::new();
        let mut push = |reading: &str, surface: &str| {
            choices.push(ResultChoice {
                source: 1,
                reading: cstring(reading),
                surface: cstring(surface),
                segments: Vec::new(),
            });
        };
        for word in eng.english_for_katakana(prefix).iter().take(3) {
            push(prefix, word);
        }
        for item in mac_prediction::predict_candidates(dict, "", prefix, None, None, 24) {
            if item.reading.len() > prefix.len() && item.reading.starts_with(prefix) {
                push(&item.reading, &item.surface);
            }
        }
        Some(AsteriaEngineResult { ai: 1, choices })
    };
    catch_unwind(AssertUnwindSafe(run)).ok().flatten()
        .map_or(std::ptr::null_mut(), |result| Box::into_raw(Box::new(result)))
}
