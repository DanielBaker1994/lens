import Foundation

/// The Tools-tab tools that were Bansho's paste boxes and window finder (docs/BANSHO-MERGE-PLAN.md §4.4, Phase 3c / 3d).
/// Pure half: names, rows, save paths, Pretty Print highlighting, Find Window's candidate rules. The app half is
/// `ToolSession` + `PasteToolsView` + `LensApp+Tools`.
/// Usage: `PasteTool.tool(ofRun: "lens:tool:create-file")` → `.createFile`.
public enum PasteTool: String, CaseIterable, Sendable {
    case createFile = "create-file", formatText = "format-text", findWindow = "find-window"

    public static let runPrefix = "lens:tool:"
    public var run: String { Self.runPrefix + rawValue }
    public var rowID: String { "tool-" + rawValue }
    public static func tool(ofRun run: String) -> PasteTool? {
        run.hasPrefix(runPrefix) ? PasteTool(rawValue: String(run.dropFirst(runPrefix.count))) : nil
    }

    public var title: String {
        switch self {
        case .createFile: "Create File"
        case .formatText: "Format Text"
        case .findWindow: FindWindow.title
        }
    }
    public var icon: String {
        switch self {
        case .createFile: "doc.badge.plus"
        case .formatText: "text.alignleft"
        case .findWindow: "macwindow"
        }
    }
    /// the `settings.toml` table that holds `save-dir` (Format Text: per mode, `FormatTextMode.settingsTable`)
    public var settingsTable: String? {
        switch self {
        case .createFile: "filefast"
        case .formatText: FormatTextMode.prettyPrint.settingsTable
        case .findWindow: nil
        }
    }
    public var defaultSaveDir: String {
        switch self {
        case .createFile: FileFast.downloadsRoot
        case .formatText: FileFast.datedDir(root: FileFast.downloadsRoot)
        case .findWindow: ""
        }
    }
    /// The save folder: the user's `[table] save-dir` (with `~`), else the default. 
    public func saveDir(_ tables: [String: [String: TOMLValue]]) -> String {
        guard let t = settingsTable, let v = tables[t]?["save-dir"]?.string, !v.trimmingCharacters(in: .whitespaces).isEmpty else { return defaultSaveDir }
        return (v as NSString).expandingTildeInPath
    }
    public var footer: String {
        switch self {
        case .createFile: "⌘⏎ Save + copy path   ⏎ (in name) Save   Tab Name / Text   ⌘V Paste   Esc"
        case .formatText: FormatTextMode.prettyPrint.footer
        case .findWindow: "↑↓ Select   ⏎ Quit…   Esc"
        }
    }
    public var taskName: String {
        switch self {
        case .createFile: "Save file"
        case .formatText: "Copy formatted"
        case .findWindow: "Quit app"
        }
    }
    public static let boxWidth = 760
    public static let boxLines = 16
    /// Format Text: one fixed content size for all four modes (the palette adds its header and footer); Tab never resizes it
    public static let formatWidth = 800
    public static let formatHeight = 472
}

// MARK: Create File

public enum FileFast {
    /// Where Create File and Format Text save unless `save-dir` says otherwise: `~/Downloads/Lens/<yyyy_MM_dd>`. Not /tmp (macOS clears it),
    /// not Documents or Desktop (they may sync to iCloud). Created when needed.
    public static let downloadsRoot = NSHomeDirectory() + "/Downloads/Lens"
    /// `<root>/yyyy_MM_dd`, Bansho's dated folder (local time).
    public static func datedDir(root: String, date: Date = Date()) -> String {
        let r = (root as NSString).expandingTildeInPath
        return (r.hasSuffix("/") && r.count > 1 ? String(r.dropLast()) : r) + "/" + stamp(date, "yyyy_MM_dd")
    }
    /// What an empty name field saves as: `note-HHmmss.txt`.
    public static func defaultName(_ date: Date = Date()) -> String { "note-" + stamp(date, "HHmmss") + ".txt" }

    /// A file name only: no folders, no leading dots; empty → the default.
    public static func cleanName(_ raw: String, date: Date = Date()) -> String {
        var n = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        while n.hasPrefix(".") { n.removeFirst() }
        return n.isEmpty ? defaultName(date) : n
    }

