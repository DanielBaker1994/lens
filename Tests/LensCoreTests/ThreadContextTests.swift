import Testing
import Foundation
@testable import LensCore

@Suite struct ThreadContextTests {
    static let desktop = """
    From: Anna Lee <anna@x.com>
    Sent: Thursday, December 3, 2026 4:18 PM
    To: Dan Baker <dan@x.com>; Raj Patel <raj@x.com>
    Subject: Q3 launch

    Hi Dan, can you confirm Thursday? Raj, please send the numbers.

    From: Dan Baker <dan@x.com>
    Sent: Thursday, December 3, 2026 3:02 PM
    To: Anna Lee <anna@x.com>
    Cc: Raj Patel <raj@x.com>
    Subject: RE: Q3 launch

    Hi Anna, the draft is attached as promised. Thanks, Dan

    From: Raj Patel <raj@x.com>
    Sent: Thursday, December 3, 2026 9:30 AM
    To: Dan Baker <dan@x.com>
    Subject: Q3 launch

    Kicking this off.
    """

    @Test func outlookDesktopHeaderBlocks() throws {
        let t = try #require(ThreadContext.make(raw: Self.desktop, source: .composeQuote, owner: "Dan Baker"))
        #expect(t.messageCount == 3)
        #expect(t.names == ["Anna Lee", "you", "Raj Patel"])
        #expect(!t.trimmed)
        #expect(t.text.hasPrefix("From: Anna Lee"))
        #expect(t.statusLine.hasPrefix("Thread: 3 messages · Anna Lee, you, Raj Patel · "))
    }

    @Test func outlookWebFlattenedHeaders() throws {
        let raw = """
        From: Sam Ortiz <sam@x.com> Sent: Friday, December 4, 2026 8:00 AM To: Dan Baker <dan@x.com> Subject: Budget
        Can we move the review to Monday?
        From: Dan Baker <dan@x.com> Sent: Thursday, December 3, 2026 5:00 PM To: Sam Ortiz <sam@x.com> Subject: Budget
        Review is Friday.
        """
        let t = try #require(ThreadContext.make(raw: raw, source: .composeQuote, owner: "Dan Baker"))
        #expect(t.messageCount == 2)
        #expect(t.names == ["Sam Ortiz", "you"])
    }

    @Test func wroteLines() throws {
        let raw = """
        On Mon, 3 Dec 2026, Anna <a@x.com> wrote:
        > Thursday?

        On Sun, Dec 2, 2026 at 9:00 AM Raj Patel wrote:
        > Kick off
        """
        let t = try #require(ThreadContext.make(raw: raw, source: .composeQuote, owner: ""))
        #expect(t.messageCount == 2)
        #expect(t.names == ["Anna", "Raj Patel"])
        #expect(ThreadContext.nameBeforeWrote("On Mon, 3 Dec 2026, Anna <a@x> wrote:") == "Anna")
        #expect(ThreadContext.nameBeforeWrote("On Mon, Dec 1, 2026 at 9:00 AM Sarah Connor wrote:") == "Sarah Connor")
        #expect(ThreadContext.nameBeforeWrote("On Mon, Dec 1, 2026 at 9:00 AM <s@x.com> wrote:") == "s@x.com")
        #expect(ThreadContext.nameBeforeWrote("On Mon, Dec 1, 2026,\nAnna Lee <a@x.com> wrote:") == "Anna Lee")
    }

    @Test func originalMessageMarker() throws {
        let raw = "-----Original Message-----\nFrom: Anna Lee\nSent: Monday\nTo: Dan\nSubject: x\n\nHello\n"
        let t = try #require(ThreadContext.make(raw: raw, source: .composeQuote))
        #expect(t.messageCount == 1)
        #expect(t.names == ["Anna Lee"])
    }

    @Test func readingPaneNewestOnTopAndUnknownCounts() throws {
        let pane = """
        Anna Lee <anna@x.com>
        To: Dan Baker
        Can you confirm Thursday?

        Raj Patel <raj@x.com>
        To: Dan Baker
        Kicking this off.
        """
        let t = try #require(ThreadContext.make(raw: pane, source: .readingPane, owner: "Dan Baker"))
        #expect(t.messageCount == 2)
        #expect(t.names == ["Anna Lee", "Raj Patel"])
        let plain = try #require(ThreadContext.make(raw: "Just one message with no header at all.", source: .readingPane))
        #expect(plain.messageCount == nil)
        #expect(plain.statusLine == "Thread: 8 words")
        #expect(ThreadContext.make(raw: "  \n ", source: .composeQuote) == nil)
    }

