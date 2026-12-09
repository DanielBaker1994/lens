import Foundation

/// What the writing tools must never "correct": names, @mentions, email addresses, links, paths, code, Markdown and
/// technical identifiers (camelCase, PascalCase, snake_case, kebab-case, dotted names, ALL CAPS, words with digits).
/// One list for the live checker (it skips these ranges), the local grammar rules, and the AI grammar fix (any change
/// it makes inside them is put back: `restore`). Usage: `ProtectedText.ranges(in: body)`, `ProtectedText.restore(original:revised:)`
public enum ProtectedText {
    /// Text that is never prose (links, email addresses, paths, code, @mentions, Markdown links / tags / tables):
    /// grammar rules skip it. Names and identifiers are not in it: "APIs was down" and "me and Sam" are still grammar.
    public static func grammarRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }
        let full = NSRange(location: 0, length: ns.length)
        var out = entityRanges(ns, text: text, full: full)
        for re in nonProse { for m in re.matches(in: text, range: full) { out.append(m.range) } }
        return out
    }

    /// Every protected range in `text` (UTF-16), possibly overlapping: never prose, plus names, Markdown emphasis and
    /// identifiers. Spelling and the AI fix leave all of it alone.
    public static func ranges(in text: String) -> [NSRange] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }
        let full = NSRange(location: 0, length: ns.length)
        var out = grammarRanges(in: text)

        for re in patterns {
            for m in re.matches(in: text, range: full) { out.append(m.range) }
        }
        // a capitalised word inside a sentence is a name (Siobhan, Kubernetes, PagerDuty): not a spelling mistake
        for m in capitalised.matches(in: text, range: full) where !startsSentence(ns, at: m.range.location) {
            out.append(m.range)
        }
        return out
    }

    /// True when `range` touches anything protected.
    public static func isProtected(_ range: NSRange, in protected: [NSRange]) -> Bool {
        protected.contains { NSIntersectionRange($0, range).length > 0 || (range.length == 0 && NSLocationInRange(range.location, $0) && range.location != $0.location) }
    }

    /// `revised` with every change that touches protected text in `original` undone (names, mentions, Markdown,
    /// identifiers stay exactly as written); every other change kept.
    public static func restore(original: String, revised: String) -> String {
        guard original != revised else { return revised }
        let protected = ranges(in: original)
        guard !protected.isEmpty else { return revised }
        // one edit = changes joined by nothing but whitespace ("PaymentService" → "Payment" + " " + "Service"), so a
        // half-undone edit can't leave "PaymentService Service"; an edit touching protected text is undone whole
        var out = "", pos = 0
        var orig = "", new = "", start: Int?, changed = false
        func flush() {
            if let s = start {
                let r = NSRange(location: s, length: orig.utf16.count)
                out += changed && !isProtected(r, in: protected) ? new : orig
            }
            start = nil; orig = ""; new = ""; changed = false
        }
        for seg in TextDiff.diff(original: original, revised: revised) {
            switch seg {
            case .same(let t):
                if start != nil, t.allSatisfy(\.isWhitespace), !t.contains("\n") {
                    orig += t; new += t; pos += t.utf16.count          // whitespace between two changes: same edit
                } else {
                    flush(); out += t; pos += t.utf16.count
                }
            case .removed(let t):
                if start == nil { start = pos }
                orig += t; changed = true; pos += t.utf16.count
            case .added(let t):
                if start == nil { start = pos }
                new += t; changed = true
            }
        }
        flush()
        return out
    }

    /// Links, email addresses, paths, Jira keys: every occurrence.
    private static func entityRanges(_ ns: NSString, text: String, full: NSRange) -> [NSRange] {
        var out: [NSRange] = []
        for e in Entities.detect(text) {
            var search = full
            while search.length > 0 {
                let hit = ns.range(of: e.value, range: search)
                guard hit.location != NSNotFound else { break }
                out.append(hit)
                let next = NSMaxRange(hit)
                search = NSRange(location: next, length: ns.length - next)
            }
        }
        return out
    }

    private static let nonProse: [NSRegularExpression] = [
        #"```[\s\S]*?```"#,                                         // fenced code
        #"`[^`\n]+`"#,                                              // inline code
        #"!?\[[^\]\n]*\]\([^)\n]*\)"#,                              // [text](link), ![alt](src)
        #"<[^<>\n]{1,200}>"#,                                       // <tags>, <autolinks>
        #"^[ \t]*\|.*\|[ \t]*$"#,                                   // Markdown table rows
        #"(?<![\w.%+-])@[\p{L}0-9._-]+(?:[ \x{00A0}]\p{Lu}[\p{L}'’-]*){0,2}"#,   // @handle, @First Last
    ].map { try! NSRegularExpression(pattern: $0, options: [.anchorsMatchLines]) }

    private static let patterns: [NSRegularExpression] = [
        #"~~[^~\n]+~~"#, #"\*\*[^*\n]+\*\*"#, #"__[^_\n]+__"#,      // Markdown strike, bold
        #"(?<![\w*])\*[^*\s][^*\n]*\*(?![\w*])"#, #"(?<![\w_])_[^_\s][^_\n]*_(?![\w_])"#,   // Markdown italics
        #"[^\s]*[`~*#|\\{}\[\]<>=^$][^\s]*"#,                       // any word touching Markdown / code punctuation
        #"\b\p{Ll}+\p{Lu}[\p{L}\d]*\b"#,                             // camelCase (useState, iPhone)
        #"\b\p{Lu}[\p{L}\d]*\p{Lu}[\p{L}\d]*\b"#,                    // PascalCase / mixed (PaymentService, GitHub, AXUIElement)
        #"\b[\p{L}\d]+(?:_[\p{L}\d]+)+\b"#,                          // snake_case, SCREAMING_CASE
        #"\b\p{Ll}[\p{Ll}\d]*(?:-[\p{Ll}\d]+)+\b"#,                   // kebab-case (order-service, us-east-1)
        #"\b[\p{L}\d]+(?:\.[\p{L}\d]+)+\b"#,                          // dotted (com.apple.finder, config.yaml, v2.1)
        #"\b\p{Lu}{2,}\b"#,                                          // ALL CAPS (API, KUBERNETES)
        #"\b[\p{L}]*\d[\p{L}\d]*\b"#,                                 // words with digits (s3, x86, Q3)
        #"(?<!\S)--?[\p{L}][\p{L}\d-]*"#,                             // command-line flags (--dry-run, -v)
    ].map { try! NSRegularExpression(pattern: $0, options: [.anchorsMatchLines]) }

    private static let capitalised = try! NSRegularExpression(pattern: #"\b\p{Lu}\p{Ll}[\p{L}'’]*\b"#)

    /// A word at the start of a sentence: the text's or a line's start, or after . ! ? (and quotes / brackets).
    private static func startsSentence(_ ns: NSString, at loc: Int) -> Bool {
        var i = loc - 1
        while i >= 0, let c = Unicode.Scalar(ns.character(at: i)), " \t\"'“‘([".unicodeScalars.contains(c) { i -= 1 }
        guard i >= 0, let c = Unicode.Scalar(ns.character(at: i)) else { return true }
        return ".!?\n\r:;•-–—".unicodeScalars.contains(c)
    }
}