    /// `name` when free or already holding exactly `contents`; else the first free `stem-2.ext`, `stem-3.ext` …
    public static func freeName(dir: String, name: String, contents: String) -> String {
        let fm = FileManager.default
        func ok(_ n: String) -> Bool {
            let p = dir + "/" + n
            if let d = fm.contents(atPath: p) { return d == Data(contents.utf8) }
            return !fm.fileExists(atPath: p)
        }
        if ok(name) { return name }
        let ns = name as NSString
        let ext = ns.pathExtension.isEmpty || ns.deletingPathExtension.isEmpty ? "" : "." + ns.pathExtension
        let stem = ext.isEmpty ? name : ns.deletingPathExtension
        return (2..<1000).lazy.map { "\(stem)-\($0)\(ext)" }.first(where: ok) ?? name
    }

    /// Writes the file into the dated folder, never over a different file; returns its path.
    public static func save(name raw: String, contents: String, root: String, date: Date = Date()) throws -> String {
        let dir = datedDir(root: root, date: date)
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let name = freeName(dir: dir, name: cleanName(raw, date: date), contents: contents)
        let path = dir + "/" + name
        try Data(contents.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
        return path
    }

    static func stamp(_ d: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f.string(from: d)
    }
}

// MARK: Pretty Print

public enum PrettyPrint {
    public enum Kind: Sendable { case json, xml, text }

    /// first non-space `{` / `[` = JSON, `<` = XML, else plain
    public static func kind(of s: String) -> Kind {
        switch s.drop(while: { $0.isWhitespace }).first {
        case "{", "[": .json
        case "<": .xml
        default: .text
        }
    }
    public static func ext(_ s: String) -> String {
        switch kind(of: s) { case .json: "json"; case .xml: "xml"; case .text: "txt" }
    }
    public static func savePath(dir: String, contents: String, date: Date = Date()) -> String {
        let base = (dir as NSString).expandingTildeInPath
        let trimmed = base.count > 1 && base.hasSuffix("/") ? String(base.dropLast()) : base
        return "\(trimmed == "/" ? "" : trimmed)/prettyprint-\(FileFast.stamp(date, "yyyyMMdd-HHmmss")).\(ext(contents))"
    }
    public static func save(_ contents: String, dir: String, date: Date = Date()) throws -> String {
        let path = savePath(dir: dir, contents: contents, date: date)
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
        return path
    }

