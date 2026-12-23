import Foundation
import Testing
@testable import LensCore

/// One place for grammar: the copy buttons follow the RESULT, every result is a file, history carries runs and old Apple FM entries.
@Suite("Grammar · Markdown or not")
struct GrammarMarkdownDetectTests {
    /// ordinary prose and near-misses: a lone `-`, `*`, `_`, `#`, snake_case, apostrophes, numbers, emails, dashes
    @Test(arguments: [
        "Hi Sam,\n\nThanks for the update. I'll look at it tomorrow.\n\nBest,\nDan",
        "- ok", "* ok", "_ok_", "#", "ok #", "a # b", "#1 priority this week", "Issue #42 is fixed.", "C# and F# are fine.",
        "The file is my_config_file.yaml and the var is snake_case_name.", "Use the foo_bar function, not foo__bar.",
        "5 * 3 = 15 and 2 * 4 = 8", "a - b", "Meeting - 3pm - room 4", "Dan's note -- see below", "Price: $5 - $10",
        "1. Only one numbered line", "First: do this.\nSecond: do that.", "2023. Then things changed.",
        "I don`t think it`s ready", "don`t do it, it`s late", "Cost is 10% (about $5).", "What?! No way...",
        "Call 555-1234\nor 555-9876", "email me: a@b.com", "see https://example.com/a_b_c now", "[note] this is fine",
        "Thanks!\n\n--\nDan", "Hello.\n\n---\n\nBye.", "a > b and b < c", "x=1; y=2", "Dear all,\nPlease read (see section 2) before Friday.",
        "** not bold **", "**", "``", "```", "hello_world and hello_there", "tags: #urgent #review",
    ])
    func proseIsNotMarkdown(text: String) {
        #expect(!GrammarCopy.isMarkdown(text), "false positive: \(text)")
        #expect(GrammarCopy.buttons(forResult: text) == [.plain])
    }

    @Test(arguments: [
        "Steps:\n\n1. Open it\n2. Press Save\n3. Close it", "- apples\n- pears\n- plums", "* a\n* b",
        "## Status\n\nAll green.", "| a | b |\n|---|---|\n| 1 | 2 |", "Run `make test` first.", "See [the docs](https://example.com/x).",
        "**Done:** auth\n**Next:** UI", "```\nmake\n```\n\n```\nmore\n```", "> quoted line\n\nreply", "- [ ] todo\n- [x] done",
    ])
    func structureIsMarkdown(text: String) {
        #expect(GrammarCopy.isMarkdown(text), "false negative: \(text)")
        #expect(GrammarCopy.buttons(forResult: text) == [.email, .webex, .markdown])
    }
}

