import Foundation
import Synchronization

/// A single local writing issue detected in a draft (spelling, deterministic grammar, or optional clarity trim).
public struct WritingIssue: Identifiable, Equatable, Sendable {
    public enum Category: String, Sendable {
        case spelling   // red: misspelled word
        case grammar    // red: subject-verb agreement, repeated word, a/an, pronoun casing, spacing
        case clarity    // blue: optional concise phrasing trim
    }

    public let id: String
    public let category: Category
    public let range: NSRange          // UTF-16 range inside the user's message (`mine`)
    public let original: String
    public let suggestions: [String]
    public let title: String           // e.g. "Spelling", "Subject–verb agreement", "Concise phrasing"
    public let detail: String          // short human explanation
    public let isSafeAutoFix: Bool     // true for deterministic spelling/grammar with a clear top fix

    public var primarySuggestion: String? { suggestions.first }

    /// Key used for session-level dismissals (independent of character offset as the user edits).
    public var dismissKey: String {
        "\(category.rawValue):\(original.lowercased())"
    }

    public init(
        category: Category,
        range: NSRange,
        original: String,
        suggestions: [String],
        title: String,
        detail: String,
        isSafeAutoFix: Bool
    ) {
        self.id = "\(category.rawValue):\(range.location):\(range.length):\(original.lowercased())"
        self.category = category
        self.range = range
        self.original = original
        self.suggestions = suggestions
        self.title = title
        self.detail = detail
        self.isSafeAutoFix = isSafeAutoFix
    }
}

