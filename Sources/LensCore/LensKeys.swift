import Foundation

/// One line of the key sheet: `keys` does `does` in `scope`.
public struct KeyRow: Codable, Equatable, Sendable {
    public var scope: String
    public var keys: String
    public var does: String
    public init(scope: String, keys: String, does: String) { self.scope = scope; self.keys = keys; self.does = does }
}

/// Where a key sheet is asked for: the step of the palette (or the other Lens panel) in front.
public enum KeyScope: String, CaseIterable, Sendable {
    case global, palette, tools, recent, screenshots, here, mark, fileSet, form, grammarFast, createFile, tool, findWindow, textViewer, review, activity, toast, overlay

    public var title: String {
        switch self {
        case .global: "Everywhere on the Mac"
        case .palette: "Every palette step"
        case .tools: "Tools tab"
        case .recent: "Recent Files tab"
        case .screenshots: "Recent Screenshots tab"
        case .here: "Actions (from the Review Drawer)"
        case .mark: "File Sets"
        case .fileSet: "A set's files"
        case .form: "SSH & SCP panel"
        case .grammarFast: "Grammar fast"
        case .createFile: "Create File"
        case .tool: "Format Text"
        case .findWindow: FindWindow.title
        case .textViewer: "Text viewer (Open on a text file)"
        case .review: "Review Drawer"
        case .activity: "Activity"
        case .toast: "Change toast"
        case .overlay: "Screenshot overlay"
        }
    }

    /// The scopes a sheet for this step shows, most specific first (`palette` keys are always last).
    public var sheet: [KeyScope] {
        switch self {
        case .global, .palette: [.palette, .global]
        default: [self, .palette, .global]
        }
    }
}

/// The one table of Lens's keys: feeds the `⌘/` sheet (this step), the Hyper+/ sheet (everything), `Lens keys --json`
/// and the guard (`UIConsistencyGuardTests`). A key that exists in code but not here is a bug the guard names.
/// Usage: `LensKeys.rows(for: .recent).map(\.keys)` → ["Space", "Tab", …]
public enum LensKeys {
    private static func r(_ s: KeyScope, _ keys: String, _ does: String) -> KeyRow { KeyRow(scope: s.rawValue, keys: keys, does: does) }

    /// Global keys come from the user's `[hotkeys]` (a key turned off is not listed).
    public static func globalRows(plan: HotkeyPlan) -> [KeyRow] {
        let what: [HotkeySlot: String] = [
            .palette: "Open Lens on Tools (again: next tab)", .screenshot: "Screenshot (Hyper+X again stops a recording)",
            .recent: "Open Lens on Recent Files", .tools: "Open Lens on Tools", .keys: "Every Lens key (this sheet)",
            .chrome: "Chrome Tabs & Bookmarks (All; Tab narrows)",
        ]
        return plan.entries.compactMap { e in what[e.slot].map { r(.global, HotkeyFormat.display(e.spec), $0) } }
    }

