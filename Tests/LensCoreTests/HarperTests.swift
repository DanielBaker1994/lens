import Foundation
import Testing
@testable import LensCore

/// Embedded Harper (rust/lens-harper): accuracy with WritingRules, UTF-16 ranges, skips, merge priority, speed, config.
@Suite("Harper")
struct HarperTests {
    static let email = """
        The new policy will effect everyone on the team, and its important that we start now. \
        I'll be there in a hour to walk through the deployement plan we recieved yesterday.

        You should of seen the dashboard. We have alot of work left, so we need to try too finish by Friday.
        """

    /// What WritingChecker does minus macOS: Lens rules first, Harper second.
    static func check(_ text: String) -> [WritingIssue] {
        let skips = WritingRules.ignoredRanges(in: text)
        return WritingRules.merge(
            primary: WritingRules.checkLocalRules(in: text, ignoredRanges: skips),
            secondary: HarperEngine.lint(text, ignoredRanges: skips)
        )
    }

    @Test func confusableEmailComesOutClean() {
        HarperEngine.warm()
        let issues = Self.check(Self.email)
        let pairs = Set(issues.map { "\($0.original)→\($0.primarySuggestion ?? "")" })
        let found = pairs.sorted().joined(separator: ", ")
        for want in ["effect→affect", "its→it's", "a→an", "deployement→deployment", "recieved→received",
                     "of→have", "alot→a lot", "too→to"] {
            let hit = pairs.contains(want)
            #expect(hit, "missing \(want) in \(found)")
        }
        #expect(issues.allSatisfy { $0.isSafeAutoFix })
        let fixed = WritingRules.applyFixes(issues, to: Self.email)
        #expect(fixed == """
            The new policy will affect everyone on the team, and it's important that we start now. \
            I'll be there in an hour to walk through the deployment plan we received yesterday.

            You should have seen the dashboard. We have a lot of work left, so we need to try to finish by Friday.
            """)
        // the fixed text is clean for both tiers
        #expect(Self.check(fixed).filter { $0.category != .clarity }.isEmpty, "\(Self.check(fixed).map(\.original))")
    }

    @Test func utf16RangesSurviveMultiScalarEmoji() {
        let text = "Launch day 🚀👍🏽 for the 👨‍👩‍👧 team: we recieved teh build, and it work great 🎉 on a hour notice."
        let ns = text as NSString
        let issues = HarperEngine.lint(text)
        #expect(issues.contains { $0.original == "recieved" })
        #expect(issues.contains { $0.original == "teh" })
        for i in issues {
            #expect(NSMaxRange(i.range) <= ns.length)
            #expect(ns.substring(with: i.range) == i.original)
        }
        let fixed = WritingRules.applyFixes(issues.filter { $0.category == .spelling }, to: text)
        #expect(fixed.contains("🚀👍🏽 for the 👨‍👩‍👧 team: we received the build"))
    }

    @Test func skipsCodeURLsCaretAndPersonalWords() {
        let text = """
            Run `recieve_data --teh` first, see https://example.com/recieved/teh and mail ops@recieved.io.
            ```
            teh recieved alot
            ```
            The Zorblat dashbord is ready.
            """
        let issues = HarperEngine.lint(text)
        let ns = text as NSString
        let fenceEnd = ns.range(of: "```", options: .backwards)
        #expect(issues.allSatisfy { $0.range.location > NSMaxRange(fenceEnd) }, "\(issues.map(\.original))")
        #expect(issues.contains { $0.original == "dashbord" })

        // a personal-dictionary word is flagged without the filter and skipped with it
        #expect(issues.contains { $0.original == "Zorblat" })
        let withDict = HarperEngine.lint(text, ignoreSpelling: { $0 == "Zorblat" })
        #expect(!withDict.contains { $0.original == "Zorblat" })

        // the word being typed at the caret is left alone
        let caret = ns.range(of: "dashbord").location + 4
        #expect(!HarperEngine.lint(text, caretLocation: caret).contains { $0.original == "dashbord" })
    }

    @Test func harperWinsOverMacOSOnOverlapButNotElsewhere() {
        let text = "We recieved the report weather or not it was late."
        let harper = HarperEngine.lint(text)
        let recieved = (text as NSString).range(of: "recieved")
        #expect(harper.contains { $0.range == recieved && $0.primarySuggestion == "received" })
        // macOS stand-ins: an overlapping (worse) guess and a non-overlapping catch Harper does not make
        let system = [
            WritingIssue(category: .spelling, range: recieved, original: "recieved", suggestions: ["relieved"],
                         title: "Spelling", detail: "", isSafeAutoFix: true),
            WritingIssue(category: .grammar, range: (text as NSString).range(of: "weather"), original: "weather",
                         suggestions: ["whether"], title: "Grammar", detail: "", isSafeAutoFix: true),
        ]
        let merged = WritingRules.merge(primary: WritingRules.merge(primary: [], secondary: harper), secondary: system)
        #expect(merged.first { $0.range == recieved }?.primarySuggestion == "received")
        #expect(merged.contains { $0.original == "weather" && $0.primarySuggestion == "whether" })
        #expect(merged.count == Set(merged.map(\.range.location)).count)
    }

    @Test func clarityLintsAreBlueAndNeverAutoApplied() {
        #expect(HarperEngine.category(forKind: "Spelling") == .spelling)
        for k in ["Typo", "Eggcorn", "BoundaryError", "Capitalization", "Grammar", "Agreement", "Punctuation",
                  "Miscellaneous", "WordChoice", "Usage", "Formatting", "Repetition"] {
            #expect(HarperEngine.category(forKind: k) == .grammar, "\(k)")
        }
        for k in ["Style", "Readability", "Redundancy", "Wordiness", "Enhancement", "Regionalism"] {
            #expect(HarperEngine.category(forKind: k) == .clarity, "\(k)")
        }
        let issues = HarperEngine.lint("In my personal opinion, the end result is a free gift for each and every user.")
        #expect(issues.filter { $0.category == .clarity }.allSatisfy { !$0.isSafeAutoFix })
        #expect(issues.allSatisfy { !$0.isSafeAutoFix || !$0.suggestions.isEmpty })
    }

    @Test func warmLintIsFast() {
        HarperEngine.warm()
        _ = HarperEngine.lint(Self.email)
        let clock = ContinuousClock()
        let elapsed = clock.measure { for _ in 0..<5 { _ = HarperEngine.lint(Self.email) } } / 5
        #expect(elapsed < .milliseconds(50), "warm lint took \(elapsed)")
    }

    @Test func emptyAndTinyInputsReturnNothing() {
        #expect(HarperEngine.lint("").isEmpty)
        #expect(HarperEngine.lint("ok").isEmpty)
        #expect(HarperEngine.lint("nul\0byte teh").isEmpty)
    }

    @Test func configDefaultsOnAndParsesOff() {
        #expect(HarperEngine.isEnabled(settings: ActionConfig.load(user: nil).settings))
        #expect(HarperEngine.isEnabled(settings: ActionConfig.load(user: "hotkey = \"cmd+k\"").settings))
        #expect(!HarperEngine.isEnabled(settings: ActionConfig.load(user: "harper = false").settings))
        #expect(HarperEngine.isEnabled(settings: ActionConfig.load(user: "harper = true").settings))
    }

    @Test func coreVersionMatchesCargoPin() throws {
        let cargo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("rust/lens-harper/Cargo.toml")
        let text = try String(contentsOf: cargo, encoding: .utf8)
        #expect(text.contains("version = \"=\(HarperEngine.coreVersion)\""))
    }

    @Test func doctorLineShowsHarperTiming() {
        let h = HarperEngine.benchmark(enabled: true)
        #expect(h.lintMs ?? 999 < 50)
        #expect((h.issues ?? 0) > 0)
        let r = DoctorReport(accessibility: true, ai: .init(usable: false, status: "off"), mdgenPath: nil, herdrPath: nil,
                             settings: .init(exists: false, actionCount: 0), dictionaryWords: 0,
                             ssh: .init(iniExists: false, iniHosts: 0, iniFolders: 0, sshConfigHosts: 0),
                             hotkey: "⌘K", harper: h)
        #expect(DoctorReport.formatText(r).contains("ok Harper"))
        #expect(DoctorReport.formatText(r).contains("lint "))
    }
}

@Suite("WritingRules silent-h and confusables")
struct WritingRulesConfusableTests {
    func fixes(_ text: String) -> [String] {
        WritingRules.checkLocalRules(in: text).map { "\($0.original)→\($0.primarySuggestion ?? "")" }
    }

    @Test func silentHTakesAn() {
        #expect(fixes("See you in a hour.").contains("a→an"))
        #expect(fixes("She is a honest person.").contains("a→an"))
        #expect(fixes("It was a honor to help.").contains("a→an"))
        #expect(fixes("He is a heir to it.").contains("a→an"))
        #expect(fixes("A hourly report.").contains("A→An"))
        // no false positives on sounded h, or when "an" is already used
        #expect(fixes("A house, a hotel, a herb garden, a human, a huge hole, an hour, an heir.").isEmpty)
    }

    @Test func theirAreBecomesThere() {
        #expect(fixes("Their are two tickets open.").contains("Their→There"))
        #expect(fixes("Thanks. Their is a problem.").contains("Their→There"))
        #expect(fixes("I checked, and their was nothing.").contains("their→there"))
        #expect(fixes("Their area is large and their isolation is total. Their are-you-sure prompt works.").isEmpty)
        #expect(fixes("Ask them what their issues are. Their team is great.").isEmpty)
    }

    @Test func ifCommaThanBecomesThen() {
        #expect(fixes("If the build passes, than we can ship it.").contains("than→then"))
        #expect(fixes("When it lands, than I will review.").contains("than→then"))
        #expect(fixes("It is better than we thought, and faster than I can type. If anything, more than we can use.").isEmpty)
    }

    @Test func itsBecomesItsContraction() {
        #expect(fixes("I think its important that we ship.").contains("its→it's"))
        #expect(fixes("Its been a week.").contains("Its→It's"))
        #expect(fixes("Honestly its a mess.").contains("its→it's"))
        #expect(fixes("The app and its settings. Each team has its own plan. It shows its important-items list.").isEmpty)
    }
}

/// Harper is the #1 grammar action in every entry point that lists Email / Webex rows (palette, menu bar, orb menu):
/// they all run these default actions, so the order here is the order everywhere.
@Suite("Harper first everywhere")
struct HarperFirstTests {
    let actions = ActionConfig.load(user: nil).actions

    func ctx(_ f: (inout AppContext) -> Void) -> AppContext {
        var c = AppContext()
        f(&c)
        c.refreshEntities()
        return c
    }

    func ids(_ c: AppContext) -> [String] { ActionMatcher.items(actions, for: c).map(\.action.id) }

    @Test func harperActionsAreOfflineInstantAndClean() {
        for id in ["fix-grammar-harper-email", "webex-fix-grammar-harper"] {
            let a = actions.first { $0.id == id }
            #expect(a != nil, "missing \(id)")
            #expect(a?.title == "Fix grammar & spelling · Harper")
            #expect(a?.run == "lens:harper-grammar")
            #expect(a?.output == .replace)
            #expect(a?.input == .selectionOrField)
            #expect(a?.keepLines == true)
            #expect(a?.instantUnlessReply == true, "\(id): pastes at once on a new message, diff preview on a reply")
            #expect(a?.preview == true)
            #expect(a?.askOptional == false, "\(id): no ask step, one Enter runs it")
            #expect(a?.ask == nil)
            #expect(a?.keywords.contains("harper") == true)
            #expect(a?.htmlRun == nil, "\(id): no mdgen dependency")
        }
        #expect(actions.first { $0.id == "fix-grammar-harper-email" }?.mineOnly == true)
        #expect(actions.first { $0.id == "fix-grammar-harper-email" }?.role == "AXTextArea")
    }

    @Test func harperDeclaredBeforeEveryOtherGrammarRow() {
        let order = actions.map(\.id)
        let i = { (id: String) in order.firstIndex(of: id) ?? -1 }
        #expect(i("fix-grammar-harper-email") >= 0 && i("fix-grammar-harper-email") < i("fix-grammar-email"))
        #expect(i("webex-fix-grammar-harper") >= 0 && i("webex-fix-grammar-harper") < i("webex-fix-grammar"))
        // nothing else runs Harper, and every grammar row family has its Harper twin first
        #expect(actions.filter { $0.run == "lens:harper-grammar" }.map(\.id) == ["fix-grammar-harper-email", "webex-fix-grammar-harper"])
    }

    @Test func harperIsFirstInEveryEmailPalette() {
        let urls = ["https://outlook.live.com/mail/0/", "https://outlook.office.com/mail/0/", "https://outlook.office365.com/mail/0/",
                    "https://outlook.office365.us/mail/0/", "https://outlook.cloud.microsoft/mail/0/", "https://mail.google.com/mail/u/0/"]
        var contexts: [(String, AppContext)] = []
        for url in urls {
            for reply in [false, true] {
                contexts.append(("\(url) reply=\(reply)", ctx {
                    $0.bundleID = "com.google.Chrome"; $0.url = url; $0.focusedEditable = true; $0.focusedRole = "AXTextArea"
                    $0.selectionReliable = true; $0.hasQuotedThread = reply
                }))
            }
        }
        for reply in [false, true] {
            contexts.append(("Outlook desktop reply=\(reply)", ctx {
                $0.bundleID = "com.microsoft.Outlook"; $0.focusedEditable = true; $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true; $0.hasQuotedThread = reply
            }))
        }
        for (name, c) in contexts {
            let list = ids(c)
            #expect(list.first == "fix-grammar-harper-email", "\(name): \(list)")
            #expect(Array(list.prefix(3)) == ["fix-grammar-harper-email", "fix-grammar-email", "rewrite-email"], "\(name): \(list)")
            #expect(list.last == "strip-formatting", "\(name): \(list)")
            #expect(list.contains("draft-reply") == c.hasQuotedThread, "\(name): \(list)")
        }
    }

    @Test func markdownPasteStillOutranksHarperThenHarperLeads() {
        let c = ctx {
            $0.bundleID = "com.google.Chrome"; $0.url = "https://outlook.office.com/mail/0/"; $0.focusedEditable = true
            $0.focusedRole = "AXTextArea"; $0.selectionReliable = true; $0.clipboardHasMarkdown = true
        }
        let list = ids(c)
        #expect(Array(list.prefix(3)) == ["paste-md-outlook", "fix-grammar-harper-email", "fix-grammar-email"], "\(list)")
    }

    @Test func harperIsFirstInWebex() {
        #expect(ids(ctx { $0.bundleID = "Cisco-Systems.Spark" }) == ["webex-fix-grammar-harper", "webex-fix-grammar", "webex-rewrite", "webex-attach"])
    }
}
