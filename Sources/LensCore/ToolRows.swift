import Foundation

/// The Tools pill's rows (Phase 7 name of what Phase 1 called `BanshoQuick`; row ids are unchanged so settings keep working).
/// Screenshot rows go to lens-shot (`ShotHelper`), the others open Lens's own steps (`PasteTool`).
/// Usage: `ToolRows.actions(for: .tools, herdr: true)`.
public enum ToolRows {
    public struct Row: Equatable, Sendable {
        public let pill: Pill
        public let id: String          // palette row id
        public let title: String
        public let command: String     // the lens-shot request name (see `ShotHelper.request(ofRun:)`) or the tool's old id
        public let icon: String
        /// the one-line detail shown under / beside the title
        public var detail = ""
        /// the pill a ⏎ / Tab on this row opens (Recent Files, Recent Screenshots)
        public var opens: Pill?
        public var needsHerdr = false
        /// the screenshot rows go to lens-shot (Lens's own helper)
        public var toShotHelper = false
        /// the paste-box tools and Find Window are Lens's own steps (`PasteTool`)
        public var tool: PasteTool?
    }

    /// The flat Tools list (option A): rows 1–9 are what bare `1`–`9` / `⌘1`–`⌘9` run. Recent Files and Recent Screenshots open
    /// their pill (⏎ or Tab); `Screenshot Recents` (the overlay's own grid) is row 10, and ⌘G / the Shots row menu open it too.
    public static let rows: [Row] = [
        Row(pill: .tools, id: recentFilesID, title: "Recent Files", command: "recent", icon: "clock.arrow.circlepath", detail: "files you made, downloaded or copied", opens: .recent),
        Row(pill: .tools, id: recentShotsID, title: "Recent Screenshots", command: "shots", icon: "photo.stack", detail: "the screenshot history", opens: .shots),
        Row(pill: .tools, id: "shot-screenshot", title: "Screenshot", command: "screenshot", icon: "camera.viewfinder", detail: "area, window or recording", toShotHelper: true),
        Row(pill: .tools, id: "bansho-filefast", title: "Create File", command: "filefast", icon: "doc.badge.plus", detail: "paste text, save it as a file", tool: .createFile),
        Row(pill: .tools, id: GrammarFast.actionID, title: GrammarFast.title, command: "grammar-fast", icon: "wand.and.sparkles", detail: "polish text → clipboard"),
        Row(pill: .tools, id: "bansho-prettyprint", title: "Pretty Print", command: "prettyprint", icon: "text.alignleft", detail: "JSON or XML, highlighted", tool: .prettyPrint),
        Row(pill: .tools, id: "bansho-text-table", title: "Text to Table", command: "text-table", icon: "tablecells", detail: "pasted text → table for email", tool: .textTable),
        Row(pill: .tools, id: "bansho-find-window", title: "Find Window", command: "find-window", icon: "macwindow", detail: "point at a window, then close it", tool: .findWindow),
        Row(pill: .tools, id: "shot-pane-shot", title: "Pane Shot", command: "pane-shot", icon: "rectangle.split.2x1", detail: "a herdr pane as a picture", needsHerdr: true, toShotHelper: true),
        Row(pill: .tools, id: "shot-screenshot-recents", title: "Screenshot Recents", command: "screenshot-recents", icon: "photo.on.rectangle", detail: "the overlay's grid of recent shots", toShotHelper: true),
    ]

    public static let recentFilesID = "tools-recent-files"
    public static let recentShotsID = "tools-recent-shots"
    /// The run of the two rows that open a pill (`lens:pill:recent`, `lens:pill:shots`).
    public static let pillRunPrefix = "lens:pill:"

    /// The pill a Tools row opens (Recent Files, Recent Screenshots), from its run.
    public static func pill(ofRun run: String) -> Pill? {
        guard run.hasPrefix(pillRunPrefix) else { return nil }
        return Pill(rawValue: String(run.dropFirst(pillRunPrefix.count)))
    }

    /// The one-line detail of a row (live ones come from `recentFilesDetail` / `recentShotsDetail`); `hint` is the global key shown beside it.
    /// `id` is the palette row's action id (`Row.tool?.rowID ?? Row.id`).
    public static func detail(id: String) -> String { rows.first { ($0.tool?.rowID ?? $0.id) == id }?.detail ?? "" }
    public static func hint(id: String, screenshotKey: String?) -> String? { id == "shot-screenshot" ? screenshotKey : nil }

    /// The action id of the Tools rows that open a pill instead of running (⏎ and Tab open them).
    public static func opens(id: String) -> Pill? { rows.first { ($0.tool?.rowID ?? $0.id) == id }?.opens }

    /// "48 in 14 days · newest report-q4.xlsx, 3 m" (the Recent Files row).
    public static func recentFilesDetail(_ entries: [RecentEntry], days: Int, now: Date) -> String {
        guard let first = entries.first else { return "nothing yet in \(days) days" }
        return "\(entries.count) in \(days) days · newest \((first.path as NSString).lastPathComponent), \(RecentFiles.shortAge(first.date, now: now))"
    }

    /// "6 today · newest 3 m" (the Recent Screenshots row; `files` newest first).
    public static func recentShotsDetail(_ files: [ShotList.File], now: Date, calendar: Calendar = .current) -> String {
        guard let first = files.first else { return "no screenshots yet" }
        let today = files.filter { calendar.isDate($0.modified, inSameDayAs: now) }.count
        return "\(today == 0 ? "none" : "\(today)") today · newest \(RecentFiles.shortAge(first.modified, now: now))"
    }

    /// The rows of one pill as palette actions (only Tools has any; Recent / Shots are native file lists, `RecentPillView`).
    public static func actions(for pill: Pill, herdr: Bool) -> [Action] {
        rows.filter { $0.pill == pill && (herdr || !$0.needsHerdr) }.map { r in
            let run: String
            if let p = r.opens { run = pillRunPrefix + p.rawValue }
            else if r.id == GrammarFast.actionID { run = GrammarFast.run }
            else { run = r.tool?.run ?? ShotHelper.runPrefix + r.command }
            var a = Action(id: r.tool?.rowID ?? r.id, title: r.title, run: run)
            a.icon = r.icon
            return a
        }
    }
}
