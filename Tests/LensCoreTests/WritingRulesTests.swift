import Foundation
import Testing
@testable import LensCore

@Suite("WritingRules")
struct WritingRulesTests {
    @Test func catchesSubjectVerbAgreementAndRepeatedWords() {
        let text = "Thanks for the the update. We was hoping there is two clauses we can review."
        let issues = WritingRules.checkLocalRules(in: text)
        let pairs = issues.map { ($0.original, $0.primarySuggestion ?? "", $0.category) }
        #expect(pairs.contains { $0.0 == "the the" && $0.1 == "the" && $0.2 == .grammar })
        #expect(pairs.contains { $0.0 == "was" && $0.1 == "were" && $0.2 == .grammar })
        #expect(pairs.contains { $0.0 == "is" && $0.1 == "are" && $0.2 == .grammar })
        let allSafe = issues.allSatisfy { $0.isSafeAutoFix }
        #expect(allSafe)
    }

    @Test func catchesArticlesWithPhoneticExceptions() {
        let bad = "We need a apple and an project plan."
        let badIssues = WritingRules.checkLocalRules(in: bad)
        #expect(badIssues.contains { $0.original == "a" && $0.primarySuggestion == "an" })
        #expect(badIssues.contains { $0.original == "an" && $0.primarySuggestion == "a" })

        let good = "Send a user a URL in an hour over an SSH tunnel for a one-time check."
        let goodIssues = WritingRules.checkLocalRules(in: good)
        #expect(goodIssues.isEmpty)
    }

    @Test func catchesPronounCasingConfusablesAndDoubleSpaces() {
        let text = "i think  we should of sent alot more details and i'm ready."
        let issues = WritingRules.checkLocalRules(in: text)
        let fixed = WritingRules.applyFixes(issues.filter(\.isSafeAutoFix), to: text)
        #expect(fixed == "I think we should have sent a lot more details and I'm ready.")
    }

    @Test func clarityRulesAreOptionalAndPreserveCase() {
        let text = "In order to ship on time, we need to finalize due to the fact that legal asked."
        let issues = WritingRules.checkLocalRules(in: text)
        #expect(issues.count == 2)
        #expect(issues.allSatisfy { $0.category == .clarity && !$0.isSafeAutoFix })
        #expect(issues[0].original == "In order to" && issues[0].primarySuggestion == "To")
        #expect(issues[1].original == "due to the fact that" && issues[1].primarySuggestion == "because")
    }

    @Test func skipsTechTokensUrlsCodeAndCaretWord() {
        #expect(WritingRules.shouldIgnoreSpellingToken("AXUIElement"))
        #expect(WritingRules.shouldIgnoreSpellingToken("macOS"))
        #expect(WritingRules.shouldIgnoreSpellingToken("API"))
        #expect(WritingRules.shouldIgnoreSpellingToken("user_id"))
        #expect(WritingRules.shouldIgnoreSpellingToken("v2"))
        #expect(WritingRules.shouldIgnoreSpellingToken("Webex"))
        #expect(!WritingRules.shouldIgnoreSpellingToken("scheduel"))
        #expect(!WritingRules.shouldIgnoreSpellingToken("recieved"))

        let codeText = "Check `we was` and https://example.com/a/b and @sarah_chen before OPS-421."
        let issues = WritingRules.checkLocalRules(in: codeText)
        #expect(issues.isEmpty)

        // Caret inside "was" suppresses that issue while typing
        let typing = "we was"
        let suppressed = WritingRules.checkLocalRules(in: typing, caretLocation: 5)
        #expect(suppressed.isEmpty)
        let ready = WritingRules.checkLocalRules(in: typing, caretLocation: 0)
        #expect(ready.count == 1)
    }

    @Test func mergePrefersPrimaryAndSortsAscending() {
        let p = WritingIssue(category: .grammar, range: NSRange(location: 10, length: 3), original: "was", suggestions: ["were"], title: "Grammar", detail: "", isSafeAutoFix: true)
        let sOverlap = WritingIssue(category: .grammar, range: NSRange(location: 8, length: 6), original: "e was ", suggestions: ["were"], title: "NSSpell", detail: "", isSafeAutoFix: false)
        let sEarly = WritingIssue(category: .spelling, range: NSRange(location: 0, length: 5), original: "helo", suggestions: ["hello"], title: "Spelling", detail: "", isSafeAutoFix: true)
        let merged = WritingRules.merge(primary: [p], secondary: [sOverlap, sEarly])
        #expect(merged.map(\.original) == ["helo", "was"])
    }
}
