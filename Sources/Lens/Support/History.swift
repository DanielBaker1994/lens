import AppKit
import Foundation
import LensCore

/// Persistent MRU history (rewrite instructions, SSH hosts, per-host remote folders, pinned / frequent folders and
/// recently moved files) at ~/Library/Application Support/lens/history.json,
/// plus direct `~/.ssh/config` reading (with Include glob expansion) and `~/external/lens/ssh.ini` (common hosts + folders).
@MainActor
final class History {
    static let shared = History()
    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/lens/history.json")
    static let sshConfig = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/config")
    /// $LENS_SSH_INI overrides the path (tests).
    static let serversINI = ProcessInfo.processInfo.environment["LENS_SSH_INI"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("external/lens/ssh.ini")

    private(set) var store: HistoryStore

    private init() {
        if let data = try? Data(contentsOf: Self.file),
           let decoded = try? JSONDecoder().decode(HistoryStore.self, from: data) {
            store = decoded
        } else {
            store = HistoryStore()
        }
    }

    func recordRewrite(_ instruction: String) {
        let before = store
        store.recordRewrite(instruction)
        if store != before { save() }
    }

    func recordSSH(host: String, remoteDir: String? = nil) {
        let before = store
        store.recordSSH(host: host, remoteDir: remoteDir)
        if store != before { save() }
    }

    /// SSH to server…'s Then run after ⏎ (kept only when it differs from the server's `[run]` line).
    func recordSSHRun(host: String, typed: String, configured: String?) { mutate { $0.recordSSHRun(host: host, typed: typed, configured: configured) } }

    /// The remembered Then run values saved in the last 24 hours (`SSHRun.rememberedTTL`), by server key.
    func freshSSHRunMemory() -> [String: String] { store.freshSSHRuns() }
    /// The form's `×` on the `remembered` chip.
    func forgetSSHRun(host: String) { mutate { $0.forgetSSHRun(host: host) } }

    func rewriteSuggestions() -> [String] { store.rewriteInstructions }
    /// Upload destinations for `host`: recently used, then its ssh.ini folders, then `~`.
    func dirSuggestions(for host: String) -> [String] {
        SSHChoices.dirs(recent: store.remoteDirs[host] ?? [], configured: Self.servers().paths[host] ?? [])
    }
    func recentHosts() -> [String] { store.sshHosts }

    /// Recent History ▸ Clear Recent History: rewrite instructions and servers (folders and files stay).
    func clear() {
        mutate { $0.clearRecentHistory() }
    }

    // MARK: folders and files moved (Folders & Paths ▸, "Download from saved folder…")

    func recordLocalTransfer(filePath: String) { mutate { $0.recordLocalTransfer(filePath: filePath) } }
    func recordRemoteTransfer(host: String, remotePath: String, isDirectory: Bool) {
        mutate { $0.recordRemoteTransfer(host: host, remotePath: remotePath, isDirectory: isDirectory) }
    }
    /// A successful copy (SCP lines): the path on `host` goes to the top of its Remote path list, with direction and time.
    func recordTransfer(host: String, path: String, direction: SCPDirection) {
        mutate { $0.recordTransfer(host: host, path: path, direction: direction) }
    }
    /// ⌫ on a Remote path row.
    func forgetTransfer(host: String, path: String) { mutate { $0.forgetTransfer(host: host, path: path) } }
    /// The Remote path rows for `host`: copied paths (most recent first), then its ssh.ini folders.
    func remotePathChoices(host: String) -> [SCPChoice] {
        let ini = Self.servers().paths
        let configured = ini.first { $0.key.lowercased() == host.lowercased() }?.value ?? []
        return store.remotePathChoices(host: host, configured: configured)
    }
    /// Local folders Lens copied into or from (pinned, then frequent), for the Save to part.
    func recentLocalFolders() -> [String] {
        (store.pinnedDirectories + store.frequentDirectories(limit: 12)).filter { $0.kind == .local }.map(\.path)
    }
    func togglePin(id: String) { mutate { $0.togglePin(id: id) } }
    /// Directories & Paths ▸ Pin Local Folder… / Pin Server Folder…
    func pinLocalDirectory(_ path: String) { mutate { $0.pinDirectory(kind: .local, path: path) } }
    func pinRemoteDirectory(host: String, path: String) { mutate { $0.pinDirectory(kind: .remote(host: host), path: path) } }
    func clearRecentDirectoriesAndPaths() { mutate { $0.clearRecentDirectoriesAndPaths() } }
    func clearPinnedDirectories() { mutate { $0.clearPinnedDirectories() } }

    var pinnedDirectories: [DirectoryEntry] { store.pinnedDirectories }
    func frequentDirectories(limit: Int = 10) -> [DirectoryEntry] { store.frequentDirectories(limit: limit) }
    var recentFiles: [RecentFileEntry] { store.recentFiles }
    /// "Download from saved folder…": pinned and frequent server folders, then the `[host]` folders in ssh.ini.
    func savedRemoteDirectories() -> [DirectoryEntry] {
        HistoryStore.mergedRemoteDirectories(saved: store.savedRemoteDirectories(), configured: Self.servers())
    }
    var hasSavedRemoteDirs: Bool { !savedRemoteDirectories().isEmpty }

    private func mutate(_ change: (inout HistoryStore) -> Void) {
        let before = store
        change(&store)
        if store != before { save() }
    }

    /// SSH hosts for the pick step: the terminal's active ssh host, ssh.ini hosts, recently used, then every
    /// non-wildcard host in `~/.ssh/config` (and its Includes).
    func sshHosts(preferred: String? = nil) -> [String] {
        let cfg = (try? String(contentsOf: Self.sshConfig, encoding: .utf8)) ?? ""
        let raw = SSHHosts.list(configText: cfg, read: { try? String(contentsOfFile: $0, encoding: .utf8) })
            .filter { $0 != "github.com" }
        return SSHChoices.hosts(active: preferred, configured: Self.servers().hosts, recent: store.sshHosts, sshConfig: raw)
    }

    /// The SCP line's Server rows: the same order as `sshHosts`, each saying where it comes from (and `password` for [pam]).
    func scpServers(preferred: String?, isPAM: (String) -> Bool) -> [SCPChoice] {
        let cfg = (try? String(contentsOf: Self.sshConfig, encoding: .utf8)) ?? ""
        let raw = SSHHosts.list(configText: cfg, read: { try? String(contentsOfFile: $0, encoding: .utf8) })
            .filter { $0 != "github.com" }
        return SCPServers.choices(active: preferred, configured: Self.servers().hosts, recent: store.sshHosts, sshConfig: raw, isPAM: isPAM)
    }

    private var sshTargetsCache: (sshMtime: Date?, iniMtime: Date?, recent: [String], result: [String])?

    /// SSH to server…'s Server box: recently used first, then ssh.ini's servers, then ~/.ssh/config (+ Includes).
    /// Cached by file mtime + recent hosts so Hyper+S does not re-read/re-parse SSH configs on every press.
    func sshTargets() -> [String] {
        let fm = FileManager.default
        let sshMtime = (try? fm.attributesOfItem(atPath: Self.sshConfig.path)[.modificationDate]) as? Date
        let iniMtime = (try? fm.attributesOfItem(atPath: Self.serversINI.path)[.modificationDate]) as? Date
        if let c = sshTargetsCache, c.sshMtime == sshMtime, c.iniMtime == iniMtime, c.recent == store.sshHosts {
            return c.result
        }
        let cfg = (try? String(contentsOf: Self.sshConfig, encoding: .utf8)) ?? ""
        let raw = SSHHosts.list(configText: cfg, read: { try? String(contentsOfFile: $0, encoding: .utf8) }).filter { $0 != "github.com" }
        let out = SSHChoices.hosts(active: nil, configured: store.sshHosts, recent: Self.servers().hosts, sshConfig: raw)
        sshTargetsCache = (sshMtime, iniMtime, store.sshHosts, out)
        return out
    }

    /// ~/external/lens/ssh.ini, read fresh each time (a commented template is written when there is none).
    static func servers() -> SSHServersINI {
        ensureServersINI()
        return SSHServersINI.parse((try? String(contentsOf: serversINI, encoding: .utf8)) ?? "")
    }

    static func ensureServersINI() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: serversINI.path) else { return }
        try? fm.createDirectory(at: serversINI.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? SSHServersINI.template.write(to: serversINI, atomically: true, encoding: .utf8)) != nil {
            Log.info("ssh", "wrote the template \(serversINI.path)")
        }
    }

    static func openServersINI() {
        ensureServersINI()
        NSWorkspace.shared.open(serversINI)
    }

    /// Opens ~/external/lens/ssh.ini (template if new) and ~/.ssh/config (created if missing).
    static func openSSHConfig() {
        openServersINI()
        openSSHConfigFile()
    }

    /// Opens ~/.ssh/config (created if missing).
    static func openSSHConfigFile() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: sshConfig.path) {
            try? fm.createDirectory(at: sshConfig.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? "# SSH host aliases used by ssh, scp, and Lens\n".write(to: sshConfig, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(sshConfig)
    }

    private func save() {
        let dir = Self.file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(store) {
            try? data.write(to: Self.file, options: .atomic)
        }
    }
}