    @Test func readingPaneSubjectLeadIsNotAMessage() throws {
        let hdr = "Anna Lee <anna@x.com>\nTo: Dan Baker\nBody one.\n\nRaj Patel <raj@x.com>\nTo: Dan Baker\nBody two."
        let subj = try #require(ThreadContext.make(raw: "Q3 launch timeline\n" + hdr, source: .readingPane))
        #expect(subj.messageCount == 2)
        let body = try #require(ThreadContext.make(raw: "Thanks all, see below.\nI will follow up on Friday.\n\n" + hdr, source: .readingPane))
        #expect(body.messageCount == 3)
    }

    @Test func ownerMatchingNeedsEveryPart() {
        let me = ThreadContext.ownerTokens("Dan Baker")
        #expect(ThreadContext.isOwner("Baker, Dan", tokens: me))
        #expect(ThreadContext.isOwner("Dan", tokens: me))
        #expect(!ThreadContext.isOwner("Daniel Smith", tokens: me))
        #expect(!ThreadContext.isOwner("Dan Smith", tokens: me))
        #expect(!ThreadContext.isOwner("Anna", tokens: []))
    }

    @Test func wordCountShownInK() {
        #expect(ThreadContext.words(1200) == "1.2k words")
        #expect(ThreadContext.words(1) == "1 word")
        #expect(ThreadContext.words(80) == "80 words")
    }

    @Test func trimsToNewestAtAMessageBoundary() throws {
        func msg(_ i: Int) -> String { "From: P\(i) <p\(i)@x.com>\nSent: Day \(i)\nTo: Dan\nSubject: s\n\n" + String(repeating: "word ", count: 40) + "\n\n" }
        let raw = (1...10).map(msg).joined()
        let t = try #require(ThreadContext.make(raw: raw, source: .composeQuote, limit: 700))
        #expect(t.trimmed)
        let n = try #require(t.messageCount)
        #expect(n < 10 && n >= 1)
        #expect(t.text.hasPrefix("From: P1 "))                    // the newest (first) stay
        #expect(!t.text.contains("From: P10 "))                    // the oldest go
        #expect(t.text.count <= 700)
        #expect(t.text.hasSuffix("word"))                          // cut between messages, not in a word
        #expect(t.fileText.contains(ThreadContext.trimmedNote))
        #expect(t.statusLine.contains("older trimmed"))
        let whole = try #require(ThreadContext.make(raw: raw, source: .composeQuote))
        #expect(!whole.trimmed && whole.messageCount == 10 && !whole.fileText.contains(ThreadContext.trimmedNote))
    }

    @Test func oneHugeMessageIsCutAtAParagraph() throws {
        let raw = (1...30).map { _ in String(repeating: "alpha ", count: 20) }.joined(separator: "\n\n")
        let t = try #require(ThreadContext.make(raw: raw, source: .readingPane, limit: 1000))
        #expect(t.trimmed && t.text.count <= 1000 && t.text.hasSuffix("alpha"))
    }

    @Test func fileTextNamesOwnerAndSource() throws {
        let t = try #require(ThreadContext.make(raw: Self.desktop, source: .composeQuote, owner: "Dan Baker"))
        #expect(t.fileText.contains("Owner") && t.fileText.contains("Dan Baker"))
        #expect(t.fileText.contains("compose quote") && t.fileText.contains("Messages: 3"))
        #expect(t.fileText.contains(Self.desktop.trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(!t.logSummary.contains("Kicking"), "the log line never has thread text")
        #expect(t.logSummary == "source=compose quote messages=3 chars=\(t.text.count) whole")
    }

    // MARK: request line, summary, guard

    @Test func requestLineNamesTheContextFile() {
        #expect(GrammarFast.request(file: "/a/req-1.md") == "polish /a/req-1.md")
        let r = GrammarFast.request(file: "/a/req-1.md", context: "/a/ctx-1.md")
        #expect(r.hasPrefix("polish /a/req-1.md with context /a/ctx-1.md"))
        #expect(r.contains("read thread-context.md for how to use /a/ctx-1.md"))
        #expect(GrammarFast.claudeArgs(file: "/f.md", context: "/c.md")[1].contains("with context /c.md"))
        #expect(GrammarFast.request(file: "/f.md", note: "x", context: "/c.md").hasSuffix(" — x"))
    }

