import Foundation

/// One block of a rewrite preview: unchanged text, or a change the user can keep (`accepted`) or reject.
public struct DiffHunk: Identifiable, Equatable, Sendable {
    public let id: Int
    public let original: String
    public let revised: String
    public var accepted: Bool
    public var isChanged: Bool { original != revised }

    public init(id: Int, original: String, revised: String, accepted: Bool = true) {
        self.id = id
        self.original = original
        self.revised = revised
        self.accepted = accepted
    }
}

/// Splits a rewrite into line/paragraph hunks (LCS on lines, newlines kept byte for byte) so each changed block can be
/// kept or rejected, then puts the final text back together.
/// Usage: `var h = DiffHunks.build(original: mine, revised: ai); h[1].accepted = false; DiffHunks.assemble(h)`
public enum DiffHunks {
    /// Above this many line pairs the LCS table is skipped and the middle becomes one changed hunk.
    static let maxCells = 4_000_000

    public static func build(original: String, revised: String) -> [DiffHunk] {
        if original == revised { return original.isEmpty ? [] : [DiffHunk(id: 0, original: original, revised: revised)] }
        let a = lines(original), b = lines(revised)

        // common prefix / suffix first: cheap, and keeps the LCS table small
        var pre = 0
        while pre < a.count, pre < b.count, a[pre] == b[pre] { pre += 1 }
        var suf = 0
        while suf < a.count - pre, suf < b.count - pre, a[a.count - 1 - suf] == b[b.count - 1 - suf] { suf += 1 }
        let midA = Array(a[pre..<(a.count - suf)]), midB = Array(b[pre..<(b.count - suf)])

        // ops: (from a, from b); a matched line has both
        var ops: [(String?, String?)] = a[..<pre].map { ($0, $0) }
        ops += align(midA, midB)
        ops += a[(a.count - suf)...].map { ($0, $0) }

        var out: [DiffHunk] = []
        var curA = "", curB = "", curChanged: Bool?
        func flush() {
            guard let changed = curChanged else { return }
            if changed {
                let aLines = lines(curA), bLines = lines(curB)
                // Outlook Web separates paragraphs with a single `\n`: split equal-count multi-line changed blocks
                // into per-paragraph hunks so each paragraph gets its own accept/reject checkbox.
                if aLines.count > 1 && aLines.count == bLines.count {
                    for (la, lb) in zip(aLines, bLines) {
                        out.append(DiffHunk(id: out.count, original: la, revised: lb))
                    }
                } else {
                    out.append(DiffHunk(id: out.count, original: curA, revised: curB))
                }
            } else if !curA.isEmpty {
                out.append(DiffHunk(id: out.count, original: curA, revised: curB))
            }
            curA = ""; curB = ""; curChanged = nil
        }
        for (x, y) in ops {
            let changed = !(x != nil && y != nil)
            if curChanged != changed { flush(); curChanged = changed }
            curA += x ?? ""
            curB += y ?? ""
        }
        flush()
        return out
    }

    /// Accepted hunks take the revised text, rejected ones keep the original.
    public static func assemble(_ hunks: [DiffHunk]) -> String {
        hunks.reduce(into: "") { $0 += $1.accepted ? $1.revised : $1.original }
    }

    /// Lines with their line ending attached (the last one may have none); joined they give back `s` exactly.
    static func lines(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        for ch in s {
            cur.append(ch)
            if ch.isNewline { out.append(cur); cur = "" }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// Weighted LCS: a matching text line counts far more than a matching blank line, so paragraphs line up with
    /// paragraphs instead of the blank lines between them.
    private static func align(_ a: [String], _ b: [String]) -> [(String?, String?)] {
        let n = a.count, m = b.count
        if n == 0 { return b.map { (nil, $0) } }
        if m == 0 { return a.map { ($0, nil) } }
        if n * m > maxCells { return a.map { ($0, nil) } + b.map { (nil, $0) } }
        func weight(_ line: String) -> Int {
            line.allSatisfy(\.isWhitespace) ? 1 : 100
        }
        // dp[i][j] = best score of a[i...] vs b[j...]
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                if a[i] == b[j] {
                    dp[i][j] = dp[i + 1][j + 1] + weight(a[i])
                } else {
                    dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var ops: [(String?, String?)] = []
        var i = 0, j = 0
        while i < n && j < m {
            if a[i] == b[j] && dp[i][j] == dp[i + 1][j + 1] + weight(a[i]) {
                ops.append((a[i], b[j])); i += 1; j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                ops.append((a[i], nil)); i += 1
            } else {
                ops.append((nil, b[j])); j += 1
            }
        }
        while i < n { ops.append((a[i], nil)); i += 1 }
        while j < m { ops.append((nil, b[j])); j += 1 }
        return ops
    }
}
