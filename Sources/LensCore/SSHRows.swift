import Foundation

/// The three server rows behind Tools row 6 "SSH & SCP" (one panel with three modes, `SSHPanelMode`): server work from any app.
/// Ids and runs are the ones the rows had in Here / the old SSH tab (jobs, `Lens run`, `dev-run` and the menu bar keep working);
/// they live here, never in `DefaultActions` (nothing server-related is tied to the app in front).
/// SCP local → remote sends the Finder selection or the files on screen when there are any, else the line opens with Send empty.
/// Usage: `SSHRows.actions` → [SSH to server…, SCP remote → local, SCP local → remote]; `SSHRows.isRow(id:)`.
public enum SSHRows {
    public static let sshID = "terminal-ssh-space"
    public static let downID = "terminal-scp-down"
    public static let upID = "terminal-scp-up"
    public static let ids: [String] = [sshID, downID, upID]

    public static let actions: [Action] = {
        var ssh = Action(id: sshID, title: "SSH to server…", run: DefaultActions.sshSpaceRun)
        ssh.icon = "rectangle.split.1x2"
        ssh.keywords = ["ssh", "connect", "login", "server", "shell", "panes", "space", "workspace", "rex", "split"]
        var down = Action(id: downID, title: "SCP remote → local", run: "lens:mark-download")
        down.icon = "arrow.down.doc"
        down.keywords = ["scp", "ssh", "fetch", "download", "server", "files", "get", "pull", "copy", "remote", "local"]
        var up = Action(id: upID, title: "SCP local → remote", run: "lens:mark-upload")
        up.icon = "arrow.up.doc"
        up.keywords = ["scp", "ssh", "upload", "send", "server", "files", "put", "copy", "local", "remote"]
        return [ssh, down, up]
    }()

    public static func isRow(id: String) -> Bool { ids.contains(id) }

    /// What ⏎ does on the row (the footer verb).
    public static func verb(id: String) -> String? {
        switch id {
        case sshID: "Connect"
        case downID: "Download"
        case upID: "Upload"
        default: nil
        }
    }

    /// The one-line detail beside a row's title.
    public static func detail(id: String) -> String {
        switch id {
        case sshID: "stacked ssh panes in Rex"
        case downID: "fetch server files to this Mac"
        case upID: "send files to a server"
        default: ""
        }
    }
}

/// The one "SSH & SCP" panel (Tools row 6): three modes in one strip, `SSH ⌘1 · SCP ↓ Download ⌘2 · SCP ↑ Upload ⌘3`.
/// Usage: `SSHPanelMode.initial(query: "upload", sshHosts: hosts, inRemoteShell: false, hasLocalFiles: false)` → `.upload`
public enum SSHPanelMode: String, CaseIterable, Sendable {
    case ssh, download, upload

    public var title: String {
        switch self {
        case .ssh: "SSH"
        case .download: "SCP ↓ Download"
        case .upload: "SCP ↑ Upload"
        }
    }
    /// "SSH · SCP ↓ Download · SCP ↑ Upload" (the Tools row's detail).
    public static let stripTitle = allCases.map(\.title).joined(separator: " · ")
    /// 1–3 for ⌘1–⌘3.
    public var number: Int { Self.allCases.firstIndex(of: self)! + 1 }
    public static func mode(number: Int) -> SSHPanelMode? { allCases.indices.contains(number - 1) ? allCases[number - 1] : nil }
    public var next: SSHPanelMode { let a = Self.allCases; return a[(a.firstIndex(of: self)! + 1) % a.count] }
    public var previous: SSHPanelMode { let a = Self.allCases; return a[(a.firstIndex(of: self)! + a.count - 1) % a.count] }

    private static func words(_ query: String) -> [String] {
        query.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
    }
    private static let uploadWords: Set<String> = ["upload", "up", "send", "put"]
    private static let downloadWords: Set<String> = ["download", "down", "fetch", "pull", "get"]

    /// The server the query names: a word equal to a host (case-insensitive), else the one host that contains the query; nil otherwise.
    public static func matchingHost(query: String, sshHosts: [String]) -> String? {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return nil }
        let ws = words(query)
        if let h = sshHosts.first(where: { $0.lowercased() == q || ws.contains($0.lowercased()) }) { return h }
        let partial = sshHosts.filter { h in ws.contains { $0.count >= 2 && h.lowercased().contains($0) } }
        return partial.count == 1 ? partial[0] : nil
    }

    /// Which mode the panel opens in, from what was typed on Tools before ⏎: upload words, download words, a server's name, `scp`.
    /// `scp` alone: a remote shell in front downloads, local files (selected / on screen) upload, else download.
    /// A server's name decides SSH, except next to `scp` itself ("scp prod" is still an scp).
    public static func initial(query: String, sshHosts: [String], inRemoteShell: Bool, hasLocalFiles: Bool) -> SSHPanelMode {
        let ws = words(query)
        func has(_ set: Set<String>, long: String) -> Bool { ws.contains { set.contains($0) || ($0.count >= 3 && long.hasPrefix($0)) } }
        if has(uploadWords, long: "upload") { return .upload }
        if has(downloadWords, long: "download") { return .download }
        let scp = ws.contains("scp")
        if !scp, matchingHost(query: query, sshHosts: sshHosts) != nil { return .ssh }
        if scp { return inRemoteShell ? .download : (hasLocalFiles ? .upload : .download) }
        return .ssh
    }
}

extension SSHPanelMode {
    /// The mode a key asks for inside the panel: ⌘1–⌘3 directly, ⌃Tab / ⌃⇧Tab next / previous (wrapping); nil for any other key.
    /// Usage: `SSHPanelMode.mode(for: KeyStroke(keyCode: 19, characters: "2", cmd: true), current: .ssh)` → `.download`
    public static func mode(for k: KeyStroke, current: SSHPanelMode) -> SSHPanelMode? {
        if k.cmdOnly, let n = Int(k.characters) { return mode(number: n) }
        if k.keyCode == NavigationKey.Code.tab, k.ctrl, !k.cmd, !k.opt { return k.shift ? current.previous : current.next }
        return nil
    }
}
