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
    public init(path: String, at: Double, why: RecentWhy, source: String? = nil) {
        self.path = path; self.at = at; self.why = why; self.source = source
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

/// What the ledger asks the disk (injected so the pure rules can be tested without events or xattrs).
public struct RecentEnv: Sendable {
    /// Exists with exactly this spelling (a case-only rename must not keep the old name alive).
    public var present: @Sendable (String) -> Bool
    /// The download origin of a file (quarantine / where-from): "Safari · example.com", "AirDrop"; nil = not downloaded.
    public var origin: @Sendable (String) -> String?
    public init(present: @escaping @Sendable (String) -> Bool, origin: @escaping @Sendable (String) -> String?) {
        self.present = present; self.origin = origin
    }
    public static let live = RecentEnv(present: RecentFilesWatch.present, origin: RecentFilesWatch.origin)
}

/// The list itself: every rule, no threads and no FSEvents (`RecentFilesWatch` feeds it). Items are keyed by path;
/// a rename takes the entry along (paired by inode), a folder rename takes everything inside it.
/// Usage: `var l = RecentLedger(home: NSHomeDirectory()); l.handle([.init(path: p, flags: [.created, .isFile], id: 7)], now: t)`
public struct RecentLedger: Sendable {
    public struct Event: Sendable, Equatable {
        public var path: String
        public var flags: RecentFlags
        public var id: UInt64?
        public init(path: String, flags: RecentFlags, id: UInt64? = nil) { self.path = path; self.flags = flags; self.id = id }
    }

    struct Item: Equatable { var at: Double; var why: RecentWhy; var source: String? }
    struct Departed { var at: Double; var items: [String: Item]; var path: String }

    public let home: String
    public var ignore: RecentIgnore
    /// Folders whose new files are screenshots (the Hyper+X history, the macOS screenshot folder).
    public var screenshotDirs: [String]
    public var limit: Int
    var items: [String: Item] = [:]
    var departed: [UInt64: Departed] = [:]

    public init(home: String, ignore: RecentIgnore = RecentIgnore(), screenshotDirs: [String] = [], limit: Int = 200) {
        self.home = home; self.ignore = ignore; self.screenshotDirs = screenshotDirs; self.limit = max(20, limit)
    }

    // MARK: scope and rules

    /// Inside `~` (not `~/Library`, not `~/Files`, the NFS mount whose stat() can block forever) or `/private/tmp`.
    public func inScope(_ p: String) -> Bool {
        if p.hasPrefix(home + "/") { return !p.hasPrefix(home + "/Library/") && !p.hasPrefix(home + "/Files/") }
        return p.hasPrefix("/private/tmp/")
    }

    static let noiseDirs: Set<String> = ["node_modules", "DerivedData", "__pycache__", "site-packages", "Pods", "venv", "Caches", "CachedData", "logs", "xcuserdata"]
    static let packageExts: Set<String> = ["photoslibrary", "photolibrary", "migratedphotolibrary", "aplibrary", "musiclibrary", "tvlibrary", "app", "bundle", "framework", "plugin", "kext", "xcarchive", "xcodeproj", "xcworkspace", "playground", "sparsebundle", "photobooth"]
    static let noiseExts: Set<String> = ["crdownload", "part", "download", "partial", "swp", "swo", "swx", "tmp", "lock", "pid", "sock", "socket", "db-journal", "db-wal", "db-shm", "sqlite-journal", "sqlite-wal", "sqlite-shm"]

    /// In scope, no hidden or noise folder, not a package, not an editor temp file, not in the ignore list.
    public func keep(_ p: String) -> Bool {
        guard inScope(p) else { return false }
        let comps = (p as NSString).pathComponents
        for c in comps.dropFirst() {
            if c.hasPrefix(".") || Self.noiseDirs.contains(c) || c == "Photo Booth Library" { return false }
            if Self.packageExts.contains((c as NSString).pathExtension.lowercased()) { return false }
        }
        if p.hasPrefix(home + "/Music/Music/") { return false }
        let name = comps.last ?? ""
        if Self.noiseExts.contains((name as NSString).pathExtension.lowercased()) || name.hasSuffix("~") || name == "4913" { return false }
        if p.hasPrefix("/private/tmp/"), !p.hasPrefix(home + "/") {
            let top = comps.count > 3 ? comps[3] : ""
            if ["com.apple", "claude", "tmp", "ws-", "bansho", "lens", "jira-poll"].contains(where: top.hasPrefix) { return false }
        }
        return !ignore.ignores(p)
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
            var item = items[p] ?? Item(at: now, why: .created, source: nil)
            let existing = items[p]
            item.at = now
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
                                   existing: existing ?? carried?.items[""], movedIn: movedIn, screenshotDirs: screenshotDirs, now: now)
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

    public mutating func forget(_ path: String) { _ = take(Self.real(path)) }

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
        guard items.count > limit * 2 else { return }
        items = Dictionary(uniqueKeysWithValues: items.sorted { $0.value.at > $1.value.at }.prefix(limit * 2).map { ($0.key, $0.value) })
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
        return items.filter { $0.value.at >= since && keep($0.key) && exists($0.key) }
            .sorted { $0.value.at != $1.value.at ? $0.value.at > $1.value.at : $0.key < $1.key }
            .prefix(limit).map { RecentEntry(path: $0.key, at: $0.value.at, why: $0.value.why, source: $0.value.source) }
    }

    public var all: [RecentEntry] { items.map { RecentEntry(path: $0.key, at: $0.value.at, why: $0.value.why, source: $0.value.source) } }

    struct Stored: Codable { var version = 1; var entries: [RecentEntry] }

    public func encoded() -> Data? {
        let top = items.sorted { $0.value.at > $1.value.at }.prefix(limit).map { RecentEntry(path: $0.key, at: $0.value.at, why: $0.value.why, source: $0.value.source) }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(Stored(entries: Array(top)))
    }

    /// Loads what `encoded()` wrote; entries older than `days` or no longer kept are dropped; unknown whys become `modified`.
    public mutating func load(_ data: Data, now: Double, days: Int = 14) {
        guard let s = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        let since = now - Double(max(1, days)) * 86400
        for e in s.entries where e.at >= since {
            let p = Self.real(e.path)
            if keep(p), (items[p]?.at ?? 0) < e.at { items[p] = Item(at: e.at, why: e.why, source: e.source) }
        }
    }
}

