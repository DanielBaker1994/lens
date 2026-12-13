import Foundation

/// The Recent Screenshots tab's pure half (BANSHO-MERGE-PLAN §4.2): the screenshot history folder as rows (the same `RecentList.Row` the
/// Recent Files tab uses, so ⏎, marks, the row menu and drag-out are one code path), the thumbnail cache key, the empty states, the footer.
/// Usage: `ShotList.rows(ShotList.scan(dir: d), query: "", now: Date())` → newest first; `ShotList.thumbKey(file)` → `path@mtime`.
public enum ShotList {
    public struct File: Equatable, Sendable {
        public let path: String
        public let modified: Date
        public let size: Int
        public init(path: String, modified: Date, size: Int) { self.path = path; self.modified = modified; self.size = size }
    }

    public static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "heic", "tif", "tiff", "bmp", "webp"]
    public static let limit = 200

    /// The history folder's pictures (by extension: the folder is Lens's own), newest first. Missing folder = [].
    public static func scan(dir: String, limit: Int = ShotList.limit) -> [File] {
        let base = (dir as NSString).expandingTildeInPath
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: base) else { return [] }
        var out: [File] = []
        for n in names where !n.hasPrefix(".") && imageExtensions.contains((n as NSString).pathExtension.lowercased()) {
            let p = base + "/" + n
            guard let a = try? FileManager.default.attributesOfItem(atPath: p), (a[.type] as? FileAttributeType) == .typeRegular,
                  let m = a[.modificationDate] as? Date else { continue }
            out.append(File(path: p, modified: m, size: (a[.size] as? Int) ?? 0))
        }
        return Array(out.sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.path > $1.path }.prefix(limit))
    }

    /// The thumbnail cache key: a changed file (same path, new mtime) is a new thumbnail.
    public static func thumbKey(_ f: File) -> String { thumbKey(path: f.path, modified: f.modified) }
    public static func thumbKey(path: String, modified: Date) -> String { "\(path)@\(Int(modified.timeIntervalSince1970 * 1000))" }

    /// Newest first, filtered like Recent (`*.png`, words, `!reject`); `why` is the file size.
    public static func rows(_ files: [File], query: String, now: Date, home: String = NSHomeDirectory()) -> [RecentList.Row] {
        let sizes = Dictionary(files.map { ($0.path, $0.size) }, uniquingKeysWith: { a, _ in a })
        let entries = files.map { RecentEntry(path: $0.path, at: $0.modified.timeIntervalSince1970, why: .screenshot) }
        return RecentList.rows(entries, query: query, now: now, home: home).map {
            RecentList.Row(entry: $0.entry, name: $0.name, folder: $0.folder, why: sizeLabel(sizes[$0.path] ?? 0), age: $0.age)
        }
    }

    public static func sizeLabel(_ bytes: Int) -> String {
        if bytes >= 1_000_000 { return String(format: "%.1f MB", Double(bytes) / 1_000_000) }
        return "\(max(1, (bytes + 500) / 1000)) KB"
    }

    public static func emptyMessage(query: String, folder: String, folderExists: Bool) -> String {
        if !query.isEmpty { return "Nothing matches “\(query)”." }
        return folderExists ? "No screenshots yet: Hyper+X takes one.\n\(folder)" : "No screenshot folder yet: Hyper+X takes the first one.\n\(folder)"
    }

    /// The line under the header while rows are marked.
    public static func markedLine(_ n: Int, verb: String) -> String {
        n >= 2 ? "\(n) marked · ⌘M merge into one · ⏎ \(verb) them" : "1 marked · mark one more to merge · ⏎ \(verb) it"
    }

    /// The footer: ⌘M only once two are marked; `verb` is what ⏎ does (Preview on one picture).
    /// `filterTyped`: a filter is typed and still has the keyboard, so Space types: the footer says `↓ Space Mark` (↓ gives the list the keyboard).
    public static func footer(marked: Int, verb: String, esc: String, filterTyped: Bool = false) -> String {
        var p = ["⏎ \(verb)\(marked > 1 ? " \(marked)" : "")", RecentList.markLabel(filterTyped: filterTyped), "⇧Space Look", "⌘E Edit"]
        if marked > 1 { p.append("⌘M Merge") }
        p += ["⌘T Text", "⌘K Actions", "⌃U SCP", "Tab Next tab", esc]
        return p.joined(separator: "   ")
    }
}
