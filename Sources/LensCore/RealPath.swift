import Foundation

/// What the file system says about one path (injected, so the rules are tested without a disk).
public struct RealPathStat: Equatable, Sendable {
    public var isDirectory: Bool
    public var modified: Date?
    public var readable: Bool
    public init(isDirectory: Bool, modified: Date? = nil, readable: Bool = true) {
        self.isDirectory = isDirectory; self.modified = modified; self.readable = readable
    }
}

/// One name in a folder listing, with the kind the directory entry itself carries (no stat of the child).
public struct RealPathEntry: Equatable, Sendable {
    public var name: String
    public var isDirectory: Bool
    public init(name: String, isDirectory: Bool) { self.name = name; self.isDirectory = isDirectory }
}

/// The reads the lookup needs. `disk` is the real one: call it off the main thread (a network or sshfs mount can hang; `RealPathQueue`).
public struct RealPathFS: Sendable {
    public var stat: @Sendable (String) -> RealPathStat?
    /// the names inside a folder (nil = not a folder / not readable)
    public var children: @Sendable (String) -> [String]?
    /// Names with their entry type, read from the directory alone. When set, a folder listing never stats a child (one dead mount in
    /// `/Volumes` or `~` cannot take the other rows with it); the children then have no date. nil = `children` + a stat each.
    public var entries: (@Sendable (String) -> [RealPathEntry]?)?
    public init(stat: @escaping @Sendable (String) -> RealPathStat?, children: @escaping @Sendable (String) -> [String]?,
                entries: (@Sendable (String) -> [RealPathEntry]?)? = nil) {
        self.stat = stat; self.children = children; self.entries = entries
    }

    public static let disk = RealPathFS(stat: diskStat, children: { try? FileManager.default.contentsOfDirectory(atPath: $0) }, entries: diskEntries)
}

/// readdir: the name and `d_type` of each entry, no stat. A link or an unknown type counts as a file (it still opens).
private func diskEntries(_ path: String) -> [RealPathEntry]? {
    guard let d = opendir(path) else { return nil }
    defer { closedir(d) }
    var out: [RealPathEntry] = []
    while let e = readdir(d) {
        let name = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
        if name == "." || name == ".." { continue }
        out.append(RealPathEntry(name: name, isDirectory: e.pointee.d_type == UInt8(DT_DIR)))
    }
    return out
}

private func diskStat(_ path: String) -> RealPathStat? {
    var s = Darwin.stat()
    if stat(path, &s) == 0 {
        let dir = (s.st_mode & S_IFMT) == S_IFDIR
        let mod = Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec) + Double(s.st_mtimespec.tv_nsec) / 1e9)
        return RealPathStat(isDirectory: dir, modified: mod, readable: access(path, R_OK) == 0)
    }
    var l = Darwin.stat()
    if lstat(path, &l) == 0 {   // a dangling link is there, it just opens nothing
        return RealPathStat(isDirectory: false, modified: Date(timeIntervalSince1970: Double(l.st_mtimespec.tv_sec)), readable: false)
    }
    return nil
}

/// "If it's an absolute path, and it's a real path, show me the file": the Recent Files filter typed as a path (`/…`, `~`, `~/…`,
/// pasted with quotes, `\ `, `file://`, `:line:col`) finds the file whatever the watcher recorded.
/// Usage: `RealPath.lookup("'~/a b.txt':12", home: "/Users/me", fs: .disk)` → `.found(hit, children: [])`
public enum RealPath {
    public static let childCap = 50

    public struct Hit: Equatable, Sendable {
        public var path: String
        public var isDirectory: Bool
        public var modified: Date?
        public var readable: Bool
        public var line: Int?
        public var column: Int?
    }

    public enum Lookup: Equatable, Sendable {
        /// the query is not a path: the normal filter
        case notAPath
        /// a path with nothing at it (and no parent to narrow down in)
        case missing
        /// the file or folder; a folder lists its direct children by name
        case found(Hit, children: [Hit])
        /// not there, but its parent is: the children of the parent that match what is typed
        case partial([Hit])
        /// no answer yet after `slowAfter` seconds (a hung drive); a late answer replaces it
        case slow
    }

    struct Candidate: Equatable { var path: String; var line: Int?; var column: Int? }

