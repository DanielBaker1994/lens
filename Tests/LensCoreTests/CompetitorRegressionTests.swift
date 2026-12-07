import CoreGraphics
import Foundation
import Testing
@testable import LensCore

/// Regression armor built from bugs other writing / palette tools shipped and then fixed (Harper, LanguageTool,
/// Grammarly, Raycast). Each group names the source; a test here must keep passing forever.
@Suite("Competitor regressions")
struct CompetitorRegressionTests {
    private func issues(_ text: String) -> [WritingIssue] { WritingRules.checkLocalRules(in: text) }
    private func originals(_ text: String) -> [String] { issues(text).map(\.original) }

    // MARK: Harper #1538: "opt-in in settings" flagged as the repeated word "in in"

    @Test func hyphenatedCompoundIsNotARepeatedWord() {
        #expect(issues("Turn on the opt-in in settings.").isEmpty)
        #expect(issues("Do the check-in in the lobby and the log-in in Safari.").isEmpty)
        #expect(issues("We had a sit-down down the hall.").isEmpty)
        // a real repeat after a hyphenated word is still caught
        #expect(originals("The opt-in is is broken.") == ["is is"])
    }

    // MARK: Harper #3863: a non-breaking space (U+00A0) hides multi-token lints (Outlook Web types &nbsp;)

    @Test func nonBreakingSpaceStillFindsRepeatsAndDoubleSpaces() {
        let text = "Thanks for the\u{00A0}the update."
        let found = issues(text)
        #expect(found.map(\.original) == ["the\u{00A0}the"])
        #expect(WritingRules.applyFixes(found, to: text) == "Thanks for the update.")
        // contenteditable stores a typed double space as " \u{00A0}"
        let spaced = "Send it \u{00A0}today."
        #expect(WritingRules.applyFixes(issues(spaced), to: spaced) == "Send it today.")
        // a single NBSP between words (French spacing, "10\u{00A0}GB") is fine
        #expect(issues("We need 10\u{00A0}GB free.").isEmpty)
    }

    // MARK: Harper #2550 ("an LED"), #3648 ("a SNES" and "an SNES"), #3921 (a/an + all-caps word)

    @Test func articleBeforeInitialismsIsNotFlagged() {
        #expect(issues("Swap in an LED and an MBA grad wrote an FBI memo.").isEmpty)
        #expect(issues("I bought an SNES, then a SNES cartridge.").isEmpty)
        #expect(issues("Open an HTML file over an SSH link with an NDA.").isEmpty)
    }

    // MARK: LanguageTool EN_A_VS_AN / Harper an_a.rs: initialisms read as "you-…" take "a"

    @Test func uInitialismTakesA() {
        #expect(issues("Save it as a UTF-8 file with a UTC timestamp.").isEmpty)
        #expect(issues("Paste a URI or a UUID here.").isEmpty)
        // vowel-sound initialisms still need "an"
        #expect(originals("Call a API and a ISO check.") == ["a", "a"])
    }

    // MARK: LanguageTool EN_A_VS_AN: "you"-sounding u-words (Unicode, usable, usage, ubiquitous)

    @Test func youSoundingUWordsTakeA() {
        #expect(issues("It is a Unicode string with a usable API.").isEmpty)
        #expect(issues("That is a ubiquitous pattern and a usage note.").isEmpty)
        // genuine vowel sounds are still flagged
        #expect(originals("We hit a unexpected error in a umbrella build.") == ["a", "a"])
    }

    // MARK: Harper #609 / #2098: underlines and replacements off by one after an emoji

