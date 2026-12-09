import AppKit
import Foundation
import LensCore

/// Unified on-device writing checker, two tiers merged in priority order on overlapping spans:
/// Lens `WritingRules` → macOS grammar. No live spelling: the mail app already underlines misspellings, and a second
/// spell-checker only fought it (names, mentions, identifiers flagged). The AI fix still corrects spelling on request.
/// All tiers share tech false-positive filtering, `PersonalDictionary` and session dismissals. Fully offline.
@MainActor
enum WritingChecker {
    static func check(_ text: String, caretLocation: Int?, tag: Int) -> [WritingIssue] {
        let ns = text as NSString
        guard ns.length >= 3 else { return [] }

        let skips = WritingRules.ignoredRanges(in: text)
        let dict = PersonalDictionary.shared

        // 1. Deterministic local grammar + clarity rules (high precision, catches what NSSpellChecker misses)
        let localIssues = WritingRules.checkLocalRules(in: text, caretLocation: caretLocation, ignoredRanges: skips)
            .filter { !dict.isDismissed($0) }

        // 2. macOS NSSpellChecker native grammar (spelling is left to the mail app)
        let checker = NSSpellChecker.shared
        let results = checker.check(
            text,
            range: NSRange(location: 0, length: ns.length),
            types: NSTextCheckingResult.CheckingType.grammar.rawValue,
            options: nil,
            inSpellDocumentWithTag: tag,
            orthography: nil,
            wordCount: nil
        )

        var systemIssues: [WritingIssue] = []
        for r in results {
            if r.resultType == .spelling {
                let sr = r.range
                guard sr.length > 0, NSMaxRange(sr) <= ns.length else { continue }
                if let caret = caretLocation, caret >= sr.location && caret <= NSMaxRange(sr) { continue }
                if skips.contains(where: { NSIntersectionRange($0, sr).length > 0 }) { continue }
                let word = ns.substring(with: sr)
                if WritingRules.shouldIgnoreSpellingToken(word) || dict.contains(word) { continue }
                let rawGuesses: [String] = checker.guesses(forWordRange: sr, in: text, language: nil, inSpellDocumentWithTag: tag) ?? []
                let guesses = Array(rawGuesses.prefix(3))
                let issue = WritingIssue(
                    category: .spelling,
                    range: sr,
                    original: word,
                    suggestions: guesses,
                    title: "Spelling",
                    detail: guesses.first.map { "Replace \"\(word)\" with \"\($0)\"" } ?? "Possible misspelling",
                    isSafeAutoFix: !guesses.isEmpty
                )
                if !dict.isDismissed(issue) { systemIssues.append(issue) }
            } else if r.resultType == .grammar, let details = r.grammarDetails {
                for d in details {
                    guard let sub = (d[NSGrammarRange] as? NSValue)?.rangeValue else { continue }
                    let sr = NSRange(location: r.range.location + sub.location, length: sub.length)
                    guard sr.length > 0, NSMaxRange(sr) <= ns.length else { continue }
                    if let caret = caretLocation, caret >= sr.location && caret <= NSMaxRange(sr) { continue }
                    if skips.contains(where: { NSIntersectionRange($0, sr).length > 0 }) { continue }
                    let orig = ns.substring(with: sr)
                    let desc = (d[NSGrammarUserDescription] as? String) ?? "Grammar suggestion"
                    let rawCorrections: [String] = (d[NSGrammarCorrections] as? [String]) ?? []
                    let corrections = Array(rawCorrections.prefix(3))
                    let issue = WritingIssue(
                        category: .grammar,
                        range: sr,
                        original: orig,
                        suggestions: corrections,
                        title: "Grammar",
                        detail: desc,
                        isSafeAutoFix: !corrections.isEmpty
                    )
                    if !dict.isDismissed(issue) { systemIssues.append(issue) }
                }
            }
        }

        // Lens rules beat macOS on the same span; non-overlapping macOS catches still come through.
        return WritingRules.merge(primary: localIssues, secondary: systemIssues)
    }
}
