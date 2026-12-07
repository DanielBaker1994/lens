import Foundation
import Testing
@testable import LensCore

/// Applies edits (already last-first) to `original` in UTF-16 space.
private func apply(_ edits: [InPlaceEdits.Edit], to original: String) -> String {
    var ns = original as NSString
    for e in edits { ns = ns.replacingCharacters(in: e.range, with: e.replacement) as NSString }
    return ns as String
}

@Suite("Fidelity: ReplyPrompt.cleanOutput")
struct ReplyCleanOutputFidelityTests {
    let reply = "Hi Sarah,\n\nThanks, Friday works.\n\nDaniel"

    @Test func clean_reply_untouched() {
        #expect(ReplyPrompt.cleanOutput(reply) == reply)
        #expect(ReplyPrompt.cleanOutput(reply + "\n") == reply + "\n")
    }

    @Test(arguments: ["markdown", "md", "text", ""])
    func unwrapsWholeReplyFence(lang: String) {
        #expect(ReplyPrompt.cleanOutput("```\(lang)\n\(reply)\n```") == reply)
        #expect(ReplyPrompt.cleanOutput("\n```\(lang)\n\(reply)\n```\n") == reply)
    }

    @Test func unwrapKeepsInteriorCodeBlocks() {
        let inner = "Run this:\n\n```bash\nmake test\n```\n\nThen ping me."
        #expect(ReplyPrompt.cleanOutput("```markdown\n\(inner)\n```") == inner)
        #expect(ReplyPrompt.cleanOutput("````\n\(inner)\n````") == inner)
    }

    @Test func leavesGenuineCodeOnlyAndMultiBlockReplies() {
        let two = "```bash\nmake\n```\n\nthen\n\n```bash\nmake test\n```"
        #expect(ReplyPrompt.cleanOutput(two) == two)
        let one = "```bash\nmake test\n```"
        #expect(ReplyPrompt.cleanOutput(one) == one)
        let mixed = "Try:\n\n```\nls\n```"
        #expect(ReplyPrompt.cleanOutput(mixed) == mixed)
    }

    @Test(arguments: ["Here is a draft reply:", "Here's your reply:", "Here’s a draft reply:", "Draft reply:",
                      "Suggested reply:", "Sure! Here is a drafted response:", "**Draft reply:**"])
    func stripsPreamble(pre: String) {
        #expect(ReplyPrompt.cleanOutput("\(pre)\n\n\(reply)") == reply)
        #expect(ReplyPrompt.cleanOutput("\(pre)\n\(reply)") == reply)
    }

    @Test func preambleThenFence() {
        #expect(ReplyPrompt.cleanOutput("Here is a draft reply:\n\n```markdown\n\(reply)\n```") == reply)
    }

    @Test func stripsBareSubjectLine() {
        #expect(ReplyPrompt.cleanOutput("Subject: Re: Friday\n\n\(reply)") == reply)
        #expect(ReplyPrompt.cleanOutput("Draft reply:\n\nSubject: Re: Friday\n\n\(reply)") == reply)
    }

    @Test func stripsLeakedThreadTail() {
        #expect(ReplyPrompt.cleanOutput("\(reply)\n\n---\n\nFrom: Sarah <s@x.com>\nSent: Monday\n\nCan you do Friday?") == reply)
        #expect(ReplyPrompt.cleanOutput("\(reply)\n\n___\nOn Mon, Dec 1, 2026 at 9:00 AM Sarah wrote:\n> Can you do Friday?") == reply)
        #expect(ReplyPrompt.cleanOutput("\(reply)\n\n---\nOn Mon, Dec 1, 2026 at 9:00 AM,\nSarah <s@x.com> wrote:\n> hi") == reply)
    }

    @Test func neverStripsRealProse() {
        let cases = [
            "Subject to approval, we can ship Friday.\n\nDaniel",
            "The subject: budget. Please review.\n\nDaniel",
            "Subject line is fine.\n\nDaniel",
            "Here is the plan: we ship Friday.\n\nDaniel",
            "Here is what I think:\n\nWe ship Friday.",
            "Here is a reply to your last point.\n\nDaniel",
            "Hi,\n\nSubject: budget\nOwner: me\n\nDaniel",
            "Hi,\n\nSee below.\n\n---\n\nThanks,\nDaniel",
            "Hi,\n\n---\n\nFrom now on I will send notes Friday.",
            "Draft replies are due Friday.\n\nDaniel",
        ]
        for c in cases { #expect(ReplyPrompt.cleanOutput(c) == c, "changed: \(c)") }
    }

    @Test func existingHeadingLeakStillWorks() {
        let leaked = "# MY NOTES\n\n\(reply)\n\n---\n\n# THREAD (context, do not rewrite)\n\nold"
        #expect(ReplyPrompt.cleanOutput(leaked) == reply)
    }
}

@Suite("Fidelity: Markdown detection")
struct MarkdownFidelityTests {
    @Test(arguments: [
        "2 * 3 * 4 = 24", "Total: 2 * 3 * 4\nDone", "Delete all *.swift files and *.md files",
        "Rename foo_bar_baz to qux_quux", "See __init__ and my_var_name.", "Well-known, state-of-the-art stuff.",
        "Thanks,\n-- \nDaniel Baker", "Thanks,\n--\nDaniel", "Best,\n— Daniel", "a - b - c", "5 - 3 = 2",
        "Call me at 555-1234 or 555-9876.", "- just one dash item", "1. only one numbered item",
        "Price is $5 * 2.\nTotal $10", "x ** 2 and y ** 3", "email me at a@b.com (or c@d.com)",
        "[sic] and (see above)", "[1] ref (https://x.com)", "Hello.\n\n---\n\nBye.",
    ])
    func plainIsNotMarkdown(text: String) {
        #expect(!MarkdownDetect.isMarkdown(text), "false positive: \(text)")
        #expect(!EmailText.wantsHTML(original: text, produced: text))
    }

