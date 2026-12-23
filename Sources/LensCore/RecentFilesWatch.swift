import Foundation
import CoreServices

/// Why a file is in the Recent list. Raw values are what `recent.json` stores and what the list shows.
public enum RecentWhy: String, Codable, Sendable, CaseIterable {
    case created, modified, downloaded, copied, screenshot, filefast
}

/// One row of the Recent list. `source` is where a download came from ("Safari · example.com", "AirDrop").
public struct RecentEntry: Codable, Sendable, Equatable {
    public var path: String
    public var at: Double
    public var why: RecentWhy
    public var source: String?
    /// A bulk drop shown as one row: `path` is its folder, `count` the files inside (nil = an ordinary file).
    public var count: Int?
    public init(path: String, at: Double, why: RecentWhy, source: String? = nil, count: Int? = nil) {
        self.path = path; self.at = at; self.why = why; self.source = source; self.count = count
    }
    public var date: Date { Date(timeIntervalSince1970: at) }
}

/// The FSEvents item flags the ledger reads (values from `FSEvents.h`; a test checks them against CoreServices).
public struct RecentFlags: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let created = RecentFlags(rawValue: 0x100)
    public static let removed = RecentFlags(rawValue: 0x200)
    public static let renamed = RecentFlags(rawValue: 0x800)
    public static let modified = RecentFlags(rawValue: 0x1000)
    public static let isFile = RecentFlags(rawValue: 0x10000)
    public static let isDir = RecentFlags(rawValue: 0x20000)
}

/// Which paths never show up: Bansho's `config/paths.ignore` as defaults, plus `[recent] ignore = [...]`.
/// A pattern ending in `/` names a folder anywhere in the path (`build/`); any other is an `fnmatch` pattern tried on the
/// whole path and on the file name, or a path prefix (`~/Music/Music`).
/// Usage: `RecentIgnore(patterns: RecentIgnore.defaults + ["*.psd"]).ignores("/Users/me/a.psd")` → true
public struct RecentIgnore: Sendable, Equatable {
    public var patterns: [String]
    public init(patterns: [String] = RecentIgnore.defaults) {
        self.patterns = patterns.map { ($0 as NSString).expandingTildeInPath == $0 ? $0 : ($0 as NSString).expandingTildeInPath + ($0.hasSuffix("/") ? "/" : "") }
            .filter { !$0.isEmpty }
    }

    /// Bansho's `config/paths.ignore` (copied 2026-12-11).
    public static let defaults: [String] = [
        "*.pyc", "*.pyo", "*.o", "*.obj", "*.class", "*.so", "*.dylib", "*.a", "*.d", "*.swiftmodule", "*.swiftdeps", "*.swiftdoc",
        "*.swp", "*.swo", "*~", "~$*", ".DS_Store", "*.tmp", "*.temp", "*.bak", "*.orig",
        "*.crdownload", "*.part", "*.partial", "*.download",
        "*.plist", "*.log", "*.lock", "*.pid", "*.sqlite", "*.sqlite-journal", "*.db-journal",
        "build/", "dist/", "target/", "out/", ".build/", ".cache/", "__pycache__/", "node_modules/", "vendor/", "coverage/", ".venv/", "venv/",
    ]

    public func ignores(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        let comps = (path as NSString).pathComponents.dropFirst()
        for g in patterns {
            if g.hasSuffix("/") {
                let dir = String(g.dropLast())
                if dir.hasPrefix("/") { if path == dir || path.hasPrefix(g) { return true } }
                else if comps.dropLast().contains(where: { fnmatch(dir, $0, 0) == 0 }) { return true }
            } else if fnmatch(g, path, 0) == 0 || fnmatch(g, name, 0) == 0 || path.hasPrefix(g) {
                return true
            }
        }
        return false
    }
}

/// A bulk drop (unzip, checkout, build output) kept as ONE row for its folder: "2,100 files in …/folder".
/// A burst is `minFiles` or more new or changed files (never downloads, screenshots or Lens's own files) whose dates chain with
/// gaps of at most `gap` seconds, under one folder; files saved one by one never reach it.
public struct RecentBurst: Codable, Equatable, Sendable {
    public static let minFiles = 25
    public static let gap = 5.0
    /// a later batch of the same folder joins a burst up to this long after its newest file (a slow unzip pauses)
    public static let joinGap = 30.0
    static let eligible: Set<RecentWhy> = [.created, .modified, .copied]

    public var folder: String
    public var count: Int
    public var since: Double
    public var at: Double
    public var why: RecentWhy

    /// Is `path` one more file of this drop?
    func covers(_ path: String, at t: Double) -> Bool {
        RecentLedger.under(path, folder) && path != folder && t >= since - Self.gap && t <= at + Self.joinGap
    }

    /// The deepest folder (below `home`) holding at least 80% of the most any folder holds; nil when none holds `minFiles`.
    static func folder(of paths: [String], home: String) -> String? {
        var n: [String: Int] = [:]
        for p in paths {
            var dir = (p as NSString).deletingLastPathComponent
            while dir.count > 1, dir != home, dir != "/private/tmp", dir.hasPrefix("/") { n[dir, default: 0] += 1; dir = (dir as NSString).deletingLastPathComponent }
        }
        guard let most = n.values.max(), most >= minFiles else { return nil }
        // the deepest folder that still holds (nearly) all of them: the unzip's own folder, not the Downloads above it
        return n.filter { Double($0.value) >= Double(most) * 0.8 && $0.value >= minFiles }.max { $0.key.count < $1.key.count }?.key
    }
}

/// The pure half of ⌘F: which of Spotlight's paths are shown, and in what order.
public enum RecentSearch {
    /// Kept by the ledger's search rules and by the filter, newest first (ties by path), at most `searchCap`; `total` = how many matched.
    /// `entry` reads a file from disk (nil = not a regular file). At most 5,000 candidates are looked at.
    static func rank(_ paths: [String], filter f: FileFilter, ledger l: RecentLedger, entry: (String) -> RecentEntry?) -> (top: [RecentEntry], total: Int) {
        var seen = Set<String>(), found: [RecentEntry] = []
        for p in paths {
            let r = RecentLedger.real(p)
            guard seen.insert(r).inserted, l.searchKeep(r), f.isEmpty || f.matches(PathDisplay(r, home: l.home).full) else { continue }
            if let e = entry(r) { found.append(e) }
            if found.count >= 5000 { break }
        }
        found.sort { $0.at != $1.at ? $0.at > $1.at : $0.path < $1.path }
        return (Array(found.prefix(RecentFilesWatch.searchCap)), found.count)
    }
}

