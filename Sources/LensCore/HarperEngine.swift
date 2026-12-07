import CLensHarper
import Foundation

/// Harper (harper-core, embedded via rust/lens-harper): offline grammar + spelling, ~1 ms per email once warm.
/// Usage: `HarperEngine.warm()` at launch, then `HarperEngine.lint(text, caretLocation: caret, ignoredRanges: skips)`.
public enum HarperEngine {
    /// harper-core version linked in (rust/lens-harper/Cargo.toml pins it; a test keeps the two equal).
    public static let coreVersion = "2.0.0"

    /// Loads the dictionary + lint group (~300 ms once). Blocking: call off the main thread at launch; tests call it directly.
    public static func warm() {
        lens_harper_warm()
    }

    /// Harper lints as `WritingIssue`s, after Lens's filters: ignored spans (code, URLs, paths), the word at the caret,
    /// technical tokens and `ignoreSpelling` words (personal dictionary), and any range that does not slice to its text.
    public static func lint(
        _ text: String,
        caretLocation: Int? = nil,
        ignoredRanges: [NSRange]? = nil,
        ignoreSpelling: (String) -> Bool = { _ in false }
    ) -> [WritingIssue] {
        let ns = text as NSString
        guard ns.length >= 3, !text.contains("\0") else { return [] }
        guard let raw = text.withCString({ lens_harper_lint($0) }) else { return [] }
        defer { lens_harper_free(raw) }
        guard let lints = try? JSONDecoder().decode([Lint].self, from: Data(bytes: raw, count: strlen(raw))) else { return [] }

        let skips = ignoredRanges ?? WritingRules.ignoredRanges(in: text)
        var out: [WritingIssue] = []
        for l in lints {
            let r = NSRange(location: l.loc, length: l.len)
            guard l.len > 0, l.loc >= 0, NSMaxRange(r) <= ns.length, ns.substring(with: r) == l.orig else { continue }
            if let caret = caretLocation, caret >= r.location && caret <= NSMaxRange(r) { continue }
            if skips.contains(where: { NSIntersectionRange($0, r).length > 0 }) { continue }
            let category = category(forKind: l.kind)
            if category == .spelling, WritingRules.shouldIgnoreSpellingToken(l.orig) || ignoreSpelling(l.orig) { continue }
            let suggestions = l.suggestions.filter { $0 != l.orig }
            out.append(WritingIssue(
                category: category,
                range: r,
                original: l.orig,
                suggestions: suggestions,
                title: l.title,
                detail: plain(l.detail),
                isSafeAutoFix: category != .clarity && !suggestions.isEmpty
            ))
        }
        // Several lints on one span ("alot": spelling guesses + "a lot"): the specific grammar fix goes first.
        return out.enumerated().sorted {
            if $0.element.range != $1.element.range { return $0.element.range.location < $1.element.range.location }
            let s0 = $0.element.category == .spelling, s1 = $1.element.category == .spelling
            return s0 != s1 ? !s0 : $0.offset < $1.offset
        }.map(\.element)
    }

    /// `Lens doctor --bench`: warm-up time (0 when already warm) and one warm lint of a short sample.
    public static func benchmark(enabled: Bool) -> DoctorReport.Harper {
        let clock = ContinuousClock()
        let warmTime = clock.measure { warm() }
        let sample = "Their are two issue's we should of fixed, and its a hour late."
        var count = 0
        let lintTime = clock.measure { count = lint(sample).count }
        func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }
        return .init(enabled: enabled, version: coreVersion, warmMs: ms(warmTime), lintMs: ms(lintTime), issues: count)
    }

    /// settings.toml `harper = true|false` (default true: Harper runs ahead of macOS spelling/grammar).
    public static func isEnabled(settings: [String: TOMLValue]) -> Bool {
        settings["harper"]?.bool ?? true
    }

    /// Harper's `LintKind` → Lens's red (spelling / grammar) or blue (clarity: never auto-applied) category.
    public static func category(forKind kind: String) -> WritingIssue.Category {
        switch kind {
        case "Spelling": .spelling
        case "Style", "Readability", "Redundancy", "Wordiness", "Enhancement", "Regionalism": .clarity
        default: .grammar
        }
    }

    /// Harper messages quote words in Markdown backticks; the drawer shows plain text with quotes.
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "`", with: "\"")
    }

    private struct Lint: Decodable {
        let loc: Int
        let len: Int
        let orig: String
        let kind: String
        let title: String
        let detail: String
        let suggestions: [String]
    }
}
