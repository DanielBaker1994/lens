import Foundation

/// What the writing tools may correct, decided by rule rather than by a list of things to skip:
/// 1. Shape: only plain words are correctable (letters, optionally one apostrophe; all lowercase, or capitalised at a
///    sentence start). Anything else is someone's identifier and stays as written: PaymentService, order-service,
///    max_retries, config.yaml, KUBERNETES, s3, @dbaker, --dry-run, emails, links, words carrying Markdown symbols.
/// 2. Context: a capitalised word inside a sentence is a name, and so is a capitalised word that also appears elsewhere
///    in the message or the quoted thread ("Siobhan, can you…" when she wrote the mail below).
/// 3. What may change: inside protected text only a Markdown repair (`**Note*` → `**Note**`): same letters, digits and
///    spacing, no Markdown symbol lost.
/// Spans whose inner words look like prose are structural: code, `~~a b~~`, `**a b**`, `[text](link)`, `<tags>`,
/// table rows, `@First Last`. Usage: `ProtectedText.restore(original: mine, revised: fixed, context: wholeField)`
public enum ProtectedText {
    /// Text that is never prose (links, emails, paths, code, @mentions, Markdown links / tags / tables): grammar rules
    /// skip it. Names and identifiers are not in it: "APIs was down" and "me and Sam" are still grammar.
    public static func grammarRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }
        let full = NSRange(location: 0, length: ns.length)
        var out = entityRanges(ns, text: text, full: full)
        for re in nonProse { for m in re.matches(in: text, range: full) { out.append(m.range) } }
        return out
    }

    /// Every range of `text` whose spelling must not change (UTF-16, possibly overlapping). `context`: the rest of the
    /// field (quoted thread, signature) whose capitalised words count as names.
    public static func ranges(in text: String, context: String = "") -> [NSRange] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }
        let full = NSRange(location: 0, length: ns.length)
        var out = grammarRanges(in: text)
        for re in emphasis { for m in re.matches(in: text, range: full) { out.append(m.range) } }
        let names = capitalisedWords(in: context)
        for (range, core, coreRange) in tokens(ns) {
            if !isPlain(core) { out.append(range); continue }                       // rule 1: not a plain word
            guard let first = core.unicodeScalars.first, CharacterSet.uppercaseLetters.contains(first) else { continue }
            if !startsSentence(ns, at: coreRange.location) || names.contains(core) || appearsMidSentence(core, in: ns) {
                out.append(coreRange)                                               // rule 2: a name
            }
        }
        return out
    }

    /// True when `range` touches anything protected.
    public static func isProtected(_ range: NSRange, in protected: [NSRange]) -> Bool {
        protected.contains { NSIntersectionRange($0, range).length > 0 || (range.length == 0 && NSLocationInRange(range.location, $0) && range.location != $0.location) }
    }

    /// `revised` with every edit that changes the letters of protected text undone; everything else kept (rule 3:
    /// punctuation fixes inside protected text are fine).
    public static func restore(original: String, revised: String, context: String = "") -> String {
        guard original != revised else { return revised }
        let protected = ranges(in: original, context: context)
        guard !protected.isEmpty else { return revised }
        // one edit = changes joined by nothing but whitespace ("PaymentService" → "Payment" + " " + "Service"), so a
        // half-undone edit can't leave "PaymentService Service"; an edit is kept or undone whole
        var out = "", pos = 0
        var orig = "", new = "", start: Int?, changed = false
        func flush() {
            if let s = start {
                let r = NSRange(location: s, length: orig.utf16.count)
                let keep = changed && (!isProtected(r, in: protected) || isMarkupRepair(orig, new))
                out += keep ? new : orig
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

    // MARK: rules

    /// A plain word: letters with at most one inner apostrophe, all lowercase or capitalised (`dont`, `Their`, `don't`).
    static func isPlain(_ w: String) -> Bool {
        guard let m = plainWord.firstMatch(in: w, range: NSRange(location: 0, length: (w as NSString).length)),
              m.range.length == (w as NSString).length else { return false }
        return true
    }

    /// Whitespace-separated tokens: the whole token, and its core without sentence punctuation around it
    /// ("(Siobhan," → "Siobhan"). Markdown and code symbols stay in the core, so they make it not plain.
    private static func tokens(_ ns: NSString) -> [(NSRange, String, NSRange)] {
        var out: [(NSRange, String, NSRange)] = []
        for m in token.matches(in: ns as String, range: NSRange(location: 0, length: ns.length)) {
            var a = m.range.location, b = NSMaxRange(m.range)
            while a < b, let c = Unicode.Scalar(ns.character(at: a)), edgePunct.contains(c) { a += 1 }
            while b > a, let c = Unicode.Scalar(ns.character(at: b - 1)), edgePunct.contains(c) { b -= 1 }
            guard b > a else { continue }
            let core = NSRange(location: a, length: b - a)
            out.append((m.range, ns.substring(with: core), core))
        }
        return out
    }

    private static func capitalisedWords(in text: String) -> Set<String> {
        guard !text.isEmpty else { return [] }
        let ns = text as NSString
        return Set(tokens(ns).map(\.1).filter { isPlain($0) && $0.first?.isUppercase == true })
    }

    /// The same capitalised word somewhere else in the text, not at a sentence start: a name.
    private static func appearsMidSentence(_ word: String, in ns: NSString) -> Bool {
        tokens(ns).contains { $0.1 == word && !startsSentence(ns, at: $0.2.location) }
    }

    /// Rule 3: inside protected text only a Markdown repair is fine: the same letters, digits and spacing, and no
    /// Markdown symbol lost (`**Note*` → `**Note**`, `` `cmd' `` → `` `cmd` ``); never `~~old~~` → `~old~` or a split word.
    static func isMarkupRepair(_ orig: String, _ new: String) -> Bool {
        func keep(_ s: String, _ set: CharacterSet) -> String { String(s.unicodeScalars.filter { set.contains($0) }) }
        let markup = CharacterSet(charactersIn: "*_~`")
        return keep(orig, .alphanumerics) == keep(new, .alphanumerics)
            && keep(orig, .whitespacesAndNewlines) == keep(new, .whitespacesAndNewlines)
            && keep(new, markup).count >= keep(orig, markup).count
    }

    /// A word at the start of a sentence: the text's or a line's start, or after . ! ? : ; or a bullet.
    private static func startsSentence(_ ns: NSString, at loc: Int) -> Bool {
        var i = loc - 1
        while i >= 0, let c = Unicode.Scalar(ns.character(at: i)), " \t\"'“‘([".unicodeScalars.contains(c) { i -= 1 }
        guard i >= 0, let c = Unicode.Scalar(ns.character(at: i)) else { return true }
        return ".!?\n\r:;•-–—".unicodeScalars.contains(c)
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

    private static let plainWord = try! NSRegularExpression(pattern: #"(?:\p{Ll}+|\p{Lu}\p{Ll}*)(?:['’]\p{Ll}+)?"#)
    private static let token = try! NSRegularExpression(pattern: #"\S+"#)
    private static let edgePunct = CharacterSet(charactersIn: ".,!?;:\"'“”‘’()…")

    /// Multi-word spans whose inner words look like prose.
    private static let nonProse: [NSRegularExpression] = [
        #"```[\s\S]*?```"#,                                         // fenced code
        #"`[^`\n]+`"#,                                              // inline code
        #"!?\[[^\]\n]*\]\([^)\n]*\)"#,                              // [text](link), ![alt](src)
        #"<[^<>\n]{1,200}>"#,                                       // <tags>, <autolinks>
        #"^[ \t]*\|.*\|[ \t]*$"#,                                   // Markdown table rows
        #"(?<![\w.%+-])@[\p{L}0-9._-]+(?:[ \x{00A0}]\p{Lu}[\p{L}'’-]*){0,2}"#,   // @handle, @First Last
    ].map { try! NSRegularExpression(pattern: $0, options: [.anchorsMatchLines]) }

    private static let emphasis: [NSRegularExpression] = [
        #"~~[^~\n]+~~"#, #"\*\*[^*\n]+\*\*"#, #"__[^_\n]+__"#,      // Markdown strike, bold
        #"(?<![\w*])\*[^*\s][^*\n]*\*(?![\w*])"#, #"(?<![\w_])_[^_\s][^_\n]*_(?![\w_])"#,   // Markdown italics
    ].map { try! NSRegularExpression(pattern: $0, options: [.anchorsMatchLines]) }
}