    /// In-process fallback when `jq` is missing: Foundation's pretty printer (keeps `/` unescaped, sorts keys for a stable view).
    public static func foundationJSON(_ raw: String) -> String? {
        guard let d = raw.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]),
              let out = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys, .fragmentsAllowed]) else { return nil }
        return String(decoding: out, as: UTF8.self) + "\n"
    }

    public enum Token: Sendable { case key, string, number, literal, punct, tag, attribute, comment }
    public struct Span: Equatable, Sendable {
        public let range: NSRange
        public let token: Token
    }

    /// Syntax spans over `text` (UTF-16 ranges, for `NSAttributedString`). Anything not listed is plain.
    public static func highlight(_ text: String, kind: Kind? = nil) -> [Span] {
        switch kind ?? self.kind(of: text) {
        case .json: jsonSpans(Array(text.utf16))
        case .xml: xmlSpans(Array(text.utf16))
        case .text: []
        }
    }

    static func jsonSpans(_ u: [UInt16]) -> [Span] {
        var out: [Span] = []
        var i = 0
        func ch(_ c: Character) -> UInt16 { c.utf16.first! }
        let quote = ch("\""), backslash = ch("\\"), colon = ch(":")
        while i < u.count {
            let c = u[i]
            if c == quote {
                var j = i + 1
                while j < u.count, u[j] != quote { j += u[j] == backslash ? 2 : 1 }
                j = min(j + 1, u.count)
                var k = j
                while k < u.count, u[k] == 32 || u[k] == 10 || u[k] == 9 || u[k] == 13 { k += 1 }
                out.append(Span(range: NSRange(location: i, length: j - i), token: k < u.count && u[k] == colon ? .key : .string))
                i = j
            } else if "{}[],:".utf16.contains(c) {
                out.append(Span(range: NSRange(location: i, length: 1), token: .punct)); i += 1
            } else if (c >= 48 && c <= 57) || c == ch("-") {
                var j = i + 1
                while j < u.count, (u[j] >= 48 && u[j] <= 57) || "+-.eE".utf16.contains(u[j]) { j += 1 }
                out.append(Span(range: NSRange(location: i, length: j - i), token: .number)); i = j
            } else if (c >= 97 && c <= 122) {
                var j = i
                while j < u.count, u[j] >= 97 && u[j] <= 122 { j += 1 }
                out.append(Span(range: NSRange(location: i, length: j - i), token: .literal)); i = j
            } else { i += 1 }
        }
        return out
    }

    static func xmlSpans(_ u: [UInt16]) -> [Span] {
        var out: [Span] = []
        var i = 0
        let lt = "<".utf16.first!, gt = ">".utf16.first!, quote = "\"".utf16.first!, apos = "'".utf16.first!, eq = "=".utf16.first!
        func starts(_ s: String, at i: Int) -> Bool { let p = Array(s.utf16); return i + p.count <= u.count && Array(u[i..<i + p.count]) == p }
        func isName(_ c: UInt16) -> Bool { !(c == 32 || c == 10 || c == 9 || c == 13 || c == gt || c == eq || c == quote || c == apos || c == 47 || c == 63) }
        while i < u.count {
            guard u[i] == lt else { i += 1; continue }
            if starts("<!--", at: i) {
                var j = i + 4
                while j < u.count, !starts("-->", at: j) { j += 1 }
                j = min(j + 3, u.count)
                out.append(Span(range: NSRange(location: i, length: j - i), token: .comment)); i = j; continue
            }
            // `<` `/`? name, then attributes up to `>`
            var j = i + 1
            while j < u.count, u[j] == 47 || u[j] == "?".utf16.first! || u[j] == "!".utf16.first! { j += 1 }
            var k = j
            while k < u.count, isName(u[k]) { k += 1 }
            out.append(Span(range: NSRange(location: i, length: k - i), token: .tag))
            j = k
            while j < u.count, u[j] != gt {
                if u[j] == quote || u[j] == apos {
                    let q = u[j]; var e = j + 1
                    while e < u.count, u[e] != q { e += 1 }
                    e = min(e + 1, u.count)
                    out.append(Span(range: NSRange(location: j, length: e - j), token: .string)); j = e
                } else if isName(u[j]) {
                    var e = j
                    while e < u.count, isName(u[e]) { e += 1 }
                    out.append(Span(range: NSRange(location: j, length: e - j), token: .attribute)); j = e
                } else { j += 1 }
            }
            if j < u.count { out.append(Span(range: NSRange(location: max(j - (u[j - 1] == 47 || u[j - 1] == "?".utf16.first! ? 1 : 0), 0), length: 1 + (u[j - 1] == 47 || u[j - 1] == "?".utf16.first! ? 1 : 0)), token: .tag)); j += 1 }
            i = j
        }
        return out
    }
}

// MARK: Find Window

public enum FindWindow {
    public static let countdownSeconds = 2
    /// Tools row 7. It ends the WHOLE app (SIGTERM, then SIGKILL), not one window: the name and detail say so. `find window` stays a search keyword.
    public static let title = "Quit a Stuck App"
    public static let detail = "point at its window; quits the whole app"
    public static let keywords = ["find window", "kill", "force", "frozen", "hung"]

