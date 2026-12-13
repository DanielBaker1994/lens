import Foundation

/// One file or folder printed in a terminal: the text as shown, and the path Lens keeps for it.
/// Usage: `ScreenFile(display: "Makefile", path: "/Users/me/src/lens/Makefile", source: "ls")`
public struct ScreenFile: Sendable, Equatable, Hashable, Codable {
    /// As the terminal printed it (`Makefile`, `docs/a.pdf`, `~/x.txt`, `docs/` for a folder).
    public var display: String
    /// Absolute local path; on an ssh pane the server path as the prompt showed it (may start with `~`).
    public var path: String
    /// The ssh host for a server path, nil on this Mac.
    public var host: String?
    /// The command whose output printed it (`ls`, `git status --short`), "screen" when no prompt was seen above.
    public var source: String
    /// Known to be a folder (exists as one locally, or `ls -F` / `ls -p` marked it with `/`).
    public var isFolder: Bool
    /// Upload › Pick files: a row that stands for a whole file set (its name); Space marks all its files, → opens it.
    public var fileSet: String?
    /// A set's file that is no longer there: shown ✕, never marked, left out of the upload.
    public var missing = false

    public init(display: String, path: String, host: String? = nil, source: String = "screen", isFolder: Bool = false,
                fileSet: String? = nil, missing: Bool = false) {
        self.display = display
        self.path = path
        self.host = host
        self.source = source
        self.isFolder = isFolder
        self.fileSet = fileSet
        self.missing = missing
    }

    /// One identity per real file: `host:path` on a server, the path here. Marks and sets key on it.
    public var id: String { fileSet.map { "set:\($0)" } ?? host.map { "\($0):\(path)" } ?? path }
}

/// The files and folders a terminal screen shows, each with the path Lens keeps: relative names (`Makefile`) are joined
/// to the folder of the prompt above them (`~/src/lens ❯ ls`), else to `cwd`. On this Mac only names that exist are kept;
/// on an ssh pane nothing can be checked, so `ls` output is trusted and other lines keep only names that read like files.
/// Usage: `ScreenFiles.find(screen, cwd: "/Users/me/src/lens", home: NSHomeDirectory()) { fm.kind($0) }`
public enum ScreenFiles {
    public enum Kind: Sendable { case file, folder }

