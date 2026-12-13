//! Port of `PaneShot.swift` — the pane-shot CLI grammar, the `[pane-shot]`
//! config and the `rex` wrapper.
//!
//! The Swift type delegates arg/config parsing and the JSON envelope to
//! `pylib/paneshot.py`; this is the pure-Rust mirror of that python reference
//! (the accepted port of the Swift suite), so the logic is testable without
//! the helper. Process spawning goes through `run_process`.

use std::collections::HashMap;

use crate::app::process_run::run_process;

pub const MAX_LINES: i64 = 1000;
pub const USAGE: &str = "pane-shot [--pane ID] [--lines N|all] [--file PATH|-] [--no-save] [--no-copy]";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Problem {
    pub message: String,
}

impl Problem {
    pub fn new(message: impl Into<String>) -> Self {
        Problem {
            message: message.into(),
        }
    }
}

impl std::fmt::Display for Problem {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for Problem {}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PaneShotArgs {
    pub pane: Option<String>,
    pub lines: Option<i64>,
    pub all: bool,
    pub file: Option<String>,
    pub save: Option<bool>,
    pub copy: Option<bool>,
}

impl PaneShotArgs {
    pub fn parse(words: &[String]) -> Result<PaneShotArgs, Problem> {
        let mut a = PaneShotArgs::default();
        let mut i = 0usize;
        while i < words.len() {
            let w = words[i].as_str();
            match w {
                "--pane" | "-p" => a.pane = Some(value(words, &mut i, w)?),
                "--lines" | "-n" => {
                    let v = value(words, &mut i, w)?;
                    if v == "all" {
                        a.all = true;
                    } else {
                        let n: i64 = v.trim().parse().unwrap_or(-1);
                        if n < 0 {
                            return Err(Problem::new(format!(
                                "--lines takes a number or \"all\", not {v}"
                            )));
                        }
                        a.lines = Some(n);
                    }
                }
                "--file" | "-f" => a.file = Some(value(words, &mut i, w)?),
                "--save" => a.save = Some(true),
                "--no-save" => a.save = Some(false),
                "--copy" => a.copy = Some(true),
                "--no-copy" => a.copy = Some(false),
                "-h" | "--help" => {
                    return Err(Problem::new(format!("usage: bansho {USAGE}")))
                }
                _ => {
                    return Err(Problem::new(format!(
                        "unknown argument {w}\nusage: bansho {USAGE}"
                    )))
                }
            }
            i += 1;
        }
        Ok(a)
    }
}

fn value(words: &[String], i: &mut usize, flag: &str) -> Result<String, Problem> {
    *i += 1;
    if *i >= words.len() || words[*i].is_empty() {
        return Err(Problem::new(format!("{flag} needs a value")));
    }
    Ok(words[*i].clone())
}

#[derive(Debug, Clone, PartialEq)]
pub struct PaneShotConfig {
    pub lines: i64,
    pub save: bool,
    pub copy: bool,
    pub preview: bool,
    pub rex_bin: String,
    pub ghostty_bin: String,
    pub font: String,
    pub font_size: f64,
    pub background: String,
    pub padding: f64,
    pub save_path: String,
    pub filename_pattern: String,
    pub toast: String,
}

impl Default for PaneShotConfig {
    fn default() -> Self {
        PaneShotConfig {
            lines: 200,
            save: true,
            copy: true,
            preview: true,
            rex_bin: String::new(),
            ghostty_bin: "/Applications/Ghostty.app/Contents/MacOS/ghostty".to_string(),
            font: String::new(),
            font_size: 0.0,
            background: String::new(),
            padding: 16.0,
            save_path: String::new(),
            filename_pattern: "%F_%H-%M-%S pane".to_string(),
            toast: "Screenshot of {pane} copied ({n} lines)".to_string(),
        }
    }
}

impl PaneShotConfig {
    pub fn from_entries(entries: &HashMap<String, String>) -> PaneShotConfig {
        let d = PaneShotConfig::default();
        let s = |k: &str, dflt: &str| -> String {
            match entries.get(k) {
                Some(v) if !v.trim().is_empty() => v.trim().to_string(),
                _ => dflt.to_string(),
            }
        };
        let n = |k: &str, dflt: f64, lo: f64, hi: f64| -> f64 {
            let v = entries
                .get(k)
                .and_then(|s| s.trim().parse::<f64>().ok())
                .unwrap_or(dflt);
            v.max(lo).min(hi)
        };
        PaneShotConfig {
            lines: n("lines", d.lines as f64, 0.0, MAX_LINES as f64) as i64,
            save: tri(entries.get("save").map(String::as_str)).unwrap_or(d.save),
            copy: tri(entries.get("copy").map(String::as_str)).unwrap_or(d.copy),
            preview: tri(entries.get("preview").map(String::as_str)).unwrap_or(d.preview),
            rex_bin: s("rex-bin", &d.rex_bin),
            ghostty_bin: s("ghostty-bin", &d.ghostty_bin),
            font: s("font", &d.font),
            font_size: n("font-size", d.font_size, 0.0, 72.0),
            background: s("background", &d.background),
            padding: n("padding", d.padding, 0.0, 200.0),
            save_path: s("save-path", &d.save_path),
            filename_pattern: s("filename-pattern", &d.filename_pattern),
            toast: match entries.get("toast") {
                Some(t) => t.clone(),
                None => d.toast,
            },
        }
    }
}

fn tri(s: Option<&str>) -> Option<bool> {
    match s.map(str::to_lowercase).as_deref() {
        Some("true") | Some("yes") | Some("1") | Some("on") => Some(true),
        Some("false") | Some("no") | Some("0") | Some("off") => Some(false),
        _ => None,
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Failure {
    pub message: String,
}

impl Failure {
    pub fn new(message: impl Into<String>) -> Self {
        Failure {
            message: message.into(),
        }
    }
}

impl std::fmt::Display for Failure {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for Failure {}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Pane {
    pub id: String,
    pub title: String,
    pub viewport_rows: i64,
}

/// The `rex` CLI (Rex's terminal multiplexer): sessions hold windows (tabs) that hold blocks (panes).
pub struct Rex;

/// Where `rex` lives when it is not on PATH: the owner's Mac (the server the app installed), then the app's helper.
pub const REX_FALLBACKS: [&str; 2] = [
    "~/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
    "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex",
];

impl Rex {
    /// The `rex` to run: `[pane-shot] rex-bin` when set, else PATH, else `REX_FALLBACKS`.
    pub fn find(cfg: &PaneShotConfig) -> Option<String> {
        if !cfg.rex_bin.is_empty() {
            let p = expand_tilde(&cfg.rex_bin);
            return is_executable_file(&p).then_some(p);
        }
        Self::find_in(&std::env::var("PATH").unwrap_or_default())
    }

    pub fn find_in(path_env: &str) -> Option<String> {
        for dir in path_env.split(':').filter(|d| !d.is_empty()) {
            let c = format!("{dir}/rex");
            if is_executable_file(&c) {
                return Some(c);
            }
        }
        REX_FALLBACKS
            .iter()
            .map(|p| expand_tilde(p))
            .find(|p| is_executable_file(p))
    }

    /// Whether a runnable rex exists: the palette shows Pane Shot only then (someone without Rex gets no dead row).
    pub fn available(cfg: &PaneShotConfig) -> bool {
        Self::find(cfg).is_some()
    }

    pub const MAX_LINES: i64 = MAX_LINES;

    fn json(text: &str) -> Option<serde_json::Value> {
        serde_json::from_str(text).ok()
    }

    /// `rex ls --json` → (session id, label).
    pub fn sessions_from_json(text: &str) -> Vec<(String, String)> {
        let d = Self::json(text).unwrap_or(serde_json::Value::Null);
        d.get("sessions")
            .and_then(|s| s.as_array())
            .map(|a| {
                a.iter()
                    .filter_map(|s| {
                        let id = s.get("session_id")?.as_str()?.to_string();
                        let label = s.get("label").and_then(|l| l.as_str()).unwrap_or("").to_string();
                        Some((id, label))
                    })
                    .collect()
            })
            .unwrap_or_default()
    }

    /// `rex session inspect --json` → the focused block of the active window.
    pub fn focused_block_from_json(text: &str) -> Result<String, Failure> {
        let d = Self::json(text).ok_or_else(|| Failure::new("rex answered no JSON"))?;
        let active = d.get("active_window_id").and_then(|v| v.as_str());
        let block = d
            .get("windows")
            .and_then(|w| w.as_array())
            .and_then(|ws| ws.iter().find(|w| w.get("window_id").and_then(|v| v.as_str()) == active))
            .and_then(|w| w.get("focused_block_id"))
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty());
        block
            .map(str::to_string)
            .ok_or_else(|| Failure::new("rex answered without a focused block"))
    }

    /// `rex block inspect --json` → the block's label (a title when the program set none).
    pub fn label_from_json(text: &str) -> Option<String> {
        Self::json(text)?
            .get("block")?
            .get("label")?
            .as_str()
            .filter(|s| !s.is_empty())
            .map(str::to_string)
    }

    /// `rex block call size` → rows.
    pub fn rows_from_json(text: &str) -> i64 {
        Self::json(text)
            .and_then(|d| d.get("rows").and_then(|r| r.as_i64()))
            .unwrap_or(0)
    }

    /// `rex block call title` → the title the program set ("" when none).
    pub fn title_from_json(text: &str) -> String {
        Self::json(text)
            .and_then(|d| d.get("title").and_then(|t| t.as_str()).map(str::to_string))
            .unwrap_or_default()
    }

    pub fn lines(viewport: i64, history: i64, all: bool) -> i64 {
        if all {
            MAX_LINES
        } else {
            MAX_LINES.min(viewport.saturating_add(history).max(1))
        }
    }

    /// The last `n` lines of a capture (`rex` prints the whole scrollback).
    pub fn tail(text: &str, n: i64) -> String {
        let lines: Vec<&str> = text.lines().collect();
        let n = n.max(1) as usize;
        let start = lines.len().saturating_sub(n);
        lines[start..].join("\n")
    }

    /// The environment for `rex`: `REX_BLOCK` dropped (this process is not that block; the block is named with `-b`).
    pub fn environment(env: &HashMap<String, String>) -> HashMap<String, String> {
        const DROP: [&str; 1] = ["REX_BLOCK"];
        env.iter()
            .filter(|(k, _)| !DROP.contains(&k.as_str()))
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect()
    }

    /// rex's own error text without its `Error: ` prefix and the usage hint after it.
    pub fn message(stderr: &str) -> String {
        let first = stderr.trim().lines().next().unwrap_or("").trim();
        first.strip_prefix("Error: ").unwrap_or(first).to_string()
    }

    pub fn run(bin: &str, args: &[String]) -> Result<String, Failure> {
        let exe = expand_tilde(bin);
        if !is_executable_file(&exe) {
            return Err(Failure::new(format!(
                "rex not found at {bin} ([pane-shot] rex-bin)"
            )));
        }
        let env = Self::environment(&current_environment());
        let pairs: Vec<(String, String)> = env.into_iter().collect();
        let r = match run_process(&exe, args, None, Some(&pairs), false) {
            Ok(r) => r,
            Err(_) => return Err(Failure::new(format!("could not run {bin}"))),
        };
        if r.code != 0 {
            let msg = Self::message(&r.err);
            return Err(Failure::new(if msg.is_empty() {
                format!("rex exited {}", r.code)
            } else {
                msg
            }));
        }
        Ok(r.out)
    }

    fn args(words: &[&str]) -> Vec<String> {
        words.iter().map(|w| w.to_string()).collect()
    }

    /// The block to capture: `id` when given, else `$REX_BLOCK` (Lens run from a Rex block), else the focused block of
    /// the only session; with several sessions it asks for `--pane` (Lens passes the block that was in front).
    pub fn pane(bin: &str, id: Option<&str>) -> Result<Pane, Failure> {
        let id = match id {
            Some(id) => id.to_string(),
            None => match std::env::var("REX_BLOCK").ok().filter(|b| !b.is_empty()) {
                Some(b) => b,
                None => {
                    let sessions = Self::sessions_from_json(&Self::run(bin, &Self::args(&["ls", "--json"]))?);
                    match sessions.as_slice() {
                        [] => return Err(Failure::new("no Rex session is open")),
                        [(sid, _)] => {
                            let out = Self::run(bin, &Self::args(&["session", "inspect", sid, "--json"]))?;
                            Self::focused_block_from_json(&out)?
                        }
                        many => {
                            let names: Vec<&str> = many.iter().map(|(_, l)| l.as_str()).collect();
                            return Err(Failure::new(several_sessions_message(&names)));
                        }
                    }
                }
            },
        };
        let info = Self::run(bin, &Self::args(&["block", "inspect", &id, "--json"]))?;
        let size = Self::run(bin, &Self::args(&["block", "call", "-b", &id, "size"])).unwrap_or_default();
        let title = Self::run(bin, &Self::args(&["block", "call", "-b", &id, "title"]))
            .map(|t| Self::title_from_json(&t))
            .unwrap_or_default();
        let title = if !title.is_empty() {
            title
        } else {
            Self::label_from_json(&info).unwrap_or_else(|| id.clone())
        };
        Ok(Pane {
            id,
            title,
            viewport_rows: Self::rows_from_json(&size),
        })
    }

    /// The block's screen and scrollback as ANSI (`--format=vt`), its last `lines` lines.
    pub fn read(bin: &str, id: &str, lines: i64) -> Result<String, Failure> {
        let out = Self::run(bin, &Self::args(&["capture", "-b", id, "--format=vt", "--trim"]))?;
        Ok(Self::tail(&out, lines))
    }
}

/// The toast / CLI text when no pane is named and Rex has several sessions (nothing says which one the user means).
pub fn several_sessions_message(names: &[&str]) -> String {
    format!(
        "Several Rex sessions ({}): open Lens (Hyper+S) with the Rex window in front, then Pane Shot. CLI: --pane BLOCK",
        names.join(", ")
    )
}

fn current_environment() -> HashMap<String, String> {
    std::env::vars_os()
        .filter_map(|(k, v)| Some((k.into_string().ok()?, v.into_string().ok()?)))
        .collect()
}

pub use crate::app::pathfmt::expand_tilde;

pub fn is_executable_file(path: &str) -> bool {
    use std::os::unix::fs::PermissionsExt;
    std::fs::metadata(path).is_ok_and(|m| m.is_file() && (m.permissions().mode() & 0o111) != 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(words: &[&str]) -> Option<PaneShotArgs> {
        let owned: Vec<String> = words.iter().map(|s| s.to_string()).collect();
        PaneShotArgs::parse(&owned).ok()
    }

    fn split(s: &str) -> Vec<String> {
        if s.is_empty() {
            Vec::new()
        } else {
            s.split(' ').map(str::to_string).collect()
        }
    }

    fn p(s: &str) -> Option<PaneShotArgs> {
        PaneShotArgs::parse(&split(s)).ok()
    }

    fn entries(pairs: &[(&str, &str)]) -> HashMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    #[test]
    fn several_sessions_says_what_to_do() {
        let m = several_sessions_message(&["Onboarding", "silent-narrows"]);
        assert!(m.contains("Onboarding, silent-narrows") && m.contains("Hyper+S") && m.contains("--pane BLOCK"));
    }

    #[test]
    fn args_no_args() {
        assert_eq!(p(""), Some(PaneShotArgs::default()), "no args");
    }

    #[test]
    fn args_pane_and_lines() {
        assert_eq!(parse(&["--pane", "wB:p1", "--lines", "50"]).unwrap().pane, Some("wB:p1".into()));
        assert_eq!(parse(&["--lines", "50"]).unwrap().lines, Some(50), "pane + lines");
        assert!(p("-n all").unwrap().all, "lines all");
    }

    #[test]
    fn args_file_and_switches() {
        let a = p("--file - --no-save --no-copy").unwrap();
        assert_eq!((a.file, a.save, a.copy), (Some("-".into()), Some(false), Some(false)), "file + switches");
    }

    #[test]
    fn args_bad_refused() {
        for s in ["--lines x", "--lines", "--bogus", "--lines -3"] {
            assert_eq!(p(s), None, "{s}");
        }
    }

    #[test]
    fn config_defaults() {
        let d = PaneShotConfig::from_entries(&HashMap::new());
        assert_eq!(d.lines, 200);
        assert!(d.save && d.copy);
        assert_eq!(d.font, "");
        assert_eq!(d.font_size, 0.0);
    }

    #[test]
    fn config_values_and_clamps() {
        let c = PaneShotConfig::from_entries(&entries(&[
            ("lines", "5000"),
            ("save", "false"),
            ("font-size", "14"),
            ("padding", "-3"),
            ("rex-bin", "/x/rex"),
        ]));
        assert_eq!(c.lines, MAX_LINES, "lines clamped to the cap");
        assert!(!c.save);
        assert_eq!(c.font_size, 14.0);
        assert_eq!(c.padding, 0.0);
        assert_eq!(c.rex_bin, "/x/rex", "values");
    }

    const LS: &str = include_str!("../../../../Tests/LensCoreTests/fixtures/rex-ls.json");
    const INSPECT: &str = include_str!("../../../../Tests/LensCoreTests/fixtures/rex-session-inspect.json");

    #[test]
    fn rex_sessions_parsed() {
        assert_eq!(
            Rex::sessions_from_json(LS),
            vec![
                ("session:01a26a9e-fa41-7b9c-8cbe-cf6b8ffee4c0".to_string(), "probe1".to_string()),
                ("session:01a26a9f-28f1-7c29-9301-cb0753d48536".to_string(), "Onboarding".to_string()),
            ]
        );
        assert!(Rex::sessions_from_json("not json").is_empty());
    }

    #[test]
    fn rex_focused_block_of_the_active_window() {
        assert_eq!(
            Rex::focused_block_from_json(INSPECT).unwrap(),
            "block:01a26aa0-70e7-7c9a-938e-c43d5a5661aa"
        );
        assert!(Rex::focused_block_from_json("not json").is_err());
        assert!(Rex::focused_block_from_json("{\"windows\":[]}").is_err());
    }

    #[test]
    fn rex_size_title_and_label() {
        assert_eq!(Rex::rows_from_json("{\"columns\":80,\"rows\":24,\"owner\":null}"), 24);
        assert_eq!(Rex::rows_from_json("nope"), 0);
        assert_eq!(Rex::title_from_json("{\"title\":\"build things\"}"), "build things");
        assert_eq!(Rex::title_from_json("{\"title\":\"\"}"), "");
        assert_eq!(Rex::label_from_json("{\"block\":{\"label\":\"shell\"}}").as_deref(), Some("shell"));
    }

    #[test]
    fn rex_lines() {
        assert_eq!(Rex::lines(60, 200, false), 260, "screen + history");
        assert_eq!(Rex::lines(60, 5000, false), MAX_LINES, "capped");
        assert_eq!(Rex::lines(60, 0, true), MAX_LINES, "all");
    }

    #[test]
    fn rex_tail_keeps_the_last_lines() {
        assert_eq!(Rex::tail("a\nb\nc\nd", 2), "c\nd");
        assert_eq!(Rex::tail("a\nb", 10), "a\nb");
    }

    #[test]
    fn rex_environment_drops_the_block() {
        let env = entries(&[("REX_BLOCK", "a"), ("REX_SERVER", "/s"), ("HOME", "/h")]);
        assert_eq!(
            Rex::environment(&env),
            entries(&[("REX_SERVER", "/s"), ("HOME", "/h")]),
            "block dropped, server kept"
        );
    }

    #[test]
    fn rex_message_strips_the_error_prefix() {
        assert_eq!(Rex::message("Error: block target \"x\" not found\n\nUsage:\n  rex"), "block target \"x\" not found");
    }

    #[cfg(unix)]
    #[test]
    fn rex_stderr_error_surfaces() {
        use std::os::unix::fs::PermissionsExt;
        let path = std::env::temp_dir().join(format!("fake-rex-{}", std::process::id()));
        let script = "#!/bin/sh\necho 'Error: block target \"x\" not found' >&2\nexit 1\n";
        std::fs::write(&path, script).unwrap();
        let mut perms = std::fs::metadata(&path).unwrap().permissions();
        perms.set_mode(0o755);
        std::fs::set_permissions(&path, perms).unwrap();
        let res = Rex::pane(path.to_str().unwrap(), Some("x"));
        let _ = std::fs::remove_file(&path);
        let f = res.expect_err("expected failure");
        assert_eq!(f.message, "block target \"x\" not found", "rex's stderr error surfaces");
    }

    #[test]
    fn rex_missing_binary_names_config_key() {
        let res = Rex::run("/no/such/rex", &["ls".to_string()]);
        let f = res.expect_err("expected failure");
        assert!(f.message.contains("rex-bin"), "{}", f.message);
    }
}
