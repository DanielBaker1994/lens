import Foundation

/// What changed between the text you gave Grammar fast… and the polished result, for showing it in the result pane: the changed words as
/// ranges, or "Rewritten" when most of the text changed or prose became Markdown (colouring everything would show nothing). The ranges
/// are only for drawing; the result file and the clipboard never see them.
/// Usage: `GrammarChanges.analyse(original: "teh cat sat", polished: "the cat sat")` → `.words(changed: [0..<3], removed: [0..<3])`
public enum GrammarChanges {
    public enum Result: Equatable, Sendable {
        /// nothing differs
        case unchanged
        /// `changed`: UTF-16 ranges in the polished text; `removed`: UTF-16 ranges in the original (for "Show original")
        case words(changed: [NSRange], removed: [NSRange])
        /// most of the text was reworded, or it became Markdown
        case rewritten
    }

    public static let rewrittenLabel = "Rewritten"
    public static let rewrittenHelp = "Most of the text was reworded or became Markdown, so no words are marked. ⌘D shows your original."
    public static let showOriginal = "Show original"
    public static let showPolished = "Show polished"
    public static let originalNote = "Your original · the copy buttons still copy the polished text"
    public static let legend = "changed words are underlined"
    /// At least this share of the polished words changed → `.rewritten`
    public static let rewrittenShare = 0.5
    /// Beyond this many words a word diff is skipped (it would colour everything anyway)
    static let maxTokens = 20_000

    struct Token { let text: String; let range: NSRange; let isWord: Bool }

    /// Words (letters, digits, `'`, `’` inside a word) and single punctuation marks, each with its UTF-16 range.
    static func tokens(_ s: String) -> [Token] {
        let ns = s as NSString
        var out: [Token] = []
        var i = 0
        let n = ns.length
        func isWordChar(_ c: unichar) -> Bool {
            guard let u = Unicode.Scalar(c) else { return true }   // a surrogate half: part of a letter outside the BMP, keep it in the word
            return CharacterSet.alphanumerics.contains(u) || c == 95
        }
        while i < n {
            let c = ns.character(at: i)
            if let u = Unicode.Scalar(c), CharacterSet.whitespacesAndNewlines.contains(u) { i += 1; continue }
            if isWordChar(c) {
                var j = i + 1
                while j < n {
                    let d = ns.character(at: j)
                    if isWordChar(d) { j += 1; continue }
                    if (d == 39 || d == 0x2019), j + 1 < n, isWordChar(ns.character(at: j + 1)) { j += 2; continue }   // don't, it's
                    break
                }
                let r = NSRange(location: i, length: j - i)
                out.append(Token(text: ns.substring(with: r), range: r, isWord: true))
                i = j
            } else {
                let r = ns.rangeOfComposedCharacterSequence(at: i)
                out.append(Token(text: ns.substring(with: r), range: r, isWord: false))
                i = r.location + r.length
            }
        }
        return out
    }

    /// Joins ranges that touch or are separated only by spaces / tabs (not a line break) in `s`, so "a b" changed reads as one mark.
    static func merged(_ ranges: [NSRange], in s: String) -> [NSRange] {
        let ns = s as NSString
        var out: [NSRange] = []
        for r in ranges.sorted(by: { $0.location < $1.location }) {
            if var last = out.last {
                let gap = NSRange(location: last.location + last.length, length: max(0, r.location - (last.location + last.length)))
                let between = gap.length == 0 ? "" : ns.substring(with: gap)
                if between.allSatisfy({ $0 == " " || $0 == "\t" }) {
                    last.length = r.location + r.length - last.location
                    out[out.count - 1] = last
                    continue
                }
            }
            out.append(r)
        }
        return out
    }

    public static func analyse(original: String, polished: String) -> Result {
        if original == polished { return .unchanged }
        // prose that became a list or a table: say Rewritten
        if MarkdownDetect.isMarkdown(polished) && !MarkdownDetect.isMarkdown(original) { return .rewritten }
        let a = tokens(original), b = tokens(polished)
        guard a.count + b.count <= maxTokens else { return .rewritten }
        let diff = b.map(\.text).difference(from: a.map(\.text))
        var added: [NSRange] = [], gone: [NSRange] = []
        var addedWords = 0
        for c in diff {
            switch c {
            case .insert(let offset, _, _): added.append(b[offset].range); if b[offset].isWord { addedWords += 1 }
            case .remove(let offset, _, _): gone.append(a[offset].range)
            }
        }
        if added.isEmpty && gone.isEmpty { return .unchanged }   // only spacing differs
        let words = b.filter(\.isWord).count
        if words > 0, Double(addedWords) / Double(words) >= rewrittenShare { return .rewritten }
        return .words(changed: merged(added, in: polished), removed: merged(gone, in: original))
    }
}
