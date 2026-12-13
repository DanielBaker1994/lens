import Foundation

// SCP local → remote / SCP remote → local: one line in scp's order (approved design A, 2026-12-11).
//   remote → local:  [Server] : [Remote path] → [Save to (this Mac)]
//   local → remote:  [Send (this Mac)] → [Server] : [Remote path]
// Keys: ⌃Y completes (ghost text, else the list; each further ⌃Y steps down), Tab / ⇧Tab move between parts,
// ⏎ copies, ⌃R swaps the direction. Everything here is pure; the palette (LensApp.handleSCPLine) drives it.

/// Which way the copy goes.
public enum SCPDirection: String, Sendable, Codable, Equatable {
    /// remote → local
    case download
    /// local → remote
    case upload

    public var swapped: SCPDirection { self == .download ? .upload : .download }

    /// The palette row's title (and the menu's, in Title Case: `menuTitle`).
    public var title: String { self == .download ? "SCP remote → local" : "SCP local → remote" }
    public var menuTitle: String { self == .download ? "SCP Remote → Local…" : "SCP Local → Remote…" }

    /// The parts left to right, in scp's own order (source first, destination last).
    public var parts: [SCPPart] { self == .download ? [.server, .remotePath, .saveTo] : [.send, .server, .remotePath] }

    /// Tab: the part to the right (nil at the right end: Tab stays).
    public func part(after p: SCPPart) -> SCPPart? {
        guard let i = parts.firstIndex(of: p), i + 1 < parts.count else { return nil }
        return parts[i + 1]
    }

    /// ⇧Tab: the part to the left (nil at the left end).
    public func part(before p: SCPPart) -> SCPPart? {
        guard let i = parts.firstIndex(of: p), i > 0 else { return nil }
        return parts[i - 1]
    }

    /// The part a swapped line lands on: the same part when the other direction has it, else Server.
    public func landing(from p: SCPPart) -> SCPPart { parts.contains(p) ? p : .server }
}

/// One box of the line.
public enum SCPPart: String, Sendable, Equatable, CaseIterable {
    case send, server, remotePath, saveTo

    /// The small uppercase label above the box.
    public var label: String {
        switch self {
        case .send: "SEND (THIS MAC)"
        case .server: "SERVER"
        case .remotePath: "REMOTE PATH"
        case .saveTo: "SAVE TO (THIS MAC)"
        }
    }

    /// Parts you type into (Send shows the marked files; ⌃Y there goes back to marking them).
    public var isText: Bool { self != .send }
}

/// One row of a part's list (⌃Y): what fills the part, and what the row says about it.
public struct SCPChoice: Sendable, Equatable {
    public var value: String
    /// right-hand text: "ssh.ini · recent", "↓ downloaded · 2 h ago · 3×"
    public var meta: String
    /// a short tag after the value ("password" for a [pam] server)
    public var badge: String?
    /// ⌫ on the highlighted row forgets it (a path from Lens's history; never ssh.ini or the filesystem)
    public var forgettable: Bool

    public init(_ value: String, meta: String = "", badge: String? = nil, forgettable: Bool = false) {
        self.value = value
        self.meta = meta
        self.badge = badge
        self.forgettable = forgettable
    }
}

/// Typing filters, it never reorders: values starting with the text first (a path's last name counts too), then
/// values containing it, each in the given order. Usage: `SCPMatch.filter(choices, typed: "ut")`
public enum SCPMatch {
    public static func filter(_ choices: [SCPChoice], typed: String) -> [SCPChoice] {
        let t = typed.lowercased()
        guard !t.isEmpty else { return choices }
        var starts: [SCPChoice] = [], nameStarts: [SCPChoice] = [], contains: [SCPChoice] = []
        for c in choices {
            let v = c.value.lowercased()
            if v.hasPrefix(t) { starts.append(c) }
            else if lastName(v).hasPrefix(t) { nameStarts.append(c) }
            else if v.contains(t) { contains.append(c) }
        }
        return starts + nameStarts + contains
    }