    /// where a candidate came from; the order is the order of the list
    public enum Kind: Int, Sendable { case underPointer = 0, focused, frontmost, small
        public var label: String {
            switch self { case .underPointer: "under the pointer"; case .focused: "focused window"; case .frontmost: "front app"; case .small: "small window" }
        }
    }
    public struct RawWindow: Equatable, Sendable {
        public var pid: Int32, owner: String, title: String, layer: Int, alpha: Double
        public var x: Double, y: Double, width: Double, height: Double
        public init(pid: Int32, owner: String, title: String = "", layer: Int = 0, alpha: Double = 1, x: Double = 0, y: Double = 0, width: Double, height: Double) {
            self.pid = pid; self.owner = owner; self.title = title; self.layer = layer; self.alpha = alpha
            self.x = x; self.y = y; self.width = width; self.height = height
        }
    }
    public struct Candidate: Equatable, Identifiable, Sendable {
        public var kind: Kind
        public var pid: Int32
        public var app: String
        public var title: String
        public var size: String
        public var note: String
        public var id: Int32 { pid }
        public var detail: String {
            ([kind.label, "pid \(pid)"] + [size, note].filter { !$0.isEmpty && $0 != "-" }).joined(separator: " · ")
        }
    }

    static let skipOwners: Set<String> = ["Window Server", "Dock", "borders", "WindowManager", "Control Center", "Control Centre", "Notification Center", "Notification Centre"]

    /// Bansho's `winwatch --pids2`: windows under the pointer (front to back, up to 3), the focused window's process, the
    /// front app, and small windows (any layer; menu-bar items skipped). `notes(pid)` = what macOS thinks the process is.
    /// One row per pid, the most specific kind wins. Never lists `exclude` (Lens itself) or pids ≤ 1.
    public static func candidates(windows: [RawWindow], mouse: (x: Double, y: Double), focused: (pid: Int32, name: String)?,
                                  front: (pid: Int32, name: String)?, exclude: Int32, notes: (Int32) -> [String] = { _ in [] }) -> [Candidate] {
        func skip(_ pid: Int32) -> Bool { pid == exclude || pid <= 1 }
        func size(_ w: RawWindow) -> String { "\(Int(w.width))x\(Int(w.height))" }
        var out: [Candidate] = []
        var under = 0
        for w in windows {
            if skip(w.pid) || skipOwners.contains(w.owner) || w.layer < 0 || w.width < 1 || w.height < 1 { continue }
            var extra: [String] = []
            if w.alpha < 0.05 { extra.append("invisible") }
            if w.layer != 0 { extra.append("layer \(w.layer)") }
            let note = (extra + notes(w.pid)).joined(separator: ", ")
            if under < 3, mouse.x >= w.x, mouse.x < w.x + w.width, mouse.y >= w.y, mouse.y < w.y + w.height {
                out.append(Candidate(kind: .underPointer, pid: w.pid, app: w.owner, title: w.title, size: size(w), note: note))
                under += 1
            }
            let statusItem = w.layer == 25 && w.y < 40
            if (w.width < 200 || w.height < 200) && !statusItem {
                out.append(Candidate(kind: .small, pid: w.pid, app: w.owner, title: w.title, size: size(w), note: note))
            }
        }
        if let f = focused, !skip(f.pid) {
            out.append(Candidate(kind: .focused, pid: f.pid, app: f.name, title: titleOf(f.pid, windows), size: "-", note: notes(f.pid).joined(separator: ", ")))
        }
        if let f = front, !skip(f.pid) {
            out.append(Candidate(kind: .frontmost, pid: f.pid, app: f.name, title: titleOf(f.pid, windows), size: "-", note: notes(f.pid).joined(separator: ", ")))
        }
        return merge(out)
    }

    static func titleOf(_ pid: Int32, _ windows: [RawWindow]) -> String { windows.first { $0.pid == pid && !$0.title.isEmpty }?.title ?? "" }

    /// One row per pid: the most specific kind (and the first title found), ordered pointer → focused → front → small.
    public static func merge(_ all: [Candidate]) -> [Candidate] {
        var best: [Int32: Candidate] = [:]
        var order: [Int32] = []
        for c in all {
            if var b = best[c.pid] {
                if c.kind.rawValue < b.kind.rawValue { let t = b.title; b = c; if b.title.isEmpty { b.title = t } }
                else if b.title.isEmpty { b.title = c.title }
                best[c.pid] = b
            } else { best[c.pid] = c; order.append(c.pid) }
        }
        return order.compactMap { best[$0] }.enumerated().sorted { ($0.element.kind.rawValue, $0.offset) < ($1.element.kind.rawValue, $1.offset) }.map(\.element)
    }