    @Test(arguments: [
        "| a | b |\n|---|---|\n| 1 | 2 |", "a | b\n--- | ---\n1 | 2", "| a | b |\n| :-- | --: |\n| 1 | 2 |",
        "```swift\nlet x = 1\n```", "~~~python\nprint(1)\n~~~", "Run:\n\n```\nmake\n```\n",
        "See [the docs](https://example.com/a) now.", "Mail [me](mailto:a@b.com).",
        "**Status:** green\n**Next:** ship", "- **Done:** auth\n- **Next:** UI", "* a\n* b", "1. a\n2. b",
        "- [x] done\n- [ ] todo", "## Update\n\nAll good", "> quoted\n> more", "Use `make test` first.",
    ])
    func markdownIsDetected(text: String) {
        #expect(MarkdownDetect.isMarkdown(text), "false negative: \(text)")
        #expect(EmailText.wantsHTML(original: "plain", produced: text))
        #expect(EmailText.wantsHTML(original: text, produced: "plain"))
    }

    @Test func plainInPlainOutStaysPlain() {
        #expect(!EmailText.wantsHTML(original: "Hi,\nthanks.", produced: "Hi,\nThanks."))
    }
}

@Suite("Fidelity: InPlaceEdits")
struct InPlaceEditsFidelityTests {
    private func roundTrip(_ a: String, _ b: String, sourceLocation: SourceLocation = #_sourceLocation) -> [InPlaceEdits.Edit]? {
        guard let e = InPlaceEdits.edits(original: a, revised: b) else { return nil }
        #expect(apply(e, to: a) == b, "round trip failed: \(a.debugDescription) -> \(b.debugDescription)", sourceLocation: sourceLocation)
        return e
    }

    @Test func punctuationAttachedToWord() {
        let e = roundTrip("Please fix the scheduel.", "Please fix the schedule.")
        #expect(e?.count == 1)
        #expect(e?.first?.replacement.contains("schedule") == true)
    }

    @Test func curlyQuotesAndApostrophes() {
        _ = roundTrip("It’s “fine” I thnk.", "It’s “fine” I think.")
        _ = roundTrip("Dont forget Sarah’s “plan”.", "Don’t forget Sarah’s “plan”.")
        _ = roundTrip("He said “helo” to me.", "He said “hello” to me.")
        _ = roundTrip("He said \"helo\" to me.", "He said “hello” to me.")
        _ = roundTrip("It's ready", "It’s ready")
    }

    @Test func emojiAndSurrogates() {
        _ = roundTrip("Great job 🎉 teem 👍🏽 today", "Great job 🎉 team 👍🏽 today")
        _ = roundTrip("Hi 👩‍👩‍👧 thre", "Hi 👩‍👩‍👧 there")
        _ = roundTrip("café naïve resumé wrng", "café naïve resumé wrong")
    }

    @Test func multiParagraphWithNewlines() {
        _ = roundTrip("Hi Sarh,\nthanks for teh note.\nSee you.", "Hi Sarah,\nthanks for the note.\nSee you.")
        _ = roundTrip("Hi Sarh,\n\nthanks for teh note.\n\nSee yuo.", "Hi Sarah,\n\nthanks for the note.\n\nSee you.")
        _ = roundTrip("a teh\r\nb wrng", "a the\r\nb wrong")
    }

    @Test func insertionsAndDeletions() {
        _ = roundTrip("I will send it Friday", "I will send it on Friday")
        _ = roundTrip("I will send the the file", "I will send the file")
        _ = roundTrip("Thanks", "Thanks!")
        _ = roundTrip("Hello world", "Hello, world")
        _ = roundTrip("one two three", "one three")
    }

    @Test func structuralChangesAreRejected() {
        #expect(InPlaceEdits.edits(original: "a\nb", revised: "a\n\nb") == nil)
        #expect(InPlaceEdits.edits(original: "a b", revised: "a\nb") == nil)
        #expect(InPlaceEdits.edits(original: "a  b", revised: "a b") == nil)
    }

    @Test func identicalIsEmpty() {
        #expect(InPlaceEdits.edits(original: "same ’text’", revised: "same ’text’")?.isEmpty == true)
    }

    @Test func editsAreLastFirstAndNonOverlapping() throws {
        let a = "teh quick brwn fox jumpd"
        let b = "the quick brown fox jumped"
        let e = try #require(roundTrip(a, b))
        #expect(e.count == 3)
        for (x, y) in zip(e, e.dropFirst()) { #expect(x.range.location >= y.range.location + y.range.length) }
    }

    @Test func randomizedRoundTrip() {
        let words = ["hello", "wrold", "world", "it’s", "“quote”", "teh", "the", "café", "🎉", "done.", "done", "x,"]
        var seed: UInt64 = 42
        func next() -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) }
        for _ in 0..<300 {
            let a = (0..<(3 + next() % 8)).map { _ in words[next() % words.count] }
            var b = a
            for _ in 0..<(next() % 3) { if !b.isEmpty { b[next() % b.count] = words[next() % words.count] } }
            if next() % 3 == 0, b.count > 2 { b.remove(at: next() % b.count) }
            let sep = next() % 4 == 0 ? "\n" : " "
            let (oa, ob) = (a.joined(separator: sep), b.joined(separator: sep))
            if let e = InPlaceEdits.edits(original: oa, revised: ob) {
                #expect(apply(e, to: oa) == ob, "\(oa.debugDescription) -> \(ob.debugDescription)")
            }
        }
    }
}