/// What the ledger asks the disk (injected so the pure rules can be tested without events or xattrs).
public struct RecentEnv: Sendable {
    /// Exists with exactly this spelling (a case-only rename must not keep the old name alive).
    public var present: @Sendable (String) -> Bool
    /// The download origin of a file (quarantine / where-from): "Safari · example.com", "AirDrop"; nil = not downloaded.
    public var origin: @Sendable (String) -> String?
    /// When the file last changed (newest of modified / created), for events replayed from the FSEvents journal: they happened earlier than "now".
    public var stamp: @Sendable (String) -> Double?
    public init(present: @escaping @Sendable (String) -> Bool, origin: @escaping @Sendable (String) -> String?,
                stamp: @escaping @Sendable (String) -> Double? = { _ in nil }) {
        self.present = present; self.origin = origin; self.stamp = stamp
    }
    public static let live = RecentEnv(present: RecentFilesWatch.present, origin: RecentFilesWatch.origin, stamp: RecentFilesWatch.stamp)
}

/// The list itself: every rule, no threads and no FSEvents (`RecentFilesWatch` feeds it). Items are keyed by path;
/// a rename takes the entry along (paired by inode), a folder rename takes everything inside it.
/// Usage: `var l = RecentLedger(home: NSHomeDirectory()); l.handle([.init(path: p, flags: [.created, .isFile], id: 7)], now: t)`
public struct RecentLedger: Sendable {
    public struct Event: Sendable, Equatable {
        public var path: String
        public var flags: RecentFlags
        public var id: UInt64?
        /// came from the journal replay (the file changed earlier than now)
        public var replay: Bool
        public init(path: String, flags: RecentFlags, id: UInt64? = nil, replay: Bool = false) { self.path = path; self.flags = flags; self.id = id; self.replay = replay }
    }

    struct Item: Equatable { var at: Double; var why: RecentWhy; var source: String? }
    struct Departed { var at: Double; var items: [String: Item]; var path: String }