    /// Why a pid must not be quit from here, else nil.
    public static func refusal(pid: Int32, own: Int32) -> String? {
        if pid <= 1 { return "That is the system, not a window" }
        if pid == own { return "That is Lens itself" }
        return nil
    }
    public static func confirm(_ c: Candidate) -> String { "Quit all of \(c.app) (pid \(c.pid))?" }
    public static func countdown(_ left: Int) -> String { "Point at the window: \(left) s" }
}

/// "Open as Outlook draft" from a paste box: the Markdown goes to a temp `.md`, `mdgen email FILE BASE --open --no-clipboard`
/// builds the draft (the way the Finder `.md` row does it). Usage: `OutlookDraft.command(file: "/tmp/x/draft.md")`.
public enum OutlookDraft {
    public static let key = "⌘E"
    public static let title = "Open as Outlook draft"
    /// `<dir>/lens-draft-STAMP/draft.md`
    public static func file(tmpdir: String, stamp: String) -> String {
        (tmpdir.hasSuffix("/") ? tmpdir : tmpdir + "/") + "lens-draft-\(stamp)/draft.md"
    }
    public static func command(file: String) -> String {
        let base = (file as NSString).deletingPathExtension
        return "mdgen email \(Template.quote(file)) \(Template.quote(base)) --open --no-clipboard"
    }
}

// MARK: Format Text

/// The five modes of the one `Format Text` panel, in Tab order. Usage: `FormatTextMode.table.next` → `.toGrep`.
public enum FormatTextMode: String, CaseIterable, Sendable {
    case prettyPrint = "pretty-print", table = "table", toGrep = "to-grep", toSQL = "to-sql", timestamp = "timestamp"

    public var title: String {
        switch self {
        case .prettyPrint: "Pretty Print"
        case .table: "Table"
        case .toGrep: "To Grep"
        case .toSQL: "To SQL"
        case .timestamp: "Timestamp"
        }
    }
    /// the strip, as the Tools row's detail reads
    public static var stripTitle: String { allCases.map(\.title).joined(separator: " · ") }

    /// Tab / ⇧Tab: wrapping
    public var next: FormatTextMode { Self.allCases[(index + 1) % Self.allCases.count] }
    public var previous: FormatTextMode { Self.allCases[(index + Self.allCases.count - 1) % Self.allCases.count] }
    public var index: Int { Self.allCases.firstIndex(of: self)! }
    /// ⌘1–⌘4
    public static func mode(digit: Int) -> FormatTextMode? { allCases.indices.contains(digit - 1) ? allCases[digit - 1] : nil }

    /// `settings.toml` table holding this mode's `save-dir`: the old Pretty Print / Text to Table tables keep working;
    /// To Grep / To SQL use Pretty Print's (`/tmp`).
    public var settingsTable: String { self == .table ? "text-table" : "prettyprint" }
    public var defaultSaveDir: String { FileFast.datedDir(root: FileFast.downloadsRoot) }
    public func saveDir(_ tables: [String: [String: TOMLValue]]) -> String {
        guard let v = tables[settingsTable]?["save-dir"]?.string, !v.trimmingCharacters(in: .whitespaces).isEmpty else { return defaultSaveDir }
        return (v as NSString).expandingTildeInPath
    }

    /// Quiet footer (docs/RAYCAST-UI-PRINCIPLES.md §1): the four anchors; ⌘⇧C, ⌘E, the chips' keys and Esc live in ⌘K / the key sheet.
    public var footer: String {
        "⌘⏎ \(self == .table ? "Copy for Outlook" : "Copy & close")   ⌘S Save   ⌘F Find   Tab Mode"
    }
    /// while the Find bar has the keyboard
    public static let findFooter = "⏎ Next   ⇧⏎ Previous   Esc Close find"
    /// while the inline Save bar has the keyboard
    public static let saveFooter = "⏎ Save   Esc Cancel"

    /// What a ⌘⏎ toast says
    public var copiedTitle: String {
        switch self {
        case .prettyPrint: "Formatted text copied"
        case .table: "Table copied"
        case .toGrep: "Grep pattern copied"
        case .toSQL: "SQL list copied"
        case .timestamp: "SQL timestamp window copied"
        }
    }

