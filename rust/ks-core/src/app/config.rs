//! lens-shot's config: one TOML file (`--config FILE`, written by Lens from `settings.toml`
//! `[screenshot]` / `[pane-shot]`; Bansho's format), read by a plain line scan: no helper
//! process. The file is `$WS_COMMANDS_CONF` (set from `--config`).

use std::path::{Path, PathBuf};

use crate::ui::theme::Rgba;

/// The `[app]` keys the preview ring reads.
#[derive(Clone, Debug)]
pub struct AppSettings {
    pub preview_border: Rgba,
    pub preview_border_width: f64,
}

impl Default for AppSettings {
    fn default() -> Self {
        AppSettings { preview_border: Rgba::new(0.753, 0.753, 0.753, 1.0), preview_border_width: 2.0 }
    }
}

/// `hexColor(_:)` — see [`crate::ui::theme::HexColor::parse`].
pub fn hex_color(s: &str) -> Option<Rgba> {
    crate::ui::theme::HexColor::parse(s)
}

pub fn apply_app_config_from_disk(settings: &mut AppSettings) {
    let Some(text) = read_config_text() else { return };
    let app = crate::app::sections::parse_sections(&text).get("app").cloned().unwrap_or_default();
    let get = |k: &str| app.get(k).map(|v| v.trim().to_string());
    settings.preview_border =
        get("preview-border").and_then(|v| hex_color(&v)).unwrap_or_else(|| AppSettings::default().preview_border);
    settings.preview_border_width = get("preview-border-width")
        .and_then(|v| v.parse::<f64>().ok())
        .map(|n| n.clamp(0.0, 8.0))
        .unwrap_or(2.0);
}

pub fn home_dir() -> String {
    std::env::var("HOME").unwrap_or_default()
}

/// The config file: `$WS_COMMANDS_CONF` (lens-shot sets it from `--config`).
pub fn commands_conf_path() -> PathBuf {
    match std::env::var("WS_COMMANDS_CONF") {
        Ok(p) if !p.is_empty() => PathBuf::from(p),
        _ => PathBuf::from(home_dir()).join("Library/Application Support/Lens/lens-shot.toml"),
    }
}

pub fn read_config_text_at(path: &Path) -> Option<String> {
    // Drop a UTF-8 BOM so the first section header still parses.
    std::fs::read_to_string(path).ok().map(|t| match t.strip_prefix('\u{feff}') {
        Some(rest) => rest.to_string(),
        None => t,
    })
}

pub fn read_config_text() -> Option<String> {
    read_config_text_at(&commands_conf_path())
}

/// Kept for the callers that name the "pure" read (there is no other kind any more).
pub fn read_config_text_pure() -> Option<String> {
    read_config_text()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn missing_file_reads_as_none_and_defaults_hold() {
        assert!(read_config_text_at(Path::new("/nonexistent/lens-shot.toml")).is_none());
        assert_eq!(AppSettings::default().preview_border_width, 2.0);
    }

    #[test]
    fn bom_is_dropped() {
        let p = std::env::temp_dir().join(format!("lens-shot-cfg-{}.toml", std::process::id()));
        std::fs::write(&p, "\u{feff}[screenshot]\nenabled = true\n").unwrap();
        let t = read_config_text_at(&p).unwrap();
        assert!(t.starts_with("[screenshot]"));
        let _ = std::fs::remove_file(p);
    }
}