    public let home: String
    public var ignore: RecentIgnore
    /// Folders whose new files are screenshots (the Hyper+X history, the macOS screenshot folder).
    public var screenshotDirs: [String]
    public var limit: Int
    /// `[recent] include`: dot folders (any folders) that show even when they are not git repos; `~` expanded.
    public var includeDirs: [String] = []
    /// `$TMPDIR` (real path, no trailing slash): document types only.
    public var tmpDir: String
    /// Is this hidden folder a git repo? (`dir/.git` exists); injected so tests need no disk.
    public var repoCheck: @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0 + "/.git") }
    // what recent.json keeps besides the entries
    public var lastEventId: UInt64?
    /// the last time the watcher was alive (a heartbeat every minute): the start of a gap when the journal cannot be replayed
    public var aliveAt: Double?
    public var lastCheck: Double?
    public var misses = 0
    public var coverageSince: Double?
    public var gap: RecentGap?
    public var volume: String?
    var forgotten: [String] = []
    /// Bulk drops (unzip, checkout, build output) kept as one row each: the files are not in `items`.
    var bursts: [RecentBurst] = []
    /// Files that were in the list and were pushed out (cap or burst): the Spotlight cross-check never brings them back.
    var evicted: Set<String> = []
    var items: [String: Item] = [:]
    var departed: [UInt64: Departed] = [:]

    public init(home: String, ignore: RecentIgnore = RecentIgnore(), screenshotDirs: [String] = [], limit: Int = 200, tmpDir: String? = nil) {
        self.home = home; self.ignore = ignore; self.screenshotDirs = screenshotDirs; self.limit = max(20, limit)
        self.tmpDir = tmpDir ?? Self.realTmpDir()
    }

    /// `$TMPDIR` as FSEvents spells it (`/private/var/folders/…/T`), without the trailing slash.
    public static func realTmpDir() -> String {
        var d = NSTemporaryDirectory()
        if let r = realpath(d, nil) { d = String(cString: r); free(r) }
        while d.count > 1, d.hasSuffix("/") { d.removeLast() }
        return d
    }

    // MARK: scope and rules

    /// The folder under `~/Library` that is kept: the cloud providers (OneDrive, Dropbox, Google Drive …). iCloud Drive
    /// (`~/Library/Mobile Documents`) is not: nothing from it is used, so it is never scanned, listed or cross-checked.
    public var cloudRoots: [String] { [home + "/Library/CloudStorage"] }
    /// iCloud Drive: excluded from the FSEvents stream and dropped from the callback before anything else looks at it.
    public var iCloudRoot: String { home + "/Library/Mobile Documents" }

    /// Folders outside the plain `~` rule that are watched on purpose: the cloud roots, the screenshot folders (Lens's history
    /// folder lives in `~/Library`), `[recent] include`.
    var extraRoots: [String] { cloudRoots + screenshotDirs.filter { !$0.isEmpty } + includeDirs }

    static func under(_ p: String, _ root: String) -> Bool { p == root || p.hasPrefix(root.hasSuffix("/") ? root : root + "/") }

    /// Inside `~` (not `~/Library` except the cloud folders, not `~/Files`, the sshfs mount whose stat() can block forever),
    /// `/private/tmp`, `$TMPDIR`, or one of the folders watched on purpose (`extraRoots`).
    public func inScope(_ p: String) -> Bool {
        if extraRoots.contains(where: { Self.under(p, $0) }) { return true }
        if p.hasPrefix(home + "/") { return !p.hasPrefix(home + "/Library/") && !p.hasPrefix(home + "/Files/") }
        if !tmpDir.isEmpty, p.hasPrefix(tmpDir + "/") { return true }
        return p.hasPrefix("/private/tmp/")
    }

    static let noiseDirs: Set<String> = ["node_modules", "DerivedData", "__pycache__", "site-packages", "Pods", "venv", "Caches", "CachedData", "logs", "xcuserdata"]
    static let packageExts: Set<String> = ["photoslibrary", "photolibrary", "migratedphotolibrary", "aplibrary", "musiclibrary", "tvlibrary", "app", "bundle", "framework", "plugin", "kext", "xcarchive", "xcodeproj", "xcworkspace", "playground", "sparsebundle", "photobooth"]
    static let noiseExts: Set<String> = ["crdownload", "part", "download", "partial", "swp", "swo", "swx", "tmp", "lock", "pid", "sock", "socket", "db-journal", "db-wal", "db-shm", "sqlite-journal", "sqlite-wal", "sqlite-shm"]
    /// hidden folders that never show, even inside a repo or an include (`.git`, caches, package stores)
    static let hiddenNoise: Set<String> = [".git", ".cache", ".build", ".Trash", ".npm", ".gradle", ".cargo", ".rustup", ".venv", ".tox", ".mypy_cache", ".pytest_cache", ".next", ".svn", ".hg", ".idea", ".vscode", ".swiftpm", ".DS_Store", ".Spotlight-V100", ".fseventsd", ".TemporaryItems", ".localized"]
    /// what `$TMPDIR` lists: documents only (the rest is app scratch)
    public static let tmpDocTypes: Set<String> = ["pdf", "docx", "xlsx", "pptx", "png", "jpg", "jpeg", "heic", "csv", "zip", "md", "txt"]

    /// Cloud providers' scratch and conflict copies: `.tmp.driveupload`, `(conflicted copy …)`, `desktop.ini`, `~$` locks, `.icloud` placeholders.
    public static func isProviderJunk(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains(" (conflicted copy") || n.contains("(case conflict") || n.hasSuffix(".odtmp") || n.hasSuffix(".icloud")
            || n.contains(".tmp.drive") || n == "desktop.ini" || n.hasPrefix("icon\r") || n.hasPrefix(".dropbox") || n.hasPrefix("~$") || n.hasPrefix("~wrl")
    }

    /// Is `dir` (an absolute hidden folder) one the user listed?
    func isIncluded(_ dir: String) -> Bool { includeDirs.contains { Self.under(dir, $0) } }

    /// In scope, no hidden folder (unless it is a git repo, listed in `[recent] include`, or inside one that is), no noise folder,
    /// not a package, not an editor temp file, not a cloud provider's scratch file, `$TMPDIR` only for documents, not in the
    /// ignore list (`ignored: false` skips that last rule: ⌘F name search).
    public func keep(_ p: String, ignored: Bool = true) -> Bool {
        guard inScope(p) else { return false }
        let comps = (p as NSString).pathComponents
        var cur = ""
        var inDot = false
        let listed = isIncluded(p)   // under a folder `[recent] include` names: its hidden folders (`~/.config/nvim`) are fine
        for (i, c) in comps.enumerated().dropFirst() {
            cur += "/" + c
            if c.hasPrefix(".") {
                if i == comps.count - 1 || Self.hiddenNoise.contains(c) { return false }   // a dotfile itself never shows
                guard inDot || listed || repoCheck(cur) else { return false }
                inDot = true
            } else if Self.noiseDirs.contains(c) || c == "Photo Booth Library" || Self.packageExts.contains((c as NSString).pathExtension.lowercased()) {
                return false
            }
        }
        if p.hasPrefix(home + "/Music/Music/") { return false }
        let name = comps.last ?? ""
        let ext = (name as NSString).pathExtension.lowercased()
        if Self.noiseExts.contains(ext) || name.hasSuffix("~") || name == "4913" { return false }
        if cloudRoots.contains(where: { Self.under(p, $0) }), Self.isProviderJunk(name) { return false }
        if !tmpDir.isEmpty, p.hasPrefix(tmpDir + "/") {
            guard Self.tmpDocTypes.contains(ext) else { return false }
            let top = (p.dropFirst(tmpDir.count + 1)).split(separator: "/").first.map(String.init) ?? ""
            if ["com.apple", "claude", "TemporaryItems", "NSIRD", "lens", "cvm"].contains(where: top.hasPrefix) { return false }
        }
        if p.hasPrefix("/private/tmp/"), !p.hasPrefix(home + "/") {
            let top = comps.count > 3 ? comps[3] : ""
            if ["com.apple", "claude", "tmp", "ws-", "bansho", "lens", "jira-poll"].contains(where: top.hasPrefix) { return false }
        }
        return !ignored || !ignore.ignores(p)
    }

    /// ⌘F's rules: `keep` without the ignore list, and no hidden folder or file below `~`, no build / dist / vendor-style folder.
    public func searchKeep(_ p: String) -> Bool {
        guard keep(p, ignored: false) else { return false }
        let skip = Set(RecentIgnore.defaults.filter { $0.hasSuffix("/") && !$0.hasPrefix("/") }.map { String($0.dropLast()) })
        let rel = p.hasPrefix(home + "/") ? String(p.dropFirst(home.count + 1)) : p
        let parts = (rel as NSString).pathComponents
        return !parts.contains { $0.hasPrefix(".") } && !parts.dropLast().contains { skip.contains($0) }
    }

    /// `/tmp/x` → `/private/tmp/x` (FSEvents reports the short form).
    static func real(_ p: String) -> String { p.hasPrefix("/tmp/") ? "/private" + p : p }

    /// The first rule that fits: a download (quarantine), a screenshot, moved in from another folder, new; an old
    /// entry edited later is `modified`, a downloaded / screenshot / filefast one keeps its why.
    static func why(path: String, created: Bool, renamed: Bool, origin: String?, existing: Item?, movedIn: Bool,
                    screenshotDirs: [String], now: Double) -> RecentWhy {
        let name = (path as NSString).lastPathComponent
        let folder = (path as NSString).deletingLastPathComponent
        if created || renamed {
            if origin != nil { return .downloaded }
            if name.hasPrefix("Screenshot ") || name.hasPrefix("Screen Shot ") || screenshotDirs.contains(folder) { return .screenshot }
            if movedIn { return .copied }
            if let e = existing, !created { return e.why == .created && now - e.at > 600 ? .modified : e.why }
            return .created
        }
        guard let e = existing else { return .modified }
        switch e.why {
        case .created, .copied: return now - e.at > 600 ? .modified : e.why
        default: return e.why
        }
    }

    // MARK: events

    /// Applies one FSEvents batch. Returns true when the list changed.
    @discardableResult
    public mutating func handle(_ events: [Event], now: Double, env: RecentEnv = .live) -> Bool {
        departed = departed.filter { now - $0.value.at < 10 }
        var touched = false
        for ev in events {
            let p = Self.real(ev.path)
            guard inScope(p) else { continue }
            let f = ev.flags
            if !f.isDisjoint(with: [.removed, .renamed]), !env.present(p) {
                let gone = take(p)
                if !gone.isEmpty { touched = true }
                if let id = ev.id, f.contains(.renamed) { departed[id] = Departed(at: now, items: gone, path: p) }
                continue
            }
            let isFile = f.contains(.isFile), isDir = f.contains(.isDir)
            let created = f.contains(.created), renamed = f.contains(.renamed), modified = f.contains(.modified)
            guard (isFile && (created || renamed || modified)) || (isDir && (created || renamed)),
                  keep(p), env.present(p) else { continue }
            let at = ev.replay ? min(now, env.stamp(p) ?? now) : now   // a replayed event happened when the file changed, not now
            var item = items[p] ?? Item(at: at, why: .created, source: nil)
            let existing = items[p]
            item.at = max(at, existing?.at ?? 0)
            var origin: String?
            if created || renamed { origin = env.origin(p) }   // quarantine is set at creation or the download's rename: no syscalls on plain edits
            var movedIn = false
            var carried: Departed?
            if renamed, let id = ev.id, let was = departed.removeValue(forKey: id) {
                carried = was
                let own = was.items[""]
                movedIn = (was.path as NSString).deletingLastPathComponent != (p as NSString).deletingLastPathComponent && own == nil
                if existing == nil, let own { item.why = own.why; item.source = own.source }
                for (suffix, it) in was.items where !suffix.isEmpty { put(p + suffix, it) }
            }
            if let o = origin { item.source = o }
            let derived = Self.why(path: p, created: created, renamed: renamed && carried?.items[""] == nil, origin: origin,
                                   existing: existing ?? carried?.items[""], movedIn: movedIn, screenshotDirs: screenshotDirs, now: at)
            // a paired rename of something we know keeps its why (renaming a download is still a download)
            item.why = (carried?.items[""] != nil && origin == nil) ? carried!.items[""]!.why : derived
            items[p] = item
            touched = true
        }
        if touched { trim() }
        return touched
    }

    /// A change Lens made itself (FSEvents' IgnoreSelf hides it): a new file (`old == nil`, `why`) or a rename, which
    /// takes the entry along so the row keeps its place.
    public mutating func ownChange(old: String?, new: String, why: RecentWhy = .created, now: Double, env: RecentEnv = .live) {
        let new = Self.real(new)
        var carried = false
        if let old {
            let gone = take(Self.real(old))
            for (suffix, it) in gone { put(new + suffix, it) }
            carried = !gone.isEmpty
        }
        if !carried, keep(new), env.present(new) { items[new] = Item(at: now, why: old == nil ? why : .modified, source: nil) }
        trim()
    }

    /// Rename of `p` under `old` → `new` (a folder rename moves what is inside).
    public static func rekeyed(_ p: String, from old: String, to new: String) -> String? {
        if p == old { return new }
        if p.hasPrefix(old + "/") { return new + p.dropFirst(old.count) }
        return nil
    }

    /// ⌘⌫ Forget: gone from the list, and the Spotlight cross-check does not bring it back.
    public mutating func forget(_ path: String) {
        let p = Self.real(path)
        _ = take(p)
        bursts.removeAll { $0.folder == p }
        forgotten.append(p)
        if forgotten.count > 300 { forgotten.removeFirst(forgotten.count - 300) }
    }

    /// Files Spotlight found that the ledger does not have (the cross-check, a gap fill). Returns the paths that were new
    /// (not forgotten, kept by the rules, never seen, not older than the oldest kept entry of a full list, not part of a burst);
    /// known ones only take a newer date.
    @discardableResult
    public mutating func addFound(_ found: [RecentEntry]) -> [RecentEntry] {
        var added: [RecentEntry] = []
        let floor = fullListFloor()
        for e in found where keep(e.path) && !forgotten.contains(e.path) {
            if let have = items[e.path] {
                if e.at > have.at { items[e.path]?.at = e.at }
                continue
            }
            if evicted.contains(e.path) || (floor.map { e.at < $0 } ?? false) || bursts.contains(where: { $0.covers(e.path, at: e.at) }) { continue }
            items[e.path] = Item(at: e.at, why: e.why, source: e.source)
            added.append(e)
        }
        if !added.isEmpty { trim() }
        return added
    }

    /// The date of the oldest entry the list keeps once it is full (nil while it has room): older files are never added again.
    func fullListFloor() -> Double? {
        guard items.count >= limit else { return nil }
        return items.values.map(\.at).sorted(by: >)[limit - 1]
    }

    mutating func take(_ p: String) -> [String: Item] {
        var gone: [String: Item] = [:]
        for (k, it) in items where k == p || k.hasPrefix(p + "/") { gone[String(k.dropFirst(p.count))] = it }
        for s in gone.keys { items[p + s] = nil }
        return gone
    }

    mutating func put(_ p: String, _ it: Item) {
        guard let have = items[p] else { items[p] = it; return }
        items[p] = Item(at: max(have.at, it.at), why: have.at >= it.at ? have.why : it.why, source: have.source ?? it.source)
    }

    mutating func trim() {
        collapseBursts()
        guard items.count > limit * 2 else { return }
        let sorted = items.sorted { $0.value.at > $1.value.at }
        for (k, _) in sorted.dropFirst(limit * 2) { evicted.insert(k) }
        if evicted.count > 20_000 { evicted = Set(sorted.dropFirst(limit * 2).map(\.key)) }
        items = Dictionary(uniqueKeysWithValues: sorted.prefix(limit * 2).map { ($0.key, $0.value) })
    }

    /// Moves every bulk drop out of `items` into `bursts` (see `RecentBurst`), so it never pushes the owner's own files out.
    mutating func collapseBursts() {
        let eligible = items.filter { RecentBurst.eligible.contains($0.value.why) }
        guard !eligible.isEmpty else { return }
        var moved: [String] = []
        // 1. files that belong to a burst already known (a long unzip arrives in several batches)
        var rest: [(path: String, at: Double)] = []
        for (p, it) in eligible {
            if let i = bursts.firstIndex(where: { $0.covers(p, at: it.at) }) {
                if !evicted.contains(p) { bursts[i].count += 1 }   // a file already counted that changed again is not counted twice
                bursts[i].since = min(bursts[i].since, it.at); bursts[i].at = max(bursts[i].at, it.at)
                moved.append(p)
            } else { rest.append((p, it.at)) }
        }
        // 2. new clusters: files within `RecentBurst.gap` seconds of each other, `minFiles` or more, under one folder
        rest.sort { $0.at < $1.at }
        var cluster: [(path: String, at: Double)] = []
        func flush() {
            defer { cluster = [] }
            guard cluster.count >= RecentBurst.minFiles, let folder = RecentBurst.folder(of: cluster.map(\.path), home: home) else { return }
            let members = cluster.filter { Self.under($0.path, folder) && $0.path != folder }   // the drop's own folder is the row, not one of its files
            guard members.count >= RecentBurst.minFiles else { return }
            let why: RecentWhy = members.contains { items[$0.path]?.why == .created } ? .created : (items[members[0].path]?.why ?? .modified)
            let b = RecentBurst(folder: folder, count: members.count, since: members.first!.at, at: members.last!.at, why: why)
            if let i = bursts.firstIndex(where: { $0.folder == folder && $0.at >= b.since - RecentBurst.joinGap }) {
                bursts[i].count += b.count; bursts[i].since = min(bursts[i].since, b.since); bursts[i].at = max(bursts[i].at, b.at)
            } else { bursts.append(b) }
            moved += members.map(\.path)
            if cluster.contains(where: { $0.path == folder }) { moved.append(folder) }   // its plain entry would repeat the row
        }
        for r in rest {
            if let last = cluster.last, r.at - last.at > RecentBurst.gap { flush() }
            cluster.append(r)
        }
        flush()
        guard !moved.isEmpty else { return }
        for p in moved { items[p] = nil; evicted.insert(p) }
        if bursts.count > 20 { bursts = Array(bursts.sorted { $0.at > $1.at }.prefix(20)) }
    }

    /// Adds files found by the start-up scan: newer wins, an existing why is kept.
    public mutating func merge(found: [RecentEntry]) {
        for e in found where keep(e.path) {
            if let have = items[e.path], have.at >= e.at { continue }
            items[e.path] = Item(at: e.at, why: items[e.path]?.why ?? e.why, source: items[e.path]?.source ?? e.source)
        }
        trim()
    }

    // MARK: reading and saving

    /// Newest first, still on disk (exact spelling), kept by the rules, within `days`, at most `limit`.
    public func entries(now: Double, days: Int = 14, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> [RecentEntry] {
        let since = now - Double(max(1, days)) * 86400
        let files = items.filter { $0.value.at >= since && keep($0.key) && exists($0.key) }
            .map { RecentEntry(path: $0.key, at: $0.value.at, why: $0.value.why, source: $0.value.source) }
        // one row per folder: a folder unzipped into twice keeps its newest drop (two rows would share one id)
        var newest: [String: RecentBurst] = [:]
        for b in bursts where b.at >= since && inScope(b.folder) && exists(b.folder) { if (newest[b.folder]?.at ?? -1) < b.at { newest[b.folder] = b } }
        let drops = newest.values.map { RecentEntry(path: $0.folder, at: $0.at, why: $0.why, count: $0.count) }
        // the unzip's own folder entry and its bulk-drop row are one path (one row id): the drop row replaces the plain entry
        let dropFolders = Set(drops.map(\.path))
        return (files.filter { !dropFolders.contains($0.path) } + drops).sorted { $0.at != $1.at ? $0.at > $1.at : $0.path < $1.path }.prefix(limit).map { $0 }
    }

    public var all: [RecentEntry] { items.map { RecentEntry(path: $0.key, at: $0.value.at, why: $0.value.why, source: $0.value.source) } }

    struct Stored: Codable {
        var version = 1
        var entries: [RecentEntry]
        var lastEventId: UInt64?
        var aliveAt: Double?
        var lastCheck: Double?
        var misses: Int?
        var coverageSince: Double?
        var gap: RecentGap?
        var volume: String?
        var forgotten: [String]?
        var bursts: [RecentBurst]?
    }

    public func encoded() -> Data? {
        let top = items.sorted { $0.value.at > $1.value.at }.prefix(limit).map { RecentEntry(path: $0.key, at: $0.value.at, why: $0.value.why, source: $0.value.source) }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(Stored(entries: Array(top), lastEventId: lastEventId, aliveAt: aliveAt, lastCheck: lastCheck, misses: misses,
                                      coverageSince: coverageSince, gap: gap, volume: volume, forgotten: forgotten,
                                      bursts: bursts.sorted { $0.at > $1.at }))
    }

    /// Loads what `encoded()` wrote; entries older than `days` or no longer kept are dropped; unknown whys become `modified`.
    public mutating func load(_ data: Data, now: Double, days: Int = 14) {
        guard let s = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        lastEventId = s.lastEventId; aliveAt = s.aliveAt; lastCheck = s.lastCheck; misses = s.misses ?? 0
        coverageSince = s.coverageSince; gap = s.gap; volume = s.volume; forgotten = s.forgotten ?? []; bursts = s.bursts ?? []
        let since = now - Double(max(1, days)) * 86400
        for e in s.entries where e.at >= since {
            let p = Self.real(e.path)
            if keep(p), (items[p]?.at ?? 0) < e.at { items[p] = Item(at: e.at, why: e.why, source: e.source) }
        }
    }
}