/// Pure, fast (<10 ms), 100% local deterministic grammar, clarity, and false-positive filtering rules.
public enum WritingRules {
    /// UTF-16 ranges of URLs, emails, file paths, Jira keys, @mentions, inline code, and fenced code blocks
    /// that should never be flagged by spell or grammar checks.
    public static func ignoredRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }
        let full = NSRange(location: 0, length: ns.length)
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

        // Fenced code blocks, inline code spans, and @mentions
        let patterns = [
            #"```[\s\S]*?```"#,
            #"`[^`\n]+`"#,
            #"(?<![A-Za-z0-9._%+-])@[A-Za-z0-9._-]+"#,
        ]
        for pat in patterns {
            if let re = try? NSRegularExpression(pattern: pat) {
                for m in re.matches(in: text, range: full) {
                    out.append(m.range)
                }
            }
        }
        return out
    }

    /// True if a spelling token looks like a technical identifier, acronym, product name, or code token.
    public static func shouldIgnoreSpellingToken(_ word: String) -> Bool {
        guard !word.isEmpty else { return true }
        // Numbers, underscores, slashes, dots inside identifiers
        if word.contains(where: { $0.isNumber || $0 == "_" || $0 == "/" || $0 == "." }) { return true }
        // 2-6 letter ALL CAPS acronyms (API, SSH, DNS, QBR, HTTPS, OKR)
        if word.count >= 2 && word.count <= 6 && word.allSatisfy(\.isUppercase) { return true }
        // camelCase or mixed-case tech terms (macOS, iPhone, GitHub, OneDrive, AXUIElement, useState)
        if word.count >= 3 {
            let tail = word.dropFirst()
            if tail.contains(where: \.isUppercase) && word.contains(where: \.isLowercase) {
                return true
            }
        }
        // Common workplace / Apple / dev product names
        if builtInTechWords.contains(word.lowercased()) { return true }
        return false
    }

    private static let builtInTechWords: Set<String> = [
        "webex", "outlook", "gmail", "ghostty", "iterm", "jira", "confluence", "slack", "zoom",
        "github", "gitlab", "bitbucket", "kubernetes", "kubectl", "docker", "terraform", "ansible",
        "proxmox", "tailscale", "wireguard", "macos", "xcode", "swiftui", "appkit", "homebrew",
        "markdown", "json", "yaml", "toml", "oauth", "webhook", "webhooks", "localhost", "subnet",
        "repo", "repos", "rollout", "signoff", "standup", "async", "syncing", "unblock", "unblocked",
        "repro", "onboarding", "offboarding", "runbook", "playbook", "backfill", "deprecate", "deprecated",
    ]

    /// Runs deterministic local grammar and optional clarity checks on `text`.
    /// Skips anything overlapping `ignoredRanges` or touching `caretLocation`.
    public static func checkLocalRules(
        in text: String,
        caretLocation: Int? = nil,
        ignoredRanges: [NSRange]? = nil
    ) -> [WritingIssue] {
        let ns = text as NSString
        guard ns.length >= 3 else { return [] }
        let full = NSRange(location: 0, length: ns.length)
        let skips = ignoredRanges ?? Self.ignoredRanges(in: text)
        var issues: [WritingIssue] = []

        func isSkipped(_ r: NSRange) -> Bool {
            if let caret = caretLocation, caret >= r.location && caret <= NSMaxRange(r) { return true }
            return skips.contains { NSIntersectionRange($0, r).length > 0 }
        }
        /// "you" doubles as an object ("what I told you was true"): count it as the subject only when it starts a clause.
        func youIsSubject(_ subj: NSRange) -> Bool {
            ns.substring(with: subj).lowercased() != "you" || accepts(lead(in: ns, before: subj.location), allowThat: true, singular: false)
        }

        // 1. Repeated consecutive words ("the the", "to to"); not "opt-in in" (hyphenated compound), NBSP counts as space
        if let re = regex(#"(?<![-'’])\b([A-Za-z]+)[ \t\u00A0]+\1\b(?![-'’])"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range
                guard !isSkipped(r) else { continue }
                let first = ns.substring(with: m.range(at: 1))
                let lower = first.lowercased()
                if lower == "had" || lower == "that" { continue }
                let orig = ns.substring(with: r)
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [first],
                    title: "Repeated word",
                    detail: "Remove duplicate \"\(first)\"",
                    isSafeAutoFix: true
                ))
            }
        }

        // 2. Subject–verb agreement: we/they/you + was -> were
        if let re = regex(#"\b(we|they|you)\s+(was)\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 2)
                guard !isSkipped(r), youIsSubject(m.range(at: 1)) else { continue }
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase("were", matching: orig)
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Subject–verb agreement",
                    detail: "Use \"\(fix)\" with plural/second-person subject",
                    isSafeAutoFix: true
                ))
            }
        }

        // 3. Subject–verb agreement: "There is two/three/many/several/..." -> "are" (and "There was two/..." -> "were")
        let pluralQuantifiers = "two|three|four|five|six|seven|eight|nine|ten|several|many|multiple|numerous|both|few|\\d{2,}"
        if let re = regex(#"\bthere\s+(is)\s+(?:"# + pluralQuantifiers + #")\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase("are", matching: orig)
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Subject–verb agreement",
                    detail: "Use \"\(fix)\" before a plural subject",
                    isSafeAutoFix: true
                ))
            }
        }
        if let re = regex(#"\bthere\s+(was)\s+(?:"# + pluralQuantifiers + #")\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase("were", matching: orig)
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Subject–verb agreement",
                    detail: "Use \"\(fix)\" before a plural subject",
                    isSafeAutoFix: true
                ))
            }
        }

        // 4. Subject–verb agreement: I/we/they/you + has -> have
        if let re = regex(#"\b(I|we|they|you)\s+(has)\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 2)
                guard !isSkipped(r), youIsSubject(m.range(at: 1)) else { continue }
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase("have", matching: orig)
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Subject–verb agreement",
                    detail: "Use \"\(fix)\" here",
                    isSafeAutoFix: true
                ))
            }
        }

        // 5. Common confusables: should/could/would/must/might + "of" -> "have", "alot" -> "a lot"
        if let re = regex(#"\b(?:should|could|would|must|might)\s+(of)\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase("have", matching: orig)
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Grammar",
                    detail: "Use \"\(fix)\" instead of \"\(orig)\"",
                    isSafeAutoFix: true
                ))
            }
        }
        if let re = regex(#"\b(alot)\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase("a lot", matching: orig)
                issues.append(WritingIssue(
                    category: .spelling,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Spelling",
                    detail: "\"a lot\" is two words",
                    isSafeAutoFix: true
                ))
            }
        }

        // 5b. High-precision confusables; each pattern only matches where the other word cannot be meant.
        func confusable(_ pattern: String, options: NSRegularExpression.Options = [], fix: String, clauseStart: Bool = false) {
            guard let re = regex(pattern, options: options) else { return }
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r), !skips.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) else { continue }
                if clauseStart, lead(in: ns, before: r.location) == .other { continue }
                let orig = ns.substring(with: r)
                let rep = preserveLeadingCase(fix, matching: orig)
                issues.append(WritingIssue(
                    category: .grammar, range: r, original: orig, suggestions: [rep],
                    title: "Word choice", detail: "Use \"\(rep)\" instead of \"\(orig)\"", isSafeAutoFix: true
                ))
            }
        }
        // "Their are two tickets" (a possessive needs a noun after it) -> "There"
        confusable(#"\b([Tt]heir)\s+(?:are|is|was|were)\b(?![-'’])"#, fix: "there", clauseStart: true)
        // "If it passes, than we can ship" -> "then" (a comparative "than" never follows a comma before subject + modal)
        confusable(#"\b(?:[Ii]f|[Ww]hen|[Oo]nce)\b[^.!?\n,]{1,80},[ \t]*(than)\s+(?:I|we|you|he|she|they)\s+(?:can|will|should|could|might|would)\b"#,
                   fix: "then")
        // "its important that", "its been", "its a/an/the" (a possessive is never followed by these) -> "it's"
        confusable(#"\b([Ii]ts)\s+(?:been|not|a|an|the|okay|ok|going\s+to|important\s+(?:that|to))\b(?![-'’])"#, fix: "it's")

        // 6. Article a / an mismatch (with phonetic exceptions)
        if let re = regex(#"\b(a)\s+([aeiou][a-z]+)\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                let rawNext = ns.substring(with: m.range(at: 2))
                let nextWord = rawNext.lowercased()
                if consonantSoundVowels.contains(where: { nextWord == $0 || nextWord.hasPrefix($0) }) { continue }
                if rawNext.first == "U", rawNext.allSatisfy(\.isUppercase) { continue }   // "a UTF-8", "a UTC", "a URI"
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase("an", matching: orig)
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Article",
                    detail: "Use \"\(fix)\" before \"\(ns.substring(with: m.range(at: 2)))\"",
                    isSafeAutoFix: true
                ))
            }
        }
        // silent h: "a hour", "a honest", "a heir" -> "an" (not "a herb"/"a homage": both are standard somewhere)
        if let re = regex(#"\b(a)\s+(h[a-z]+)\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                let rawNext = ns.substring(with: m.range(at: 2))
                guard silentH.contains(where: { rawNext.lowercased().hasPrefix($0) }) else { continue }
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase("an", matching: orig)
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Article",
                    detail: "Use \"\(fix)\" before \"\(rawNext)\" (silent h)",
                    isSafeAutoFix: true
                ))
            }
        }
        if let re = regex(#"\b(an)\s+([bcdfghjklmnpqrstvwxyz][a-z]+)\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                let rawNext = ns.substring(with: m.range(at: 2))
                let nextWord = rawNext.lowercased()
                if vowelSoundConsonants.contains(where: { nextWord == $0 || nextWord.hasPrefix($0) }) { continue }
                if rawNext.allSatisfy(\.isUppercase) { continue }   // e.g. "an SSH", "an NDA", "an M3"
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase("a", matching: orig)
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Article",
                    detail: "Use \"\(fix)\" before \"\(rawNext)\"",
                    isSafeAutoFix: true
                ))
            }
        }

        // 7. Standalone lowercase pronoun "i" (and contractions i'm, i'll, i've, i'd)
        if let re = regex(#"(?<![A-Za-z0-9_'\-/])(i(?:'(?:m|ll|ve|d))?)(?![A-Za-z0-9_'\-/])(?!\.\p{L})"#) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r), !isRomanListMarker(ns, r) else { continue }
                let orig = ns.substring(with: r)
                let fix = "I" + orig.dropFirst()
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Capitalization",
                    detail: "Capitalize \"\(fix)\"",
                    isSafeAutoFix: true
                ))
            }
        }

        // 8. Double spaces inside a line
        if let re = regex(#"(?<=\S)([ \u00A0]{2,})(?=\S)"#) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                issues.append(WritingIssue(
                    category: .grammar,
                    range: r,
                    original: ns.substring(with: r),
                    suggestions: [" "],
                    title: "Extra spacing",
                    detail: "Replace multiple spaces with a single space",
                    isSafeAutoFix: true
                ))
            }
        }

        // 9. Agreement rules that need clause context (it make, my brother don't, the prices was, the food were, ...)
        for hit in agreementHits(text: text, ns: ns) {
            guard !isSkipped(hit.range), !skips.contains(where: { NSIntersectionRange($0, hit.context).length > 0 }) else { continue }
            issues.append(hit.issue)
        }

        // 10. Broken light Markdown (`cmd', **word*, [label](https://x.com) outside fenced code
        for hit in markdownHits(text: text, ns: ns, skips: skips) {
            if let caret = caretLocation, caret >= hit.context.location && caret <= NSMaxRange(hit.context) { continue }
            issues.append(hit.issue)
        }

        // 11. Clarity (optional concise phrasing trims — blue category, not auto-applied by safe-only fix unless chosen)
        for rule in clarityRules {
            guard let re = regex(#"\b("# + rule.pattern + #")\b"#, options: [.caseInsensitive]) else { continue }
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                let orig = ns.substring(with: r)
                let fix = preserveLeadingCase(rule.replacement, matching: orig)
                issues.append(WritingIssue(
                    category: .clarity,
                    range: r,
                    original: orig,
                    suggestions: [fix],
                    title: "Clarity",
                    detail: "More concise: \"\(fix)\"",
                    isSafeAutoFix: false
                ))
            }
        }

        return merge(primary: issues, secondary: [])
    }

    /// Merges two issue lists, keeping higher-priority (primary) entries when UTF-16 ranges overlap,
    /// sorted by ascending offset.
    public static func merge(primary: [WritingIssue], secondary: [WritingIssue]) -> [WritingIssue] {
        var accepted: [WritingIssue] = []
        for issue in primary + secondary {
            guard issue.range.length > 0 else { continue }
            if accepted.contains(where: { NSIntersectionRange($0.range, issue.range).length > 0 }) {
                continue
            }
            accepted.append(issue)
        }
        return accepted.sorted { $0.range.location < $1.range.location }
    }

    /// Applies the primary suggestion of each non-overlapping issue to `text` in reverse-offset order.
    public static func applyFixes(_ issues: [WritingIssue], to text: String) -> String {
        let out = NSMutableString(string: text)
        let sorted = issues
            .filter { $0.primarySuggestion != nil }
            .sorted { $0.range.location > $1.range.location }
        var lastStart = Int.max
        for issue in sorted {
            guard let fix = issue.primarySuggestion,
                  NSMaxRange(issue.range) <= out.length,
                  NSMaxRange(issue.range) <= lastStart else { continue }
            out.replaceCharacters(in: issue.range, with: fix)
            lastStart = issue.range.location
        }
        return out as String
    }

    /// "(i)" or "i)" opening a line: a Roman numeral list marker, not the pronoun.
    static func isRomanListMarker(_ ns: NSString, _ r: NSRange) -> Bool {
        let end = NSMaxRange(r)
        guard r.length == 1, end < ns.length, ns.character(at: end) == 0x29 else { return false }   // ")"
        var i = r.location - 1
        if i >= 0, ns.character(at: i) == 0x28 { return true }                                        // "(i)"
        while i >= 0, ns.character(at: i) == 0x20 || ns.character(at: i) == 0x09 { i -= 1 }
        return i < 0 || ns.character(at: i) == 0x0A || ns.character(at: i) == 0x0D                    // "i)" at line start
    }

    /// Matches the leading capitalization style of `original` when generating a replacement.
    public static func preserveLeadingCase(_ replacement: String, matching original: String) -> String {
        guard let firstOrig = original.first, let firstRep = replacement.first else { return replacement }
        if original.count > 1 && original.allSatisfy({ !$0.isLetter || $0.isUppercase }) {
            return replacement.uppercased()
        }
        if firstOrig.isUppercase {
            return String(firstRep).uppercased() + replacement.dropFirst()
        }
        return replacement
    }

    private static let consonantSoundVowels: [String] = [
        "user", "use", "useful", "useless", "usual", "unique", "unit", "union", "united", "universal",
        "university", "uniform", "unilateral", "uranium", "utensil", "utility", "utilize",
        "european", "euro", "eulogy", "euphemism", "one", "once", "url", "ui", "ux", "usb", "uuid", "utm",
        "unicode", "unicorn", "usable", "usage", "ubiquitous",
    ]

    private static let vowelSoundConsonants: [String] = [
        "hour", "honest", "honor", "honour", "heir", "herb", "homage",
        "http", "https", "html", "ssh", "sql", "ssl", "xml", "mfa", "nda", "sla", "sre", "rsa", "rfc", "mvp", "faq", "fbi", "npr",
    ]

    /// Words whose "h" is silent, so they take "an" (hour, hourly, honest, honorable, heir, heirloom).
    private static let silentH: [String] = ["hour", "honest", "honor", "honour", "heir"]

    private static let clarityRules: [(pattern: String, replacement: String)] = [
        (#"in\s+order\s+to"#, "to"),
        (#"at\s+this\s+point\s+in\s+time"#, "now"),
        (#"due\s+to\s+the\s+fact\s+that"#, "because"),
        (#"for\s+the\s+purpose\s+of"#, "for"),
        (#"in\s+the\s+event\s+that"#, "if"),
        (#"at\s+the\s+present\s+time"#, "currently"),
        (#"has\s+the\s+ability\s+to"#, "can"),
        (#"have\s+the\s+ability\s+to"#, "can"),
        (#"a\s+large\s+number\s+of"#, "many"),
        (#"in\s+close\s+proximity\s+to"#, "near"),
        (#"prior\s+to"#, "before"),
        (#"utilize"#, "use"),
    ]

    private static let regexCache = Mutex<[String: NSRegularExpression]>([:])

    /// Compiled once per pattern + options (keeps a full check well under 10 ms).
    private static func regex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = "\(options.rawValue)|\(pattern)"
        if let hit = regexCache.withLock({ $0[key] }) { return hit }
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        regexCache.withLock { $0[key] = re }
        return re
    }
}


// MARK: - Clause-aware agreement rules

/// High-precision subject–verb rules. Every rule only fires when its subject starts a clause (sentence start,
/// after a comma, a conjunction or a sentence adverb), so objects ("let it make", "made it look", "the person who
/// owns the files is") and questions ("did it work", "does anyone have") never match.
extension WritingRules {
    struct Hit {
        let issue: WritingIssue
        /// UTF-16 range that must not touch the caret (the replaced span).
        var range: NSRange { issue.range }
        /// Whole matched phrase: must not overlap URLs, code or other ignored spans.
        let context: NSRange
    }

    enum Lead: Equatable {
        case boundary                       // start of text, after . ! ? ; : newline, bullet or opening quote/paren
        case comma
        case adverb
        case conj(String, verbBefore: Bool) // verbBefore: a finite verb sits earlier in the same sentence
        case other
    }

    // MARK: word lists

    private static let conjunctions: Set<String> = [
        "and", "or", "nor", "but", "so", "because", "cause", "cos", "if", "when", "whenever", "although", "though",
        "since", "as", "while", "whilst", "unless", "until", "till", "once", "then", "yet", "that", "where", "whereas",
    ]
    private static let sentenceAdverbs: Set<String> = [
        "also", "now", "still", "plus", "actually", "unfortunately", "apparently", "honestly", "basically", "currently",
        "today", "yesterday", "tonight", "recently", "finally", "sadly", "luckily", "thankfully", "obviously", "clearly",
        "hopefully", "otherwise", "however", "anyway", "besides", "meanwhile", "suddenly", "eventually", "maybe",
        "perhaps", "probably", "fortunately", "overall",
    ]
    /// Verbs that take a whole clause as complement ("I think it make sense"): what follows starts a clause.
    private static let clauseVerbs: Set<String> = [
        "think", "thought", "believe", "believed", "guess", "hope", "reckon", "suppose", "assume", "bet", "sure",
    ]
    /// Evidence that the text before "and"/"or" is already a full clause (not the first half of a compound subject).
    private static let finiteVerbs: Set<String> = [
        "is", "was", "are", "were", "am", "be", "been", "has", "have", "had", "do", "does", "did", "will", "would",
        "can", "could", "should", "shall", "may", "might", "must", "got", "went", "came", "left", "took", "made",
        "said", "told", "gave", "found", "thought", "knew", "felt", "sent", "ran", "began", "became", "kept",
        "brought", "bought", "wrote", "spent", "lost", "met", "paid", "saw", "heard", "arrived", "called", "asked",
        "tried", "wanted", "needed", "started", "finished", "waited", "decided", "it's", "that's", "he's", "she's",
        "there's", "here's", "what's", "let's",
    ]
    private static let imperativeAfterDont = #"(?!\s+(?:worry|forget|panic|hesitate|bother|stress|be|you|ever|let|even)\b)"#
    private static let singularPeople = "brother|sister|mother|father|mom|mum|dad|wife|husband|partner|son|daughter|friend|"
        + "boyfriend|girlfriend|boss|manager|colleague|coworker|co-worker|client|customer|teacher|neighbou?r|team|vendor|"
        + "lead|director|landlord|doctor|kid|child|baby|cousin|uncle|aunt|grandma|grandpa|grandmother|grandfather|"
        + "roommate|flatmate|system|server|app|build|script|code|link|page|button|feature|test|printer|laptop|"
        + "computer|phone|car|website|site|tool|machine|device"
    private static let pluralSubjects = "prices|shops|details|files|changes|dates|numbers|results|issues|items|teams|"
        + "users|emails|messages|clauses|options|steps|updates|tests|tickets|tasks|reports|slides|meetings|invoices|"
        + "logs|servers|builds|costs|figures|requirements|documents|docs|notes|comments|links|values|deadlines"
    private static let singularMassSubjects = "food|email|meeting|schedule|plan|report|budget|timeline|server|build|"
        + "deploy|deployment|weather|traffic|invoice|document|contract|proposal|presentation|update|release|service"
    /// Nouns ending in "s" that are singular (never plural evidence).
    private static let singularS: Set<String> = [
        "news", "series", "species", "means", "lens", "gas", "canvas", "atlas", "alias", "bias", "chaos", "yes",
        "kudos", "mumps", "measles", "diabetes", "headquarters", "whereabouts", "barracks", "crossroads", "innings",
        "billiards", "physics", "mathematics", "maths", "economics", "politics", "ethics", "logistics", "analytics",
        "statistics", "electronics", "athletics", "linguistics", "genetics", "robotics", "gymnastics", "acoustics",
        "dynamics", "mechanics", "aws", "dns", "ios", "macos", "https", "sms", "gps", "cms", "os", "christmas",
        "texas", "ethos", "pathos", "cosmos", "thanks", "always", "perhaps", "sometimes", "whereas", "towards",
    ]

    // MARK: compiled patterns

    private static let reHeSheDont = try! NSRegularExpression(
        pattern: #"\b(?<subj>[Hh]e|[Ss]he)\s+(?<verb>[Dd]on['’]t)\b"# + imperativeAfterDont)
    private static let reSubjectDont = try! NSRegularExpression(
        pattern: #"\b(?<subj>[Ii]t|[Tt]his|[Tt]hat|(?:[Ee]very|[Ss]ome|[Aa]ny)(?:one|body)|[Nn]obody|(?:[Ee]very|[Nn]o)thing|"#
            + #"(?:[Mm]y|[Yy]our|[Hh]is|[Hh]er|[Oo]ur|[Tt]heir|[Tt]he|[Tt]his|[Tt]hat)\s+(?:"# + singularPeople + #"))"#
            + #"\s+(?<verb>[Dd]on['’]t)\b"# + imperativeAfterDont)
    private static let reBareVerb = try! NSRegularExpression(
        pattern: #"\b(?<subj>[Ii]t|[Hh]e|[Ss]he)\s+(?<verb>make|seem|look|work|need|take|feel|happen|mean|sound)\b(?![-'’])"#
            + #"(?!\s+(?:not|only|never|hardly|scarcely)\b)"#)
    private static let reThingVerb = try! NSRegularExpression(
        pattern: #"\b(?<subj>[Ee]verything|[Nn]othing)\s+(?<verb>are|were|have|taste|look|seem|work|feel|sound)\b(?![-'’])"#)
    private static let rePersonVerb = try! NSRegularExpression(
        pattern: #"\b(?<subj>(?:[Ee]very|[Ss]ome|[Aa]ny)(?:one|body)|[Nn]obody)\s+(?<verb>are|were|seem|have(?=\s+been\b))\b(?![-'’])"#)
    private static let reQuantifiedPlural = try! NSRegularExpression(
        pattern: #"\b(?<q>[Mm]ost|[Ss]ome|[Aa]ll|[Mm]any|[Ss]everal|[Bb]oth|(?:[Aa]\s+)?[Ff]ew)\s+of\s+(?:the|these|those|our|my|your|their)\s+"#
            + #"(?<noun>[A-Za-z]{2,}s)\s+(?<verb>(?i:was|is))\b(?!['’])"#)
    private static let rePluralNoun = try! NSRegularExpression(
        pattern: #"\b(?<det>[Tt]he|[Tt]hese|[Tt]hose|[Mm]y|[Oo]ur|[Yy]our|[Tt]heir)\s+(?<noun>"# + pluralSubjects + #")\s+(?<verb>(?i:was|is))\b(?!['’])"#
            + #"(?!\s+(?:that|what|whether|how|why|where|when|who|because|if)\b)"#)
    private static let reSingularWere = try! NSRegularExpression(
        pattern: #"\b(?<det>[Tt]he|[Tt]his|[Tt]hat|[Mm]y|[Oo]ur|[Yy]our|[Hh]is|[Hh]er|[Tt]heir)\s+(?<noun>"# + singularMassSubjects + #")\s+(?<verb>(?i:were))\b"#
            + #"(?!\s+to\b)"#)
    private static let reMeAnd = try! NSRegularExpression(
        pattern: #"\b(?<me>[Mm]e)\s+and\s+(?<np>(?:my|our|his|her|their|the|your)\s+[a-z]{2,}|(?!I\b)[A-Z][a-z]+)\s+"#
            + #"(?<verb>was|were|are|is|have|had|went|will|would|can|could|did|got)\b"#)
    private static let reSubjunctive = try! NSRegularExpression(
        pattern: #"\b(?:if|wish|wished|wishes|though|suppose|supposing|imagine|whether|unless)\b"#, options: [.caseInsensitive])

    // MARK: rules

    static func agreementHits(text: String, ns: NSString) -> [Hit] {
        let full = NSRange(location: 0, length: ns.length)
        var hits: [Hit] = []

        func add(_ m: NSTextCheckingResult, group: String, fix: String, detail: String) {
            let r = m.range(withName: group)
            let orig = ns.substring(with: r)
            hits.append(Hit(issue: WritingIssue(
                category: .grammar, range: r, original: orig, suggestions: [fix],
                title: "Subject–verb agreement", detail: detail, isSafeAutoFix: true
            ), context: m.range))
        }

        // he/she + don't (he/she is always a subject; only skip "he and she don't")
        for m in reHeSheDont.matches(in: text, range: full) {
            let lead = lead(in: ns, before: m.range(withName: "subj").location)
            if case .conj(let w, false) = lead, ["and", "or", "nor"].contains(w) { continue }
            let orig = ns.substring(with: m.range(withName: "verb"))
            let fix = preserveLeadingCase(orig.contains("’") ? "doesn’t" : "doesn't", matching: orig)
            add(m, group: "verb", fix: fix, detail: "Use \"\(fix)\" with a singular subject")
        }

        // it / this / that / everyone / my brother / the team + don't
        for m in reSubjectDont.matches(in: text, range: full) {
            let subjRange = m.range(withName: "subj")
            let subj = ns.substring(with: subjRange).lowercased()
            let lead = lead(in: ns, before: subjRange.location)
            if subj == "that" {
                guard lead == .boundary else { continue }          // "the files that don't match": relative clause
            } else {
                guard accepts(lead, allowThat: true, singular: true) else { continue }
            }
            // "Everyone don't forget…" style vocatives at sentence start
            if lead == .boundary, subj.hasSuffix("one") || subj.hasSuffix("body"), subj != "nobody" { continue }
            let orig = ns.substring(with: m.range(withName: "verb"))
            let fix = preserveLeadingCase(orig.contains("’") ? "doesn’t" : "doesn't", matching: orig)
            add(m, group: "verb", fix: fix, detail: "Use \"\(fix)\" with a singular subject")
        }

        // it / he / she + bare verb ("it make" -> "it makes")
        for m in reBareVerb.matches(in: text, range: full) {
            let lead = lead(in: ns, before: m.range(withName: "subj").location)
            guard accepts(lead, allowThat: false, singular: true) else { continue }
            let verb = ns.substring(with: m.range(withName: "verb"))
            let fix = verb + "s"
            add(m, group: "verb", fix: fix, detail: "Use \"\(fix)\" with \"\(ns.substring(with: m.range(withName: "subj")))\"")
        }

        // everything / nothing / everyone / nobody … + plural verb
        for re in [reThingVerb, rePersonVerb] {
            for m in re.matches(in: text, range: full) {
                let verbRange = m.range(withName: "verb")
                let verb = ns.substring(with: verbRange)
                let lower = verb.lowercased()
                let bare = !["are", "were", "have"].contains(lower)
                let lead = lead(in: ns, before: m.range(withName: "subj").location)
                guard accepts(lead, allowThat: !bare, singular: true) else { continue }
                if lower == "were" {
                    if followedBy(ns, verbRange, word: "to") || inSubjunctive(ns, before: verbRange.location) { continue }
                }
                let fix: String
                switch lower {
                case "are": fix = preserveLeadingCase("is", matching: verb)
                case "were": fix = preserveLeadingCase("was", matching: verb)
                case "have": fix = preserveLeadingCase("has", matching: verb)
                default: fix = verb + "s"
                }
                add(m, group: "verb", fix: fix, detail: "\"\(ns.substring(with: m.range(withName: "subj")))\" is singular: use \"\(fix)\"")
            }
        }

        // most / some / all of the <plurals> was|is
        for m in reQuantifiedPlural.matches(in: text, range: full) {
            let noun = ns.substring(with: m.range(withName: "noun"))
            guard looksPlural(noun) else { continue }
            let lead = lead(in: ns, before: m.range(withName: "q").location)
            guard accepts(lead, allowThat: true, singular: false) else { continue }
            let verb = ns.substring(with: m.range(withName: "verb"))
            let fix = preserveLeadingCase(verb.lowercased() == "was" ? "were" : "are", matching: verb)
            add(m, group: "verb", fix: fix, detail: "Use \"\(fix)\" with the plural \"\(noun)\"")
        }

        // the prices / the shops / the files … was|is
        for m in rePluralNoun.matches(in: text, range: full) {
            let lead = lead(in: ns, before: m.range(withName: "det").location)
            guard accepts(lead, allowThat: true, singular: false) else { continue }
            let verb = ns.substring(with: m.range(withName: "verb"))
            let noun = ns.substring(with: m.range(withName: "noun"))
            let fix = preserveLeadingCase(verb.lowercased() == "was" ? "were" : "are", matching: verb)
            add(m, group: "verb", fix: fix, detail: "Use \"\(fix)\" with the plural \"\(noun)\"")
        }

        // the food / the meeting … were (not "if the server were", not "were to")
        for m in reSingularWere.matches(in: text, range: full) {
            let verbRange = m.range(withName: "verb")
            let lead = lead(in: ns, before: m.range(withName: "det").location)
            guard accepts(lead, allowThat: true, singular: true), !inSubjunctive(ns, before: verbRange.location) else { continue }
            let verb = ns.substring(with: verbRange)
            let noun = ns.substring(with: m.range(withName: "noun"))
            let fix = preserveLeadingCase("was", matching: verb)
            add(m, group: "verb", fix: fix, detail: "Use \"\(fix)\" with the singular \"\(noun)\"")
        }

        // me and my brother was -> my brother and I were
        for m in reMeAnd.matches(in: text, range: full) {
            let meRange = m.range(withName: "me")
            let lead = lead(in: ns, before: meRange.location)
            switch lead {
            case .boundary, .comma, .adverb: break
            case .conj(let w, _) where !["and", "or", "nor"].contains(w): break
            default: continue
            }
            let npRange = m.range(withName: "np")
            let np = ns.substring(with: npRange)
            let me = ns.substring(with: meRange)
            let phraseRange = NSRange(location: meRange.location, length: NSMaxRange(npRange) - meRange.location)
            let phrase = ns.substring(with: phraseRange)
            let fixedNP = me.first == "M" ? np.prefix(1).uppercased() + np.dropFirst() : np
            let fix = fixedNP + " and I"
            hits.append(Hit(issue: WritingIssue(
                category: .grammar, range: phraseRange, original: phrase, suggestions: [fix],
                title: "Pronoun order", detail: "Use \"\(fix)\" as the subject", isSafeAutoFix: true
            ), context: m.range))
            let verbRange = m.range(withName: "verb")
            let verb = ns.substring(with: verbRange)
            let plural = ["was": "were", "is": "are"][verb]
            if let plural {
                hits.append(Hit(issue: WritingIssue(
                    category: .grammar, range: verbRange, original: verb, suggestions: [plural],
                    title: "Subject–verb agreement", detail: "Use \"\(plural)\" with a compound subject", isSafeAutoFix: true
                ), context: m.range))
            }
        }
        return hits
    }

    /// Whether a subject preceded by `lead` starts a clause. `singular`: reject "X and <subj>" compound subjects.
    static func accepts(_ lead: Lead, allowThat: Bool, singular: Bool) -> Bool {
        switch lead {
        case .boundary, .comma, .adverb: return true
        case .other: return false
        case .conj(let w, let verbBefore):
            if w == "that" { return allowThat }
            if singular && ["and", "or", "nor"].contains(w) { return verbBefore }
            return true
        }
    }

    /// Classifies what sits right before UTF-16 offset `loc` (skipping spaces and tabs).
    static func lead(in ns: NSString, before loc: Int) -> Lead {
        func isHSpace(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 || c == 0xA0 }
        func isNewline(_ c: unichar) -> Bool { c == 0x0A || c == 0x0D }
        var i = loc - 1
        while i >= 0 && isHSpace(ns.character(at: i)) { i -= 1 }
        guard i >= 0 else { return .boundary }
        let c = ns.character(at: i)
        if isNewline(c) || ".!?;:(—–…".utf16.contains(c) { return .boundary }
        if "\"“‘'-*•>".utf16.contains(c) {
            // bullet or opening quote: only when it follows whitespace / start
            guard i > 0 else { return .boundary }
            let p = ns.character(at: i - 1)
            return isHSpace(p) || isNewline(p) ? .boundary : .other
        }
        if c == 0x2C { return .comma }
        var start = i
        while start >= 0 && isWordUnit(ns.character(at: start)) { start -= 1 }
        start += 1
        guard start <= i else { return .other }
        let word = ns.substring(with: NSRange(location: start, length: i - start + 1)).lowercased()
            .replacingOccurrences(of: "’", with: "'")
        if conjunctions.contains(word) {
            if word == "as" {   // "as well as he", "such as it"
                if let prev = previousWord(ns, before: start), ["well", "such", "same", "so"].contains(prev) { return .other }
            }
            return .conj(word, verbBefore: finiteVerbBefore(ns, before: start))
        }
        if sentenceAdverbs.contains(word) || clauseVerbs.contains(word) { return .adverb }
        return .other
    }

    private static func isWordUnit(_ c: unichar) -> Bool {
        if c == 0x27 || c == 0x2019 { return true }
        guard let s = UnicodeScalar(c) else { return false }
        return CharacterSet.letters.contains(s)
    }

    private static func previousWord(_ ns: NSString, before loc: Int) -> String? {
        var i = loc - 1
        while i >= 0 && (ns.character(at: i) == 0x20 || ns.character(at: i) == 0x09) { i -= 1 }
        var start = i
        while start >= 0 && isWordUnit(ns.character(at: start)) { start -= 1 }
        start += 1
        guard start <= i else { return nil }
        return ns.substring(with: NSRange(location: start, length: i - start + 1)).lowercased()
    }

    private static func sentenceStart(_ ns: NSString, before loc: Int) -> Int {
        var i = loc - 1
        while i >= 0 {
            let c = ns.character(at: i)
            if c == 0x0A || c == 0x0D || ".!?;:".utf16.contains(c) { return i + 1 }
            i -= 1
        }
        return 0
    }

    private static func finiteVerbBefore(_ ns: NSString, before loc: Int) -> Bool {
        let s = sentenceStart(ns, before: loc)
        let clause = ns.substring(with: NSRange(location: s, length: loc - s)).lowercased()
            .replacingOccurrences(of: "’", with: "'")
        let words = clause.split(whereSeparator: { !($0.isLetter || $0 == "'") }).map(String.init)
        let pronouns: Set<String> = ["i", "we", "you", "they", "he", "she", "it", "who"]
        return words.indices.contains { i in
            let w = words[i]
            if finiteVerbs.contains(w) || w.hasSuffix("n't") || w.hasSuffix("'ll") || w.hasSuffix("'re")
                || w.hasSuffix("'ve") || w.hasSuffix("'m") || w.hasSuffix("'d") { return true }
            // "I restarted it and …": a past tense right after a subject pronoun (not "my tired brother and …")
            return w.count >= 4 && w.hasSuffix("ed") && i > 0 && pronouns.contains(words[i - 1])
        }
    }

    private static func inSubjunctive(_ ns: NSString, before loc: Int) -> Bool {
        let s = sentenceStart(ns, before: loc)
        return reSubjunctive.firstMatch(in: ns as String, range: NSRange(location: s, length: loc - s)) != nil
    }

    private static func followedBy(_ ns: NSString, _ r: NSRange, word: String) -> Bool {
        let tail = ns.substring(from: NSMaxRange(r)).prefix(word.count + 3)
        let trimmed = tail.drop(while: { $0 == " " || $0 == "\t" })
        guard trimmed.lowercased().hasPrefix(word) else { return false }
        let after = trimmed.dropFirst(word.count).first
        return after == nil || !(after!.isLetter)
    }

    /// True for a regular "-s" plural (files, APIs, ideas); false for singulars like news, status, process, analysis.
    static func looksPlural(_ noun: String) -> Bool {
        let lower = noun.lowercased()
        guard lower.count >= 3, lower.hasSuffix("s"), !singularS.contains(lower) else { return false }
        let stem = noun.dropLast()
        if noun.last == "s", stem.count >= 2, stem.allSatisfy({ $0.isUppercase }) { return true }   // APIs, PRs, URLs
        if lower.hasSuffix("ss") || lower.hasSuffix("us") || lower.hasSuffix("is") { return false }
        if noun.allSatisfy({ $0.isUppercase }) { return false }                         // DNS, AWS
        if let f = noun.first, f.isUppercase, noun.dropFirst().allSatisfy({ $0.isLowercase }) { return false }  // Teams, Beatles
        return true
    }
}

// MARK: - Broken light Markdown

extension WritingRules {
    private static let reTickQuote = try! NSRegularExpression(
        pattern: #"(?<![`\w])`(?<code>[^`'\s](?:[^`'\n]{0,78}[^`'\s])?)'(?=[\s.,;:!?)]|$)"#, options: [.anchorsMatchLines])
    private static let reHalfBold = try! NSRegularExpression(
        pattern: #"(?<![*\w\\])\*\*(?<inner>[\p{L}\p{N}](?:[^*\n]{0,78}[^*\s])?)\*(?![*\w])"#)
    private static let reOpenLink = try! NSRegularExpression(
        pattern: #"(?<![\\\w])!?\[(?<label>[^\[\]\n]{1,120})\]\((?<url>https?://[^\s()<>\[\]]*[^\s()<>\[\].,;:!?'"])(?=[.,;:!?]*(?:[ \t]|$))"#,
        options: [.anchorsMatchLines])
    private static let reInlineCode = try! NSRegularExpression(pattern: #"`[^`\n]+`"#)
    private static let reDoubleStar = try! NSRegularExpression(pattern: #"\*\*"#)

    /// Fenced code blocks (``` pairs; an unclosed fence runs to the end of the text).
    static func fencedRanges(in ns: NSString) -> [NSRange] {
        var out: [NSRange] = []
        var search = NSRange(location: 0, length: ns.length)
        var open: Int?
        while search.length > 0 {
            let hit = ns.range(of: "```", options: [], range: search)
            guard hit.location != NSNotFound else { break }
            if let o = open {
                out.append(NSRange(location: o, length: NSMaxRange(hit) - o))
                open = nil
            } else {
                open = hit.location
            }
            search = NSRange(location: NSMaxRange(hit), length: ns.length - NSMaxRange(hit))
        }
        if let o = open { out.append(NSRange(location: o, length: ns.length - o)) }
        return out
    }

    static func markdownHits(text: String, ns: NSString, skips: [NSRange]) -> [Hit] {
        let full = NSRange(location: 0, length: ns.length)
        let fenced = fencedRanges(in: ns)
        func inFence(_ r: NSRange) -> Bool { fenced.contains { NSIntersectionRange($0, r).length > 0 } }
        func lineRange(_ r: NSRange) -> NSRange { ns.lineRange(for: r) }
        func count(_ re: NSRegularExpression, in r: NSRange) -> Int { re.numberOfMatches(in: text, range: r) }
        var hits: [Hit] = []

        func add(_ r: NSRange, fix: String, detail: String) {
            hits.append(Hit(issue: WritingIssue(
                category: .grammar, range: r, original: ns.substring(with: r), suggestions: [fix],
                title: "Markdown", detail: detail, isSafeAutoFix: true
            ), context: r))
        }

        // `cmd'  ->  `cmd`   (the line's other backticks must pair up once the broken spans are removed)
        let ticks = reTickQuote.matches(in: text, range: full).filter { !inFence($0.range) }
        var byLine: [Int: [NSTextCheckingResult]] = [:]
        for m in ticks { byLine[lineRange(m.range).location, default: []].append(m) }
        for (_, ms) in byLine {
            let line = lineRange(ms[0].range)
            let lineText = ns.substring(with: line)
            guard !lineText.contains("```") else { continue }
            let totalTicks = lineText.utf16.filter { $0 == 0x60 }.count
            guard (totalTicks - ms.count) % 2 == 0 else { continue }
            for m in ms {
                let code = ns.substring(with: m.range(withName: "code"))
                add(m.range, fix: "`\(code)`", detail: "Close inline code with a backtick")
            }
        }

        // **word*  ->  **word**
        for m in reHalfBold.matches(in: text, range: full) {
            let r = m.range
            guard !inFence(r), !skips.contains(where: { NSIntersectionRange($0, r).length > 0 }) else { continue }
            let line = lineRange(r)
            let before = NSRange(location: line.location, length: r.location - line.location)
            let after = NSRange(location: NSMaxRange(r), length: NSMaxRange(line) - NSMaxRange(r))
            guard count(reDoubleStar, in: before) % 2 == 0, count(reDoubleStar, in: after) % 2 == 0 else { continue }
            let inner = ns.substring(with: m.range(withName: "inner"))
            add(r, fix: "**\(inner)**", detail: "Close bold with two asterisks")
        }

        // [label](https://x.com   ->  [label](https://x.com)
        let codeSpans = reInlineCode.matches(in: text, range: full).map(\.range)
        for m in reOpenLink.matches(in: text, range: full) {
            let r = m.range
            guard !inFence(r), !codeSpans.contains(where: { NSIntersectionRange($0, r).length > 0 }) else { continue }
            let line = lineRange(r)
            let rest = ns.substring(with: NSRange(location: NSMaxRange(r), length: NSMaxRange(line) - NSMaxRange(r)))
            guard !rest.contains(")") else { continue }
            add(r, fix: ns.substring(with: r) + ")", detail: "Close the link with \")\"")
        }
        return hits
    }
}
