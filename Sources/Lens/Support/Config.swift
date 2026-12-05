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

    var hotkey: String { settings["hotkey"]?.string ?? "hyper+space" }
    /// OCR around the mouse when Accessibility finds nothing there (needs Screen Recording).
    var ocr: Bool { settings["ocr"]?.bool ?? true }
    var grammarBadge: Bool { settings["grammar_badge"]?.bool ?? true }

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
        return Config(actions: l.actions, settings: l.settings, errors: l.errors)
    }

    /// Creates ~/external/lens/settings.toml with commented examples when it does not exist yet.
    static func ensureFile() {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? template.write(to: url, atomically: true, encoding: .utf8)
    }

    static let template = #"""
# ~/external/lens/settings.toml: Lens settings for this Mac (never in a repo). Read at launch and on "Reload".
# Built-in actions: Lens repo Sources/LensCore/DefaultActions.swift. Same id here replaces one;
# `enabled = false` hides it.

hotkey = "hyper+space"     # modifiers: hyper cmd ctrl opt shift; keys: a-z 0-9 space return f1-f12 / , . ; ' [ ] - =
ocr = true                 # read text under the mouse with OCR when Accessibility finds none (Screen Recording)
grammar_badge = true       # Grammarly-style badge + underlines on the field you type in (mail, chat, browser)
# jira_url = "https://yourco.atlassian.net"   # actions see it as $LENS_JIRA_URL

# [[action]]
# id = "worktree"
# title = "Worktree for {entity}"
# entity = "jira"                  # path | url | jira | email: one row per match in the selection / under the mouse
# run = "~/.dotfiles/bash/worktree.sh {entity}"
# output = "show"                  # replace | clipboard | show | none
#
# [[action]]
# id = "shout"
# title = "UPPERCASE selection"
# apps = []                        # bundle ids (empty = any app)
# url = ""                         # regex on the browser URL (optional)
# input = "selection"              # selection | field | selection-or-field | clipboard | under-mouse | none
# run = "tr a-z A-Z < {file}"      # placeholders: {file} {text} {entity} {target} {url} {app}
# output = "replace"
"""#
}
