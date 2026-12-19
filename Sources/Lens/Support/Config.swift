import Foundation
import LensCore

/// ~/external/lens/settings.toml: settings (top-level keys) + your own `[[action]]` tables, over the built-in defaults.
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

    /// Every global key: palette (Hyper+S, opens on the tab you last ran something from), screenshot (Hyper+X), here (Hyper+Space, opens there too),
    /// and recent / tools (off until set; an old `shots = …` line is ignored). The old top-level `hotkey = …` means `here`.
    var hotkeys: HotkeyPlan { HotkeyPlan.resolve(top: settings, table: hotkeyTable) }
    /// the key that opens Lens on Tools (the orb's), or "" when off
    var hotkey: String { hotkeys.spec(.here) ?? "" }
    /// Proactive live checking + status indicator in email/Webex compose fields (on by default; toggleable from menu bar).
    var grammarBadge: Bool {
        if let v = UserDefaults.standard.object(forKey: "pref.liveChecking") as? Bool { return v }
        return settings["grammar_badge"]?.bool ?? true
    }
    /// Use Apple's on-device Foundation Models for fast offline grammar fixes when available (on by default; toggleable from menu bar).
    var appleAI: Bool {
        if let v = UserDefaults.standard.object(forKey: "pref.appleAI") as? Bool { return v }
        return settings["apple_ai"]?.bool ?? true
    }

    static func setLiveChecking(_ on: Bool) { UserDefaults.standard.set(on, forKey: "pref.liveChecking") }
    static func setAppleAI(_ on: Bool) { UserDefaults.standard.set(on, forKey: "pref.appleAI") }

    /// Every top-level string setting as LENS_<KEY> for action commands (jira_url → $LENS_JIRA_URL).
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

    /// Creates ~/external/lens/settings.toml with commented examples when it does not exist yet.
    static func ensureFile() {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? template.write(to: url, atomically: true, encoding: .utf8)
    }

    static let template = #"""
# ~/external/lens/settings.toml: Lens settings for this Mac (never in a repo). Read at launch and on "Reload".
# Run `Lens items` to see active actions. Same id here overrides a built-in; `enabled = false` hides it.

# apple_ai = true          # use Apple's on-device Foundation Models for fast offline grammar fixes when available
# grammar_badge = true     # live spelling/grammar indicator in email/Webex compose fields (on by default)
# jira_url = "https://yourco.atlassian.net"   # actions see it as $LENS_JIRA_URL

# Global keys (modifiers: hyper cmd ctrl opt shift; keys: a-z 0-9 space return f1-f12 / , . ; ' [ ] - =). "" = off.
# An old top-level `hotkey = "…"` still works and means `here`.
[hotkeys]
palette = "hyper+s"        # opens the palette on the tab you last ran something from (Tools at first); pressed again while open: the next tab (Tools → Recent Files → Recent Screenshots)
screenshot = "hyper+x"     # the screenshot overlay (lens-shot, Lens's own helper)
here = "hyper+space"       # opens the palette on that same tab (on Tools the app in front's rows sit under its six)
keys = "hyper+/"           # every Lens key on one sheet (⌘/ in a panel shows that step's keys)
chrome = "hyper+y"         # opens Chrome Tabs & Bookmarks on All (Tab narrows to Open Tabs / Bookmarks)
# recent = "hyper+r"       # open straight on Recent / Tools (off by default)
# tools = ""
# (keep top-level settings above [hotkeys]: a key below it belongs to the table)

# Screenshot overlay (Hyper+X) and Pane Shot: Bansho's [screenshot] / [pane-shot] keys, only what you change (Lens passes them to
# lens-shot on start and on Reload; the defaults are built in). Keep these tables last, before your [[action]]s.
# [screenshot]
# history = 30
# history-dir = "~/Library/Application Support/Lens/screenshots"
# text-accuracy = "auto"     # fast | accurate | auto
# [pane-shot]
# lines = 200

# Your own writing prompt (expands to mdgen polish + preview; mine_only and Outlook HTML are added for email apps):
# [[action]]
# id = "status-update"
# title = "Turn into a status update"
# apps = ["com.microsoft.Outlook"]
# prompt = "turn this into a status update"

# Your own shell action (same fields as the built-ins):
# [[action]]
# id = "my-action"
# title = "What it does"
# apps = ["Cisco-Systems.Spark"]   # the app it belongs to (bundle id)
# input = "selection-or-field"     # selection | field | selection-or-field | under-mouse | files | none
# run = "some-command {file}"      # placeholders: {file} {text} {entity} {target} {url} {pick} {input}
# output = "replace"               # replace | show | clipboard | none
"""#
}
