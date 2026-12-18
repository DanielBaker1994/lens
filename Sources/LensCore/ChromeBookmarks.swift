import Foundation

/// Reads Google Chrome's local `Bookmarks` JSON across profiles (`Default`, `Profile *`) for fuzzy search in the palette.
/// Pure JSON parser + filesystem reader; opening the URL in a new Chrome tab happens in `LensApp`.
/// Usage: `ChromeBookmarks.pickOptions(ChromeBookmarks.loadAll())`.
public struct ChromeBookmark: Equatable, Sendable {
    public let name: String
    public let url: String
    public let folder: String

    public init(name: String, url: String, folder: String = "") {
        self.name = name
        self.url = url
        self.folder = folder
    }
}

public enum ChromeBookmarks {
    /// Default Chrome user data directory on macOS.
    public static var defaultChromeDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome", isDirectory: true)
    }

    /// Loads and deduplicates bookmarks across `Default` and `Profile *` under `chromeDir`.
    public static func loadAll(chromeDir: URL? = nil) -> [ChromeBookmark] {
        let base = chromeDir ?? defaultChromeDir
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        let profileDirs = entries
            .filter { url in
                let name = url.lastPathComponent
                return name == "Default" || name.hasPrefix("Profile ")
            }
            .sorted { a, b in
                if a.lastPathComponent == "Default" { return true }
                if b.lastPathComponent == "Default" { return false }
                return a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
            }
        var seen = Set<String>()
        var all: [ChromeBookmark] = []
        for dir in profileDirs {
            let file = dir.appendingPathComponent("Bookmarks")
            guard let data = try? Data(contentsOf: file) else { continue }
            for bm in parse(data) where seen.insert(bm.url).inserted {
                all.append(bm)
            }
        }
        return all
    }

    /// Parses one Chrome `Bookmarks` JSON file (`roots.bookmark_bar`, `roots.other`, `roots.synced`).
    public static func parse(_ data: Data) -> [ChromeBookmark] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = root["roots"] as? [String: Any] else {
            return []
        }
        var out: [ChromeBookmark] = []
        var seen = Set<String>()
        let orderedKeys = ["bookmark_bar", "other", "synced"]
        let extraKeys = roots.keys.filter { !orderedKeys.contains($0) }.sorted()
        for key in orderedKeys + extraKeys {
            guard let node = roots[key] as? [String: Any] else { continue }
            walk(node, path: [], isRoot: true, seen: &seen, out: &out)
        }
        return out
    }

    private static func walk(_ node: [String: Any], path: [String], isRoot: Bool, seen: inout Set<String>, out: inout [ChromeBookmark]) {
        let type = (node["type"] as? String) ?? ""
        let rawName = ((node["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if type == "url", let rawURL = node["url"] as? String {
            let url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = url.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://"), seen.insert(url).inserted else { return }
            let title = rawName.isEmpty ? shortURL(url) : rawName
            out.append(ChromeBookmark(name: title, url: url, folder: path.joined(separator: " / ")))
            return
        }
        if let children = node["children"] as? [[String: Any]] {
            let nextPath = (isRoot || rawName.isEmpty) ? path : path + [rawName]
            for child in children {
                walk(child, path: nextPath, isRoot: false, seen: &seen, out: &out)
            }
        }
    }

    /// Formats bookmarks as `.pick` options so `PickOption.filter` fuzzy-matches name, folder, and host/path.
    public static func pickOptions(_ bookmarks: [ChromeBookmark]) -> [PickOption] {
        bookmarks.map { b in
            let host = shortURL(b.url)
            let detail = b.folder.isEmpty ? host : "\(b.folder)  ·  \(host)"
            return PickOption(title: "\(b.name)  ·  \(detail)", value: b.url)
        }
    }

    static func shortURL(_ raw: String) -> String {
        guard let u = URL(string: raw), let host = u.host else { return raw }
        let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let path = u.path
        if path.isEmpty || path == "/" { return cleanHost }
        let clipped = path.count > 36 ? String(path.prefix(36)) + "…" : path
        return cleanHost + clipped
    }
}