    /// The rest of the first choice that starts with what is typed, shown greyed after the caret; nil when nothing
    /// is typed, nothing starts with it, or it is already complete. Case-insensitive: taking it writes the choice's
    /// own spelling (`ghostTaken`).
    public static func ghost(_ choices: [SCPChoice], typed: String) -> String? {
        guard let full = ghostValue(choices, typed: typed) else { return nil }
        return String(full.dropFirst(typed.count))
    }

    /// The whole value ⌃Y / → writes when a ghost shows. None when what is typed already names a choice: `selftest`
    /// stays `selftest` (⏎ in Server would otherwise take the longer `selftest-pam`); ⌃Y then lists both.
    public static func ghostValue(_ choices: [SCPChoice], typed: String) -> String? {
        guard !typed.isEmpty else { return nil }
        let t = typed.lowercased()
        if choices.contains(where: { $0.value.lowercased() == t }) { return nil }
        guard let c = choices.first(where: { $0.value.lowercased().hasPrefix(t) && $0.value.count > typed.count }) else { return nil }
        return c.value
    }

    /// `/srv/media/` → `media`, `a.png` → `a.png`.
    static func lastName(_ v: String) -> String {
        var s = Substring(v)
        while s.count > 1, s.hasSuffix("/") { s = s.dropLast() }
        return s.split(separator: "/").last.map(String.init) ?? String(s)
    }
}

/// The ⌃Y list of the part the cursor is in. ⌃Y with a ghost takes it (list stays closed); on an empty part or with
/// no ghost it opens the list; each further ⌃Y (or ↓) steps down and fills the part with that row, ↑ steps up. The
/// list filters by what was typed before stepping, so stepping never narrows it. Esc closes it and puts the typed
/// text back; Tab leaves with the row taken.
public struct SCPCompletion: Sendable, Equatable {
    public private(set) var listOpen = false
    /// the highlighted row of `shown`; nil = none yet (the part holds what was typed)
    public private(set) var highlighted: Int?
    /// what the list filters by: the text typed before ⌃Y / stepping
    public private(set) var filter = ""
    /// the text Lens last wrote into the part (a row or the ghost): its echo is not typing
    public private(set) var filled: String?

    public init() {}

    /// The rows the list shows.
    public func shown(_ choices: [SCPChoice]) -> [SCPChoice] { SCPMatch.filter(choices, typed: filter) }

    /// ⌃Y. Returns the text to write into the part, or nil when the part keeps its text (the list just opened).
    public mutating func controlY(text: String, choices: [SCPChoice]) -> String? {
        if !listOpen {
            if let full = SCPMatch.ghostValue(choices, typed: text) {
                filled = full
                return full
            }
            listOpen = true
            filter = text
            highlighted = nil
            return nil
        }
        return step(1, text: text, choices: choices)
    }

    /// ↓ (+1) / ↑ (-1): opens the list when closed, then moves the highlight (wrapping) and fills the part.
    public mutating func step(_ delta: Int, text: String, choices: [SCPChoice]) -> String? {
        if !listOpen {
            listOpen = true
            filter = text
            highlighted = nil
        }
        let rows = shown(choices)
        guard !rows.isEmpty else { return nil }
        let n = rows.count
        let next: Int
        if let h = highlighted { next = ((h + delta) % n + n) % n }
        else { next = delta >= 0 ? 0 : n - 1 }
        highlighted = next
        filled = rows[next].value
        return rows[next].value
    }

    /// The part's text changed. Lens's own fill is ignored; real typing re-filters an open list and drops the highlight.
    public mutating func typed(_ text: String) {
        if let f = filled, f == text { return }
        filled = nil
        highlighted = nil
        filter = text
    }

    /// Esc on an open list: closes it; returns the typed text to put back when a row had filled the part.
    public mutating func close() -> String? {
        guard listOpen else { return nil }
        listOpen = false
        defer { highlighted = nil }
        if highlighted != nil { filled = filter; return filter }
        return nil
    }