    /// Opening from the Tools filter: what was typed picks the mode (`timestamp`/`trunc`/`interval`/`between`, `grep`, `sql`, `table`, `pretty`/`json`/`xml`).
    /// nil = nothing typed that names a mode.
    public static func mode(forQuery query: String) -> FormatTextMode? {
        let q = query.lowercased()
        if q.contains("timestamp") || q.contains("trunc") || q.contains("interval") || q.contains("between") || q.contains("time") { return .timestamp }
        if q.contains("grep") { return .toGrep }
        if q.contains("sql") { return .toSQL }
        if q.contains("table") { return .table }
        if q.contains("pretty") || q.contains("json") || q.contains("xml") { return .prettyPrint }
        return nil
    }

    /// Empty filter, looks at the clipboard: JSON / XML → Pretty Print · a table → Table · a timestamp or date → Timestamp ·
    /// a list of 2+ clean numbers → To SQL · 2+ short lines (ids, hosts, file names; no sentences) → To Grep · anything else → Pretty Print (tab 1).
    public static func autoDetect(clipboard: String) -> FormatTextMode {
        if PrettyPrint.kind(of: clipboard) != .text { return .prettyPrint }
        if TextTable.looksLikeTable(clipboard) { return .table }
        let trimmed = clipboard.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains("\n"), trimmed.count <= 96, FormatText.parseTimestamp(trimmed) != nil { return .timestamp }
        let tokens = clipboard.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == " " || $0 == "\t" || $0 == "," }).map(String.init)
        if tokens.count >= 2, tokens.allSatisfy(FormatText.isCleanNumber) { return .toSQL }
        let lines = clipboard.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if lines.count >= 2, lines.allSatisfy({ l in
            l.count <= 48 && !(l.last.map { ".!?".contains($0) } ?? false) && l.split(separator: " ").count <= 3
        }) { return .toGrep }
        return .prettyPrint
    }

    /// The mode a Format Text opens in: the typed filter first, else the clipboard.
    public static func initial(query: String, clipboard: String) -> FormatTextMode {
        mode(forQuery: query) ?? autoDetect(clipboard: clipboard)
    }

    /// `to-grep-yyyyMMdd-HHmmss.txt` / `to-sql-….sql` / `timestamp-….sql` in `dir` (Pretty Print and Table have their own save paths)
    public func listSavePath(dir: String, date: Date = Date()) -> String {
        let base = (dir as NSString).expandingTildeInPath
        let trimmed = base.count > 1 && base.hasSuffix("/") ? String(base.dropLast()) : base
        return "\(trimmed == "/" ? "" : trimmed)/\(rawValue)-\(FileFast.stamp(date, "yyyyMMdd-HHmmss")).\(self == .toSQL || self == .timestamp ? "sql" : "txt")"
    }
}

public enum SQLQuoteMode: String, CaseIterable, Sendable {
    case auto, quoted, unquoted
    public var title: String {
        switch self { case .auto: "Auto"; case .quoted: "Quoted"; case .unquoted: "Unquoted" }
    }
    /// `⌘'`: Auto → Quoted → Unquoted → Auto
    public var next: SQLQuoteMode {
        switch self { case .auto: .quoted; case .quoted: .unquoted; case .unquoted: .auto }
    }
}

public enum TimestampPrecision: Equatable, Sendable {
    case timestamp, dateOnly
    public var mask: String { self == .timestamp ? "YYYY-MM-DD HH24:MI:SS.FF3" : "YYYY-MM-DD" }
}

public struct ParsedTimestamp: Equatable, Sendable {
    public let value: String
    public let precision: TimestampPrecision
}

