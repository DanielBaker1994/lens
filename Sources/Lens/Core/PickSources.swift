import Foundation
import LensCore

/// Where a pick step's rows come from: built-in lists (SSH hosts from ssh.ini + ~/.ssh/config + MRU, recent files) or a command's lines.
/// Usage: `try await PickSources.options("lens:ssh-hosts", config: c, ctx: ctx, pick: nil)`
@MainActor
enum PickSources {
    /// Opens ~/external/lens/ssh.ini (common hosts + folders) and ~/.ssh/config.
    static let editSSHConfig = PickOption(title: "Edit servers & folders…", value: "lens:edit-ssh-config")   // one name (UI audit F13): ssh.ini + ~/.ssh/config
    nonisolated static let errorMarker = "lens:error"
    /// Last row of a server folder listing: type a name instead (hidden or nested files, or an empty listing).
    nonisolated static let typeFilename = "lens:type-filename"

    /// `host:dir` as a pick value (and back): the host is everything before the first `:`.
    nonisolated static func remoteDirValue(host: String, dir: String) -> String { "\(host):\(dir)" }
    nonisolated static func parseRemoteDir(_ value: String) -> (host: String, dir: String)? {
        guard let cut = value.firstIndex(of: ":") else { return nil }
        let host = String(value[..<cut]), dir = String(value[value.index(after: cut)...])
        return host.isEmpty ? nil : (host, TransferPaths.cleanRemote(dir))
    }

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
        case "lens:remote-dirs":
            let dirs = History.shared.savedRemoteDirectories().map { d in
                let host = d.kind.host ?? ""
                return PickOption(title: "\(host):\(d.path)", value: remoteDirValue(host: host, dir: d.path))
            }
            return dirs.isEmpty ? [] : dirs + [editSSHConfig]   // empty: emptyMessage says where folders come from
        case "lens:file-sets":
            // most recently used first, each with its item count
            let lib = FileSetLibrary.shared
            lib.reload()
            let sets = lib.sets.map { s in
                PickOption(title: "\(s.name)  ·  \(s.items.count) \(FileSetMenu.noun(s.items, plural: s.items.count != 1).lowercased())", value: s.name)
            }
            return sets
        case "lens:remote-files":
            let value = String(expanded.dropFirst(name.count)).trimmingCharacters(in: .whitespaces)
            guard let folder = parseRemoteDir(value) else { return [] }
            let files = await Executor.listRemoteFiles(host: folder.host, directory: folder.dir, env: config.environment)
            return files.map { PickOption(title: $0) } + [PickOption(title: "Type a filename in \(folder.dir)…", value: typeFilename)]
        case "lens:chrome-bookmarks":
            let bmRes = await Task.detached { ChromeBookmarks.loadAllData() }.value
            let tabsOut = await Runner.run("osascript -e \(Template.quote(ChromeBookmarks.listTabsAppleScript))", env: config.environment, timeout: 4)
            let tabs = tabsOut.status == 0 ? ChromeBookmarks.parseTabs(tabsOut.stdout) : []
            if bmRes.permissionDenied {
                Log.info("pick", "chrome-bookmarks: permission denied reading ~/Library/Application Support/Google/Chrome (Full Disk Access required)")
            }
            if tabsOut.status != 0 {
                Log.info("pick", "chrome-tabs: osascript exit \(tabsOut.status): \(tabsOut.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
            return ChromeBookmarks.pickOptions(tabs: tabs, bookmarks: bmRes.bookmarks, folders: bmRes.folders, bookmarksPermissionDenied: bmRes.permissionDenied)
        default:
            let r = await Runner.run(expanded, env: config.environment, timeout: 15)
            return r.stdout.split(separator: "\n").map { PickOption.parse(String($0)) }
        }
    }

    static func emptyMessage(for spec: String?) -> String {
        switch spec?.split(separator: " ").first.map(String.init) {
        case "lens:recent-files": return "No recent files found in Downloads, Desktop, or Documents (last 14 days)."
        case "lens:ssh-hosts": return "No SSH hosts found in ~/external/lens/ssh.ini or ~/.ssh/config."
        case "lens:file-sets": return "No file sets yet: mark files in a terminal (Mark files on screen…) or add Finder files."
        case "lens:remote-dirs": return "No saved server folders yet: upload or download a file first, or add folders to ~/external/lens/ssh.ini."
        case "lens:chrome-bookmarks": return "No Chrome tabs or bookmarks found (grant Lens Automation for Chrome and Full Disk Access for Bookmarks in System Settings)."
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