    /// Commands whose output is a listing: every word on their lines is a name.
    static let listers: Set<String> = ["ls", "ll", "la", "l", "eza", "exa", "lsd", "gls", "tree", "find", "fd"]
    static let longListing = try! NSRegularExpression(
        pattern: #"^[-bcdlpsD][rwxsStT-]{9}[@+.]?\s+\d+\s+\S+\s+\S+\s+[\d.,]+[KMGTB]?\s+\w{3}\s+\d{1,2}\s+[\d:]{4,5}\s+(.+)$"#)
    /// `user@host:dir$ cmd`, `dir ❯ cmd`, `dir branch ❯ cmd`, or a bare `❯ cmd` / `$ cmd` (two-line prompts):
    /// group `dir` = the folder shown (if any), group `cmd` = the command. `# …` alone is a comment line in output,
    /// so `#` counts only after a folder.
    static let promptCommand = try! NSRegularExpression(
        pattern: #"^\s*(?:(?:\[?[\w.-]+@[\w.-]+[: ]\s*(?<udir>(?:~|/)[^\s$#%>\]]*)\]?\s*|(?<pdir>(?:~|/)[\w./@+~-]*)(?:\s+[^\s❯➜λ$%#]+)?\s+)[❯➜λ$%#]|[❯➜λ$%])(?:\s+(?<cmd>.*))?$"#)

    public static func find(_ text: String, cwd: String?, home: String = NSHomeDirectory(), host: String? = nil,
                            kind: (String) -> Kind?) -> [ScreenFile] {
        let remote = host != nil
        let ls = TerminalText.lines(text)
        // output above the first prompt on screen (scrolled off, or after `clear`): the folder of the first prompt below
        let firstPrompt = ls.indices.lazy.compactMap { i in prompt(ls[i])?.folder ?? TerminalText.promptFolder(ls[i], next: i + 1 < ls.count ? ls[i + 1] : nil) }.first
        var folder: String? = (cwd.flatMap { $0.isEmpty ? nil : $0 } ?? firstPrompt).map { remote ? $0 : TerminalText.expand($0, home: home) }
        var command = "screen"
        var lister = false
        var out: [ScreenFile] = []
        var seen = Set<String>()

        func add(_ raw: String, folderMark: Bool) {
            guard let tok = clean(raw, lister: lister) else { return }
            var display = tok.name
            let markedFolder = folderMark || tok.slash
            let resolved: String
            if display.hasPrefix("/") {
                resolved = normalize(display)
            } else if display == "~" || display.hasPrefix("~/") {
                resolved = remote ? display : normalize(TerminalText.expand(display, home: home))
            } else {
                guard let f = folder, f.hasPrefix("/") || (remote && f.hasPrefix("~")) else { return }
                resolved = normalize((f == "/" ? "" : f) + "/" + (display.hasPrefix("./") ? String(display.dropFirst(2)) : display))
            }
            guard resolved != folder, resolved != "/", !resolved.hasPrefix("/dev/"), !resolved.hasPrefix("/proc/") else { return }
            var isFolder = markedFolder
            if remote {
                // nothing can be checked on the server: listings are names; elsewhere only what reads like a path
                guard lister || display.contains("/") || TerminalText.looksLikeFile(display) else { return }
            } else {
                guard let k = kind(resolved) else { return }
                isFolder = k == .folder
            }
            if isFolder && !display.hasSuffix("/") { display += "/" }
            let file = ScreenFile(display: display, path: resolved, host: host, source: command, isFolder: isFolder)
            if seen.insert(file.id).inserted { out.append(file) }
        }

        for (i, line) in ls.enumerated() {
            let onPrompt = prompt(line)
            if let p = onPrompt?.folder ?? TerminalText.promptFolder(line, next: i + 1 < ls.count ? ls[i + 1] : nil) {
                folder = remote ? p : TerminalText.expand(p, home: home)
            }
            if let cmd = onPrompt?.command {
                command = cmd.isEmpty ? "screen" : String(cmd.prefix(48))
                let words = cmd.split(whereSeparator: \.isWhitespace).map(String.init)
                lister = words.first.map { listers.contains(($0 as NSString).lastPathComponent) } ?? false
                // the command's own arguments (`open notes.md`): files too, never its flags
                for w in words.dropFirst() where !w.hasPrefix("-") {
                    let wasLister = lister
                    lister = false
                    add(w, folderMark: false)
                    lister = wasLister
                }
                continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.range(of: #"^total \d+"#, options: .regularExpression) != nil { continue }
            let ns = line as NSString
            if let m = longListing.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                var name = ns.substring(with: m.range(at: 1))
                if let arrow = name.range(of: " -> ") { name = String(name[..<arrow.lowerBound]) }
                add(name, folderMark: line.hasPrefix("d"))
                continue
            }
            for w in line.split(whereSeparator: { $0.isWhitespace || TerminalText.borders.contains($0) }) {
                add(String(w), folderMark: false)
            }
        }
        return out
    }

    /// The command typed after a prompt on `line` (empty for a bare prompt), nil when `line` is not a prompt.
    public static func commandOnPrompt(_ line: String) -> String? { prompt(line)?.command }

    /// The folder a prompt line shows (as written, `~` kept) and the command typed after it; nil when not a prompt.
    public static func prompt(_ line: String) -> (folder: String?, command: String)? {
        let ns = line as NSString
        guard let m = promptCommand.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        func group(_ name: String) -> String? {
            let r = m.range(withName: name)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
        let cmd = group("cmd")?.trimmingCharacters(in: .whitespaces) ?? ""
        return (group("udir") ?? group("pdir"), cmd)
    }

    /// A word as a name: quotes, brackets, trailing punctuation, `:line:col`, and `ls -F` marks (`*@=|`) stripped.
    /// `slash` = it ended in `/` (a folder in `ls -F` / `ls -p`). Nil when it cannot be a file name.
    static func clean(_ raw: String, lister: Bool) -> (name: String, slash: Bool)? {
        var s = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`()[]{}<>,;"))
        if let eq = s.lastIndex(of: "="), !s.hasPrefix("/"), s.distance(from: s.startIndex, to: eq) > 0, !lister {
            s = String(s[s.index(after: eq)...])   // key=path
        }
        if let r = s.range(of: #":\d+(?::\d+)?:?$"#, options: .regularExpression) { s.removeSubrange(r) }   // grep path:12:3
        while let last = s.last, ".,;:!?".contains(last), s.count > 1, !s.hasSuffix("..") { s.removeLast() }
        if lister { while let last = s.last, "*@=|".contains(last) { s.removeLast() } }
        var slash = false
        while s.count > 1, s.hasSuffix("/") { s.removeLast(); slash = true }
        guard !s.isEmpty, s != ".", s != "..", !s.hasPrefix("-"), !s.contains("://"),
              s.range(of: #"\w"#, options: .regularExpression) != nil,
              s.range(of: #"^[\w.~@%+#/,=-]+$"#, options: .regularExpression) != nil,
              s.range(of: #"^\d+([.:,]\d+)*[KMGTB]?$"#, options: .regularExpression) == nil else { return nil }
        return (s, slash)
    }

    /// `a/./b/../c` → `a/c`, no trailing slash; symlinks are left alone.
    static func normalize(_ path: String) -> String {
        var parts: [Substring] = []
        for p in path.split(separator: "/", omittingEmptySubsequences: true) {
            if p == "." { continue }
            if p == "..", let last = parts.last, last != "..", last != "~" { parts.removeLast(); continue }
            parts.append(p)
        }
        let joined = parts.joined(separator: "/")
        return path.hasPrefix("/") ? "/" + joined : joined
    }
}

/// The picker's filter: words separated by spaces, all must hold. A word with `*`, `?` or `[` is a glob (`*.png`,
/// `**.png`, `docs/**/*.pdf`, `[A-Z]*`): without a `/` it matches the name, with one the whole path as shown, and `**`
/// crosses folders. `!word` drops what it matches. Any other word is a case-insensitive part of the path as shown.
/// Usage: `FileFilter.parse("*.pdf !draft").matches("docs/SHOWCASE.pdf")` → true
public struct FileFilter: Sendable, Equatable {
    public enum Term: Sendable, Equatable {
        case contains(String)
        case glob(pattern: String, wholePath: Bool, foldersOnly: Bool)
    }
    public var include: [Term] = []
    public var exclude: [Term] = []
    public var isEmpty: Bool { include.isEmpty && exclude.isEmpty }

    public static func parse(_ query: String) -> FileFilter {
        var f = FileFilter()
        for raw in query.split(whereSeparator: \.isWhitespace).map(String.init) {
            let negative = raw.hasPrefix("!")
            let word = negative ? String(raw.dropFirst()) : raw
            guard !word.isEmpty else { continue }
            let term: Term
            if word.contains(where: { "*?[".contains($0) }) {
                let foldersOnly = word.hasSuffix("/")
                let pat = foldersOnly ? String(word.dropLast()) : word
                term = .glob(pattern: pat, wholePath: pat.contains("/"), foldersOnly: foldersOnly)
            } else {
                term = .contains(word.lowercased())
            }
            if negative { f.exclude.append(term) } else { f.include.append(term) }
        }
        return f
    }

    /// True when `display` (a path as shown; folders end in `/`) passes every word.
    public func matches(_ display: String) -> Bool {
        include.allSatisfy { Self.hit($0, display) } && !exclude.contains { Self.hit($0, display) }
    }

    static func hit(_ term: Term, _ display: String) -> Bool {
        let isFolder = display.hasSuffix("/") && display.count > 1
        let path = isFolder ? String(display.dropLast()) : display
        switch term {
        case .contains(let s):
            return display.lowercased().contains(s)
        case .glob(let pattern, let wholePath, let foldersOnly):
            if foldersOnly && !isFolder { return false }
            let target = wholePath ? path : (path as NSString).lastPathComponent
            return Glob.matches(pattern, target)
        }
    }
}

/// Shell-style globs: `*` and `?` stay inside one folder, `**` crosses folders, `[abc]` / `[!a-z]` classes; case-insensitive.
/// Usage: `Glob.matches("docs/**/*.pdf", "docs/review/a.pdf")` → true
public enum Glob {
    public static func matches(_ pattern: String, _ text: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: "^" + regex(pattern) + "$", options: [.caseInsensitive]) else { return false }
        return re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    static func regex(_ pattern: String) -> String {
        var out = ""
        let c = Array(pattern)
        var i = 0
        while i < c.count {
            let ch = c[i]
            switch ch {
            case "*":
                if i + 1 < c.count, c[i + 1] == "*" {
                    if i + 2 < c.count, c[i + 2] == "/" { out += "(?:.*/)?"; i += 3; continue }   // **/ = any folders, or none
                    out += ".*"; i += 2; continue
                }
                out += "[^/]*"
            case "?": out += "[^/]"
            case "[":
                if let close = c[(i + 1)...].firstIndex(of: "]"), close > i + 1 {
                    var body = String(c[(i + 1)..<close])
                    if body.hasPrefix("!") { body = "^" + body.dropFirst() }
                    out += "[" + body.replacingOccurrences(of: "\\", with: "\\\\") + "]"
                    i = close + 1
                    continue
                }
                out += "\\["
            default:
                out += NSRegularExpression.escapedPattern(for: String(ch))
            }
            i += 1
        }
        return out
    }
}

/// The picker's state: every file on screen, the filter, the cursor (an index into what is shown) and the marks
/// (by file identity, so they survive filtering). Usage: `var m = FileMarks(files); m.query = "*.pdf"; m.toggleAllShown()`
public struct FileMarks: Sendable, Equatable {
    public private(set) var files: [ScreenFile]
    /// Marked file ids, in the order they were marked.
    public private(set) var marked: [String] = []
    public private(set) var cursor = 0
    public private(set) var shown: [ScreenFile]
    public var query = "" {
        didSet {
            guard query != oldValue else { return }
            let keep = current?.id
            refilter()
            // the cursor stays on the same file when it is still shown, else the top
            cursor = keep.flatMap { id in shown.firstIndex { $0.id == id } } ?? 0
        }
    }

    public init(_ files: [ScreenFile]) {
        var seen = Set<String>()
        self.files = files.filter { seen.insert($0.id).inserted }
        self.shown = self.files
    }

    public var current: ScreenFile? { shown.indices.contains(cursor) ? shown[cursor] : nil }
    public func isMarked(_ f: ScreenFile) -> Bool { marked.contains(f.id) }
    /// Marked files in marking order (also those the filter hides).
    public var markedFiles: [ScreenFile] {
        let byID = Dictionary(files.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return marked.compactMap { byID[$0] }
    }
    /// Marked files the current filter hides (shown in the footer, so they are never forgotten).
    public var hiddenMarkedCount: Int {
        let ids = Set(shown.map(\.id))
        return marked.filter { !ids.contains($0) }.count
    }

    /// Space / Tab: flip the mark on the row under the cursor (the row as shown), then step down (never wrapping).
    public mutating func toggleCurrent(advance: Int = 1) {
        guard let f = current else { return }
        if let i = marked.firstIndex(of: f.id) { marked.remove(at: i) } else { marked.append(f.id) }
        if advance != 0, !shown.isEmpty { cursor = min(max(cursor + advance, 0), shown.count - 1) }
    }

    /// ⌃A: mark every row shown; when all shown are marked already, unmark just those. Hidden marks are left alone.
    /// `markable`: rows ⌃A may take (Upload leaves FILE SETS rows and missing files to Space / →).
    /// A folder row is left out when a row shown inside it is taken too: marking both sent every file twice (the folder
    /// copies its contents, then each file again). Space still marks such a folder on purpose.
    public mutating func toggleAllShown(where markable: (ScreenFile) -> Bool = { _ in true }) {
        let rows = shown.filter(markable)
        let ids = rows.filter { f in
            guard f.isFolder else { return true }
            let prefix = f.path.hasSuffix("/") ? f.path : f.path + "/"
            return !rows.contains { $0.id != f.id && $0.host == f.host && $0.path.hasPrefix(prefix) }
        }.map(\.id)
        guard !ids.isEmpty else { return }
        if ids.allSatisfy(marked.contains) {
            let drop = Set(ids)
            marked.removeAll { drop.contains($0) }
        } else {
            for id in ids where !marked.contains(id) { marked.append(id) }
        }
    }

    public mutating func clearMarks() { marked.removeAll() }

    /// Takes these ids off the marks (set rows and missing files after ⌃A: the basket decides for them).
    public mutating func unmark(_ ids: Set<String>) { marked.removeAll { ids.contains($0) } }

    /// Marks again the files of `ids` that this screen shows (marks kept from before, UI audit F2), in their order.
    /// Returns how many came back.
    @discardableResult
    public mutating func restore(_ ids: [String]) -> Int {
        let present = Set(files.map(\.id))
        let back = ids.filter { present.contains($0) && !marked.contains($0) }
        marked.append(contentsOf: back)
        return back.count
    }

    /// Moves the cursor (moves wrap, pages and jumps clamp); false when the intent is not a move or nothing is shown.
    @discardableResult
    public mutating func move(_ intent: NavigationIntent) -> Bool {
        guard let i = ListCursor.index(for: intent, from: cursor, count: shown.count) else { return false }
        cursor = i
        return true
    }

    public mutating func setCursor(_ i: Int) {
        guard shown.indices.contains(i) else { return }
        cursor = i
    }

    private mutating func refilter() {
        let f = FileFilter.parse(query)
        shown = f.isEmpty ? files : files.filter { f.matches($0.display) }
    }
}

/// Marks kept per folder for the session (UI audit F2, Q2 = a): leaving Mark files on screen / SCP local → remote
/// (Esc, a click away, an upload) keeps them; reopening in the same folder (`/Users/me/src`, or `host:/srv/x` in an ssh
/// pane) marks them again; saving them to a set clears that folder. Memory only: an app restart forgets them.
/// Usage: `kept.keep(marks, folder: f)` … `let n = kept.restore(into: &fresh, folder: f)`
public struct KeptMarks: Sendable, Equatable {
    private var byFolder: [String: [String]] = [:]

    public init() {}

    /// Remembers the marks for `folder`. Kept marks of files this screen doesn't show (scrolled away) stay kept.
    public mutating func keep(_ marks: FileMarks, folder: String?) {
        guard let folder else { return }
        let onScreen = Set(marks.files.map(\.id))
        let offScreen = (byFolder[folder] ?? []).filter { !onScreen.contains($0) && !marks.marked.contains($0) }
        let all = marks.marked + offScreen
        byFolder[folder] = all.isEmpty ? nil : all
    }

    /// Saved to a set: that folder starts empty next time.
    public mutating func clear(folder: String?) {
        if let folder { byFolder[folder] = nil }
    }

    public func ids(folder: String?) -> [String] { folder.flatMap { byFolder[$0] } ?? [] }

    /// Marks again, in `marks`, what was kept for `folder` and is on screen. Returns how many came back.
    @discardableResult
    public func restore(into marks: inout FileMarks, folder: String?) -> Int {
        marks.restore(ids(folder: folder))
    }
}
