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

// MARK: - Clause-aware agreement + broken Markdown

private func fixes(_ text: String, caret: Int? = nil) -> [String] {
    WritingRules.checkLocalRules(in: text, caretLocation: caret).map { "\($0.original)→\($0.primarySuggestion ?? "")" }
}

private func fixed(_ text: String) -> String {
    let issues = WritingRules.checkLocalRules(in: text)
    return WritingRules.applyFixes(issues.filter(\.isSafeAutoFix), to: text)
}

@Suite("WritingRules · Outlook paragraph")
struct WritingRulesOutlookParagraphTests {
    static let paragraph = "Yesterday, me and my brother was going to the shopping centre because we wanted to buy some new clothes. The bus was delayed and it make us arrive much later than expected. When we finally gets there, most of the shops was already closing. The food were delicious, although the prices was higher than what we expected. My brother don't think it was worth it, but everything taste amazing and the staff were very friendly."

    @Test func catchesEveryPreviouslyMissedError() {
        let got = fixes(Self.paragraph)
        #expect(got == [
            "me and my brother→my brother and I",
            "was→were",
            "make→makes",
            "was→were",
            "were→was",
            "was→were",
            "don't→doesn't",
            "taste→tastes",
        ])
        let issues = WritingRules.checkLocalRules(in: Self.paragraph)
        #expect(issues.allSatisfy { $0.category == .grammar && $0.isSafeAutoFix })
    }

    @Test func appliesToCleanParagraph() {
        #expect(fixed(Self.paragraph) == "Yesterday, my brother and I were going to the shopping centre because we wanted to buy some new clothes. The bus was delayed and it makes us arrive much later than expected. When we finally gets there, most of the shops were already closing. The food was delicious, although the prices were higher than what we expected. My brother doesn't think it was worth it, but everything tastes amazing and the staff were very friendly.")
    }

    @Test func rangesPointAtTheExactUTF16Span() {
        let ns = Self.paragraph as NSString
        for issue in WritingRules.checkLocalRules(in: Self.paragraph) {
            #expect(ns.substring(with: issue.range) == issue.original)
        }
    }

    @Test func staysUnderTenMilliseconds() {
        let text = Array(repeating: Self.paragraph, count: 6).joined(separator: "\n\n")   // ~2.5 KB
        _ = WritingRules.checkLocalRules(in: text)   // warm the regex cache
        let clock = ContinuousClock()
        let runs = 5
        let elapsed = clock.measure { for _ in 0..<runs { _ = WritingRules.checkLocalRules(in: text) } }
        #expect(elapsed / runs < .milliseconds(10))
    }
}

@Suite("WritingRules · agreement positives")
struct WritingRulesAgreementPositiveTests {
    @Test(arguments: [
        ("He don't reply on Fridays.", "He doesn't reply on Fridays."),
        ("I think she don't know yet.", "I think she doesn't know yet."),
        ("It don't matter.", "It doesn't matter."),
        ("This don't work on Safari.", "This doesn't work on Safari."),
        ("That don't make sense.", "That doesn't make sense."),
        ("My manager don't approve it.", "My manager doesn't approve it."),
        ("The team don't have access.", "The team doesn't have access."),
        ("I asked twice but the vendor don't answer.", "I asked twice but the vendor doesn't answer."),
        ("It works, but nobody don't care.", "It works, but nobody doesn't care."),
        ("We tried, but everyone don't agree.", "We tried, but everyone doesn't agree."),
        ("He don’t reply.", "He doesn’t reply."),
    ])
    func dontToDoesnt(_ input: String, _ expected: String) {
        #expect(fixed(input) == expected)
    }

    @Test(arguments: [
        ("It make sense.", "It makes sense."),
        ("It seem fine to me.", "It seems fine to me."),
        ("I restarted it and it work now.", "I restarted it and it works now."),
        ("When it happen again, ping me.", "When it happens again, ping me."),
        ("If it need a restart, tell me.", "If it needs a restart, tell me."),
        ("Honestly it look great.", "Honestly it looks great."),
        ("Because it take ages, we cache it.", "Because it takes ages, we cache it."),
        ("So it mean we slip a week.", "So it means we slip a week."),
        ("It sound good.", "It sounds good."),
        ("It feel slow today.", "It feels slow today."),
        ("She work remotely on Mondays.", "She works remotely on Mondays."),
        ("The build failed, he take a look later.", "The build failed, he takes a look later."),
    ])
    func bareVerbAfterItHeShe(_ input: String, _ expected: String) {
        #expect(fixed(input) == expected)
    }

    @Test(arguments: [
        ("Everything are ready.", "Everything is ready."),
        ("Nothing have changed.", "Nothing has changed."),
        ("Everything look good on staging.", "Everything looks good on staging."),
        ("Nothing seem broken.", "Nothing seems broken."),
        ("Everything work now.", "Everything works now."),
        ("Everyone are invited.", "Everyone is invited."),
        ("Nobody were there.", "Nobody was there."),
        ("Somebody have been here.", "Somebody has been here."),
        ("Everybody seem happy.", "Everybody seems happy."),
        ("Anyone are welcome to join.", "Anyone is welcome to join."),
    ])
    func indefinitePronouns(_ input: String, _ expected: String) {
        #expect(fixed(input) == expected)
    }

