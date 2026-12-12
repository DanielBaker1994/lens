import Foundation

/// Lens → Bansho's quick agent (a unix socket, `$TMPDIR/ks-quick.sock`): pure half. Messages, replies, and the
/// palette rows that forward there (Phase 1 of docs/BANSHO-MERGE-PLAN.md; each later phase makes one native).
/// Usage: `BanshoQuick.line(.open("filefast"))` → `"open\tfilefast"`; `BanshoQuick.parse("error: unknown id x")`.
public enum BanshoQuick {
    public enum Request: Equatable, Sendable {
        case open(String), screenshot, ping
    }

    public static func socketPath(tmpdir: String? = ProcessInfo.processInfo.environment["TMPDIR"]) -> String {
        var dir = tmpdir ?? "/tmp"
        if !dir.hasSuffix("/") { dir += "/" }
        return dir + "ks-quick.sock"
    }

    /// The bytes sent, newline-terminated (the agent reads one line).
    public static func line(_ r: Request) -> String {
        switch r {
        case .open(let id): "open\t\(id)\n"
        case .screenshot: "screenshot\n"
        case .ping: "ping\n"
        }
    }

    public enum Reply: Equatable, Sendable {
        case ok
        case failed(String)
    }

    /// `ok`, `pong` or nothing (ping and screenshot close without a reply) are fine; `error: …` is the agent's refusal.
    public static func parse(_ raw: String) -> Reply {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("error") {
            return .failed(t.dropFirst(5).drop(while: { $0 == ":" || $0 == " " }).description)
        }
        return .ok
    }

    public static let needsBansho = "Needs Bansho"
    public static let runPrefix = "lens:bansho:"
    public static let noScreenshotWarning = "Bansho isn't running: no screenshot"

    /// The palette command id a forwarded row carries (`lens:bansho:filefast` → `filefast`), else nil.
    public static func commandID(ofRun run: String) -> String? {
        run.hasPrefix(runPrefix) ? String(run.dropFirst(runPrefix.count)) : nil
    }

    public struct Row: Equatable, Sendable {
        public let pill: Pill
        public let id: String          // palette row id
        public let title: String
        public let command: String     // Bansho palette command id (shot rows: lens-shot's, see `ShotHelper.request(ofRun:)`)
        public let icon: String
        public var needsHerdr = false
        /// Phase 2: the screenshot rows go to lens-shot (Lens's own helper), the rest still forward to Bansho.
        public var toShotHelper = false
        /// Phase 3c / 3d: the paste-box tools and Find Window are Lens's own steps (`PasteTool`), no longer forwarded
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
            var a = Action(id: r.tool?.rowID ?? r.id, title: r.title, run: r.tool?.run ?? (r.toShotHelper ? ShotHelper.runPrefix : runPrefix) + r.command)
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