public enum TimestampInterval: Int, CaseIterable, Sendable {
    case m5 = 5, m10 = 10, m15 = 15, m30 = 30, m60 = 60
    public var title: String { "±\(rawValue) min" }
    /// `⌘M`: 5 → 10 → 15 → 30 → 60 → 5
    public var next: TimestampInterval {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

public enum TimestampDayInterval: Int, CaseIterable, Sendable {
    case d1 = 1, d2 = 2, d7 = 7, d30 = 30
    public var title: String { "±\(rawValue) day\(rawValue == 1 ? "" : "s")" }
    /// `⌘M` when input is date-only: 1 → 2 → 7 → 30 → 1
    public var next: TimestampDayInterval {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

public enum TimestampStyle: String, CaseIterable, Sendable {
    case between, single
    public var title: String { self == .between ? "BETWEEN ±" : "TO_TIMESTAMP" }
    public var next: TimestampStyle { self == .between ? .single : .between }
}

/// To Grep / To SQL: strips prior list delimiters (whitespace, commas, semicolons, pipes, bullets, outer parens/quotes)
/// and joins cleanly into a `grep -E` pattern (`|`) or a bulletproof quoted SQL `IN (…)` list. Pure.
/// Usage: `FormatText.toSQL("101, 102, 102").output` → `IN ('101', '102')`.
public enum FormatText {
    public static func toGrep(_ input: String, wrapCommand: Bool = true, dedupe: Bool = true, escapeRegex: Bool = false) -> (output: String, count: Int, dupesRemoved: Int) {
        let raw = listTokens(input)
        let (tokens, dupes) = dedupe ? uniq(raw) : (raw, 0)
        guard !tokens.isEmpty else { return ("", 0, dupes) }
        let pattern = tokens.map { escapeRegex ? escapeERE($0) : $0 }.joined(separator: "|")
        return (wrapCommand ? "grep -E " + shellQuote(pattern) : pattern, tokens.count, dupes)
    }

    public static func toSQL(_ input: String, quoteMode: SQLQuoteMode = .quoted, includeIN: Bool = true, dedupe: Bool = true) -> (output: String, count: Int, dupesRemoved: Int, quoted: Bool) {
        let raw = listTokens(input)
        let (tokens, dupes) = dedupe ? uniq(raw) : (raw, 0)
        guard !tokens.isEmpty else { return ("", 0, dupes, false) }
        let quoted: Bool
        switch quoteMode {
        case .quoted: quoted = true
        case .unquoted: quoted = false
        case .auto: quoted = !tokens.allSatisfy(isCleanNumber)
        }
        let items = tokens.map { quoted ? "'" + $0.replacingOccurrences(of: "'", with: "''") + "'" : $0 }
        return ((includeIN ? "IN " : "") + "(" + items.joined(separator: ", ") + ")", tokens.count, dupes, quoted)
    }

    /// Oracle `TO_TIMESTAMP` window:
    /// - Full timestamp (`2026-12-17 15:48:25.123`) → `YYYY-MM-DD HH24:MI:SS.FF3` with `±minutes` (`INTERVAL '10' MINUTE`).
    /// - Date-only (`2026-12-17`) → `YYYY-MM-DD` with `±days` (`INTERVAL '1' DAY`).
    public static func timestampSQL(_ input: String, interval: TimestampInterval = .m10, dayInterval: TimestampDayInterval = .d1, style: TimestampStyle = .between) -> (output: String, parsed: String?, precision: TimestampPrecision?) {
        guard let p = parseTimestamp(input) else { return ("", nil, nil) }
        let expr = "TO_TIMESTAMP('\(p.value)', '\(p.precision.mask)')"
        switch style {
        case .between:
            let amount = p.precision == .timestamp ? interval.rawValue : dayInterval.rawValue
            let unit = p.precision == .timestamp ? "MINUTE" : "DAY"
            return ("BETWEEN \(expr) - INTERVAL '\(amount)' \(unit)\n    AND \(expr) + INTERVAL '\(amount)' \(unit)", p.value, p.precision)
        case .single:
            return (expr, p.value, p.precision)
        }
    }

    /// Parses the first timestamp or date in `input`, preserving whether it has time precision (`.timestamp`) or is date-only (`.dateOnly`).
    public static func parseTimestamp(_ input: String) -> ParsedTimestamp? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let ns = s as NSString
        let full = NSRange(location: 0, length: ns.length)
        if let re = try? NSRegularExpression(pattern: #"(\d{4})[-/](\d{1,2})[-/](\d{1,2})[T\s]+(\d{1,2}):(\d{2})(?::(\d{2})(?:[.,](\d{1,9}))?)?"#),
           let m = re.firstMatch(in: s, range: full) {
            func intAt(_ i: Int) -> Int? {
                let r = m.range(at: i)
                return r.location == NSNotFound ? nil : Int(ns.substring(with: r))
            }
            guard let y = intAt(1), let mo = intAt(2), let d = intAt(3),
                  let h = intAt(4), let mi = intAt(5),
                  (1...12).contains(mo), (1...31).contains(d), (0...23).contains(h), (0...59).contains(mi) else { return nil }
            let sec = intAt(6) ?? 0
            guard (0...59).contains(sec) else { return nil }
            let fracRange = m.range(at: 7)
            let rawFrac = fracRange.location == NSNotFound ? "" : ns.substring(with: fracRange)
            let ff3 = String((rawFrac + "000").prefix(3))
            return ParsedTimestamp(value: String(format: "%04d-%02d-%02d %02d:%02d:%02d.%@", y, mo, d, h, mi, sec, ff3), precision: .timestamp)
        }
        if let re = try? NSRegularExpression(pattern: #"(\d{4})[-/](\d{1,2})[-/](\d{1,2})"#),
           let m = re.firstMatch(in: s, range: full) {
            guard let y = Int(ns.substring(with: m.range(at: 1))),
                  let mo = Int(ns.substring(with: m.range(at: 2))),
                  let d = Int(ns.substring(with: m.range(at: 3))),
                  (1...12).contains(mo), (1...31).contains(d) else { return nil }
            return ParsedTimestamp(value: String(format: "%04d-%02d-%02d", y, mo, d), precision: .dateOnly)
        }
        return nil
    }

    /// Extracts and normalizes the first timestamp in `input` (`YYYY-MM-DD HH24:MI:SS.FF3` or `YYYY-MM-DD`).
    public static func extractTimestamp(_ input: String, requireTime: Bool = false) -> String? {
        guard let p = parseTimestamp(input) else { return nil }
        if requireTime && p.precision != .timestamp { return nil }
        return p.value
    }

    /// Splits a pasted list on prior delimiters (whitespace, newlines, commas, semicolons, pipes, bullets/dashes)
    /// and trims stray outer quotes or parens, while preserving inner hyphens (`prod-web1`) and negative numbers (`-5`).
    public static func listTokens(_ input: String) -> [String] {
        let seps = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;|•–—"))
        let outerTrim = CharacterSet(charactersIn: "'\"()")
        let standaloneBullets: Set<String> = ["-", "*", "•", "–", "—"]
        return input.components(separatedBy: seps).compactMap { raw -> String? in
            var t = raw.trimmingCharacters(in: outerTrim)
            if t.isEmpty || standaloneBullets.contains(t) { return nil }
            // strip leading bullet asterisk/dash only when not a negative number (e.g. "-5" stays "-5", "*foo" → "foo")
            if t.hasPrefix("*"), t.count > 1 { t = String(t.dropFirst()) }
            return t.isEmpty ? nil : t
        }
    }

    /// Alias kept for existing callers/tests.
    public static func sqlTokens(_ input: String) -> [String] { listTokens(input) }

    /// `-?digits(.digits)?`, no leading zeros (`00123` is a code / ZIP, `0` and `0.5` are numbers)
    public static func isCleanNumber(_ s: String) -> Bool {
        s.range(of: #"^-?(0|[1-9][0-9]*)(\.[0-9]+)?$"#, options: .regularExpression) != nil
    }

    static func uniq(_ tokens: [String]) -> ([String], Int) {
        var seen = Set<String>()
        let out = tokens.filter { seen.insert($0).inserted }
        return (out, tokens.count - out.count)
    }
    /// `'…'` for a POSIX shell, an inner `'` as `'\''`
    static func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    static func escapeERE(_ s: String) -> String {
        var out = ""
        for c in s { if "\\.[](){}+*?^$|".contains(c) { out.append("\\") }; out.append(c) }
        return out
    }
}
