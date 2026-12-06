import Foundation
import LensCore

/// Where a pick step's rows come from: built-in lists (SSH hosts from ssh.ini + ~/.ssh/config + MRU, recent files) or a command's lines.
/// Usage: `try await PickSources.options("lens:ssh-hosts", config: c, ctx: ctx, pick: nil)`
@MainActor
enum PickSources {
    static let editSSHConfig = PickOption(title: "Edit ~/.ssh/config…", value: "lens:edit-ssh-config")
    static let editServersINI = PickOption(title: "Edit common servers & folders (~/external/lens/ssh.ini)…", value: "lens:edit-ssh-ini")
    nonisolated static let errorMarker = "lens:error"

    static func options(_ spec: String, config: Config, ctx: AppContext, pick: PickOption?) async throws -> [PickOption] {
        let expanded = pick.map { spec.replacingOccurrences(of: "{pick}", with: $0.value) } ?? spec
        let name = expanded.split(separator: " ").first.map(String.init) ?? expanded
        switch name {
        case "lens:ssh-hosts":
            let hosts = History.shared.sshHosts(preferred: ctx.terminalSSHHost)
            return hosts.map { PickOption(title: $0) } + [editServersINI, editSSHConfig]
        case "lens:recent-files":
            let files = await Task.detached { recentFiles() }.value   // up to 12,000 entries: never on the main thread
            return files.map { PickOption(title: "\($0.lastPathComponent)  ·  \($0.deletingLastPathComponent().lastPathComponent)", value: $0.path) }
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

    /// Files changed in the last 14 days in Downloads, Desktop, Documents (newest first, 40).
    nonisolated static func recentFiles() -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let cutoff = Date().addingTimeInterval(-14 * 86400)
        var found: [(URL, Date)] = []
        for dir in ["Downloads", "Desktop", "Documents"] {
            guard let e = fm.enumerator(at: home.appendingPathComponent(dir), includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                                        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var n = 0
            for case let u as URL in e {
                n += 1
                if n > 4000 { break }
                if e.level > 3 { e.skipDescendants(); continue }
                guard let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]), v.isRegularFile == true,
                      let d = v.contentModificationDate, d > cutoff else { continue }
                found.append((u, d))
            }
        }
        return found.sorted { $0.1 > $1.1 }.prefix(40).map(\.0)
    }
}
