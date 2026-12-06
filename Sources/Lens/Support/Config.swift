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
    var grammarBadge: Bool { settings["grammar_badge"]?.bool ?? false }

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
# Run `Lens items` to see active actions. Same id here overrides a built-in; `enabled = false` hides it.

hotkey = "hyper+space"     # modifiers: hyper cmd ctrl opt shift; keys: a-z 0-9 space return f1-f12 / , . ; ' [ ] - =
ocr = true                 # read text under the mouse with OCR when Accessibility finds none (Screen Recording)
# grammar_badge = true     # badge + underlines on the email you are typing; click = fix now (off by default)
# jira_url = "https://yourco.atlassian.net"   # actions see it as $LENS_JIRA_URL

# Your own writing prompt (expands to mdgen polish + preview; mine_only and Outlook HTML are added for email apps):
# [[action]]
# id = "status-update"
# title = "Turn into a status update"
# apps = ["com.microsoft.Outlook", "com.apple.mail"]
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
