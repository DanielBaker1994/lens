import Foundation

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

/// Pure, fast (<5 ms), 100% local deterministic grammar, clarity, and false-positive filtering rules.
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

        // 1. Repeated consecutive words ("the the", "to to")
        if let re = regex(#"\b([A-Za-z]+)[ \t]+\1\b"#, options: [.caseInsensitive]) {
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
        if let re = regex(#"\b(?:we|they|you)\s+(was)\b"#, options: [.caseInsensitive]) {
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
        if let re = regex(#"\b(?:I|we|they|you)\s+(has)\b"#, options: [.caseInsensitive]) {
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

        // 6. Article a / an mismatch (with phonetic exceptions)
        if let re = regex(#"\b(a)\s+([aeiou][a-z]+)\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
                let nextWord = ns.substring(with: m.range(at: 2)).lowercased()
                if consonantSoundVowels.contains(where: { nextWord == $0 || nextWord.hasPrefix($0) }) { continue }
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
        if let re = regex(#"(?<![A-Za-z0-9_'\-/])(i(?:'(?:m|ll|ve|d))?)(?![A-Za-z0-9_'\-/])"#) {
            for m in re.matches(in: text, range: full) {
                let r = m.range(at: 1)
                guard !isSkipped(r) else { continue }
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
        if let re = regex(#"(?<=\S)( {2,})(?=\S)"#) {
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

        // 9. Clarity (optional concise phrasing trims — blue category, not auto-applied by safe-only fix unless chosen)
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
    ]

    private static let vowelSoundConsonants: [String] = [
        "hour", "honest", "honor", "honour", "heir", "herb", "homage",
        "http", "https", "html", "ssh", "sql", "ssl", "xml", "mfa", "nda", "sla", "sre", "rsa", "rfc", "mvp", "faq", "fbi", "npr",
    ]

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

    private static func regex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: options)
    }
}