    /// Tab / ⇧Tab / ⏎ / a click: the list closes, the highlighted row stays in the part.
    public mutating func leave() {
        listOpen = false
        highlighted = nil
    }

    /// ⌫ on a highlighted forgettable row: that row (the caller forgets it), and the part back to the typed text.
    /// The highlight stays on the same position (the next row once the forgotten one is gone).
    public mutating func forgetHighlighted(_ choices: [SCPChoice]) -> SCPChoice? {
        let rows = shown(choices)
        guard listOpen, let h = highlighted, rows.indices.contains(h), rows[h].forgettable else { return nil }
        filled = filter
        return rows[h]
    }

    /// After the forgotten row is gone: the highlight on the row now at that position (none when the list is empty).
    public mutating func afterForget(_ choices: [SCPChoice]) -> String? {
        let rows = shown(choices)
        guard let h = highlighted else { return nil }
        guard !rows.isEmpty else { highlighted = nil; return filter }
        highlighted = min(h, rows.count - 1)
        filled = rows[highlighted!].value
        return rows[highlighted!].value
    }
}

/// "2 h ago", "yesterday", "last week": how long ago a path was copied (row meta).
public enum RelativeAge {
    public static func text(_ date: Date, now: Date = Date()) -> String {
        let s = max(0, now.timeIntervalSince(date))
        let min = Int(s / 60), hours = Int(s / 3600), days = Int(s / 86_400)
        if min < 1 { return "just now" }
        if hours < 1 { return "\(min) min ago" }
        if days < 1 { return "\(hours) h ago" }
        if days == 1 { return "yesterday" }
        if days < 7 { return "\(days) days ago" }
        if days < 14 { return "last week" }
        if days < 60 { return "\(days / 7) weeks ago" }
        if days < 365 { return "\(days / 30) months ago" }
        return days < 730 ? "last year" : "\(days / 365) years ago"
    }
}

/// A path copied to or from a server (Lens's own history: Lens never lists the server for the Remote path part).
public struct RemoteTransferEntry: Sendable, Codable, Equatable {
    public var host: String
    /// as typed on the server: `/srv/a.png`, `~/drop` (trailing `/` dropped)
    public var path: String
    public var lastUp: Date?
    public var lastDown: Date?
    public var count: Int

    public init(host: String, path: String, lastUp: Date? = nil, lastDown: Date? = nil, count: Int = 1) {
        self.host = host
        self.path = path
        self.lastUp = lastUp
        self.lastDown = lastDown
        self.count = count
    }

    public var lastUsed: Date { max(lastUp ?? .distantPast, lastDown ?? .distantPast) }

    /// "↓ downloaded · 2 h ago", "↑ uploaded · last week", "↑↓ both · yesterday", then " · 3×" when copied more than once.
    public func meta(now: Date = Date()) -> String {
        let what: String
        switch (lastUp, lastDown) {
        case (.some, .some): what = "↑↓ both"
        case (.some, nil): what = "↑ uploaded"
        default: what = "↓ downloaded"
        }
        return "\(what) · \(RelativeAge.text(lastUsed, now: now))" + (count > 1 ? " · \(count)×" : "")
    }
}

extension HistoryStore {
    /// remembered copied paths (all servers); the least recent go first
    public static let remoteTransfersLimit = 300

    /// A successful copy: `path` on `host` (the file or folder downloaded, or the folder uploaded into) moves to the
    /// top of that server's Remote path list with its direction and time.
    public mutating func recordTransfer(host: String, path: String, direction: SCPDirection, now: Date = Date()) {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = TransferPaths.cleanRemote(path)
        guard !h.isEmpty, !TransferPaths.isSensitiveFolderOrFile(p) else { return }
        var e = remoteTransfers.first { $0.host.lowercased() == h.lowercased() && $0.path == p }
            ?? RemoteTransferEntry(host: h, path: p, count: 0)
        remoteTransfers.removeAll { $0.host.lowercased() == h.lowercased() && $0.path == p }
        e.count += 1
        if direction == .upload { e.lastUp = now } else { e.lastDown = now }
        remoteTransfers.insert(e, at: 0)
        if remoteTransfers.count > Self.remoteTransfersLimit {
            remoteTransfers.sort { $0.lastUsed > $1.lastUsed }
            remoteTransfers.removeLast(remoteTransfers.count - Self.remoteTransfersLimit)
        }
    }

