//! Lens ↔ Harper bridge: a C ABI over `harper-core` that returns lints as JSON with UTF-16 ranges.
//! Usage (C): `lens_harper_warm(); char *j = lens_harper_lint(text); …; lens_harper_free(j);`

use std::ffi::{c_char, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::{Arc, Mutex, OnceLock};

use harper_core::linting::{LintGroup, LintKind, Linter, Suggestion};
use harper_core::spell::FstDictionary;
use harper_core::{Dialect, Document};
use serde::Serialize;

const MAX_SUGGESTIONS: usize = 3;

static DICT: OnceLock<Arc<FstDictionary>> = OnceLock::new();
/// Building the curated lint group costs ~100 ms: build it once (warm) and share it ("concurrent" makes it Send).
static LINTER: OnceLock<Mutex<LintGroup>> = OnceLock::new();

fn dict() -> &'static Arc<FstDictionary> {
    DICT.get_or_init(FstDictionary::curated)
}

/// Runs `f` with the shared curated lint group, building it on first use.
fn with_linter<R>(f: impl FnOnce(&mut LintGroup) -> R) -> R {
    let lock = LINTER.get_or_init(|| Mutex::new(LintGroup::new_curated(Arc::clone(dict()), Dialect::American)));
    let mut group = lock.lock().unwrap_or_else(|e| e.into_inner());
    f(&mut group)
}

#[derive(Serialize)]
struct Issue {
    loc: usize,
    len: usize,
    orig: String,
    kind: String,
    title: String,
    detail: String,
    suggestions: Vec<String>,
}

fn title(kind: &LintKind) -> &'static str {
    match kind {
        LintKind::Spelling => "Spelling",
        LintKind::Typo => "Typo",
        LintKind::Agreement => "Agreement",
        LintKind::BoundaryError => "Word boundary",
        LintKind::Capitalization => "Capitalization",
        LintKind::Eggcorn | LintKind::Malapropism | LintKind::WordChoice => "Word choice",
        LintKind::Punctuation => "Punctuation",
        LintKind::Repetition => "Repeated word",
        LintKind::Redundancy => "Concise phrasing",
        LintKind::Style | LintKind::Readability | LintKind::Enhancement => "Clarity",
        LintKind::Regionalism => "Regional spelling",
        LintKind::Formatting => "Formatting",
        LintKind::Usage | LintKind::Nonstandard => "Usage",
        _ => "Grammar",
    }
}

fn lint_json(text: &str) -> String {
    let chars: Vec<char> = text.chars().collect();
    // char index → UTF-16 offset (one extra entry for the end of text)
    let mut char_to_utf16 = Vec::with_capacity(chars.len() + 1);
    let mut acc = 0usize;
    for ch in &chars {
        char_to_utf16.push(acc);
        acc += ch.len_utf16();
    }
    char_to_utf16.push(acc);

    let doc = Document::new_plain_english(text, dict().as_ref());
    let lints = with_linter(|group| group.lint(&doc));

    let mut out: Vec<Issue> = Vec::with_capacity(lints.len());
    for lint in lints {
        let (start, end) = (lint.span.start, lint.span.end);
        if start >= end || end > chars.len() {
            continue;
        }
        let orig_chars = &chars[start..end];
        let orig: String = orig_chars.iter().collect();
        let mut suggestions: Vec<String> = Vec::new();
        for s in &lint.suggestions {
            let rep: String = match s {
                Suggestion::ReplaceWith(cs) => cs.iter().collect(),
                Suggestion::Remove => String::new(),
                Suggestion::InsertAfter(cs) => orig_chars.iter().chain(cs.iter()).collect(),
            };
            if rep != orig && !suggestions.contains(&rep) {
                suggestions.push(rep);
            }
            if suggestions.len() == MAX_SUGGESTIONS {
                break;
            }
        }
        let loc = char_to_utf16[start];
        out.push(Issue {
            loc,
            len: char_to_utf16[end] - loc,
            orig,
            kind: lint.lint_kind.to_string_key(),
            title: title(&lint.lint_kind).to_string(),
            detail: lint.message,
            suggestions,
        });
    }
    out.sort_by_key(|i| (i.loc, i.len));
    serde_json::to_string(&out).unwrap_or_else(|_| "[]".to_string())
}

/// Loads the curated dictionary + lint group and lints once so later calls are fast. Safe to call repeatedly.
#[no_mangle]
pub extern "C" fn lens_harper_warm() {
    let _ = catch_unwind(|| {
        let _ = lint_json("Warm up the checker.");
    });
}

/// Lints NUL-terminated UTF-8 `utf8_text`; returns a JSON array (free with `lens_harper_free`), or NULL on error.
#[no_mangle]
pub extern "C" fn lens_harper_lint(utf8_text: *const c_char) -> *mut c_char {
    if utf8_text.is_null() {
        return std::ptr::null_mut();
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        // SAFETY: caller passes a valid NUL-terminated string that outlives this call.
        let text = unsafe { CStr::from_ptr(utf8_text) }.to_str().ok()?;
        CString::new(lint_json(text)).ok()
    }));
    match result {
        Ok(Some(s)) => s.into_raw(),
        _ => std::ptr::null_mut(),
    }
}

/// Frees a string returned by `lens_harper_lint`. NULL is a no-op.
#[no_mangle]
pub extern "C" fn lens_harper_free(ptr: *mut c_char) {
    if ptr.is_null() {
        return;
    }
    let _ = catch_unwind(AssertUnwindSafe(|| {
        // SAFETY: ptr came from CString::into_raw in lens_harper_lint and is freed once.
        drop(unsafe { CString::from_raw(ptr) });
    }));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn utf16_offsets_survive_emoji() {
        let text = "Ship it 🚀👍🏽 👨‍👩‍👧 we recieved teh report.";
        let json = lint_json(text);
        let v: serde_json::Value = serde_json::from_str(&json).unwrap();
        let units: Vec<u16> = text.encode_utf16().collect();
        assert!(!v.as_array().unwrap().is_empty());
        for i in v.as_array().unwrap() {
            let (loc, len) = (i["loc"].as_u64().unwrap() as usize, i["len"].as_u64().unwrap() as usize);
            let slice = String::from_utf16(&units[loc..loc + len]).unwrap();
            assert_eq!(slice, i["orig"].as_str().unwrap());
        }
    }
}
