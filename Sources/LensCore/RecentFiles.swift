import Foundation

/// Filtering, ranking and labels for the "recent files" pick step (Webex attach etc.). Pure: no disk access.
/// Usage: `RecentFiles.pick(candidates, now: Date(), root: downloadsURL)` → newest-first, deduplicated, junk-free
public enum RecentFiles {
    public struct Candidate: Sendable, Equatable {
        public let url: URL
        public let modified: Date
        public let size: Int
        public init(url: URL, modified: Date, size: Int) { self.url = url; self.modified = modified; self.size = size }
    }

    public static let maxAge: TimeInterval = 14 * 86400
    private static let partialSuffixes = [".crdownload", ".download", ".part", ".tmp"]

    /// Dotfiles, Office/LibreOffice lock files and partial downloads: never worth attaching.
    public static func isJunkName(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.isEmpty || n.hasPrefix(".") || n.hasPrefix("~$") || partialSuffixes.contains { n.hasSuffix($0) }
    }

    /// Junk name, or any hidden folder below `root` (components of `root` itself are not judged).
    public static func isJunk(_ url: URL, root: URL? = nil) -> Bool {
        let comps = url.standardizedFileURL.pathComponents
        let skip = root.map { $0.standardizedFileURL.pathComponents.count } ?? 0
        return comps.dropFirst(min(skip, comps.count)).contains(where: isJunkName)
    }

    /// Files changed within `maxAge` of `now` (future dates allowed), non-empty, not junk; newest first, one per path, at most `limit`.
    public static func pick(_ files: [Candidate], now: Date = Date(), maxAge: TimeInterval = RecentFiles.maxAge,
                            limit: Int = 40, root: URL? = nil) -> [Candidate] {
        let cutoff = now.addingTimeInterval(-maxAge)
        var seen = Set<String>()
        return files
            .filter { $0.size > 0 && $0.modified > cutoff && !isJunk($0.url, root: root) }
            .sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.url.path < $1.url.path }
            .filter { seen.insert($0.url.standardizedFileURL.path).inserted }
            .prefix(max(0, limit)).map { $0 }
    }

    /// "2 days ago", "yesterday", "5 min ago", "just now".
    public static func age(_ date: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        switch s {
        case ..<60: return "just now"
        case ..<3600: return "\(s / 60) min ago"
        case ..<86400: return "\(s / 3600) h ago"
        case ..<172_800: return "yesterday"
        default: return "\(s / 86400) days ago"
        }
    }

    /// "now", "3 m", "2 h", "1 d": the short age of the Tools rows.
    public static func shortAge(_ date: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        switch s {
        case ..<60: return "now"
        case ..<3600: return "\(s / 60) m"
        case ..<86400: return "\(s / 3600) h"
        default: return "\(s / 86400) d"
        }
    }

    /// "532 B", "48 KB", "2.4 MB" (decimal units, one decimal below 10).
    public static func compactSize(_ bytes: Int) -> String {
        guard bytes >= 1000 else { return "\(max(0, bytes)) B" }
        var v = Double(bytes), unit = 0
        let units = ["B", "KB", "MB", "GB", "TB"]
        while v >= 999.5, unit < units.count - 1 { v /= 1000; unit += 1 }
        return v < 9.95 ? String(format: "%.1f %@", v, units[unit]) : String(format: "%.0f %@", v, units[unit])
    }

    /// "2 days ago · Downloads · 2.4 MB"
    public static func subtitle(_ f: Candidate, now: Date) -> String {
        [age(f.modified, now: now), f.url.deletingLastPathComponent().lastPathComponent, compactSize(f.size)]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