    public static let table: [KeyRow] = [
        r(.palette, "↑ ↓  ⌃N ⌃P", "Move"), r(.palette, "Tab  ⇧Tab", "Next / previous tab, wrapping: Tools → Recent Files → Recent Screenshots → Tools (in forms and steps: next / previous box)"), r(.palette, "⌘↑ ⌘↓  Home End", "First / last row"),
        r(.palette, "⏎", "Run the row"), r(.palette, "⌘1–⌘9", "Run row 1–9 (also with a filter typed; Tools and the Recent lists)"), r(.palette, "1–9", "Run row 1–9 while the filter is empty"),
        r(.palette, "Esc", "Clear the filter, then back one step, then close"), r(.palette, "⌘W", "Close at once"),
        r(.palette, "⌘K", "Search the actions of the highlighted row or panel (Raycast style: type to filter, ↑↓ ⌃N ⌃P move, ⏎ runs, Esc closes); the ⚙ chip is the settings menu"), r(.palette, "⌘L", "Focus the filter"),
        r(.palette, "⌃Tab  ⌃⇧Tab  ← →", "Switch tab too (← → while the filter is empty)"), r(.palette, "⌘/", "The keys of this step"),
        r(.palette, "⌘C ⌘X ⌘V ⌘A ⌘Z ⇧⌘Z", "Edit keys, in every field"), r(.palette, "⌃W", "Delete the word before the cursor"),
        r(.tools, "⏎", "Run the row"),
        r(.tools, "1–9  ⌘1–⌘9", "Run row 1–9 at once: 1 Create File, 2 Grammar fast…, 3 Format Text, 4 File Sets, 5 Quit a Stuck App, 6 SSH & SCP, 7 Chrome Tabs & Bookmarks; 8, 9… are this app's rows under “IN <APP>” (in a terminal with Rex that includes Pane Shot; the filter finds both)"),
        r(.tools, "⌘Y", "Activity"), r(.tools, "⌃C  ⌘C", "Copy the full path of a path row (⌘C with an empty filter)"),
        r(.here, "⌘Y", "Activity"), r(.here, "⌃C  ⌘C", "Copy the full path of a path row (⌘C with an empty filter)"),
        r(.recent, "Space", "Mark the row (with a filter typed: press ↑ ↓ first to give the list the keyboard)"), r(.recent, "⌃A", "Mark every row shown (⌘A only selects the filter's text); more than 10 files to open, attach, paste or forget ask first: ⏎ again, Esc cancels"),
        r(.recent, "⌘F", "Search all files by name, any date (Spotlight, newest first, 200 at most; same filter, same rows)"),
        r(.recent, "⏎  ⌘O  double-click", "Open: one picture → the floating preview (Esc comes back to this list), 2+ pictures marked → the Screenshot Editor (stacked and numbered; never the Preview app), one text file → the text viewer (j k gg G / n N, Esc Esc closes), anything else → its default app. In mail and Webex: Attach (⌘O still opens); in a terminal: Paste path for non-picture files (pictures always open)"),
        r(.recent, "⌘K  right-click", "Actions: Open · Open With… (⌘K, then type an app: `textedit`) · Reveal in Finder · Copy · Pictures · Organize"), r(.recent, "⌘⇧R", "Reveal in Finder"), r(.recent, "⌘R", "Rename… in place: the name without its extension is selected; ⏎ renames, Esc cancels"),
        r(.recent, "⌘E  ⌘T", "On picture(s) (lens-shot running): Screenshot Editor (2+ stacked and numbered; ⌘M does the same) · Copy Text"),
        r(.recent, "⌘⇧P", "Show / hide the preview pane on the right (filename | preview; on by default)"), r(.recent, "⌘⇧C", "Copy the file itself"), r(.recent, "⌃C  ⌘C", "Copy the path"), r(.recent, "⌘⌫", "Forget"), r(.recent, "⌃U", "Upload the marked files (SCP local → remote, any app)"),
        r(.screenshots, "Space", "Mark the row"), r(.screenshots, "⏎  ⌘O  double-click", "Open: one picture → the floating preview (Esc comes back to this list); several marked: their default app"),
        r(.screenshots, "⌘E", "Open in Screenshot Editor (2+ marked open stacked and numbered on the left, like Hyper+X; ⌘M does the same)"), r(.screenshots, "⌘K  right-click", "Actions: Open · Open With… · Reveal in Finder · Copy · Pictures · Organize"),
        r(.screenshots, "⌘⇧P", "Show / hide the large picture on the right (thumbnails | preview; on by default)"), r(.screenshots, "⌘T", "Copy the text from the picture"), r(.screenshots, "⌘⇧M", "Copy as Markdown"),
        r(.screenshots, "⌘⇧R  ⌘R  ⌘⇧C  ⌃C", "Reveal · Rename in place (stem selected, ⏎ renames, Esc cancels) · Copy file · Copy path (no Forget: the list is the folder)"),
        r(.mark, "Space  Tab", "Mark and step (⇧ steps up)"), r(.mark, "⌃A", "Mark every row shown"), r(.mark, "⏎", "Save the marks to a set (on a set: open it)"),
        r(.mark, "⌃U", "Upload the marks"), r(.mark, "→ ←", "Open a set; open / close a folder (Upload)"),
        r(.fileSet, "Space", "Mark the row"), r(.fileSet, "⌫", "Take out of the set (the files stay)"), r(.fileSet, "⌘Z", "Undo"), r(.fileSet, "⌃A", "Mark every row shown"),
        r(.fileSet, "⌘C", "Copy the paths"),
        r(.form, "⏎", "Connect / run (SSH to server… with that session already open: switch to it, nothing is closed)"), r(.form, "⌘⏎", "Replace the open Rex session of that server with a fresh one (SSH)"),
        r(.form, "↓", "Open the completion list (SCP line; ⌃Y too)"), r(.form, "⌃O", "Pick files… to send (SCP local → remote)"), r(.form, "⌘1–⌘3  ⌃Tab  ⌃⇧Tab", "Mode: SSH · SCP ↓ Download · SCP ↑ Upload (the server carries over)"), r(.form, "Tab", "Next part"), r(.form, "Space", "Turn on / off the Log in with a password box (SSH, on the checkbox)"), r(.form, "⌃Y", "Complete (SCP line); in Send: mark files in a terminal"), r(.form, "⌃R", "Swap direction (SCP line)"),
        r(.form, "⌫", "Forget the highlighted remembered path (SCP line)"),
        r(.grammarFast, "⌘⏎", "Polish in the window (the clipboard is not touched)"), r(.grammarFast, "⌃C  ⌘⇧C", "Copy the result with its default button: Outlook → Email, Webex → Webex, else Markdown; plain prose → Copy (⌘C too while the result has the keyboard). The other buttons are one click each"),
        r(.grammarFast, "⌘1  ⌘2", "Engine: Sonnet · Haiku"), r(.grammarFast, "⌘P", "Show / hide the prompt Markdown of the engine"),
        r(.grammarFast, "⌘D", "Show original ↔ Show polished in the result pane (changed words are marked; the copy buttons always copy the polished text)"), r(.grammarFast, "⌘H", "Show / hide the history rail"), r(.grammarFast, "⌘N", "New polish (empty box)"),
        r(.grammarFast, "⌘E", "Open the polished text (else the box) as an Outlook draft"), r(.grammarFast, "⌘T", "Outlook: send the email thread with your text (Thread context) or not; Sonnet and Haiku"), r(.grammarFast, "⌘V", "Paste"),
        r(.grammarFast, "⏎", "New line in the box"), r(.grammarFast, "Tab  ⇧Tab", "The other engine: Sonnet ↔ Haiku; never types a tab"), r(.grammarFast, "⌘K", "Search the actions of this panel: polish, copy (Email · Webex · Markdown), engine, prompt, history, Outlook draft"), r(.grammarFast, "Esc", "Prompt view: back to the text; else back to Tools"),
        r(.createFile, "⏎", "In Name: save (new line in Text)"), r(.createFile, "⌘⏎  ⌘S", "Save the file, copy its path, close"), r(.createFile, "Tab", "Name ↔ Text"),
        r(.createFile, "⌘V", "Paste"), r(.createFile, "Esc", "Back to Tools"),
        r(.tool, "⌘⏎", "The mode's main action: copy + close (Table: HTML for Outlook)"), r(.tool, "⌘S", "Save: a name bar opens with the default name, ⏎ saves (path copied), Esc cancels"), r(.tool, "⌘F  ⌃F", "Find in the preview: ⏎ next, ⇧⏎ previous, Esc closes the bar"), r(.tool, "⌘⇧C", "Copy the result (stays open)"),
        r(.tool, "⌘⇧⏎", "Save as Markdown (Table)"), r(.tool, "⌘E", "Open as Outlook draft (Table)"), r(.tool, "Tab", "Next mode: Pretty Print → Table → To Grep → To SQL, wrapping"),
        r(.tool, "⇧Tab", "Previous mode"),
        r(.tool, "⌘G", "grep -E '…' ↔ pattern only (To Grep)"), r(.tool, "⌘I", "IN (…) ↔ (…) (To SQL)"), r(.tool, "⌘'", "Quotes: Auto → Quoted → Unquoted (To SQL; never ⌘Q, that quits)"),
        r(.findWindow, "↑ ↓  ⌃N ⌃P", "Move in the candidates"), r(.findWindow, "⏎", "Pick the window, then ⏎ again quits the whole app (force if needed)"), r(.findWindow, "⌘R", "Look again (2 s countdown)"),
        r(.findWindow, "Esc", "Back one step: Quit? → list → Tools"),
        r(.textViewer, "j k  ↓ ↑  ⌃N ⌃P", "Move the cursor line down / up"), r(.textViewer, "h l  ← →", "Scroll long lines left / right"),
        r(.textViewer, "gg  G", "Top / bottom (the first g waits a second for its second)"), r(.textViewer, "⌃D ⌃U  Space ⇧Space ⌃B", "Half page down / up · page down / up · page up"),
        r(.textViewer, "/  ⌘F  ⌃F", "Find: ⏎ next, ⇧⏎ previous, Esc closes the bar and keeps the highlights"), r(.textViewer, "n  N", "Next / previous match (Find bar closed)"),
        r(.textViewer, "Esc Esc", "First Esc: “Press Esc again to close” (0.8 s); second Esc closes. Esc also closes the Find bar and cancels a pending g"),
        r(.textViewer, "q  ⌘W", "Close at once"), r(.textViewer, "⌃C  ⌘⇧C", "Copy the path · copy the text shown"),
        r(.review, "⏎", "Fix this issue"), r(.review, "⇧⏎", "Fix all safe issues"), r(.review, "D  ⌫", "Dismiss"), r(.review, "A", "Add the word to the dictionary"),
        r(.review, "J K  ↑ ↓", "Move"), r(.review, "Tab", "Back to the palette"),
        r(.activity, "J K  ↑ ↓", "Move"), r(.activity, "⌘.", "Cancel the job"), r(.activity, "C", "Copy the result"), r(.activity, "R", "Retry"),
        r(.activity, "Z", "Undo"),
        r(.toast, "⌘Z", "Undo the change"), r(.toast, "Esc", "Dismiss"),
        r(.overlay, "Esc", "Cancel the screenshot"), r(.overlay, "⌘R", "Recents grid (the overlay is its own process, so ⌘R does not clash with Rename)"),
    ]