    @Test(arguments: [
        ("Most of the shops was closed.", "Most of the shops were closed."),
        ("Some of the tests is flaky.", "Some of the tests are flaky."),
        ("All of our APIs was down.", "All of our APIs were down."),
        ("By noon, a few of the servers was up.", "By noon, a few of the servers were up."),
        ("The prices was higher.", "The prices were higher."),
        ("The details is in the doc.", "The details are in the doc."),
        ("I think the results is good.", "I think the results are good."),
        ("Sadly the files was deleted.", "Sadly the files were deleted."),
        ("Our emails was blocked.", "Our emails were blocked."),
        ("The dates and the numbers is final.", "The dates and the numbers are final."),
    ])
    func pluralSubjectWithSingularVerb(_ input: String, _ expected: String) {
        #expect(fixed(input) == expected)
    }

    @Test(arguments: [
        ("The food were delicious.", "The food was delicious."),
        ("The meeting were moved to 3pm.", "The meeting was moved to 3pm."),
        ("Sadly the weather were awful.", "Sadly the weather was awful."),
        ("I checked and the deploy were green.", "I checked and the deploy was green."),
        ("Our budget were cut.", "Our budget was cut."),
    ])
    func singularSubjectWithWere(_ input: String, _ expected: String) {
        #expect(fixed(input) == expected)
    }

    @Test(arguments: [
        ("Me and my brother was late.", "My brother and I were late."),
        ("Yesterday, me and Sam went home.", "Yesterday, Sam and I went home."),
        ("Yesterday me and the team were there.", "Yesterday the team and I were there."),
        ("Me and my manager is aligned.", "My manager and I are aligned."),
    ])
    func meAndNounPhrase(_ input: String, _ expected: String) {
        #expect(fixed(input) == expected)
    }

    @Test func pronounOrderAndVerbAreSeparateNonOverlappingIssues() {
        let issues = WritingRules.checkLocalRules(in: "Me and my brother was late.")
        #expect(issues.count == 2)
        #expect(issues[0].title == "Pronoun order" && issues[0].range == NSRange(location: 0, length: 17))
        #expect(issues[1].original == "was" && issues[1].range == NSRange(location: 18, length: 3))
        #expect(NSIntersectionRange(issues[0].range, issues[1].range).length == 0)
    }

    @Test func preservesCapitalisationOfTheReplacedWord() {
        #expect(fixed("Most of the files WAS gone.") == "Most of the files WERE gone.")
        #expect(fixed("HE DON'T KNOW.") == "HE DON'T KNOW.")   // shouting subject: case-sensitive pronoun, left alone
    }

    @Test func caretInsideTheVerbSuppressesTheIssue() {
        let text = "It make sense"
        #expect(fixes(text, caret: 5).isEmpty)
        #expect(fixes(text, caret: 13) == ["make→makes"])
    }
}

@Suite("WritingRules · zero false positives")
struct WritingRulesNegativeTests {
    @Test(arguments: [
        // auxiliaries, modals and causatives before it/he/she
        "Let it make the call.",
        "Did it work?",
        "Does it seem right to you?",
        "Can it take more load?",
        "Will it look okay on mobile?",
        "Would it mean a delay?",
        "Should it happen again, ping me.",
        "That made it look broken.",
        "Help it work faster by caching the token.",
        "Make sure it looks right before you merge.",
        "Is it work related?",
        "Why does she take the early shift?",
        "I recommend he take the lead on this.",
        "It is essential that it work offline.",
        "It need not be perfect.",
        "Finance and IT work closely on this.",
        // relative clauses, prepositional objects, compound subjects
        "One of the files is missing.",
        "Each of the issues is tracked in OPS-421.",
        "The status of the builds is green.",
        "The person who owns the files is on leave.",
        "Whoever reviews the emails is responsible.",
        "The files that don't match are skipped.",
        "People like my brother don't care.",
        "My brothers don't care.",
        "My brother and my sister don't agree.",
        "He and she don't talk much.",
        "My tired brother and my sister don't sleep.",
        "Whoever saw the files is in trouble.",
        "He called me and my brother was there.",
        "This is for me and my brother.",
        // subjunctive / hypothetical
        "If the server were down, we'd know.",
        "I wish the build were faster.",
        "If the deploy were to fail, we roll back.",
        "If anyone were to ask, say no.",
        "Act as if nothing were wrong.",
        // imperatives, vocatives, elliptical questions
        "If you need it don't hesitate to ask.",
        "Everyone don't forget the standup at 10.",
        "Anyone have the link?",
        "Does anyone have a minute?",
        "Hi everyone have a great weekend.",
        "Everyone have a great weekend!",
        "Someone look into this please.",
        "Make everything look consistent.",
        "Let everything settle overnight.",
        // singular nouns ending in -s, proper names and "the issues is that"
        "Most of the news was good.",
        "Most of the progress was on the API.",
        "Some of the analysis is done.",
        "Most of the status is green.",
        "Most of the Teams was migrated.",
        "The issues is that we lack time.",
        "The staff were friendly and the team are great.",
        // already correct
        "It makes sense. It doesn't matter. Everything is ready. The prices were higher.",
        "Most of the shops were closed and the food was great.",
    ])
    func cleanWorkplaceSentences(_ text: String) {
        #expect(fixes(text).isEmpty, "unexpected: \(fixes(text))")
    }

