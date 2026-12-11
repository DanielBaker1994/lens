//! Line helpers for the config text (pure; no helper process).

/// The config's lines; a leading UTF-8 BOM is dropped (an editor that saves
/// one used to hide the first `[app]` header, losing the whole section).
pub fn config_lines(text: &str) -> Vec<String> {
    text.strip_prefix('\u{feff}').unwrap_or(text).split('\n').map(str::to_string).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lines_drop_the_bom() {
        assert_eq!(config_lines("\u{feff}[a]\nk = 1"), vec!["[a]", "k = 1"]);
    }
}
