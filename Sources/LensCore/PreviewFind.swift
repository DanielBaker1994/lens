import Foundation

/// Browser-style find over a rendered preview (Format Text's pane and its expanded window): case-insensitive substring
/// matches, one current match, wrapping next / previous, and the counter the bar shows.
/// Usage: `var f = PreviewFind(text: json, query: "id"); f.next(); f.counter` → "2 / 5"
public struct PreviewFind: Equatable, Sendable {
    public private(set) var text: String
    public private(set) var query: String
    /// every match, in order, non-overlapping
    public private(set) var ranges: [Range<String.Index>]
    /// the current match, `0..<count` (0 when there are none)
    public private(set) var current = 0

    public init(text: String = "", query: String = "") {
        self.text = text
        self.query = query
        self.ranges = Self.matches(in: text, query: query)
    }

    public var count: Int { ranges.count }
    public var isEmpty: Bool { query.isEmpty }
    public var currentRange: Range<String.Index>? { ranges.indices.contains(current) ? ranges[current] : nil }

    /// "1 / 5", "0 matches" (a query with no match) or "" (no query)
    public var counter: String {
        if query.isEmpty { return "" }
        return ranges.isEmpty ? "0 matches" : "\(current + 1) / \(ranges.count)"
    }

    public mutating func next() { if !ranges.isEmpty { current = (current + 1) % ranges.count } }
    public mutating func previous() { if !ranges.isEmpty { current = (current + ranges.count - 1) % ranges.count } }

    /// Jump to match `i` (clamped to what exists).
    public mutating func select(_ i: Int) { current = ranges.isEmpty ? 0 : min(max(i, 0), ranges.count - 1) }

    /// New query: matches are rebuilt and the current match is the first one.
    public mutating func setQuery(_ q: String) {
        query = q
        ranges = Self.matches(in: text, query: q)
        current = 0
    }

    /// New text (the preview changed): the same query, the current match kept when it still exists.
    public mutating func setText(_ t: String) {
        guard t != text else { return }
        text = t
        ranges = Self.matches(in: t, query: query)
        current = min(current, max(0, ranges.count - 1))
    }

    public static func matches(in text: String, query: String) -> [Range<String.Index>] {
        guard !query.isEmpty, !text.isEmpty else { return [] }
        var out: [Range<String.Index>] = []
        var from = text.startIndex
        while from < text.endIndex, let r = text.range(of: query, options: .caseInsensitive, range: from..<text.endIndex) {
            guard !r.isEmpty else { break }
            out.append(r)
            from = r.upperBound
        }
        return out
    }

    /// Character offsets of every match (what a view maps onto its own lines or cells).
    public var offsets: [Range<Int>] {
        ranges.map { r in
            let lo = text.distance(from: text.startIndex, to: r.lowerBound)
            return lo..<(lo + text.distance(from: r.lowerBound, to: r.upperBound))
        }
    }

    /// The 0-based line holding the current match (what the preview scrolls to); nil when there is none.
    public var currentLine: Int? {
        guard let r = currentRange else { return nil }
        return text[text.startIndex..<r.lowerBound].reduce(0) { $0 + ($1 == "\n" ? 1 : 0) }
    }

    /// Matches inside one piece (a line, a table cell) that starts `start` characters into the text: `(match index, range in the piece)`.
    public func matches(segmentStart start: Int, length: Int) -> [(index: Int, range: Range<Int>)] {
        offsets.enumerated().compactMap { i, r in
            r.lowerBound >= start && r.upperBound <= start + length ? (i, (r.lowerBound - start)..<(r.upperBound - start)) : nil
        }
    }
}

