import Foundation

/// Where a remembered folder or file lives: this Mac, or a server (ssh host alias).
public enum PathLocation: Sendable, Codable, Equatable, Hashable {
    case local
    case remote(host: String)

    public var host: String? {
        if case .remote(let h) = self { return h }
        return nil
    }
}

/// A folder Lens moved files to or from: counted, dated, and optionally pinned.
/// Local paths are stored expanded (`/Users/me/Downloads`); remote ones as typed on the server (`/srv/media`, `~/x`).
public struct DirectoryEntry: Sendable, Codable, Equatable, Identifiable {
    public var kind: PathLocation
    public var path: String
    public var count: Int
    public var lastUsed: Date
    public var pinned: Bool

    public init(kind: PathLocation, path: String, count: Int = 0, lastUsed: Date = Date(), pinned: Bool = false) {
        self.kind = kind
        self.path = path
        self.count = count
        self.lastUsed = lastUsed
        self.pinned = pinned
    }

    public var id: String { DirectoryEntry.id(kind: kind, path: path) }

    public static func id(kind: PathLocation, path: String) -> String {
        switch kind {
        case .local: "local:" + path
        case .remote(let host): "remote:\(host):\(path)"
        }
    }

    /// Frequent + recent first: each use counts, halved every two weeks of not being used.
    public func score(now: Date) -> Double {
        let ageDays = max(0, now.timeIntervalSince(lastUsed) / 86_400)
        return Double(count) * pow(0.5, ageDays / 14)
    }
}

/// A file Lens uploaded or downloaded (full local path, or full remote path on `kind`'s host).
public struct RecentFileEntry: Sendable, Codable, Equatable, Identifiable {
    public var kind: PathLocation
    public var path: String
    public var lastUsed: Date

    public init(kind: PathLocation, path: String, lastUsed: Date = Date()) {
        self.kind = kind
        self.path = path
        self.lastUsed = lastUsed
    }

    public var id: String { DirectoryEntry.id(kind: kind, path: path) }
}

/// Path cleanup shared by the history, the ⌃C copy and remote listings.
/// Usage: `TransferPaths.absoluteLocal("~/a/../b.txt")` → "/Users/me/b.txt"; `TransferPaths.remoteParent("/srv/x.mkv")` → "/srv"
public enum TransferPaths {
    /// `~` / `~/x` expanded against `home`, then standardized (`..`, `.`, doubled slashes): always `/…`.
    /// UNC shares (`\\server\share`) come back as given.
    public static func absoluteLocal(_ path: String, home: String = NSHomeDirectory()) -> String {
        let p = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.hasPrefix("\\\\") || p.isEmpty { return p }
        var expanded = p
        if p == "~" { expanded = home } else if p.hasPrefix("~/") { expanded = home + p.dropFirst(1) }
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    /// What ⌃C copies for a path row: the expanded absolute path on this Mac, or the remote path verbatim.
    public static func copyable(_ value: String, remote: Bool, home: String = NSHomeDirectory()) -> String {
        remote ? value.trimmingCharacters(in: .whitespacesAndNewlines) : absoluteLocal(value, home: home)
    }

    /// No trailing slash except for `/` and `~`; an empty remote folder means the login folder (`~`).
    public static func cleanRemote(_ path: String) -> String {
        var p = path.trimmingCharacters(in: .whitespacesAndNewlines)
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        return p.isEmpty ? "~" : p
    }

    /// The folder holding a remote file: `/srv/a.mkv` → `/srv`, `/a` → `/`, `~/x` → `~`, `notes.txt` → `~`.
    public static func remoteParent(_ path: String) -> String {
        let p = cleanRemote(path)
        guard let cut = p.lastIndex(of: "/") else { return "~" }
        if cut == p.startIndex { return "/" }
        return cleanRemote(String(p[..<cut]))
    }

    /// `name` inside remote folder `dir`; a name that is already absolute (`/x`, `~/x`) stands alone.
    public static func remoteJoin(_ dir: String, _ name: String) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.hasPrefix("/") || n == "~" || n.hasPrefix("~/") { return n }
        let d = cleanRemote(dir)
        return d == "/" ? "/" + n : d + "/" + n
    }

