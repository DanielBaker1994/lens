import Foundation

/// The Tools-pill tools that were Bansho's paste boxes and window finder (docs/BANSHO-MERGE-PLAN.md §4.4, Phase 3c / 3d).
/// Pure half: names, rows, save paths, Pretty Print highlighting, Find Window's candidate rules. The app half is
/// `ToolSession` + `PasteToolsView` + `LensApp+Tools`.
/// Usage: `PasteTool.tool(ofRun: "lens:tool:create-file")` → `.createFile`.
public enum PasteTool: String, CaseIterable, Sendable {
    case createFile = "create-file", prettyPrint = "pretty-print", textTable = "text-table", findWindow = "find-window"

    public static let runPrefix = "lens:tool:"
    public var run: String { Self.runPrefix + rawValue }
    public var rowID: String { "tool-" + rawValue }
    public static func tool(ofRun run: String) -> PasteTool? {
        run.hasPrefix(runPrefix) ? PasteTool(rawValue: String(run.dropFirst(runPrefix.count))) : nil
    }

    public var title: String {
        switch self {
        case .createFile: "Create File"
        case .prettyPrint: "Pretty Print"
        case .textTable: "Text to Table"
        case .findWindow: "Find Window"
        }
    }
    public var icon: String {
        switch self {
        case .createFile: "doc.badge.plus"
        case .prettyPrint: "text.alignleft"
        case .textTable: "tablecells"
        case .findWindow: "macwindow"
        }
    }
    /// the `settings.toml` table that holds `save-dir`
    public var settingsTable: String? {
        switch self {
        case .createFile: "filefast"
        case .prettyPrint: "prettyprint"
        case .textTable: "text-table"
        case .findWindow: nil
        }
    }
    public var defaultSaveDir: String {
        switch self {
        case .createFile: "/tmp/filefast"
        case .prettyPrint: "/tmp"
        case .textTable: "/tmp/text-table"
        case .findWindow: ""
        }
    }
    /// The save folder: the user's `[table] save-dir` (with `~`), else the default. A bare `/tmp/` means the default too.
    public func saveDir(_ tables: [String: [String: TOMLValue]]) -> String {
        guard let t = settingsTable, let v = tables[t]?["save-dir"]?.string, !v.trimmingCharacters(in: .whitespaces).isEmpty else { return defaultSaveDir }
        return (v as NSString).expandingTildeInPath
    }
    public var footer: String {
        switch self {
        case .createFile: "⌘⏎ Save + copy path   ⏎ (in name) Save   Tab Name / Text   ⌘V Paste   Esc"
        case .prettyPrint: "⌘⏎ Copy + close   ⌘S Save + copy path   ⌘⇧C Copy   ⌘V Paste   Esc"
        case .textTable: "⌘⏎ Copy for Outlook   ⌘E Outlook draft   ⌘S Save Markdown   ⌘⇧C Copy Markdown   ⌘V Paste   Esc"
        case .findWindow: "↑↓ Select   ⏎ Kill…   Esc"
        }
    }
    public var taskName: String {
        switch self {
        case .createFile: "Save file"
        case .prettyPrint: "Copy formatted"
        case .textTable: "Copy table"
        case .findWindow: "Kill"
        }
    }
    public static let boxWidth = 760
    public static let boxLines = 9
}

// MARK: Create File

public enum FileFast {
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
    public static let title = "Find Window"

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

    /// Why a pid must not be killed from here, else nil.
    public static func refusal(pid: Int32, own: Int32) -> String? {
        if pid <= 1 { return "That is the system, not a window" }
        if pid == own { return "That is Lens itself" }
        return nil
    }
    public static func confirm(_ c: Candidate) -> String { "Kill \(c.app) (pid \(c.pid))?" }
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