extension PreviewFind {
    /// The matches of every piece of a text made of `lengths`-long pieces joined by one separator character (lines, table cells):
    /// `result[piece]` = `(match index, range inside the piece)`. One pass, so a long preview stays cheap.
    public func buckets(segmentLengths lengths: [Int]) -> [[(index: Int, range: Range<Int>)]] {
        var starts: [Int] = [], at = 0
        for n in lengths { starts.append(at); at += n + 1 }
        var out = [[(index: Int, range: Range<Int>)]](repeating: [], count: lengths.count)
        guard !starts.isEmpty else { return out }
        for (i, r) in offsets.enumerated() {
            var lo = 0, hi = starts.count - 1   // last piece starting at or before the match
            while lo < hi { let mid = (lo + hi + 1) / 2; if starts[mid] <= r.lowerBound { lo = mid } else { hi = mid - 1 } }
            if r.upperBound <= starts[lo] + lengths[lo] { out[lo].append((i, (r.lowerBound - starts[lo])..<(r.upperBound - starts[lo]))) }
        }
        return out
    }
}

/// The keys of Format Text's find and save bars, the same in the palette step and the expanded window.
public enum FormatPreviewKey: Equatable, Sendable {
    case openFind, findNext, findPrevious, closeFind, openSave, confirmSave, cancelSave

    /// nil = not ours (typing, or a key of the surface itself).
    public static func intent(_ k: KeyStroke, findOpen: Bool, saveOpen: Bool) -> FormatPreviewKey? {
        let ret = k.keyCode == NavigationKey.Code.returnKey || k.keyCode == NavigationKey.Code.enter
        let esc = k.keyCode == NavigationKey.Code.escape && k.noModifiers
        let isS = NavigationKey.key(k, "s", 1)
        if saveOpen {
            if esc { return .cancelSave }
            if (ret && k.noModifiers) || (k.cmdOnly && isS) { return .confirmSave }
            return nil
        }
        if k.cmdOnly && isS { return .openSave }
        let isF = NavigationKey.key(k, "f", 3, control: "\u{06}")
        if (k.cmdOnly || k.ctrlOnly) && isF { return .openFind }
        guard findOpen else { return nil }
        if esc { return .closeFind }
        if ret && k.noModifiers { return .findNext }
        if ret && k.shift && !k.cmd && !k.ctrl && !k.opt { return .findPrevious }
        if k.cmd && !k.ctrl && !k.opt && NavigationKey.key(k, "g", 5) { return k.shift ? .findPrevious : .findNext }
        return nil
    }
}

/// The inline Save bar's filename (⌘S in Format Text): `pretty-2026-12-13-153814.json`, `table-….md`, `grep-….txt`, `sql-….sql`.
public enum FormatSaveName {
    public static func defaultName(mode: FormatTextMode, contents: String, date: Date = Date()) -> String {
        let stamp = FileFast.stamp(date, "yyyy-MM-dd-HHmmss")
        switch mode {
        case .prettyPrint: return "pretty-\(stamp).\(PrettyPrint.ext(contents))"
        case .table: return "table-\(stamp).md"
        case .toGrep: return "grep-\(stamp).txt"
        case .toSQL: return "sql-\(stamp).sql"
        case .timestamp: return "timestamp-\(stamp).sql"
        }
    }

    public enum Check: Equatable, Sendable { case ok(String), invalid(String) }

    /// What ⏎ saves as: the default when the box is emptied; the typed name, with the default's extension when none was typed.
    public static func resolve(typed: String, default def: String) -> Check {
        var name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = def }
        if name.contains("/") || name.contains(":") { return .invalid("A name can't contain “/” or “:”") }
        if name == "." || name == ".." { return .invalid("Type a name") }
        let ext = (def as NSString).pathExtension
        if (name as NSString).pathExtension.isEmpty, !name.hasSuffix("."), !ext.isEmpty, !name.hasPrefix(".") { name += "." + ext }
        return .ok(name)
    }

    /// `~/…` for the bar's “Saves to …”
    public static func tilde(_ dir: String) -> String {
        let home = NSHomeDirectory()
        return dir == home ? "~" : dir.hasPrefix(home + "/") ? "~" + dir.dropFirst(home.count) : dir
    }
}