    /// A remote folder quoted for the server's shell, keeping `~` working: `~` → `"$HOME"`, `~/a b` → `"$HOME"/'a b'`.
    public static func remoteShellQuoted(_ dir: String) -> String {
        let d = cleanRemote(dir)
        if d == "~" { return "\"$HOME\"" }
        if d.hasPrefix("~/") { return "\"$HOME\"/" + Template.quote(String(d.dropFirst(2))) }
        return Template.quote(d)
    }

    /// The command run on the server to list a folder: newest first, folders marked with `/`, at most 60 lines.
    public static func remoteListCommand(_ dir: String) -> String {
        "ls -1tAp -- \(remoteShellQuoted(dir)) 2>/dev/null | head -n 60"
    }

    /// File names from `remoteListCommand`'s output: no folders, no `.`/`..`, no secrets (keys, .env, ~/.ssh…).
    public static func parseListing(_ output: String, dir: String) -> [String] {
        output.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasSuffix("/") }
            .filter { !isSensitiveFolderOrFile(remoteJoin(dir, $0)) }
    }

    /// `TerminalText.isSensitive`, also for a folder named itself (`~/.ssh`, `/home/me/.aws`).
    public static func isSensitiveFolderOrFile(_ path: String) -> Bool {
        TerminalText.isSensitive(path) || TerminalText.isSensitive(path + "/x")
    }
}

/// The folders and files part of `HistoryStore`: what was moved where, which folders are pinned.
extension HistoryStore {
    public static let recentFilesLimit = 20
    /// unpinned folders kept (lowest score dropped first)
    public static let directoriesLimit = 40

    /// An upload from this Mac: its folder counts as used and the file goes to the top of recent files.
    public mutating func recordLocalTransfer(filePath: String, now: Date = Date(), home: String = NSHomeDirectory()) {
        let p = filePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty, !p.hasPrefix("\\\\") else { return }
        let abs = TransferPaths.absoluteLocal(p, home: home)
        guard !TransferPaths.isSensitiveFolderOrFile(abs), abs != "/" else { return }
        let parent = (abs as NSString).deletingLastPathComponent
        bumpDirectory(.local, parent.isEmpty ? "/" : parent, now: now)
        bumpFile(.local, abs, now: now)
    }

    /// A transfer on `host`: a folder (upload destination) counts as used; a file also goes to recent files and its
    /// folder counts as used.
    public mutating func recordRemoteTransfer(host: String, remotePath: String, isDirectory: Bool, now: Date = Date()) {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = TransferPaths.cleanRemote(remotePath)
        guard !h.isEmpty, !TransferPaths.isSensitiveFolderOrFile(p) else { return }
        let kind = PathLocation.remote(host: h)
        if isDirectory {
            bumpDirectory(kind, p, now: now)
        } else {
            bumpDirectory(kind, TransferPaths.remoteParent(p), now: now)
            bumpFile(kind, p, now: now)
        }
    }

    /// Pins a folder (local: `~` expanded and standardized; remote: as typed, trailing `/` dropped). An existing entry
    /// keeps its use count and becomes pinned + most recent. Empty paths, `/dev/null` and secret folders are ignored.
    public mutating func pinDirectory(kind rawKind: PathLocation, path: String, now: Date = Date()) {
        var kind = rawKind
        if let h = rawKind.host {
            let host = h.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty else { return }
            kind = .remote(host: host)
        }
        guard !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let p = Self.cleanDirectory(kind, path)
        guard !p.isEmpty, p != "/dev/null", !TransferPaths.isSensitiveFolderOrFile(p) else { return }
        if let i = directories.firstIndex(where: { $0.kind == kind && $0.path == p }) {
            directories[i].pinned = true
            directories[i].lastUsed = max(directories[i].lastUsed, now)
        } else {
            directories.append(DirectoryEntry(kind: kind, path: p, count: 0, lastUsed: now, pinned: true))
        }
    }

    /// Unpinned folders stay as frequent ones when they were used; a folder only ever pinned goes away.
    public mutating func unpinDirectory(kind: PathLocation, path: String) {
        let p = Self.cleanDirectory(kind, path)
        guard let i = directories.firstIndex(where: { $0.kind == kind && $0.path == p }) else { return }
        if directories[i].count > 0 { directories[i].pinned = false } else { directories.remove(at: i) }
    }

    public mutating func togglePin(id: String, now: Date = Date()) {
        guard let e = directories.first(where: { $0.id == id }) else { return }
        if e.pinned { unpinDirectory(kind: e.kind, path: e.path) } else { pinDirectory(kind: e.kind, path: e.path, now: now) }
    }