/// The running half: FSEvents over `~` and `/private/tmp` (flags FileEvents, IgnoreSelf, UseExtendedData), a start-up
/// scan, and `recent.json`. Thread-safe: events and saving happen on its own queue, `entries()` reads a snapshot.
/// Usage: `let w = RecentFilesWatch(home: home, store: url); w.start(); w.entries()`
public final class RecentFilesWatch: @unchecked Sendable {
    public static let defaultStore = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/lens/recent.json")

    private let queue = DispatchQueue(label: "lens.recent-files")
    private let lock = NSLock()
    private var ledger: RecentLedger
    private let store: URL
    private let env: RecentEnv
    private var days: Int
    private var stream: FSEventStreamRef?
    private var saveWork: DispatchWorkItem?
    private var notifyWork: DispatchWorkItem?
    private var snapshot: [RecentEntry] = []
    /// Called on the main queue (debounced 0.3 s) when the list changed.
    public var onChange: (@Sendable () -> Void)?

    public init(home: String = NSHomeDirectory(), store: URL = RecentFilesWatch.defaultStore, ignore: RecentIgnore = RecentIgnore(),
                screenshotDirs: [String] = [], days: Int = 14, limit: Int = 200, env: RecentEnv = .live) {
        ledger = RecentLedger(home: home, ignore: ignore, screenshotDirs: screenshotDirs, limit: limit)
        self.store = store; self.days = max(1, days); self.env = env
    }