    @Test func emojiDoNotShiftRangesOrBatchFixes() {
        let text = "🚀👍🏽 Thanks for the the update, we was 👨‍👩‍👧 ready."
        let found = issues(text)
        let ns = text as NSString
        for issue in found { #expect(ns.substring(with: issue.range) == issue.original) }
        #expect(found.map(\.original) == ["the the", "was"])
        #expect(WritingRules.applyFixes(found, to: text) == "🚀👍🏽 Thanks for the update, we were 👨‍👩‍👧 ready.")
    }

    // MARK: Harper #806: zero-width spaces (pasted from web pages) break token offsets

    @Test func zeroWidthSpaceKeepsOffsetsExact() {
        let text = "\u{200B}Thanks\u{200B} for the the update."
        let found = issues(text)
        #expect(found.map(\.original) == ["the the"])
        #expect(WritingRules.applyFixes(found, to: text) == "\u{200B}Thanks\u{200B} for the update.")
    }

    // MARK: Harper #2516: curly apostrophes (`guy’s`) mangled or "corrected" to straight ones

    @Test func curlyApostrophesArePreservedByFixes() {
        let text = "i’m sure he don’t know."
        let fixed = WritingRules.applyFixes(issues(text).filter(\.isSafeAutoFix), to: text)
        #expect(fixed == "I’m sure he doesn’t know.")
        #expect(issues("The guy’s laptop isn’t here and it’s fine.").isEmpty)
    }

    // MARK: Harper #611 (abbreviations) and #3045 / #3086 (Roman numeral "I"): "i.e." and "(i)" are not the pronoun

    @Test func abbreviationsAndRomanNumeralsAreNotThePronoun() {
        #expect(issues("Use the short form, i.e. the alias.").isEmpty)
        #expect(issues("Steps: (i) back up, (ii) restore.").isEmpty)
        #expect(originals("Yes i will, i.e. tomorrow.") == ["i"])
    }

    // MARK: Harper PronounVerbAgreement false positives: an object "you" is not a subject

    @Test func objectYouIsNotASubject() {
        #expect(issues("What I told you was true.").isEmpty)
        #expect(issues("The package we sent you has arrived.").isEmpty)
        #expect(originals("I think you was right.") == ["was"])
        #expect(originals("Honestly, you has to see it.") == ["has"])
        #expect(originals("You was there.") == ["was"])
    }

    // MARK: Harper #142 / #3310: Markdown link targets and fragments are not prose

    @Test func markdownLinkTargetsAreNotChecked() {
        #expect(issues("See [the docs](https://example.com/the-the#an-apple) first.").isEmpty)
        #expect(issues("Read [notes](https://example.com/a/b) today.").isEmpty)
    }

    // MARK: Harper #1246: repeated tokens in ASCII art / code are not repeated words

    @Test func fencedAndInlineCodeAreNotChecked() {
        #expect(issues("Run this:\n```\nif if then then\n```\nDone.").isEmpty)
        #expect(issues("Type `go go` and wait.").isEmpty)
    }

    // MARK: Harper #4285: applying a fix left a residual apostrophe (`isn't'`): batch applies must not corrupt

    @Test func overlappingAndAdjacentFixesNeverCorrupt() {
        let text = "abcdef"
        let a = WritingIssue(category: .grammar, range: NSRange(location: 0, length: 3), original: "abc",
                             suggestions: ["X"], title: "", detail: "", isSafeAutoFix: true)
        let b = WritingIssue(category: .grammar, range: NSRange(location: 3, length: 3), original: "def",
                             suggestions: ["Y"], title: "", detail: "", isSafeAutoFix: true)
        let overlap = WritingIssue(category: .grammar, range: NSRange(location: 2, length: 2), original: "cd",
                                   suggestions: ["Z"], title: "", detail: "", isSafeAutoFix: true)
        #expect(WritingRules.applyFixes([a, b], to: text) == "XY")
        #expect(WritingRules.applyFixes([overlap, a], to: text) == "abZef")   // later-starting wins, never both
        let past = WritingIssue(category: .grammar, range: NSRange(location: 5, length: 9), original: "f",
                                suggestions: ["Q"], title: "", detail: "", isSafeAutoFix: true)
        #expect(WritingRules.applyFixes([past], to: text) == text)            // stale range: untouched
    }

    // MARK: LTeX / LanguageTool: CRLF line endings shifted offsets; Grammarly rewrites lost trailing newlines

    @Test func diffHunksKeepCRLFAndTrailingNewlinesByteForByte() {
        let original = "Hi team,\r\n\r\nthe build is green.\r\nThanks\r\n"
        let revised = "Hi team,\r\n\r\nThe build is green.\r\nThanks!\r\n"
        var hunks = DiffHunks.build(original: original, revised: revised)
        #expect(DiffHunks.assemble(hunks) == revised)
        for i in hunks.indices { hunks[i].accepted = false }
        #expect(DiffHunks.assemble(hunks) == original)
        // only the first change kept
        var mixed = DiffHunks.build(original: original, revised: revised)
        let changed = mixed.indices.filter { mixed[$0].isChanged }
        #expect(changed.count == 2)
        mixed[changed[1]].accepted = false
        #expect(DiffHunks.assemble(mixed) == "Hi team,\r\n\r\nThe build is green.\r\nThanks\r\n")
    }

    @Test func diffHunksHandleEmojiAndEmptySides() {
        let original = "Ship it 🚀\nThanks 👍🏽"
        let revised = "Ship it today 🚀\nThanks 👍🏽"
        let hunks = DiffHunks.build(original: original, revised: revised)
        #expect(DiffHunks.assemble(hunks) == revised)
        #expect(DiffHunks.assemble(hunks.map { var h = $0; h.accepted = false; return h }) == original)
        #expect(DiffHunks.assemble(DiffHunks.build(original: "", revised: "New")) == "New")
        #expect(DiffHunks.assemble(DiffHunks.build(original: "Old\n", revised: "")) == "")
    }

    // MARK: Hunspell / LanguageTool spelling.txt: a UTF-8 BOM glued to the first word, so it never matched

    @Test func dictionaryIgnoresByteOrderMark() {
        let f = DictionaryFile.parse("\u{FEFF}# Lens personal dictionary\r\nProxmox\r\nTailscale\r\n")
        #expect(f.comments == ["# Lens personal dictionary"])
        #expect(f.words == ["Proxmox", "Tailscale"])
        #expect(f.contains("proxmox"))
        let bare = DictionaryFile.parse("\u{FEFF}Kubectl\n")
        #expect(bare.words == ["Kubectl"])
        #expect(bare.keys.contains("kubectl"))
    }

    // MARK: Harper #2516: `’` vs `'`: a word saved with one apostrophe must match text typed with the other

    @Test func dictionaryMatchesEitherApostrophe() {
        var f = DictionaryFile.parse("O'Brien\n")
        #expect(f.contains("O’Brien"))
        #expect(f.keys.contains("o’brien") && f.keys.contains("o'brien"))
        let added = f.add("O’Brien")
        #expect(!added)                       // same word, not a duplicate line
        #expect(f.words == ["O'Brien"])
        #expect(DictionaryFile.parse("Café\n").contains("CAFÉ"))
    }

    // MARK: Grammarly for Mac: underlines drawn in the wrong place on a secondary display (negative coordinates)

    @Test func underlinesOnDisplaysLeftOfAndAbovePrimary() {
        let field = CGRect(x: -1800, y: -900, width: 900, height: 400)   // AX: monitor left of and above primary
        let word = CGRect(x: -1700, y: -800, width: 60, height: 18)
        #expect(UnderlineLayout.isPlausibleWordRect(word, in: field))
        #expect(UnderlineLayout.localRect(word, inAXField: field) == CGRect(x: 100, y: 282, width: 60, height: 18))
        // stale / degenerate rects from web engines are dropped, never clamped
        #expect(!UnderlineLayout.isPlausibleWordRect(CGRect(x: -1700, y: -800, width: 60, height: 0), in: field))
        #expect(!UnderlineLayout.isPlausibleWordRect(CGRect(x: CGFloat.nan, y: -800, width: 60, height: 18), in: field))
        // scrolled out of view: nothing visible
        #expect(UnderlineLayout.visibleFieldFrame(field: field, scrollArea: CGRect(x: 0, y: 0, width: 10, height: 10), window: nil) == nil)
    }

    // MARK: harper-ls #4992: ranges read as Unicode scalars instead of UTF-16 (emoji in web leaves)

    @Test func leafSpanCountsUTF16AroundEmoji() {
        let value = "Hi 👨‍👩‍👧 team, the the plan"
        let leaves = ["Hi 👨‍👩‍👧 team,", " the the plan"]
        #expect(UnderlineLayout.leavesMatch(value: value, leaves: leaves))
        let r = (value as NSString).range(of: "the the")
        let span = UnderlineLayout.leafSpan(for: r, in: value, leaves: leaves)
        #expect(span == UnderlineLayout.LeafSpan(leaf: 1, range: NSRange(location: 1, length: 7)))
    }

    // MARK: Raycast / Slack-style link detection: Wikipedia URLs with parentheses were cut at "("

    @Test func urlsKeepBalancedParentheses() {
        let wiki = "https://en.wikipedia.org/wiki/Swift_(programming_language)"
        #expect(Entities.detect("See \(wiki) for more.") == [Entity(.url, wiki)])
        #expect(Entities.detect("(see https://example.com/a)") == [Entity(.url, "https://example.com/a")])
        #expect(Entities.detect("Docs: \(wiki).") == [Entity(.url, wiki)])
    }

    // MARK: Raycast clipboard / path tools: shell-escaped and quoted paths with spaces

    @Test func pathsWithSpacesAndDatesAreDetectedRight() {
        #expect(Entities.detect("open ~/My\\ Docs/plan.pdf now") == [Entity(.path, "~/My Docs/plan.pdf")])
        #expect(Entities.detect("open \"/Users/me/Q3 Report (final).pdf\"") == [Entity(.path, "/Users/me/Q3 Report (final).pdf")])
        #expect(Entities.detect("due 12/05/2026 and/or later").isEmpty)
        #expect(Entities.detect("Use UTF-8 with SHA-256 for GPT-4").isEmpty)
    }

    // MARK: scp/rsync progress: `\r` meters split across reads and filenames holding "%"

    @Test func progressSurvivesSplitCRLFAndPercentInFilename() {
        var acc = LineAccumulator()
        #expect(acc.feed("50% off.pdf   10%  1MB  1.0MB/s   00:09 ETA\r").isEmpty)
        #expect(acc.feed("\n") == ["50% off.pdf   10%  1MB  1.0MB/s   00:09 ETA"])
        let p = ProgressLine.parse("50% off.pdf   12%   1.2MB   1.0MB/s   00:10 ETA")
        #expect(p?.fraction == 0.12)
        #expect(p?.eta == "00:10")
    }
}