    /// Pinned folders, most recently used first.
    public var pinnedDirectories: [DirectoryEntry] {
        directories.filter(\.pinned).sorted { $0.lastUsed != $1.lastUsed ? $0.lastUsed > $1.lastUsed : $0.path < $1.path }
    }

    /// Unpinned folders, frequent + recent first (never repeats a pinned one).
    public func frequentDirectories(limit: Int = 10, now: Date = Date()) -> [DirectoryEntry] {
        Array(directories.filter { !$0.pinned }.sorted {
            let a = $0.score(now: now), b = $1.score(now: now)
            return a != b ? a > b : $0.lastUsed > $1.lastUsed
        }.prefix(limit))
    }

    /// Server folders for "Download from saved folder…": pinned first, then frequent; at most `limit`.
    public func savedRemoteDirectories(limit: Int = 12, now: Date = Date()) -> [DirectoryEntry] {
        let pinned = pinnedDirectories.filter { $0.kind.host != nil }
        let frequent = frequentDirectories(limit: directories.count, now: now).filter { $0.kind.host != nil }
        return Array((pinned + frequent).prefix(limit))
    }

    /// Saved server folders (pinned, then frequent, from `savedRemoteDirectories`) followed by the `[host]` folders in
    /// ssh.ini (`ini.hosts` order, then any other host sorted). Each `(host, folder)` once, the saved entry winning;
    /// `/dev/null` and secret folders dropped. A folder only in ssh.ini comes back with `count: 0, pinned: false`.
    public static func mergedRemoteDirectories(saved: [DirectoryEntry], configured ini: SSHServersINI,
                                               limit: Int = 20) -> [DirectoryEntry] {
        let hosts = ini.hosts + ini.paths.keys.filter { !ini.hosts.contains($0) }.sorted()
        let fromINI = hosts.flatMap { host in
            (ini.paths[host] ?? []).map { DirectoryEntry(kind: .remote(host: host), path: $0, lastUsed: .distantPast) }
        }
        var seen = Set<String>()
        var merged: [DirectoryEntry] = []
        for var e in saved + fromINI {
            guard let host = e.kind.host?.trimmingCharacters(in: .whitespaces), !host.isEmpty,
                  !e.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            e.path = TransferPaths.cleanRemote(e.path)
            guard e.path != "/dev/null", !TransferPaths.isSensitiveFolderOrFile(e.path),
                  seen.insert(host.lowercased() + ":" + e.path).inserted else { continue }
            merged.append(e)
            if merged.count == limit { break }
        }
        return merged
    }

    /// Forgets unpinned folders, recent files and copied paths (SCP lines' Remote path history); pinned folders stay.
    public mutating func clearRecentDirectoriesAndPaths() {
        directories.removeAll { !$0.pinned }
        recentFiles.removeAll()
        remoteTransfers.removeAll()
    }

    public mutating func clearPinnedDirectories() {
        directories.removeAll(where: \.pinned)
    }

    static func cleanDirectory(_ kind: PathLocation, _ path: String) -> String {
        kind == .local ? TransferPaths.absoluteLocal(path) : TransferPaths.cleanRemote(path)
    }

    private mutating func bumpDirectory(_ kind: PathLocation, _ path: String, now: Date) {
        if let i = directories.firstIndex(where: { $0.kind == kind && $0.path == path }) {
            directories[i].count += 1
            directories[i].lastUsed = now
        } else {
            directories.append(DirectoryEntry(kind: kind, path: path, count: 1, lastUsed: now))
        }
        let unpinned = directories.filter { !$0.pinned }
        if unpinned.count > Self.directoriesLimit {
            let keep = Set(frequentDirectories(limit: Self.directoriesLimit, now: now).map(\.id))
            directories.removeAll { !$0.pinned && !keep.contains($0.id) }
        }
    }

    private mutating func bumpFile(_ kind: PathLocation, _ path: String, now: Date) {
        recentFiles.removeAll { $0.kind == kind && $0.path == path }
        recentFiles.insert(RecentFileEntry(kind: kind, path: path, lastUsed: now), at: 0)
        if recentFiles.count > Self.recentFilesLimit { recentFiles.removeLast(recentFiles.count - Self.recentFilesLimit) }
    }
}