    public var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return stream != nil }

    public func entries() -> [RecentEntry] { lock.lock(); defer { lock.unlock() }; return snapshot }

    public func configure(ignore: RecentIgnore, screenshotDirs: [String], days: Int, limit: Int) {
        queue.sync {
            ledger.ignore = ignore; ledger.screenshotDirs = screenshotDirs; ledger.limit = max(20, limit); self.days = max(1, days)
        }
        queue.async { [self] in publish() }
    }

    public func start() {
        guard !isRunning else { return }
        queue.async { [self] in
            if let data = try? Data(contentsOf: store) { ledger.load(data, now: Date().timeIntervalSince1970, days: days) }
            ledger.merge(found: Self.seed(home: ledger.home, days: days, env: env))
            publish()
        }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        var context = FSEventStreamContext(version: 0, info: ctx, retain: nil, release: nil, copyDescription: nil)
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
                           | kFSEventStreamCreateFlagUseExtendedData | kFSEventStreamCreateFlagIgnoreSelf)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let me = Unmanaged<RecentFilesWatch>.fromOpaque(info).takeUnretainedValue()
            let arr = unsafeBitCast(paths, to: NSArray.self) as? [NSDictionary] ?? []
            var events: [RecentLedger.Event] = []
            for (i, d) in arr.enumerated() where i < count {
                events.append(.init(path: d["path"] as? String ?? "", flags: RecentFlags(rawValue: flags[i]), id: (d["fileID"] as? NSNumber)?.uint64Value))
            }
            me.handle(events)
        }
        let home = queue.sync { ledger.home }
        guard let s = FSEventStreamCreate(nil, callback, &context, [home, "/private/tmp"] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, FSEventStreamCreateFlags(flags)) else { return }
        FSEventStreamSetDispatchQueue(s, queue)
        FSEventStreamStart(s)
        lock.lock(); stream = s; lock.unlock()
    }

    public func stop() {
        lock.lock(); let s = stream; stream = nil; lock.unlock()
        guard let s else { return }
        FSEventStreamStop(s); FSEventStreamInvalidate(s); FSEventStreamRelease(s)
        queue.sync { save() }
    }

    func handle(_ events: [RecentLedger.Event]) {
        if ledger.handle(events, now: Date().timeIntervalSince1970, env: env) { publish() }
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

    private func publish() {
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

    /// Files from the last `days` in Downloads / Desktop / Documents and the top of `~` (two levels), plus
    /// `/private/tmp`: so the list is not empty after the first start. Birth time ≥ modified time = created.
    static func seed(home: String, days: Int, env: RecentEnv) -> [RecentEntry] {
        let since = Date().timeIntervalSince1970 - Double(days) * 86400
        var out: [RecentEntry] = []
        let fm = FileManager.default
        func scan(_ dir: String, depth: Int) {
            for n in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where !n.hasPrefix(".") {
                let p = (dir as NSString).appendingPathComponent(n)
                var st = Darwin.stat()
                guard lstat(p, &st) == 0, st.st_mode & S_IFMT != S_IFLNK else { continue }
                let isDir = st.st_mode & S_IFMT == S_IFDIR
                let mtime = Double(st.st_mtimespec.tv_sec), birth = Double(st.st_birthtimespec.tv_sec)
                if !isDir, max(mtime, birth) >= since {
                    let origin = env.origin(p)
                    out.append(RecentEntry(path: p, at: max(mtime, birth), why: origin != nil ? .downloaded : (birth >= mtime - 60 ? .created : .modified), source: origin))
                }
                if isDir, depth > 0, !["Library", "Files"].contains(n) { scan(p, depth: depth - 1) }
            }
        }
        for d in ["Downloads", "Desktop", "Documents"] { scan(home + "/" + d, depth: 2) }
        scan(home, depth: 0)
        scan("/private/tmp", depth: 1)
        return out
    }
}