    /// The rows of one scope, in table order (the global ones from `plan`).
    public static func rows(for scope: KeyScope, plan: HotkeyPlan = HotkeyPlan.resolve(top: [:], table: [:])) -> [KeyRow] {
        scope == .global ? globalRows(plan: plan) : table.filter { $0.scope == scope.rawValue }
    }

    /// What `⌘/` shows for a step: its own keys, then the palette's, then the global ones.
    public static func sheet(for scope: KeyScope, plan: HotkeyPlan = HotkeyPlan.resolve(top: [:], table: [:])) -> [KeyRow] {
        scope.sheet.flatMap { rows(for: $0, plan: plan) }
    }

    /// What Hyper+/ shows: every scope.
    public static func everything(plan: HotkeyPlan = HotkeyPlan.resolve(top: [:], table: [:])) -> [KeyRow] {
        KeyScope.allCases.flatMap { rows(for: $0, plan: plan) }
    }

    /// `Lens keys` as plain text: a heading per scope, one line per key.
    public static func text(_ rows: [KeyRow]) -> String {
        var out: [String] = [], last = ""
        let w = min(24, (rows.map { $0.keys.count }.max() ?? 0))
        for row in rows {
            if row.scope != last {
                last = row.scope
                if !out.isEmpty { out.append("") }
                out.append(KeyScope(rawValue: row.scope)?.title ?? row.scope)
            }
            out.append("  " + row.keys.padding(toLength: w, withPad: " ", startingAt: 0) + "  " + row.does)
        }
        return out.joined(separator: "\n")
    }