/// The running half: FSEvents over `~`, `/private/tmp`, `$TMPDIR` and the watched extras (flags FileEvents, IgnoreSelf,
/// UseExtendedData), started `sinceWhen` the last event id saved in `recent.json` (files made while Lens was off are replayed),
/// a start-up scan, a Spotlight fill for any gap (journal reset, dropped events), a Spotlight cross-check every 5 minutes, and
/// `recent.json`. Everything runs on its own queue; `entries()` reads a snapshot, so the palette never waits for it.
/// Usage: `let w = RecentFilesWatch(home: home, store: url); w.start(); w.entries()`
public final class RecentFilesWatch: @unchecked Sendable {
    public static let defaultStore = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/lens/recent.json")
    /// the cross-check runs every 5 minutes (the heartbeat that saves `aliveAt` ticks every minute)
    static let checkEvery = 5
    static let heartbeat: TimeInterval = 60

    private let queue = DispatchQueue(label: "lens.recent-files")
    private let lock = NSLock()
    private var ledger: RecentLedger
    private let store: URL
    private let env: RecentEnv
    private let spotlight: @Sendable (Date, [String]) -> [String]
    private let nameSearch: @Sendable (FileFilter, [String]) -> [String]
    private var days: Int
    /// `~/Library/Mobile Documents/` (what the stream callback compares paths with, off the queue: set once at init)
    let iCloudPrefix: String
    private var stream: FSEventStreamRef?
    private var started = false
    private var replaying = false
    private var timer: DispatchSourceTimer?
    private var ticks = 0
    private var saveWork: DispatchWorkItem?
    private var notifyWork: DispatchWorkItem?
    private var snapshot: [RecentEntry] = []
    private var coverageSnapshot = RecentCoverage(watching: ["~", "/tmp"], since: Date().timeIntervalSince1970)
    private var missCount = 0
    /// Called on the main queue (debounced 0.3 s) when the list changed.
    public var onChange: (@Sendable () -> Void)?
    /// Called (on the watcher's queue) once per cross-check that found files the watcher had missed: how many, and in which folders.
    public var onMiss: (@Sendable (Int, [String]) -> Void)?
    /// Called (on the watcher's queue) with a line for the log.
    public var onLog: (@Sendable (String) -> Void)?

