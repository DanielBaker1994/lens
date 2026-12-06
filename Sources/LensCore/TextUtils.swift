import Foundation

/// Multi-token fuzzy matcher: every whitespace-separated word must match (in any order) via word prefix,
/// substring, or subsequence. Usage: `FuzzyMatch.filter(items, query: "jira q3", text: \.title)`
public enum FuzzyMatch {
    public static func score(_ query: String, in text: String) -> Int? {
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return 0 }
        let hay = text.lowercased()
        let chars = Array(hay)
        var total = 0
        for token in tokens {
            guard let s = scoreToken(token, in: hay, chars: chars) else { return nil }
            total += s
        }
        return total
    }

    public static func filter<T>(_ items: [T], query: String, text: (T) -> String) -> [T] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        var ranked: [(index: Int, score: Int, item: T)] = []
        for (i, item) in items.enumerated() {
            if let s = score(trimmed, in: text(item)) {
                ranked.append((i, s, item))
            }
        }
        return ranked.sorted { l, r in l.score != r.score ? l.score > r.score : l.index < r.index }.map(\.item)
    }

    private static func scoreToken(_ token: String, in hay: String, chars: [Character]) -> Int? {
        let tChars = Array(token)
        guard !tChars.isEmpty else { return 0 }
        // 1. Word-prefix match (highest priority)
        if let wordPos = findWordPrefix(tChars, in: chars) {
            return 120 - min(wordPos, 60)
        }
        // 2. Contiguous substring match
        if let range = hay.range(of: token) {
            let pos = hay.distance(from: hay.startIndex, to: range.lowerBound)
            return 80 - min(pos, 50)
        }
        // 3. Ordered subsequence match
        var ti = 0
        var lastMatch = -1
        var bonus = 0
        for (i, ch) in chars.enumerated() {
            if ch == tChars[ti] {
                if i == 0 || !chars[i - 1].isLetter && !chars[i - 1].isNumber { bonus += 6 }
                if lastMatch >= 0 && i == lastMatch + 1 { bonus += 4 }
                lastMatch = i
                ti += 1
                if ti == tChars.count { return max(1, 25 + bonus - (lastMatch / 6)) }
            }
        }
        return nil
    }

    private static func findWordPrefix(_ token: [Character], in chars: [Character]) -> Int? {
        guard token.count <= chars.count else { return nil }
        for i in 0...(chars.count - token.count) {
            if i > 0 && (chars[i - 1].isLetter || chars[i - 1].isNumber) { continue }
            var match = true
            for j in 0..<token.count where chars[i + j] != token[j] { match = false; break }
            if match { return i }
        }
        return nil
    }
}

/// Token-level diff for replace previews (words, spaces, newlines).
/// Usage: `TextDiff.diff(original: old, revised: new)`
public enum TextDiff {
    public enum Segment: Sendable, Equatable {
        case same(String)
        case removed(String)
        case added(String)
    }

    public static func diff(original: String, revised: String) -> [Segment] {
        if original == revised { return original.isEmpty ? [] : [.same(original)] }
        let a = tokenize(original)
        let b = tokenize(revised)
        let changes = b.difference(from: a)
        var removed = Set<Int>()
        var inserted: [Int: String] = [:]
        for change in changes {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, let el, _): inserted[offset] = el
            }
        }
        var raw: [Segment] = []
        var ai = 0, bi = 0
        while ai < a.count || bi < b.count {
            if ai < a.count && removed.contains(ai) {
                raw.append(.removed(a[ai]))
                ai += 1
            } else if let ins = inserted[bi] {
                raw.append(.added(ins))
                bi += 1
            } else if ai < a.count && bi < b.count {
                raw.append(.same(a[ai]))
                ai += 1
                bi += 1
            } else if ai < a.count {
                raw.append(.removed(a[ai]))
                ai += 1
            } else {
                raw.append(.added(b[bi]))
                bi += 1
            }
        }
        // coalesce adjacent segments of the same kind
        var out: [Segment] = []
        for seg in raw {
            switch (out.last, seg) {
            case (.same(let x), .same(let y)): out[out.count - 1] = .same(x + y)
            case (.removed(let x), .removed(let y)): out[out.count - 1] = .removed(x + y)
            case (.added(let x), .added(let y)): out[out.count - 1] = .added(x + y)
            default: out.append(seg)
            }
        }
        return out
    }

    static func tokenize(_ s: String) -> [String] {
        var tokens: [String] = []
        var cur = ""
        enum Kind { case word, space, other }
        var curKind: Kind?
        for ch in s {
            if ch == "\n" {
                if !cur.isEmpty { tokens.append(cur); cur = ""; curKind = nil }
                tokens.append("\n")
                continue
            }
            let k: Kind = (ch.isLetter || ch.isNumber || ch == "'") ? .word : (ch.isWhitespace ? .space : .other)
            if k == curKind && k != .other {
                cur.append(ch)
            } else {
                if !cur.isEmpty { tokens.append(cur) }
                cur = String(ch)
                curKind = k
            }
        }
        if !cur.isEmpty { tokens.append(cur) }
        return tokens
    }
}

/// Picks a non-overwriting path in `directory`: `name.ext`, then `name (2).ext`, `name (3).ext`…
/// Usage: `UniquePath.next(in: dir, name: "report.pdf", exists: FileManager.default.fileExists)`
public enum UniquePath {
    /// Strips directory traversal, slashes, null bytes, and `.`/`..` from a filename.
    public static func sanitize(_ name: String, fallback: String = "download") -> String {
        let stripped = name.replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return fallback }
        let leaf = (stripped as NSString).lastPathComponent
            .replacingOccurrences(of: "/", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if leaf.isEmpty || leaf == "." || leaf == ".." { return fallback }
        return leaf
    }

    /// Safe single-level subfolder name (replaces `/` with `-`, blocks `.`/`..` and null bytes).
    public static func sanitizeFolder(_ name: String, fallback: String = "chat") -> String {
        let cleaned = name.replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." { return fallback }
        return cleaned
    }

    /// Safe local download name for a remote scp path (falls back to "download" for `.`, `..`, `~`, or `/`).
    public static func scpDownloadName(for remotePath: String) -> String {
        var trimmed = remotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.count > 1 && trimmed.hasSuffix("/") { trimmed.removeLast() }
        let baseName = (trimmed as NSString).lastPathComponent
        if baseName.isEmpty || baseName == "." || baseName == ".." || baseName == "~" || baseName == "/" {
            return "download"
        }
        return sanitize(baseName, fallback: "download")
    }

    public static func next(in directory: String, name: String, exists: (String) -> Bool) -> String {
        let clean = sanitize(name, fallback: "download")
        let base = directory.hasSuffix("/") ? String(directory.dropLast()) : directory
        var candidate = "\(base)/\(clean)"
        guard exists(candidate) else { return candidate }
        let ns = clean as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        var n = 2
        while true {
            let nextName = ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
            candidate = "\(base)/\(nextName)"
            if !exists(candidate) { return candidate }
            n += 1
        }
    }
}

/// Lines from a web editor ("Hi Sarah,\nThanks…", one "\n" per typed line) as Markdown paragraphs, so a rewrite keeps
/// them; text that already has blank lines is left alone. Usage: `EmailText.paragraphs("Hi\nThanks")` → "Hi\n\nThanks"
public enum EmailText {
    public static func paragraphs(_ s: String) -> String {
        s.contains("\n\n") ? s : s.replacingOccurrences(of: "\n", with: "\n\n")
    }
}