    /// ⌫ on a Remote path row: forgets that path on `host` everywhere Lens remembered it (also the older folder and
    /// file history, so it doesn't come back from there).
    public mutating func forgetTransfer(host: String, path: String) {
        let h = host.lowercased(), p = TransferPaths.cleanRemote(path)
        remoteTransfers.removeAll { $0.host.lowercased() == h && $0.path == p }
        directories.removeAll { !$0.pinned && $0.kind.host?.lowercased() == h && $0.path == p }
        recentFiles.removeAll { $0.kind.host?.lowercased() == h && $0.path == p }
        for (k, v) in remoteDirs where k.lowercased() == h { remoteDirs[k] = v.filter { TransferPaths.cleanRemote($0) != p } }
    }

    /// The Remote path list for `host`: every path copied to or from it, most recent first (with direction and
    /// age), then what older Lens versions remembered without a direction, then its ssh.ini folders.
    public func remotePathChoices(host: String, configured: [String], now: Date = Date()) -> [SCPChoice] {
        let h = host.trimmingCharacters(in: .whitespaces).lowercased()
        guard !h.isEmpty else { return [] }
        var seen = Set<String>()
        var out: [SCPChoice] = []
        func add(_ c: SCPChoice) {
            let key = TransferPaths.cleanRemote(c.value)
            guard !key.isEmpty, key != "/dev/null", !TransferPaths.isSensitiveFolderOrFile(key), seen.insert(key).inserted else { return }
            out.append(c)
        }
        for e in remoteTransfers.filter({ $0.host.lowercased() == h }).sorted(by: { $0.lastUsed > $1.lastUsed }) {
            add(SCPChoice(e.path, meta: e.meta(now: now), forgettable: true))
        }
        // older history (no direction): recent files and folders on this server, newest first
        let legacy: [(path: String, date: Date)] =
            recentFiles.filter { $0.kind.host?.lowercased() == h }.map { ($0.path, $0.lastUsed) }
            + directories.filter { $0.kind.host?.lowercased() == h }.map { ($0.path, $0.lastUsed) }
        let ordered = legacy.enumerated().sorted { $0.element.date != $1.element.date ? $0.element.date > $1.element.date : $0.offset < $1.offset }
        for l in ordered.map(\.element) {
            add(SCPChoice(l.path, meta: "used · \(RelativeAge.text(l.date, now: now))", forgettable: true))
        }
        for (k, dirs) in remoteDirs where k.lowercased() == h {
            for d in dirs { add(SCPChoice(TransferPaths.cleanRemote(d), meta: "recent", forgettable: true)) }
        }
        for d in configured { add(SCPChoice(TransferPaths.cleanRemote(d), meta: "ssh.ini")) }
        return out
    }
}

/// Server rows: the existing order (this pane's server, ssh.ini, recent, ~/.ssh/config), each once, saying where it
/// comes from. Usage: `SCPServers.choices(active: "utm", configured: ini.hosts, recent: mru, sshConfig: cfg, isPAM: rules.isPAM)`
public enum SCPServers {
    public static func choices(active: String?, configured: [String], recent: [String], sshConfig: [String],
                               isPAM: (String) -> Bool = { _ in false }) -> [SCPChoice] {
        let names = SSHChoices.hosts(active: active, configured: configured, recent: recent, sshConfig: sshConfig)
        func has(_ list: [String], _ n: String) -> Bool { list.contains { $0.trimmingCharacters(in: .whitespaces).lowercased() == n.lowercased() } }
        return names.map { n in
            var from: [String] = []
            if let a = active, a.trimmingCharacters(in: .whitespaces).lowercased() == n.lowercased() { from.append("this pane") }
            if has(configured, n) { from.append("ssh.ini") }
            if has(recent, n) { from.append("recent") }
            if has(sshConfig, n) { from.append("~/.ssh/config") }
            return SCPChoice(n, meta: from.joined(separator: " · "), badge: isPAM(n) ? "password" : nil)
        }
    }
}