    public init(home: String = NSHomeDirectory(), store: URL = RecentFilesWatch.defaultStore, ignore: RecentIgnore = RecentIgnore(),
                screenshotDirs: [String] = [], days: Int = 14, limit: Int = 200, include: [String] = [], tmpDir: String? = nil,
                env: RecentEnv = .live,
                spotlight: @escaping @Sendable (Date, [String]) -> [String] = { RecentSpotlight.find(since: $0, roots: $1) },
                nameSearch: @escaping @Sendable (FileFilter, [String]) -> [String] = { RecentSpotlight.byName($0, roots: $1) }) {
        ledger = RecentLedger(home: home, ignore: ignore, screenshotDirs: screenshotDirs, limit: limit, tmpDir: tmpDir)
        ledger.includeDirs = Self.expand(include)
        self.store = store; self.iCloudPrefix = home + "/Library/Mobile Documents/"; self.days = max(1, days); self.env = env; self.spotlight = spotlight; self.nameSearch = nameSearch
    }

    static func expand(_ dirs: [String]) -> [String] {
        dirs.map { var d = ($0 as NSString).expandingTildeInPath; while d.count > 1, d.hasSuffix("/") { d.removeLast() }; return d }
    }

    public var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return stream != nil }

    public func entries() -> [RecentEntry] { lock.lock(); defer { lock.unlock() }; return snapshot }
    /// The line under the Recent list.
    public var coverage: RecentCoverage { lock.lock(); defer { lock.unlock() }; return coverageSnapshot }
    /// How many files the Spotlight cross-check found that the watcher had missed (since the first run).
    public var misses: Int { lock.lock(); defer { lock.unlock() }; return missCount }

    public func configure(ignore: RecentIgnore, screenshotDirs: [String], days: Int, limit: Int, include: [String] = []) {
        queue.sync {
            ledger.ignore = ignore; ledger.screenshotDirs = screenshotDirs; ledger.limit = max(20, limit); self.days = max(1, days)
            ledger.includeDirs = Self.expand(include)
        }
        queue.async { [self] in publish() }
    }

    /// Starts on the watcher's own queue (the caller, the main thread at launch, never waits for the journal or the disk).
    public func start() {
        lock.lock(); let go = !started; started = true; lock.unlock()
        guard go else { return }
        queue.async { [self] in startOnQueue() }
    }

    /// Where the stream watches: `~` (covers ~/Library/CloudStorage; iCloud Drive is excluded), `/private/tmp`, `$TMPDIR`, and
    /// screenshot / included folders outside `~`.
    static func watchedPaths(_ l: RecentLedger) -> [String] {
        var out = [l.home, "/private/tmp"]
        for p in [l.tmpDir] + l.screenshotDirs + l.includeDirs where !p.isEmpty && !out.contains(where: { RecentLedger.under(p, $0) }) { out.append(p) }
        return out.filter { FileManager.default.fileExists(atPath: $0) }
    }

    private func startOnQueue() {
        let now = Date().timeIntervalSince1970
        if let data = try? Data(contentsOf: store) { ledger.load(data, now: now, days: days) }
        let vol = Self.volumeUUID(ledger.home)
        let current = FSEventsGetCurrentEventId()
        let how = RecentReplay.start(stored: ledger.lastEventId, savedAt: ledger.aliveAt, currentID: current,
                                     volumeChanged: ledger.volume != nil && vol != nil && ledger.volume != vol, now: now)
        ledger.volume = vol
        var since = FSEventStreamEventId(kFSEventStreamEventIdSinceNow)
        switch how {
        case .sinceNow:
            ledger.coverageSince = ledger.coverageSince ?? now
            onLog?("first run: watching from now")
        case .since(let id):
            since = id
            replaying = true
            ledger.coverageSince = ledger.coverageSince ?? now
            onLog?("replaying the journal after event \(id)")
        case .sinceNowFill(let from):
            ledger.gap = RecentGap(from: from, to: now)
            ledger.coverageSince = now
            onLog?("journal reset (stored \(ledger.lastEventId.map(String.init) ?? "-"), now \(current)): filling \(Self.clock(from))–\(Self.clock(now)) from Spotlight")
            fill(since: Date(timeIntervalSince1970: from), asMiss: false)
        }
        if case .since = how {} else { ledger.lastEventId = current }   // saved at once: a quit seconds later still replays from here
        ledger.merge(found: Self.seed(ledger: ledger, days: days, env: env))
        startStream(since: since)
        refreshCoverage()
        publish()
        startTimer()
        // the first cross-check soon after start: anything made between the last save and now that neither the journal nor the scan had
        queue.asyncAfter(deadline: .now() + 20) { [self] in crossCheck() }
    }

    private func startStream(since: FSEventStreamEventId) {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        var context = FSEventStreamContext(version: 0, info: ctx, retain: nil, release: nil, copyDescription: nil)
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
                           | kFSEventStreamCreateFlagUseExtendedData | kFSEventStreamCreateFlagIgnoreSelf)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, ids in
            guard let info else { return }
            let me = Unmanaged<RecentFilesWatch>.fromOpaque(info).takeUnretainedValue()
            let arr = unsafeBitCast(paths, to: NSArray.self) as? [NSDictionary] ?? []
            var batch: [(RecentLedger.Event, UInt32)] = []
            var maxID: UInt64 = 0
            let icloud = me.iCloudPrefix
            for (i, d) in arr.enumerated() where i < count {
                maxID = max(maxID, ids[i])
                if let p = d["path"] as? String, p.hasPrefix(icloud) { continue }   // iCloud Drive: dropped at once (the stream excludes it too)
                batch.append((.init(path: d["path"] as? String ?? "", flags: RecentFlags(rawValue: flags[i]), id: (d["fileID"] as? NSNumber)?.uint64Value), flags[i]))
            }
            me.handle(batch, lastID: maxID)
        }
        guard let s = FSEventStreamCreate(nil, callback, &context, Self.watchedPaths(ledger) as CFArray, since, 1.0, FSEventStreamCreateFlags(flags)) else {
            onLog?("FSEventStreamCreate failed")
            return
        }
        FSEventStreamSetExclusionPaths(s, [ledger.iCloudRoot] as CFArray)
        FSEventStreamSetDispatchQueue(s, queue)
        FSEventStreamStart(s)
        lock.lock(); stream = s; lock.unlock()
    }

    private func startTimer() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + Self.heartbeat, repeating: Self.heartbeat)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            self.ticks += 1
            self.ledger.aliveAt = Date().timeIntervalSince1970
            self.save()
            if self.ticks % Self.checkEvery == 0 { self.crossCheck() }
        }
        timer = t
        t.resume()
    }

    public func stop() {
        lock.lock(); let s = stream; stream = nil; started = false; lock.unlock()
        timer?.cancel(); timer = nil
        guard let s else { return }
        FSEventStreamStop(s); FSEventStreamInvalidate(s); FSEventStreamRelease(s)
        queue.sync { ledger.aliveAt = Date().timeIntervalSince1970; save() }
    }

    /// One FSEvents batch (on the watcher's queue). Journal-replay events carry the file's own date; events that say "events
    /// were lost" start a Spotlight fill of the time since the last event.
    func handle(_ batch: [(RecentLedger.Event, UInt32)], lastID: UInt64) {
        let now = Date().timeIntervalSince1970
        var events: [RecentLedger.Event] = []
        var lost = false
        for (var ev, raw) in batch {
            if RecentReplay.needsFill(raw) { lost = true }
            ev.replay = replaying
            if RecentReplay.isHistoryDone(raw) { replaying = false; onLog?("journal replay done"); continue }
            if !ev.path.isEmpty { events.append(ev) }
        }
        if lastID > 0 { ledger.lastEventId = max(ledger.lastEventId ?? 0, lastID) }
        let from = ledger.aliveAt ?? now - 3600
        ledger.aliveAt = now
        var changed = ledger.handle(events, now: now, env: env)
        if lost {
            ledger.gap = RecentGap(from: from, to: now)
            ledger.coverageSince = now
            onLog?("FSEvents lost events: filling \(Self.clock(from))–\(Self.clock(now)) from Spotlight")
            fill(since: Date(timeIntervalSince1970: from), asMiss: false)
            refreshCoverage()
            changed = true
        }
        if changed { publish() }
    }

    /// Spotlight roots: the watched folders.
    private var roots: [String] { Self.watchedPaths(ledger) + ledger.cloudRoots }

    /// Spotlight (on a global queue, never the watcher's) for files changed since `since`; what the ledger lacks is added.
    private func fill(since: Date, asMiss: Bool) {
        let roots = self.roots
        let spotlight = self.spotlight
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let paths = spotlight(since, roots)
            self?.queue.async { self?.absorb(paths, asMiss: asMiss) }
        }
    }

    private func absorb(_ paths: [String], asMiss: Bool) {
        let found = paths.compactMap { Self.entry(for: RecentLedger.real($0), env: env) }
        let added = ledger.addFound(found)
        if asMiss, !added.isEmpty {
            ledger.misses += added.count
            onMiss?(added.count, Self.folders(of: added.map(\.path), home: ledger.home))
        }
        lock.lock(); missCount = ledger.misses; lock.unlock()
        if !added.isEmpty { publish() }
    }

    /// The folders of `paths`, most files first, at most 3, `~`-abbreviated (the one log line of a cross-check).
    static func folders(of paths: [String], home: String) -> [String] {
        var n: [String: Int] = [:]
        for p in paths { n[PathDisplay.abbreviateHome(((p as NSString).deletingLastPathComponent), home: home), default: 0] += 1 }
        return n.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3).map(\.key)
    }

    /// The 5-minute Spotlight cross-check: files changed since the last check (10 minutes of overlap, Spotlight indexes late)
    /// that the ledger does not have are added and counted as misses.
    func crossCheck() {
        let now = Date().timeIntervalSince1970
        let since = (ledger.lastCheck ?? ledger.aliveAt ?? now - 1800) - 600
        ledger.lastCheck = now
        fill(since: Date(timeIntervalSince1970: since), asMiss: true)
    }

    /// ⌘F "Search all files (⌘F)": Spotlight by file NAME, files of any date, newest first, at most `searchCap` (the total found is
    /// reported too). System, hidden and noise folders stay out (`RecentLedger.searchKeep`). Runs off the watcher's queue and the main
    /// thread; `completion` runs on the main queue.
    public static let searchCap = 200
    public func searchAll(query: String, completion: @escaping @Sendable (_ top: [RecentEntry], _ total: Int) -> Void) {
        let (l, roots, search, env) = queue.sync { (ledger, self.roots, self.nameSearch, self.env) }
        DispatchQueue.global(qos: .userInitiated).async {
            let f = FileFilter.parse(query)
            let paths = search(f, roots)
            let found = RecentSearch.rank(paths, filter: f, ledger: l, entry: { Self.entry(for: $0, env: env) })
            DispatchQueue.main.async { completion(found.top, found.total) }
        }
    }

    /// A file Lens made or renamed itself (the stream ignores it).
    public func ownChange(old: String?, new: String, why: RecentWhy = .created) {
        queue.async { [self] in
            ledger.ownChange(old: old, new: new, why: why, now: Date().timeIntervalSince1970, env: env)
            publish()
        }
    }

    public func forget(_ path: String) {
        queue.async { [self] in ledger.forget(path); publish() }
    }

    /// Blocks until queued work is done (tests, `Lens recent`).
    public func flush() { queue.sync {} }

    private func refreshCoverage() {
        let fm = FileManager.default
        let cloud = (try? fm.contentsOfDirectory(atPath: ledger.home + "/Library/CloudStorage")) ?? []
        let c = RecentCoverage(watching: RecentCoverage.labels(cloudFolders: cloud,
                                                              includes: ledger.includeDirs.filter { !$0.hasPrefix(ledger.home + "/Library/") }),
                               since: ledger.coverageSince ?? Date().timeIntervalSince1970, gap: ledger.gap)
        lock.lock(); coverageSnapshot = c; missCount = ledger.misses; lock.unlock()
    }

    private func publish() {
        refreshCoverage()
        let snap = ledger.entries(now: Date().timeIntervalSince1970, days: days, exists: { Self.present($0) })
        lock.lock(); snapshot = snap; lock.unlock()
        notifyWork?.cancel()
        let n = DispatchWorkItem { [weak self] in self?.onChange?() }
        notifyWork = n
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: n)
        saveWork?.cancel()
        let s = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = s
        queue.asyncAfter(deadline: .now() + 2, execute: s)
    }

    private func save() {
        guard let data = ledger.encoded() else { return }
        try? FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: store, options: .atomic)
    }

    static func clock(_ t: Double) -> String { RecentCoverage.clock(t, .current) }

    /// The volume UUID of `path`'s disk (a changed one means the event ids of the old disk mean nothing).
    static func volumeUUID(_ path: String) -> String? {
        var st = Darwin.stat()
        guard stat(path, &st) == 0, let u = FSEventsCopyUUIDForDevice(st.st_dev) else { return nil }
        return CFUUIDCreateString(nil, u) as String?
    }

    // MARK: disk helpers

    /// Exists, spelled exactly like `p` (O_EVTONLY + F_GETPATH: the on-disk casing, no directory scan).
    public static func present(_ p: String) -> Bool {
        let fd = open(p, O_EVTONLY | O_SYMLINK)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard fcntl(fd, F_GETPATH, &buf) == 0 else { return true }
        return (String(cString: buf) as NSString).lastPathComponent == (p as NSString).lastPathComponent
    }

    /// "Safari · example.com", "AirDrop", "downloaded": from the quarantine and where-from attributes; nil = neither.
    public static func origin(_ p: String) -> String? {
        guard let q = xattrData(p, "com.apple.quarantine").map({ String(decoding: $0, as: UTF8.self) }) else { return nil }
        return describeOrigin(quarantine: q, whereFromHost: whereFromHost(p))
    }

    /// The pure half of `origin`: quarantine `0083;5f3c;Safari;UUID` (+ host).
    public static func describeOrigin(quarantine q: String, whereFromHost host: String?) -> String {
        let parts = q.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        var agent = parts.count > 2 ? parts[2] : ""
        switch agent.lowercased() {
        case "sharingd", "airdrop": agent = "AirDrop"
        case "": agent = "downloaded"
        default: break
        }
        if let host, agent != "AirDrop" { return "\(agent) · \(host)" }
        return agent
    }

    private static func xattrData(_ p: String, _ name: String) -> Data? {
        let n = getxattr(p, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard n > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: n)
        guard getxattr(p, name, &buf, n, 0, XATTR_NOFOLLOW) == n else { return nil }
        return Data(buf)
    }

    private static func whereFromHost(_ p: String) -> String? {
        guard let d = xattrData(p, "com.apple.metadata:kMDItemWhereFroms"),
              let arr = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String],
              let first = arr.first(where: { $0.hasPrefix("http") }), let host = URL(string: first)?.host else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// When the file last changed: the newest of its modified and created time (nil = gone, a folder or a link).
    public static func stamp(_ p: String) -> Double? {
        var st = Darwin.stat()
        guard lstat(p, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { return nil }
        return max(Double(st.st_mtimespec.tv_sec), Double(st.st_birthtimespec.tv_sec))
    }

    /// A ledger entry for a file on disk (Spotlight results, the start-up scan): when it changed, and why: downloaded (quarantine),
    /// created (born after it was last written), else modified. Folders and links are nil.
    static func entry(for p: String, env: RecentEnv) -> RecentEntry? {
        var st = Darwin.stat()
        guard lstat(p, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { return nil }
        let mtime = Double(st.st_mtimespec.tv_sec), birth = Double(st.st_birthtimespec.tv_sec)
        let origin = env.origin(p)
        return RecentEntry(path: p, at: max(mtime, birth), why: origin != nil ? .downloaded : (birth >= mtime - 60 ? .created : .modified), source: origin)
    }

    /// Files from the last `days` in Downloads / Desktop / Documents and the top of `~` (two levels), the cloud folders
    /// (OneDrive, Dropbox, Google Drive; not iCloud Drive), git-repo dot folders and `[recent] include`, Lens's screenshot folder, `/private/tmp`
    /// and `$TMPDIR`: so the list is not empty after the first start. Birth time ≥ modified time = created.
    static func seed(ledger l: RecentLedger, days: Int, env: RecentEnv) -> [RecentEntry] {
        let since = Date().timeIntervalSince1970 - Double(days) * 86400
        var out: [RecentEntry] = []
        let fm = FileManager.default
        let home = l.home
        func scan(_ dir: String, depth: Int) {
            for n in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where !n.hasPrefix(".") {
                let p = (dir as NSString).appendingPathComponent(n)
                var st = Darwin.stat()
                guard lstat(p, &st) == 0, st.st_mode & S_IFMT != S_IFLNK else { continue }
                let isDir = st.st_mode & S_IFMT == S_IFDIR
                let mtime = Double(st.st_mtimespec.tv_sec), birth = Double(st.st_birthtimespec.tv_sec)
                if !isDir, max(mtime, birth) >= since, l.keep(p) {
                    let origin = env.origin(p)
                    out.append(RecentEntry(path: p, at: max(mtime, birth), why: origin != nil ? .downloaded : (birth >= mtime - 60 ? .created : .modified), source: origin))
                }
                if isDir, depth > 0, !["Library", "Files"].contains(n), !RecentLedger.noiseDirs.contains(n) { scan(p, depth: depth - 1) }
            }
        }
        for d in ["Downloads", "Desktop", "Documents"] { scan(home + "/" + d, depth: 2) }
        scan(home, depth: 0)
        scan("/private/tmp", depth: 1)
        if !l.tmpDir.isEmpty { scan(l.tmpDir, depth: 1) }
        for c in (try? fm.contentsOfDirectory(atPath: l.cloudRoots[0])) ?? [] where !c.hasPrefix(".") { scan(l.cloudRoots[0] + "/" + c, depth: 3) }
        for d in l.screenshotDirs where !d.isEmpty { scan(d, depth: 0) }
        for d in l.includeDirs { scan(d, depth: 2) }
        for n in (try? fm.contentsOfDirectory(atPath: home)) ?? [] where n.hasPrefix(".") && !RecentLedger.hiddenNoise.contains(n) && l.repoCheck(home + "/" + n) {
            scan(home + "/" + n, depth: 2)   // ~/.dotfiles and other repos kept in a dot folder
        }
        return out
    }
}
