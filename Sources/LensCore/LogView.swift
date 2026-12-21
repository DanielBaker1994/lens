import Foundation

/// What the View Logs window shows: the older log (greyed) above the current one, filtered, capped to the newest lines.
/// Usage: `LogView.lines(old: oldText, current: text, filter: "ERROR")` → `[Line]`; `LogView.plain(lines)` is what Copy All copies.
public enum LogView {
    public static let maxLines = 5000

    public struct Line: Equatable, Sendable {
        public var text: String
        /// from `lens.log.1` (shown greyed)
        public var isOld: Bool
        public init(text: String, isOld: Bool) { self.text = text; self.isOld = isOld }
    }

    /// Case-insensitive substring filter (empty = everything), then the last `maxLines` lines, oldest first.
    public static func lines(old: String?, current: String, filter: String, max: Int = maxLines) -> [Line] {
        func split(_ t: String, _ isOld: Bool) -> [Line] {
            var parts = t.components(separatedBy: "\n")
            if parts.last == "" { parts.removeLast() }
            return parts.map { Line(text: $0, isOld: isOld) }
        }
        var all = split(old ?? "", true) + split(current, false)
        let f = filter.trimmingCharacters(in: .whitespaces)
        if !f.isEmpty { all = all.filter { $0.text.range(of: f, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }
        return Array(all.suffix(max))
    }

    public static func plain(_ lines: [Line]) -> String { lines.map(\.text).joined(separator: "\n") }
}
