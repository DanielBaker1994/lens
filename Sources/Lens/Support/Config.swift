import Foundation
import LensCore

/// An optional TOML file (`$LENS_CONFIG`, else ~/external/lens/settings.toml): settings + `[[action]]` tables over the built-in defaults.
/// Lens never creates or opens it; with no file the built-in defaults apply. Its folder also holds ssh.ini, dictionary.txt, grammar-prompt.md.
/// Usage: `let c = Config.load(); c.hotkey; c.actions`
struct Config: Sendable {
    /// $LENS_CONFIG overrides the path (tests).
    static let url = ProcessInfo.processInfo.environment["LENS_CONFIG"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("external/lens/settings.toml")
    /// before 2026-12-05 the settings were ~/external/lens.toml: moved once into the folder
    static let oldURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("external/lens.toml")

    var actions: [Action]
    var settings: [String: TOMLValue]
    var errors: [String]
    /// the `[hotkeys]` table
    var hotkeyTable: [String: TOMLValue] = [:]
    /// the `[screenshot]` / `[pane-shot]` tables (lens-shot's settings)
    var shotSections: [String: [String: TOMLValue]] = [:]
    /// the `[recent]` table (Recent pill: `ignore`, `include`, `days`, `limit`)
    var recentTable: [String: TOMLValue] = [:]
    /// the `[theme]` table (panel colours)
    var themeTable: [String: TOMLValue] = [:]
    var theme: LensTheme { LensTheme.parse(themeTable) }
    var recent: RecentSettings { RecentSettings.parse(recentTable) }

    /// Every global key: palette (Hyper+S, opens on the tab you last ran something from), screenshot (Hyper+X),
    /// and recent / tools (off until set; an old `shots = …` or top-level `hotkey = …` line is ignored).
    var hotkeys: HotkeyPlan { HotkeyPlan.resolve(top: settings, table: hotkeyTable) }
    /// the key that opens Lens (Hyper+S; the orb's and the menu's), or "" when off
    var hotkey: String { hotkeys.spec(.palette) ?? "" }
    /// An old `hotkey = …` / `[hotkeys] here = …` line: ignored now, `Lens doctor` says to delete it.
    var hasRetiredHotkeyLine: Bool { settings["hotkey"] != nil || hotkeyTable["here"] != nil }
    /// Proactive live checking + status indicator in email/Webex compose fields (on by default unless the file sets `grammar_badge = false`).
    var grammarBadge: Bool { settings["grammar_badge"]?.bool ?? true }
    /// Use Apple's on-device Foundation Models for fast offline grammar fixes when available (on by default unless the file sets `apple_ai = false`).
    var appleAI: Bool { settings["apple_ai"]?.bool ?? true }

    /// Every top-level string setting as LENS_<KEY> for action commands.
    var environment: [String: String] {
        var env: [String: String] = [:]
        for (k, v) in settings { if let s = v.string { env["LENS_" + k.uppercased()] = s } }
        return env
    }

    static func load() -> Config {
        let fm = FileManager.default
        if fm.fileExists(atPath: oldURL.path), !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? fm.moveItem(at: oldURL, to: url)) != nil { Log.info("config", "moved \(oldURL.path) → \(url.path)") }
        }
        let text = try? String(contentsOf: url, encoding: .utf8)
        let l = ActionConfig.load(user: text)
        for e in l.errors { Log.error("config", e) }
        ThemeStore.current = LensTheme.parse(l.theme)
        return Config(actions: l.actions, settings: l.settings, errors: l.errors, hotkeyTable: l.hotkeys, shotSections: l.shot, recentTable: l.recent, themeTable: l.theme)
    }
}
