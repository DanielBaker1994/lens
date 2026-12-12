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
        public var needsHerdr = false
        /// the screenshot rows go to lens-shot (Lens's own helper)
        public var toShotHelper = false
        /// the paste-box tools and Find Window are Lens's own steps (`PasteTool`)
        public var tool: PasteTool?
    }

    /// Shots is a native list (`ShotList`); `Screenshot Recents` (the overlay's own grid) sits in Tools, and ⌘G / the Shots row menu open it.
    public static let rows: [Row] = [
        Row(pill: .tools, id: "shot-screenshot-recents", title: "Screenshot Recents", command: "screenshot-recents", icon: "photo.on.rectangle", toShotHelper: true),
        Row(pill: .tools, id: "shot-screenshot", title: "Screenshot", command: "screenshot", icon: "camera.viewfinder", toShotHelper: true),
        Row(pill: .tools, id: "bansho-filefast", title: "Create File", command: "filefast", icon: "doc.badge.plus", tool: .createFile),
        Row(pill: .tools, id: "bansho-prettyprint", title: "Pretty Print", command: "prettyprint", icon: "text.alignleft", tool: .prettyPrint),
        Row(pill: .tools, id: "bansho-text-table", title: "Text to Table", command: "text-table", icon: "tablecells", tool: .textTable),
        Row(pill: .tools, id: "bansho-find-window", title: "Find Window", command: "find-window", icon: "macwindow", tool: .findWindow),
        Row(pill: .tools, id: "shot-pane-shot", title: "Pane Shot", command: "pane-shot", icon: "rectangle.split.2x1", needsHerdr: true, toShotHelper: true),
    ]

    /// The rows of one pill as palette actions (Here has none; Recent is the native file list, `RecentPillView`). Tools ends with Lens's own `Grammar fast…`.
    public static func actions(for pill: Pill, herdr: Bool) -> [Action] {
        var out: [Action] = rows.filter { $0.pill == pill && (herdr || !$0.needsHerdr) }.map { r in
            var a = Action(id: r.tool?.rowID ?? r.id, title: r.title, run: r.tool?.run ?? ShotHelper.runPrefix + r.command)
            a.icon = r.icon
            return a
        }
        if pill == .tools {
            var g = Action(id: GrammarFast.actionID, title: GrammarFast.title, run: GrammarFast.run)
            g.icon = "wand.and.sparkles"
            out.append(g)
        }
        return out
    }
}