    /// The text forms of what was pasted, literal first: trimmed, unquoted, unescaped, a `file://` URL decoded.
    static func forms(_ query: String) -> [String] {
        let t = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        var out = [t]
        func add(_ s: String) { if !s.isEmpty, !out.contains(s) { out.append(s) } }
        var cur = t
        // 'path':12 — the line suffix sits outside the quotes
        if let q = t.first, q == "'" || q == "\"", let close = t.dropFirst().lastIndex(of: q), close != t.startIndex,
           case let rest = String(t[t.index(after: close)...]), rest.hasPrefix(":"), rest.dropFirst().allSatisfy({ $0.isNumber || $0 == ":" }) {
            add(String(t[t.index(after: t.startIndex)..<close]) + rest)
        }
        if cur.count >= 2, let f = cur.first, f == cur.last, f == "'" || f == "\"" || f == "`" {
            cur = String(cur.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            add(cur)
        }
        if cur.contains("\\") {
            var s = "", esc = false
            for ch in cur { if esc { s.append(ch); esc = false } else if ch == "\\" { esc = true } else { s.append(ch) } }
            if esc { s.append("\\") }
            cur = s
            add(cur)
        }
        if cur.lowercased().hasPrefix("file://") {
            var rest = String(cur.dropFirst(7))
            if rest.lowercased().hasPrefix("localhost/") { rest = String(rest.dropFirst(9)) }
            if let d = rest.removingPercentEncoding { add(d) } else { add(rest) }
        }
        return out
    }

    static func isPathForm(_ s: String) -> Bool { s.hasPrefix("/") || s == "~" || s.hasPrefix("~/") }

    /// Every path worth trying, literal first (a real name with `:` or a quote in it wins over the cleaned reading).
    static func candidates(_ query: String, home: String) -> [Candidate] {
        var out: [Candidate] = []
        func add(_ c: Candidate) { if !out.contains(c) { out.append(c) } }
        for f in forms(query) where isPathForm(f) {
            let p = f == "~" ? home : f.hasPrefix("~/") ? home + String(f.dropFirst(1)) : f
            add(Candidate(path: p))
            func noSlash(_ s: String) -> String { var s = s; while s.count > 1, s.hasSuffix("/") { s.removeLast() }; return s }
            add(Candidate(path: noSlash(p)))
            // trailing :line or :line:col
            let parts = p.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            var nums: [Int] = []
            var k = parts.count
            while k > 1, nums.count < 2, let n = Int(parts[k - 1]), n >= 0, !parts[k - 1].isEmpty, parts[k - 1].allSatisfy(\.isNumber) { nums.insert(n, at: 0); k -= 1 }
            if !nums.isEmpty {
                add(Candidate(path: noSlash(parts[0..<k].joined(separator: ":")), line: nums[0], column: nums.count > 1 ? nums[1] : nil))
            }
        }
        return out
    }

    /// The filter reads as an absolute path (after trimming and unquoting): worth a look at the disk.
    public static func looksLikePath(_ query: String) -> Bool { forms(query).contains(where: isPathForm) }

    public static func lookup(_ query: String, home: String = NSHomeDirectory(), fs: RealPathFS) -> Lookup {
        let cands = candidates(query, home: home)
        guard !cands.isEmpty else { return .notAPath }
        for c in cands {
            guard let st = fs.stat(c.path) else { continue }
            let hit = Hit(path: c.path, isDirectory: st.isDirectory, modified: st.modified, readable: st.readable, line: c.line, column: c.column)
            guard st.isDirectory, st.readable else { return .found(hit, children: []) }
            let list = listing(c.path, fs: fs) ?? []
            return .found(hit, children: hits(in: c.path, list: Array(list.sorted(by: byName).prefix(childCap)), fs: fs))
        }
        // nothing there: a partly typed name narrows its parent's children
        guard let last = cands.last else { return .missing }
        let ns = last.path as NSString
        let leaf = ns.lastPathComponent
        let parent = ns.deletingLastPathComponent
        guard !leaf.isEmpty, leaf != "/", parent.hasPrefix("/"), let ps = fs.stat(parent), ps.isDirectory, let all = listing(parent, fs: fs) else { return .missing }
        let l = leaf.lowercased()
        let sorted = all.sorted(by: byName)
        var m = sorted.filter { $0.name.lowercased().hasPrefix(l) }
        if m.isEmpty { m = sorted.filter { $0.name.lowercased().contains(l) } }
        guard !m.isEmpty else { return .missing }
        return .partial(hits(in: parent, list: Array(m.prefix(childCap)), fs: fs))
    }

    /// A folder's names; `kind` is nil when only the name is known (then `hits` has to stat it).
    struct Listed: Equatable { var name: String; var kind: Bool? }

    private static func byName(_ a: Listed, _ b: Listed) -> Bool { a.name.localizedStandardCompare(b.name) == .orderedAscending }

    private static func listing(_ dir: String, fs: RealPathFS) -> [Listed]? {
        if let entries = fs.entries { return entries(dir)?.map { Listed(name: $0.name, kind: $0.isDirectory) } }
        return fs.children(dir)?.map { Listed(name: $0, kind: nil) }
    }

    private static func hits(in dir: String, list: [Listed], fs: RealPathFS) -> [Hit] {
        let base = dir == "/" ? "" : dir
        return list.compactMap { n in
            let p = base + "/" + n.name
            if let isDir = n.kind { return Hit(path: p, isDirectory: isDir, modified: nil, readable: true) }   // from the entry type: no stat
            guard let st = fs.stat(p) else { return nil }
            return Hit(path: p, isDirectory: st.isDirectory, modified: st.modified, readable: st.readable)
        }
    }

    /// The Tools filter is an absolute path and the disk has something for it: the palette moves to Recent Files with the same text.
    /// Not a lone `/` or `~` (they are text on Tools, and would match everything).
    public static func shouldOpenInRecentFiles(query: String, lookup: Lookup) -> Bool {
        guard looksLikePath(query) else { return false }
        let t = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if t == "/" || t == "~" { return false }
        switch lookup {
        case .found, .partial: return true
        case .notAPath, .missing, .slow: return false
        }
    }

    /// What ⏎ does while the filter is a typed path: open a real one, close on a wrong one, wait while the disk hasn't answered.
    public enum Enter: Equatable, Sendable { case normal, open, close, wait }

    /// - lookup: the answer for this very filter (nil = none yet)
    /// - movedInList: ↑ ↓ put the cursor on a row the user can see, so a half-typed path keeps what ⏎ does on that row
    public static func enter(query: String, lookup: Lookup?, movedInList: Bool) -> Enter {
        guard looksLikePath(query) else { return .normal }
        switch lookup {
        case nil, .slow: return .wait
        case .found: return .open
        case .missing, .partial: return movedInList ? .normal : .close
        case .notAPath: return .normal
        }
    }

    /// After this long without an answer the list says `stillLookingNote`.
    public static let slowAfter: TimeInterval = 2

    public static let missingNote = "No file at that path"
    public static let stillLookingNote = "Still looking: that drive isn't answering"
}