    public static func json(_ rows: [KeyRow]) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? String(data: enc.encode(rows), encoding: .utf8)) ?? "[]"
    }
}

/// macOS's own shortcuts that a Lens global key could shadow (a short table: the ones people hit with Hyper / ⌃⌥⌘ chords
/// are rare, but the bare-⌘ and ⌃ ones are not). `Lens doctor` checks every `[hotkeys]` key against it.
/// Usage: `SystemShortcuts.clashes(plan)` → ["palette ⌘Space is Spotlight"]
public enum SystemShortcuts {
    public static let table: [(spec: String, name: String)] = [
        ("cmd+space", "Spotlight"), ("cmd+opt+space", "Finder search"), ("ctrl+space", "the input source switch"),
        ("cmd+tab", "the app switcher"), ("cmd+shift+3", "a screenshot of the screen"), ("cmd+shift+4", "a screenshot of an area"),
        ("cmd+shift+5", "the screenshot toolbar"), ("cmd+shift+6", "the Touch Bar screenshot"), ("cmd+q", "Quit"), ("cmd+h", "Hide"),
        ("cmd+opt+esc", "Force Quit"), ("cmd+ctrl+q", "Lock Screen"), ("cmd+ctrl+f", "Full Screen"), ("cmd+ctrl+space", "the Emoji picker"),
        ("ctrl+up", "Mission Control"), ("ctrl+down", "App Exposé"), ("ctrl+left", "the Space to the left"), ("ctrl+right", "the Space to the right"),
        ("cmd+`", "the next window of the app"), ("cmd+shift+/", "Help search"), ("cmd+opt+d", "the Dock hide key"), ("cmd+opt+h", "Hide Others"),
    ]

    /// One line per Lens global key that equals a system shortcut (modifiers and key compared as parsed, so `cmd+shift+4` = `shift+cmd+4`).
    public static func clashes(_ plan: HotkeyPlan) -> [String] {
        let system: [String: String] = Dictionary(table.compactMap { t in
            (try? HotkeySpec.parse(t.spec)).map { ("\($0.code)/\($0.mods)", t.name) }
        }, uniquingKeysWith: { a, _ in a })
        return plan.entries.compactMap { e in
            guard let p = try? HotkeySpec.parse(e.spec), let name = system["\(p.code)/\(p.mods)"] else { return nil }
            return "Hotkey \(e.slot.rawValue): \(HotkeyFormat.display(e.spec)) is \(name) in macOS"
        }
    }
}

extension PasteTool {
    /// The key sheet scope of this tool's step (`⌘/` inside it). Format Text keeps the old `tool` scope.
    public var keyScope: KeyScope {
        switch self {
        case .createFile: .createFile
        case .formatText: .tool
        case .findWindow: .findWindow
        }
    }
}

extension Pill {
    /// The key sheet scope of this tab (`⌘/` on the list step).
    public var keyScope: KeyScope {
        switch self {
        case .tools: .tools
        case .recent: .recent
        case .screenshots: .screenshots
        }
    }
}
