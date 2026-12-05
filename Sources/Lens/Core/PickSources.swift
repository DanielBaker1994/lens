import Foundation
import LensCore

/// Where a pick step's rows come from: built-in lists (ssh hosts, Webex chats/files, recent files) or a command's lines.
/// Usage: `try await PickSources.options("lens:webex-rooms", config: c, pick: nil)`
@MainActor
enum PickSources {
    static let manageServers = PickOption(title: "Manage servers…", value: "lens:manage-servers")

    static func options(_ spec: String, config: Config, pick: PickOption?) async throws -> [PickOption] {
        let expanded = pick.map { spec.replacingOccurrences(of: "{pick}", with: $0.value) } ?? spec
        let name = expanded.split(separator: " ").first.map(String.init) ?? expanded
        switch name {
        case "lens:ssh-hosts":
            return Servers.all().map { PickOption(title: $0) } + [manageServers]
        case "lens:webex-rooms":
            return try await Webex(config: config).rooms().map {
                PickOption(title: "\($0.title)  ·  \($0.type == "direct" ? "person" : "space")", value: $0.id)
            }
        case "lens:webex-files":
            guard let room = pick?.value else { return [] }
            let w = try Webex(config: config)
            let refs = Array(try await w.files(room: room).prefix(40))
            var rows: [PickOption] = []
            for r in refs {   // names come from HEAD requests (the API only returns file URLs)
                let i = await w.info(r.url)
                let size = i.size > 0 ? ByteCountFormatter.string(fromByteCount: Int64(i.size), countStyle: .file) : ""
                rows.append(PickOption(title: [i.name, size, r.from, String(r.created.prefix(10))].filter { !$0.isEmpty }.joined(separator: "  ·  "), value: r.url))
            }
            return rows
        case "lens:chrome-tabs":
            return await Chrome.options()
        case "lens:recent-files":
            return recentFiles().map { PickOption(title: "\($0.lastPathComponent)  ·  \($0.deletingLastPathComponent().lastPathComponent)", value: $0.path) }
        default:
            let r = await Runner.run(expanded, env: config.environment, timeout: 15)
            return r.stdout.split(separator: "\n").map { PickOption.parse(String($0)) }
        }
    }

    /// Files changed in the last 14 days in Downloads, Desktop, Documents (newest first, 40).
    static func recentFiles() -> [URL] {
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