    @Test(arguments: [
        """
        Hi Sarah,

        Thanks for the update. I reviewed the Q3 plan and it looks good. The vendor contract is with legal, and the \
        invoices were approved yesterday. Could you send the final numbers by Friday? Let me know if anything needs \
        changing.

        Best,
        Daniel
        """,
        "Deploy is green on staging. Can someone review PR #482? The flaky test in OPS-421 is quarantined.",
        "FYI the build broke at 09:14 UTC, rolled back to v2.3.1, root cause is in /var/log/app/error.log.",
        "See https://example.com/it-make/the-prices-was?me=and and ping @sam_lee before OPS-123 ships.",
        "Run `it make` in the repo; `the prices was` is a test string.",
        "Logs:\n```\nthe prices was\nit make\nme and my brother was\n```\nAll good now.",
        "Paths like ~/src/lens/it/make and C:\\Users\\it\\make are fine.",
        "Email dan.baker@example.com or call +1 555 123 4567.",
    ])
    func cleanEmailsSlackAndTechnicalText(_ text: String) {
        #expect(fixes(text).isEmpty, "unexpected: \(fixes(text))")
    }

    @Test(arguments: [
        "**bold**, *italic*, `code`, [link](https://example.com) and ![img](https://example.com/a.png).",
        "**Note:** done.",
        "***both***",
        "Glob `src/**/*.swift` and src/**/*.swift match.",
        "Compute 2**10 and call f(**kwargs).",
        "Run `echo 'hi'` then `x = 'a'` and `f('a')`.",
        "Quote `foo' bar` stays code.",
        "See [Foo](https://en.wikipedia.org/wiki/Foo_(bar)) for details.",
        "Link [a](https://x.com \"title\") works.",
        "Use `don't` and `it's` as examples.",
        "```\nrun `make' now and **bold* here and [x](https://x.com\n```",
    ])
    func validMarkdownIsLeftAlone(_ text: String) {
        #expect(fixes(text).isEmpty, "unexpected: \(fixes(text))")
    }
}

@Suite("WritingRules · broken Markdown")
struct WritingRulesMarkdownTests {
    @Test(arguments: [
        ("Run `make install' before the demo.", "Run `make install` before the demo."),
        ("Use `git status' and `git log' to check.", "Use `git status` and `git log` to check."),
        ("Try `cmd'.", "Try `cmd`."),
        ("Then `ls' and `pwd` work.", "Then `ls` and `pwd` work."),
        ("**Important* please review.", "**Important** please review."),
        ("See **docs** and **Note*.", "See **docs** and **Note**."),
        ("See [the doc](https://example.com/doc", "See [the doc](https://example.com/doc)"),
        ("See [the doc](https://example.com/doc.", "See [the doc](https://example.com/doc)."),
        ("Read [spec](https://example.com/a?b=1 then reply.", "Read [spec](https://example.com/a?b=1) then reply."),
    ])
    func fixesBrokenMarkdown(_ input: String, _ expected: String) {
        #expect(fixed(input) == expected)
        let issues = WritingRules.checkLocalRules(in: input)
        #expect(issues.allSatisfy { $0.category == .grammar && $0.isSafeAutoFix && $0.title == "Markdown" })
    }

    @Test func ignoresBrokenMarkdownInsideFencedCodeOnly() {
        let text = "Run `make' now.\n```\nrun `make' here\n```\nAnd `ls' too."
        #expect(fixed(text) == "Run `make` now.\n```\nrun `make' here\n```\nAnd `ls` too.")
    }

    @Test func unclosedFenceProtectsTheRestOfTheText() {
        let text = "Try this:\n```\n**bold* and `cmd'"
        #expect(fixes(text).isEmpty)
    }

    @Test func caretAtEndOfAHalfTypedLinkSuppressesIt() {
        let text = "See [doc](https://example.com"
        #expect(fixes(text, caret: (text as NSString).length).isEmpty)
        #expect(fixes(text, caret: 0) == ["[doc](https://example.com→[doc](https://example.com)"])
    }

    @Test func fencedRangesPairAndCoverUnclosedTail() {
        let ns = "a ```x``` b ```y" as NSString
        #expect(WritingRules.fencedRanges(in: ns) == [NSRange(location: 2, length: 7), NSRange(location: 12, length: 4)])
    }
}
