import Foundation
import LensCore

/// Where a pick step's rows come from: built-in lists (ssh hosts, Webex chats/files, recent files) or a command's lines.
/// Usage: `try await PickSources.options("lens:webex-rooms", config: c, pick: nil)`
@MainActor
enum PickSources {
    static let manageServers = PickOption(title: "Manage servers…", value: "lens:manage-servers")
    nonisolated static let errorMarker = "lens:error"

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
            guard !refs.isEmpty else { return [] }
            let started = Date()
            let maxConcurrent = 6
            let infos = await withTaskGroup(of: (Int, (name: String, size: Int)).self, returning: [(name: String, size: Int)].self) { group in
                var results = Array<(name: String, size: Int)?>(repeating: nil, count: refs.count)
                var nextIndex = 0
                while nextIndex < min(maxConcurrent, refs.count) && !Task.isCancelled && !Webex.tokenInvalidated {
                    let i = nextIndex
                    let url = refs[i].url
                    nextIndex += 1
                    group.addTask { (i, await w.info(url)) }
                }
                for await (idx, info) in group {
                    results[idx] = info
                    if !Task.isCancelled && !Webex.tokenInvalidated && nextIndex < refs.count {
                        let i = nextIndex
                        let url = refs[i].url
                        nextIndex += 1
                        group.addTask { (i, await w.info(url)) }
                    }
                }
                return results.enumerated().map { idx, val in
                    val ?? (URL(string: refs[idx].url)?.lastPathComponent ?? "file", 0)
                }
            }
            guard !Task.isCancelled else { return [] }
            if Webex.tokenInvalidated { throw Webex.Failure.unauthorized }
            Log.info("webex", "fetched metadata for \(refs.count) files (concurrency \(maxConcurrent)) in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
            return zip(refs, infos).map { r, i in
                let size = i.size > 0 ? ByteCountFormatter.string(fromByteCount: Int64(i.size), countStyle: .file) : ""
                return PickOption(title: [i.name, size, r.from, String(r.created.prefix(10))].filter { !$0.isEmpty }.joined(separator: "  ·  "), value: r.url)
            }
        case "lens:recent-files":
            let files = await Task.detached { recentFiles() }.value   // up to 12,000 entries: never on the main thread
            return files.map { PickOption(title: "\($0.lastPathComponent)  ·  \($0.deletingLastPathComponent().lastPathComponent)", value: $0.path) }
        default:
            let r = await Runner.run(expanded, env: config.environment, timeout: 15)
            return r.stdout.split(separator: "\n").map { PickOption.parse(String($0)) }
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
