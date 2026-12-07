import Foundation
import LensCore

/// Where a pick step's rows come from: built-in lists (SSH hosts from ssh.ini + ~/.ssh/config + MRU, recent files) or a command's lines.
/// Usage: `try await PickSources.options("lens:ssh-hosts", config: c, ctx: ctx, pick: nil)`
@MainActor
enum PickSources {
    /// Opens ~/external/lens/ssh.ini (common hosts + folders) and ~/.ssh/config.
    static let editSSHConfig = PickOption(title: "Edit servers & folders (ssh.ini, ~/.ssh/config)…", value: "lens:edit-ssh-config")
    nonisolated static let errorMarker = "lens:error"

    static func options(_ spec: String, config: Config, ctx: AppContext, pick: PickOption?) async throws -> [PickOption] {
        let expanded = pick.map { spec.replacingOccurrences(of: "{pick}", with: $0.value) } ?? spec
        let name = expanded.split(separator: " ").first.map(String.init) ?? expanded
        switch name {
        case "lens:ssh-hosts":
            let hosts = History.shared.sshHosts(preferred: ctx.terminalSSHHost)
            return hosts.map { PickOption(title: $0) } + [editSSHConfig]
        case "lens:recent-files":
            let files = await Task.detached { recentFiles() }.value   // up to 12,000 entries: never on the main thread
            let now = Date()
            return files.map { PickOption(title: "\($0.url.lastPathComponent)  ·  \(RecentFiles.subtitle($0, now: now))", value: $0.url.path) }
        default:
            let r = await Runner.run(expanded, env: config.environment, timeout: 15)
            return r.stdout.split(separator: "\n").map { PickOption.parse(String($0)) }
        }
    }

    static func emptyMessage(for spec: String?) -> String {
        switch spec?.split(separator: " ").first.map(String.init) {
        case "lens:recent-files": return "No recent files found in Downloads, Desktop, or Documents (last 14 days)."
        case "lens:ssh-hosts": return "No SSH hosts found in ~/external/lens/ssh.ini or ~/.ssh/config."
        default: return "No options available."
        }
    }

    /// Files changed in the last 14 days in Downloads, Desktop, Documents (newest first, 40); see `RecentFiles`.
    nonisolated static func recentFiles() -> [RecentFiles.Candidate] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]
        var found: [RecentFiles.Candidate] = []
        for dir in ["Downloads", "Desktop", "Documents"] {
            let root = home.appendingPathComponent(dir)
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var n = 0
            for case let u as URL in e {
                n += 1
                if n > 4000 { break }
                if e.level > 3 { e.skipDescendants(); continue }
                guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true,
                      let d = v.contentModificationDate else { continue }
                found.append(.init(url: u, modified: d, size: v.fileSize ?? 0))
            }
        }
        return RecentFiles.pick(found, root: home)
    }
}