    @Test func replySummaryLine() {
        #expect(GrammarFast.replySummary(seconds: 2.4, engine: .sonnet, messages: 4) == "Replied with thread · 2.4s · Sonnet · 4 messages")
        #expect(GrammarFast.replySummary(seconds: 2.4, engine: .haiku, messages: nil) == "Replied with thread · 2.4s · Haiku")
        #expect(GrammarFast.replySummary(seconds: 1, engine: .sonnet, messages: 1, fellBackFrom: .appleFM) == "Replied with thread · 1.0s · Sonnet (Apple FM can't use the thread) · 1 message")
    }

    @Test func guardWithThreadHasNoRatioCheck() {
        let notes = "say yes to thursday, ask raj for the numbers and mention the budget review on friday afternoon"
        let reply = "Hi Anna,\n\nThursday works for me. Raj, could you send the numbers when you get a chance? " + String(repeating: "Thanks again. ", count: 40) + "\n\nDan"
        #expect(GrammarFast.check(original: notes, result: reply).reason != nil, "without a thread a 10x longer result is refused")
        #expect(GrammarFast.check(original: notes, result: reply, thread: Self.desktop).text != nil)
        #expect(GrammarFast.check(original: "", result: reply, thread: Self.desktop).text != nil)
        #expect(GrammarFast.check(original: notes, result: "Hi", thread: Self.desktop).text != nil, "short replies are fine too")
    }

    @Test func guardWithThreadKeepsTheBasicChecks() {
        let t = Self.desktop
        #expect(GrammarFast.check(original: "ok", result: "  \n", thread: t).reason != nil)
        #expect(GrammarFast.check(original: "ok", result: "Here's the reply: Hi Anna", thread: t).reason != nil)
        #expect(GrammarFast.check(original: "ok", result: "---\ntitle: x\n---\nHi", thread: t).reason == "adds front matter")
        #expect(GrammarFast.check(original: "ok", result: "```\nHi Anna,\n\nYes.\n```", thread: t).text == "Hi Anna,\n\nYes.")
    }

    @Test func guardRefusesACopyOfTheThread() {
        let t = Self.desktop
        let reply = "Hi Anna,\n\nThursday works.\n\nDan"
        // header block echoed in the middle of the text: refused
        #expect(GrammarFast.check(original: "yes", result: reply + "\n\nFrom: Anna Lee <anna@x.com>\nSent: Thursday\nTo: Dan\n\nHi Dan", thread: t).reason == "the reply repeats the quoted thread")
        #expect(GrammarFast.check(original: "yes", result: reply + "\n\nOn Mon, 3 Dec 2026, Anna <a@x.com> wrote:\n> hi", thread: t).reason != nil)
        // two long lines copied
        let copied = reply + "\n\nHi Dan, can you confirm Thursday? Raj, please send the numbers.\nHi Anna, the draft is attached as promised. Thanks, Dan"
        #expect(GrammarFast.check(original: "yes", result: copied, thread: t).reason != nil)
        // one quoted line is allowed (a reply can quote a sentence)
        #expect(GrammarFast.check(original: "yes", result: reply + "\n\nYou asked: \"Hi Dan, can you confirm Thursday? Raj, please send the numbers.\"", thread: t).text != nil)
    }

    @Test func guardStripsATrailingEchoedThread() {
        let t = Self.desktop
        let reply = "Hi Anna,\n\nThursday works.\n\nDan"
        let echoed = reply + "\n\n---\n\n" + t
        let v = GrammarFast.check(original: "yes", result: echoed, thread: t)
        #expect(v.text == reply)
        // the box text itself may contain a header block (a pasted mail): not a leak then
        #expect(!ThreadContext.leaksThread(reply: "From: a\nSent: b", thread: t, original: "From: a\nSent: b\nplease reply"))
    }

    @Test func historyRemembersThatAThreadWasUsedButNotTheThread() throws {
        var h = GrammarHistory()
        h.add(.init(engine: .sonnet, original: "yes", polished: "Hi Anna, yes.", durationSeconds: 2, usedThread: true))
        let data = try JSONEncoder().encode(h)
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.contains("usedThread") && !json.contains("Kicking this off"))
        let back = try JSONDecoder().decode(GrammarHistory.self, from: data)
        #expect(back.entries[0].usedThread)
        // an old file without the key still loads
        let old = #"{"entries":[{"id":"1","createdAt":0,"engine":"haiku","original":"a","polished":"b","durationSeconds":1}]}"#
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        #expect(try dec.decode(GrammarHistory.self, from: Data(old.utf8)).entries[0].usedThread == false)
    }
}