/// The Save to part: folders on this Mac, written with `~` and a trailing `/`. Usage:
/// `LocalFolders.split("~/Doc")` → ("~/", "Doc"); `LocalFolders.choices(typed:, listing:, recent:, home:)`
public enum LocalFolders {
    public static let defaultSaveTo = "~/Downloads/"

    /// The folder part of what is typed (up to the last `/`) and the name being typed.
    public static func split(_ typed: String) -> (dir: String, name: String) {
        guard let cut = typed.lastIndex(of: "/") else { return ("", typed) }
        return (String(typed[...cut]), String(typed[typed.index(after: cut)...]))
    }

    /// `/Users/me/x` → `~/x/`; other paths as they are, always ending in `/`.
    public static func display(_ path: String, home: String) -> String {
        var p = path
        if p == home { p = "~" } else if p.hasPrefix(home + "/") { p = "~" + p.dropFirst(home.count) }
        return p.hasSuffix("/") ? p : p + "/"
    }

    /// `~/x/` → `/Users/me/x` (absolute, no trailing slash); empty → ~/Downloads.
    public static func absolute(_ typed: String, home: String) -> String {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return TransferPaths.absoluteLocal(t.isEmpty ? defaultSaveTo : t, home: home)
    }

    /// Completions for what is typed: the subfolders of the typed folder (`listing`: their names; hidden ones only
    /// when the name typed starts with `.`), then recent local folders (absolute paths), then the usual three.
    public static func choices(typed: String, listing: [String], recent: [String], home: String) -> [SCPChoice] {
        let (dir, name) = split(typed)
        var seen = Set<String>()
        var out: [SCPChoice] = []
        func add(_ v: String, _ meta: String) { if seen.insert(v).inserted { out.append(SCPChoice(v, meta: meta)) } }
        if !dir.isEmpty {
            for n in listing.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending })
            where !n.isEmpty && (name.hasPrefix(".") || !n.hasPrefix(".")) {
                add(dir + n + "/", "folder")
            }
        }
        for r in recent { add(display(r, home: home), "recent") }
        for d in ["~/Downloads/", "~/Desktop/", "~/Documents/"] { add(d, "") }
        return out
    }
}

/// What the line copies: the scp command (shell words) Lens runs on the shared connection.
/// Usage: `SCPCommand.shell(options: "-r -o …", sources: [SCPCommand.remoteSpec(host: "utm", path: "/srv/a b")], dest: "/Users/me/Downloads/a b")`
public enum SCPCommand {
    /// `host:path` quoted for the local shell, keeping `~` for the server to expand: `'utm':~'/x y'`, `'utm:/srv/a b'`.
    public static func remoteSpec(host: String, path: String) -> String {
        if path == "~" { return "\(Template.quote(host)):~" }
        if path.hasPrefix("~/") { return "\(Template.quote(host)):~\(Template.quote(String(path.dropFirst())))" }
        return Template.quote("\(host):\(path)")
    }

    /// `scp OPTIONS -- SOURCES… DEST` (sources and dest already quoted: local paths with `Template.quote`, remote
    /// ones with `remoteSpec`). `--` keeps a name starting with `-` from being read as an option.
    public static func shell(options: String, sources: [String], dest: String) -> String {
        (["scp"] + (options.isEmpty ? [] : [options]) + ["--"] + sources + [dest]).joined(separator: " ")
    }