@Suite("Grammar · copy formats")
struct GrammarCopyFormatTests {
    let md = "## Status\n\n- a\n- b"
    @Test func buttonTitles() {
        #expect(GrammarCopy.Format.plain.title == "Copy")
        #expect(GrammarCopy.Format.email.title == "Copy for Email" && GrammarCopy.Format.webex.title == "Copy for Webex" && GrammarCopy.Format.markdown.title == "Copy Markdown")
    }
    @Test func defaultFollowsTheAppInFront() {
        #expect(GrammarCopy.defaultFormat(bundleID: "com.microsoft.Outlook", url: nil, result: md) == .email)
        #expect(GrammarCopy.defaultFormat(bundleID: "com.google.Chrome", url: "https://outlook.office.com/mail/", result: md) == .email)
        #expect(GrammarCopy.defaultFormat(bundleID: "com.google.Chrome", url: "https://mail.google.com/mail/u/0", result: md) == .email)
        #expect(GrammarCopy.defaultFormat(bundleID: "Cisco-Systems.Spark", url: nil, result: md) == .webex)
        #expect(GrammarCopy.defaultFormat(bundleID: "com.google.Chrome", url: "https://example.com", result: md) == .markdown)
        #expect(GrammarCopy.defaultFormat(bundleID: "com.apple.Terminal", url: nil, result: md) == .markdown)
        #expect(GrammarCopy.defaultFormat(bundleID: "com.microsoft.Outlook", url: nil, result: "Hi, thanks.") == .plain, "plain prose: one Copy, whatever the app")
        #expect(GrammarCopy.defaultFormat(target: "email", result: md) == .email && GrammarCopy.defaultFormat(target: nil, result: md) == .markdown)
        #expect(GrammarCopy.target(bundleID: "Cisco-Systems.Spark", url: nil) == "webex" && GrammarCopy.target(bundleID: "com.apple.finder", url: nil) == nil)
    }
    @Test func webexKeepsMarkdownAndTurnsATableIntoACodeBlock() {
        #expect(GrammarCopy.webexMarkdown("## Status\n\n**Done** and `x`\n\n- a\n- b") == "## Status\n\n**Done** and `x`\n\n- a\n- b")
        #expect(GrammarCopy.webexMarkdown("#### Deep\n\ntext") == "### Deep\n\ntext")
        let t = GrammarCopy.webexMarkdown("Before\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nAfter")
        #expect(t == "Before\n\n```\n| a | b |\n|---|---|\n| 1 | 2 |\n```\n\nAfter")
        #expect(GrammarCopy.webexMarkdown("```\n| not | a table |\n```") == "```\n| not | a table |\n```", "a table inside a code block is left alone")
    }
    @Test func onlyARealMarkdownTableBecomesACodeBlock() {
        for prose in ["Use a | b to pick one", "ls -la | grep foo\nps aux | wc -l", "a | b\nc | d", "x | y\n---\nz", "| just a pipe\nnext line", "Options: yes | no\n\nThanks"] {
            #expect(GrammarCopy.webexMarkdown(prose) == prose, "not a table: \(prose)")
        }
        let t = GrammarCopy.webexMarkdown("Run `ls | wc -l` first.\n\nName | Qty\n--- | ---\napple | 2\npear | 3\nnot a row\n\n| a |\n|:-:|\n| 1 |")
        #expect(t == "Run `ls | wc -l` first.\n\n```\nName | Qty\n--- | ---\napple | 2\npear | 3\n```\nnot a row\n\n```\n| a |\n|:-:|\n| 1 |\n```")
        #expect(GrammarCopy.webexMarkdown("| a | b |\n|---|---|") == "```\n| a | b |\n|---|---|\n```", "a header and separator alone is a table")
        #expect(GrammarCopy.webexMarkdown("| a | b | c |\n|---|---|\n| 1 | 2 | 3 |") == "| a | b | c |\n|---|---|\n| 1 | 2 | 3 |", "cell counts differ: not a table")
    }
    @Test func emailFallbackIsPlainText() {
        let p = GrammarCopy.plainText(fromMarkdown: "## Status\n\n**Done:** see [docs](https://x.com/a)\n\n- `a`\n- b\n\n> quote")
        #expect(p == "Status\n\nDone: see docs (https://x.com/a)\n\n- a\n- b\n\nquote")
    }
}

