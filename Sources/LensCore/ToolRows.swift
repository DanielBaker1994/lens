import Foundation

/// The Tools tab's rows (row ids are unchanged from Phase 7 so settings keep working).
/// Screenshot-helper rows go to lens-shot (`ShotHelper`), the others open Lens's own steps (`PasteTool`).
/// Hyper+X takes screenshots and Recent Files / Recent Screenshots are tabs of their own, so none of them is a row here.
/// Usage: `ToolRows.actions(for: .tools, rex: true)`.
public enum ToolRows {
    public struct Row: Equatable, Sendable {
        public let pill: Pill
        public let id: String          // palette row id
        public let title: String
        public let command: String     // the lens-shot request name (see `ShotHelper.request(ofRun:)`) or the tool's old id
        public let icon: String
        /// the one-line detail shown under / beside the title
        public var detail = ""
        public var needsRex = false
        /// the screenshot rows go to lens-shot (Lens's own helper)
        public var toShotHelper = false
        /// the paste-box tools and Find Window are Lens's own steps (`PasteTool`)
        public var tool: PasteTool?
        /// extra words the Tools filter matches (besides the title)
        public var keywords: [String] = []
    }

    /// Tools row 3: Google Chrome open tabs + bookmarks fuzzy finder (`lens:chrome-bookmarks` picker → `lens:open-chrome-tab`).
    public static let chromeBookmarksID = "tool-chrome-bookmarks"
    public static let chromeBookmarksRun = "lens:open-chrome-tab"
    public static let chromeBookmarksPick = "lens:chrome-bookmarks"
    /// Tools row 4: the SSH / SCP ↓ / SCP ↑ panel (`SSHPanelMode`).
    public static let sshScpID = "tool-ssh-scp"
    public static let sshScpRun = "lens:ssh-scp"
    /// Tools row 5: saved marked file lists (`lens:file-sets` picker → `.fileSet(name)`).
    public static let fileSetsID = "tool-file-sets"
    public static let fileSetsRun = "lens:file-set-open"
    public static let fileSetsPick = "lens:file-sets"

    /// The Tools list: rows 1–7 are what bare `1`–`9` / `⌘1`–`⌘9` run, always in this order.
    /// The rows of the app in front follow as 8, 9… (`PaletteModel.sections`).
    public static let rows: [Row] = [
        Row(pill: .tools, id: "bansho-filefast", title: "Create File", command: "filefast", icon: "doc.badge.plus", detail: "paste text, save it as a file", tool: .createFile),
        Row(pill: .tools, id: GrammarFast.actionID, title: GrammarFast.title, command: "grammar-fast", icon: "wand.and.sparkles", detail: GrammarFast.detail),
        Row(pill: .tools, id: chromeBookmarksID, title: "Chrome Tabs & Bookmarks", command: "chrome-bookmarks", icon: "bookmark", detail: "search open tabs & bookmarks · jump or open",
            keywords: ["bookmark", "bookmarks", "tab", "tabs", "url", "open", "site", "link"]),
        Row(pill: .tools, id: sshScpID, title: "SSH & SCP", command: "ssh-scp", icon: "terminal", detail: SSHPanelMode.stripTitle,
            keywords: ["ssh", "scp", "connect", "login", "server", "shell", "panes", "rex", "download", "fetch", "pull", "get", "upload", "send", "put", "remote", "local"]),
        Row(pill: .tools, id: fileSetsID, title: "File Sets", command: "file-sets", icon: "folder.badge.plus", detail: "saved marked file lists · drag, copy, upload",
            keywords: ["sets", "marked", "files", "lists", "screen", "saved", "recent"]),
        Row(pill: .tools, id: "tool-format-text", title: "Format Text", command: "format-text", icon: "text.alignleft", detail: FormatTextMode.stripTitle, tool: .formatText,
            keywords: ["format", "pretty", "print", "json", "xml", "table", "grep", "sql", "in", "text", "list", "csv", "timestamp", "trunc", "interval", "between", "time"]),
        Row(pill: .tools, id: "bansho-find-window", title: "Find Window", command: "find-window", icon: "macwindow", detail: "point at a window, then close it", tool: .findWindow),
    ]

    /// Pane Shot is not a global Tools row: it is offered only under `IN <APP>` while a terminal is in front (`paneShotAction`).
    public static let paneShotRow = Row(pill: .tools, id: "shot-pane-shot", title: "Pane Shot", command: "pane-shot", icon: "rectangle.split.2x1",
                                        detail: "a Rex pane as a picture", needsRex: true, toShotHelper: true)

    /// Pane Shot as a palette action, only when `bundleID` is a terminal (Terminal / Rex / Ghostty / iTerm2 / Warp…) and Rex was found; else nil.
    /// Usage: `ToolRows.paneShotAction(bundleID: ctx.bundleID, rex: true)` → the row to add beside `Mark files on screen…`
    public static func paneShotAction(bundleID: String, rex: Bool) -> Action? {
        guard rex, DefaultActions.terminalIDs.contains(bundleID) else { return nil }
        let r = paneShotRow
        var a = Action(id: r.id, title: r.title, run: ShotHelper.runPrefix + r.command)
        a.icon = r.icon
        return a
    }

    /// The one-line detail of a row. `id` is the palette row's action id (`Row.tool?.rowID ?? Row.id`).
    public static func detail(id: String) -> String { (rows + [paneShotRow]).first { ($0.tool?.rowID ?? $0.id) == id }?.detail ?? "" }

    /// The rows of one pill as palette actions (only Tools has any; the Recent tabs are native file lists, `RecentPillView`; SSH & SCP is row 3 and opens the panel, `SSHPanelMode`).
    public static func actions(for pill: Pill, rex: Bool) -> [Action] {
        rows.filter { $0.pill == pill && (rex || !$0.needsRex) }.map { r in
            let run: String
            if r.id == GrammarFast.actionID { run = GrammarFast.run }
            else if r.id == chromeBookmarksID { run = chromeBookmarksRun }
            else if r.id == sshScpID { run = sshScpRun }
            else if r.id == fileSetsID { run = fileSetsRun }
            else { run = r.tool?.run ?? ShotHelper.runPrefix + r.command }
            var a = Action(id: r.tool?.rowID ?? r.id, title: r.title, run: run)
            if r.id == chromeBookmarksID { a.pick = chromeBookmarksPick }
            else if r.id == fileSetsID { a.pick = fileSetsPick }
            a.icon = r.icon
            a.keywords = r.keywords
            return a
        }
    }
}