    /// The argv of one copy, unquoted (what scp receives): download = `scp -r host:path DEST`, upload =
    /// `scp -r SOURCES… host:path`. The engine adds its connection options in front.
    public static func argv(direction: SCPDirection, host: String, remotePath: String, local: [String]) -> [String] {
        let remote = "\(host):\(TransferPaths.cleanRemote(remotePath))"
        return direction == .download ? ["scp", "-r", remote] + local.prefix(1) : ["scp", "-r"] + local + [remote]
    }

    /// The line under the boxes: the command as you would type it (`~` for your home, quoted where needed).
    public static func preview(direction: SCPDirection, host: String, remotePath: String, local: [String], home: String) -> String {
        let h = host.isEmpty ? "SERVER" : host
        let p = remotePath.trimmingCharacters(in: .whitespaces).isEmpty ? (direction == .download ? "PATH" : "~") : remotePath
        func show(_ l: String) -> String {
            let short = l == home ? "~" : l.hasPrefix(home + "/") ? "~" + l.dropFirst(home.count) : l
            return short.contains(where: { " '\"$`\\!*?()[]{}&;|<>".contains($0) }) ? Template.quote(short) : short
        }
        let remote = "\(h):\(p)".contains(" ") ? Template.quote("\(h):\(p)") : "\(h):\(p)"
        let locals = local.isEmpty ? [direction == .download ? "~/Downloads/" : "FILES"] : local.map(show)
        let words = direction == .download ? ["scp", "-r", remote] + locals.prefix(1) : ["scp", "-r"] + locals.prefix(3) + (local.count > 3 ? ["…"] : []) + [remote]
        return words.joined(separator: " ")
    }
}

/// What ⏎ copies, checked: the part to fix and why, or the copy to start.
public enum SCPLineCheck: Sendable, Equatable {
    case fix(SCPPart, String)
    case download(host: String, remotePath: String, saveTo: String)
    case upload(host: String, sources: [String], remotePath: String)

    /// `saveTo` absolute (or empty = ~/Downloads); an empty upload Remote path means the login folder (`~`).
    public static func check(direction: SCPDirection, server: String, remotePath: String, saveTo: String,
                             send: [String], home: String) -> SCPLineCheck {
        let host = server.trimmingCharacters(in: .whitespaces)
        if direction == .upload && send.isEmpty { return .fix(.send, "Nothing to send: ⌃O picks files") }
        if host.isEmpty { return .fix(.server, "Type a server (⌃Y lists them)") }
        if host.contains(where: { $0.isWhitespace || $0 == "'" || $0 == "\"" }) || host.hasPrefix("-") {
            return .fix(.server, "“\(host)” is not an ssh name (no spaces, quotes or leading -)")
        }
        let path = remotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        switch direction {
        case .download:
            if path.isEmpty { return .fix(.remotePath, "Type the file or folder to copy from \(host) (⌃Y lists what you copied before)") }
            return .download(host: host, remotePath: TransferPaths.cleanRemote(path), saveTo: LocalFolders.absolute(saveTo, home: home))
        case .upload:
            return .upload(host: host, sources: send, remotePath: path.isEmpty ? "~" : TransferPaths.cleanRemote(path))
        }
    }
}


/// The warning toast of a transfer that failed (`Upload failed` / `Download failed` + the first line that says why), so a
/// failure is never only a glyph on the menu-bar pip.
/// Usage: `TransferFailure.toast(upload: true, message: job.message)` → ("Upload failed", "Permission denied (publickey).")
public enum TransferFailure {
    public static func toast(upload: Bool, message: String?) -> (title: String, detail: String) {
        let lines = (message ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Log:") && !($0.hasPrefix("scp ") && $0.hasSuffix(" failed.")) }
        // the generic hint says nothing: scp's own line is the reason
        let why = lines.first == "Transfer failed." && lines.count > 1 ? Array(lines.dropFirst()) : lines
        return (upload ? "Upload failed" : "Download failed", String((why.first ?? "See Activity (⌘Y)").prefix(160)))
    }
}