@Suite("Grammar · history: runs, old files, result files")
struct GrammarHistoryRunTests {
    func tmp() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("lens-grammar-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func aRunIsAnEntryFromItsFirstSecond() {
        var h = GrammarHistory()
        let id = h.startRun(original: "teh cat", engine: .sonnet, usedThread: false, source: "Outlook", target: "email")
        #expect(h.running?.id == id && h.entries[0].isRunning && h.entries[0].source == "Outlook" && h.entries[0].target == "email")
        h.finishRun(id: id, polished: "the cat", seconds: 1, file: "1.md")
        #expect(h.running == nil && h.entries[0].polished == "the cat" && h.entries[0].resultFile == "1.md" && !h.entries[0].isDraft)
    }
    @Test func aFailedRunKeepsTheTextAsADraftThatSaysWhy() {
        var h = GrammarHistory()
        let id = h.startRun(original: "my text", engine: .haiku, usedThread: false, source: nil)
        h.failRun(id: id, message: "claude -p failed (offline)")
        let e = h.entries[0]
        #expect(!e.isRunning && e.isDraft && e.original == "my text" && e.error == "claude -p failed (offline)" && e.polished.isEmpty)
    }
    @Test func startingARunTakesOverItsDraft() {
        var h = GrammarHistory()
        let d = h.upsertDraft(id: nil, text: "same text", engine: .sonnet)
        #expect(d != nil)
        _ = h.startRun(original: "same text", engine: .sonnet, usedThread: false, source: nil, replacing: d)
        #expect(h.entries.count == 1 && h.entries[0].isRunning)
        var h2 = GrammarHistory()
        _ = h2.upsertDraft(id: nil, text: "same text", engine: .sonnet)
        _ = h2.startRun(original: "same text", engine: .sonnet, usedThread: false, source: nil)
        #expect(h2.entries.count == 1, "a draft with the same text is not doubled")
    }
    @Test func aRunThatWasGoingOnWhenLensQuitComesBackAsADraft() throws {
        let dir = tmp(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("h.json")
        var h = GrammarHistory()
        _ = h.startRun(original: "half done", engine: .sonnet, usedThread: false, source: nil)
        #expect(h.save(to: url, results: dir.appendingPathComponent("r")))
        let back = GrammarHistory.load(from: url)
        #expect(back.running == nil && back.entries[0].isDraft && back.entries[0].error?.contains("quit") == true && back.entries[0].original == "half done")
        #expect(GrammarHistory.load(from: url, inFlight: true).running != nil, "a live process keeps its running entry")
    }
    @Test func anOldFileWithAppleFMEntriesStillLoads() throws {
        let dir = tmp(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("h.json")
        let json = """
        {"entries":[
         {"id":"a","createdAt":"2026-12-10T10:00:00Z","engine":"appleFM","original":"teh cat","polished":"the cat","durationSeconds":0.4},
         {"id":"b","createdAt":"2026-12-10T09:00:00Z","engine":"haiku","original":"x y","polished":"X y","durationSeconds":2,"isDraft":false,"usedThread":true},
         {"id":"c","createdAt":"2026-12-10T08:00:00Z","engine":"someFutureEngine","original":"q","polished":"Q","durationSeconds":1}]}
        """
        try json.write(to: url, atomically: true, encoding: .utf8)
        let h = GrammarHistory.load(from: url, now: Date(timeIntervalSince1970: 1_796_900_000))
        #expect(h.entries.count == 3)
        #expect(h.entries[0].engineTitle == "Apple FM" && h.entries[0].polished == "the cat" && h.entries[0].resultFile == nil && !h.entries[0].isRunning)
        #expect(h.entries[1].engine == .haiku && h.entries[1].engineTitle == "Haiku" && h.entries[1].usedThread)
        #expect(h.entries[2].engineTitle == "someFutureEngine")
        // written back, an Apple FM entry stays one
        #expect(h.save(to: url, results: dir.appendingPathComponent("r")))
        #expect(GrammarHistory.load(from: url, now: Date(timeIntervalSince1970: 1_796_900_000)).entries[0].engineTitle == "Apple FM")
    }
    @Test func resultsAreFiles0600AndPrunedWithTheHistory() throws {
        let dir = tmp(); defer { try? FileManager.default.removeItem(at: dir) }
        let r = dir.appendingPathComponent("results")
        let n1 = try #require(GrammarResults.save("first", in: r, now: Date(timeIntervalSince1970: 1_000)))
        let n2 = try #require(GrammarResults.save("second", in: r, now: Date(timeIntervalSince1970: 1_000)))   // same millisecond: the next name
        #expect(n1 == "1000000.md" && n2 == "1000001.md")
        #expect(GrammarResults.read(n1, in: r) == "first")
        let mode = try FileManager.default.attributesOfItem(atPath: r.appendingPathComponent(n1).path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        try "keep me".write(to: r.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        var h = GrammarHistory()
        let id = h.startRun(original: "o", engine: .sonnet, usedThread: false, source: nil)
        h.finishRun(id: id, polished: "first", seconds: 1, file: n1)
        #expect(h.save(to: dir.appendingPathComponent("h.json"), results: r))
        #expect(GrammarResults.read(n1, in: r) != nil && GrammarResults.read(n2, in: r) == nil, "a file no entry names goes with the history")
        #expect(FileManager.default.fileExists(atPath: r.appendingPathComponent("notes.txt").path), "only <digits>.md files are ever removed")
        #expect(GrammarResults.read("../x.md", in: r) == nil)
    }
}

@Suite("Grammar · Tools rows 1–7 never move")
struct ToolsRowsStayTests {
    static let rowIDs = ["tool-create-file", "grammar-fast", "tool-chrome-bookmarks", "tool-ssh-scp", "tool-file-sets", "tool-format-text", "tool-find-window"]

    @Test(arguments: [
        ("com.microsoft.Outlook", nil), ("Cisco-Systems.Spark", nil), ("com.google.Chrome", "https://outlook.office.com/mail/0/"),
        ("com.google.Chrome", "https://example.com"), ("com.apple.finder", nil), ("com.apple.Terminal", nil), ("org.unknown.App", nil), ("", nil),
    ] as [(String, String?)])
    func sevenRowsFirstThenOnlyTheAppsRows(bundleID: String, url: String?) {
        var c = AppContext()
        c.bundleID = bundleID; c.url = url
        c.focusedEditable = true; c.focusedRole = "AXTextArea"; c.selectionReliable = true
        c.refreshEntities()
        let tools = ToolRows.actions(for: .tools, rex: true).map { PaletteItem(action: $0, entity: nil, score: 0) }
        let app = ActionMatcher.items(ActionConfig.load(user: nil).actions, for: c)
        let flat = PaletteSections.tools(tools, appItems: app, appName: "App", query: "").flatMap(\.items).map(\.action.id)
        #expect(Array(flat.prefix(7)) == Self.rowIDs, "rows 1–7 in \(bundleID)")
        #expect(!flat.dropFirst(7).contains { Self.rowIDs.contains($0) }, "the app's rows only come after row 7, and Grammar fast… is never doubled")
        if DefaultActions.mailAppIDs.contains(bundleID) || url != nil && DefaultActions.isEmailContext(bundleID: bundleID, url: url) {
            #expect(flat.dropFirst(7).contains("fix-writing-email"), "Fix Writing… is an app row (8+) in mail")
        }
        if bundleID == "Cisco-Systems.Spark" { #expect(flat.dropFirst(7).contains("fix-writing-webex")) }
        if bundleID == "com.apple.finder" || bundleID == "com.apple.Terminal" { #expect(!flat.contains { $0.hasPrefix("fix-writing") }) }
    }
}

@Suite("Grammar · the live checker's never-prose spans")
struct ProtectedSpanTests {
    func hit(_ text: String, _ word: String) -> Bool {
        let r = (text as NSString).range(of: word)
        return ProtectedText.grammarRanges(in: text).contains { NSIntersectionRange($0, r).length > 0 }
    }
    @Test func linksCodeMentionsAndTablesAreSkipped() {
        #expect(hit("see https://example.com/a now", "example.com"))
        #expect(hit("mail dan@x.com please", "dan@x.com"))
        #expect(hit("run `make test` first", "make test"))
        #expect(hit("thanks @Dana Lee for it", "Dana"))
        #expect(hit("| a | b |", "a"))
        #expect(!hit("me and Sam went", "Sam") && !hit("APIs was down", "APIs"), "words stay grammar")
    }
}

@Suite("Grammar · unseen results and new messages")
struct GrammarUnseenTests {
    @Test func unseenResultIsTheNewestEndedUnseenEntry() throws {
        var h = GrammarHistory()
        let a = h.startRun(original: "a", engine: .sonnet, usedThread: false, source: nil)
        h.finishRun(id: a, polished: "A", seconds: 1, file: nil)
        let b = h.startRun(original: "b", engine: .sonnet, usedThread: false, source: nil)
        #expect(h.unseenResult == nil)
        h.setUnseen(id: b, true)
        #expect(h.unseenResult == nil, "a run that is going on is not a result")
        h.finishRun(id: b, polished: "B", seconds: 1, file: nil)
        #expect(h.unseenResult?.id == b)
        h.setUnseen(id: b, false)
        #expect(h.unseenResult == nil)
    }
    @Test func unseenSurvivesTheFileAndOldFilesLoad() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lens-unseen-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var h = GrammarHistory()
        let a = h.startRun(original: "a", engine: .haiku, usedThread: false, source: nil)
        h.finishRun(id: a, polished: "A", seconds: 1, file: nil); h.setUnseen(id: a, true)
        #expect(h.save(to: url, results: FileManager.default.temporaryDirectory.appendingPathComponent("lens-unseen-res")))
        #expect(GrammarHistory.load(from: url).unseenResult?.id == a)
        let old = #"{"entries":[{"id":"x","createdAt":"2026-12-01T10:00:00Z","engine":"appleFM","original":"t","polished":"T","durationSeconds":1}]}"#
        try old.write(to: url, atomically: true, encoding: .utf8)
        let loaded = GrammarHistory.load(from: url, now: ISO8601DateFormatter().date(from: "2026-12-01T11:00:00Z")!)
        #expect(loaded.entries.count == 1 && loaded.entries[0].unseen == false && loaded.entries[0].engineTitle == "Apple FM")
    }
    @Test func newMessageWindowsHaveNoThread() {
        for t in ["New message - Mail - Outlook", "New message", "Untitled", "(No subject)", "Untitled - Message (HTML)"] { #expect(ThreadContext.isNewMessage(windowTitle: t), "\(t)") }
        for t in ["Re: Q3 launch timeline & vendor sign-off - Mail - Outlook", "Q3 launch timeline - Mail - Outlook", "Newsletter - Mail - Outlook", nil] { #expect(!ThreadContext.isNewMessage(windowTitle: t), "\(String(describing: t))") }
    }
}
