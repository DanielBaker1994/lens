import Testing
import Foundation
@testable import LensCore

@Suite struct GrammarFastTests {
    @Test func fenceAndQuotesStripped() {
        #expect(GrammarFast.check(original: "teh cat sat", result: "```\nthe cat sat\n```\n").text == "the cat sat")
        #expect(GrammarFast.check(original: "teh cat sat", result: "\"the cat sat\"").text == "the cat sat")
        #expect(GrammarFast.check(original: "\"teh\" cat", result: "\"the\" cat").text == "\"the\" cat")
    }
    @Test func lineBreaksKept() {
        #expect(GrammarFast.check(original: "text here\nnew line\n\ntext", result: "Text here\nNew line\n\nText\n").text == "Text here\nNew line\n\nText")
        #expect(GrammarFast.check(original: "a\n", result: "A\n").text == "A\n")
    }
    @Test func prefaceFrontMatterEmpty() {
        #expect(GrammarFast.check(original: "teh cat", result: "Here's the polished text: the cat").reason != nil)
        #expect(GrammarFast.check(original: "Sure thing, teh cat", result: "Sure thing, the cat").text != nil)
        #expect(GrammarFast.check(original: "teh cat", result: "---\ntitle: x\n---\nthe cat").reason == "adds front matter")
        #expect(GrammarFast.check(original: "teh cat", result: "  \n").reason != nil)
    }
    @Test func lengthRules() {
        let long = String(repeating: "word ", count: 20)
        // Apple FM: 50 %–150 %; the Claude engines: 30 %–250 %
        #expect(GrammarFast.check(original: long, result: "word", engine: .appleFM).reason != nil)
        #expect(GrammarFast.check(original: long, result: long + long, engine: .appleFM).reason != nil)
        let mid = String(repeating: "word ", count: 8)   // 40 % of the text
        #expect(GrammarFast.check(original: long, result: mid, engine: .appleFM).reason != nil && GrammarFast.check(original: long, result: mid).text != nil)
        let twice = String(repeating: "word ", count: 40)   // 200 %
        #expect(GrammarFast.check(original: long, result: twice).text != nil)
        #expect(GrammarFast.check(original: long, result: "word").reason != nil)
        #expect(GrammarFast.check(original: long, result: String(repeating: "word ", count: 60)).reason != nil)
        #expect(GrammarFast.check(original: "hi", result: "Hello there my friend, how are you doing today").text != nil)   // ≤ 40: no length rule
    }
    @Test func appsOffered() {
        for id in ["com.microsoft.Outlook", "com.google.Chrome", "Cisco-Systems.Spark", "com.tinyspeck.slackmacgap", "com.apple.Notes",
                   "com.apple.TextEdit", "com.apple.MobileSMS", "com.apple.Terminal", "com.microsoft.teams2"] { #expect(GrammarFast.isOffered(bundleID: id)) }
        #expect(!GrammarFast.isOffered(bundleID: "com.apple.finder"))
    }
    @Test func phases() {
        var s = GrammarFast.State(); let t0 = Date()
        s.start(); #expect(s.isWorking); s.used(); #expect(s.isWorking)
        s.finish(.ok("x"), at: t0); #expect(s.glyph == "✓")
        s.expire(now: t0.addingTimeInterval(60)); #expect(s.glyph == "✓")
        s.expire(now: t0.addingTimeInterval(121)); #expect(s.phase == .idle)
        s.start(); s.finish(.refused("no"), at: t0); #expect(s.glyph == "✕"); s.used(); #expect(s.phase == .idle)
    }
    @Test func settingsFolder() {
        #expect(GrammarFast.settingsJSON(template: "Read(__FOLDER__/**)", folder: "/a b") == "Read(/a b/**)")
    }
}

@Suite("Grammar fast · line shape")
struct GrammarFastShapeTests {
    let orig = "hey teh deploy\nnew line here\n\n\nalso this\n"

    @Test func sameShapePasses() {
        #expect(GrammarFast.shapeProblem(original: orig, result: "Hey, the deploy.\nNew line here.\n\n\nAlso this.\n") == nil)
        #expect(GrammarFast.check(original: orig, result: "Hey, the deploy.\nNew line here.\n\n\nAlso this.\n").text != nil)
    }

    @Test func droppedLineIsRefusedForAppleFMOnly() {   // Apple FM keeps the strict shape; the Claude engines may join / split lines
        let r = "Hey, the deploy.\n\nAlso this.\n"
        #expect(GrammarFast.shapeProblem(original: orig, result: r) == "changed the lines (5 → 3)")
        #expect(GrammarFast.check(original: orig, result: r, engine: .appleFM).reason == "changed the lines (5 → 3)")
        #expect(GrammarFast.check(original: orig, result: r).text != nil, "Claude engines: a changed line count is accepted")
        #expect(GrammarFast.check(original: orig, result: r, engine: .haiku).text != nil)
    }

    @Test func movedBlankIsRefused() {
        #expect(GrammarFast.shapeProblem(original: orig, result: "Hey, the deploy.\n\nNew line here.\n\nAlso this.\n") == "moved the blank lines")
    }

    @Test func trailingNewlineIsNotALine() {
        #expect(GrammarFast.lineShape("a\nb\n") == [false, false])
        #expect(GrammarFast.shapeProblem(original: "a\nb", result: "A.\nB.\n") == nil)
    }

    @Test func retryNoteNamesTheShape() {
        #expect(GrammarFast.shapeNote(orig) == "keep every line in place: exactly 5 lines, blank at line 3, 4; never drop or join a line, a sentence or a phrase")
        #expect(GrammarFast.request(file: "/f.md", note: "x") == "polish /f.md — x")
        #expect(GrammarFast.request(file: "/f.md") == "polish /f.md")
    }
}


@Suite("Grammar fast · engines and history")
struct GrammarEngineTests {
    @Test func engineCases() {
        #expect(GrammarEngine.allCases == [.sonnet, .haiku, .appleFM])
        #expect(GrammarEngine.allCases.map(\.title) == ["Sonnet", "Haiku", "Apple FM"])
        #expect(GrammarEngine.allCases.map(\.number) == [1, 2, 3])
        #expect(GrammarEngine.forNumber(1) == .sonnet && GrammarEngine.forNumber(2) == .haiku && GrammarEngine.forNumber(4) == nil)
        #expect(GrammarEngine.appleFM.claudeModel == nil && !GrammarEngine.appleFM.runsClaude && GrammarEngine.sonnet.runsClaude)
    }
    @Test func engineIsRememberedAndDefaultsToSonnet() {
        let d = UserDefaults(suiteName: "lens-grammar-engine-test")!
        d.removePersistentDomain(forName: "lens-grammar-engine-test")
        #expect(GrammarEngine.stored(d) == .sonnet)
        GrammarEngine.haiku.store(d); #expect(GrammarEngine.stored(d) == .haiku, "a stored choice is respected")
        d.set("gpt", forKey: GrammarEngine.defaultsKey); #expect(GrammarEngine.stored(d) == .sonnet, "an unknown value falls back")
        d.removePersistentDomain(forName: "lens-grammar-engine-test")
    }
    @Test func claudeArgsPickTheModel() {
        func model(_ a: [String]) -> String? { a.firstIndex(of: "--model").map { a[$0 + 1] } }
        #expect(model(GrammarFast.claudeArgs(file: "/f.md")) == "sonnet")
        #expect(model(GrammarFast.claudeArgs(file: "/f.md", model: .haiku)) == "haiku")
        #expect(model(GrammarFast.claudeArgs(file: "/f.md", note: "x", model: .sonnet)) == "sonnet")
        #expect(GrammarFast.claudeArgs(file: "/f.md", note: "x", model: .sonnet).contains("polish /f.md — x"))
    }
    @Test func changesAndSummary() {
        #expect(GrammarFast.changeCount(original: "teh cat sat", polished: "the cat sat") == 1)
        #expect(GrammarFast.changeCount(original: "teh cat recieve", polished: "the cat receive") == 2)
        #expect(GrammarFast.changeCount(original: "same", polished: "same") == 0)
        #expect(GrammarFast.summary(seconds: 1.234, engine: .haiku, changes: 3) == "Polished · 1.2s · Haiku · 3 changes")
        #expect(GrammarFast.summary(seconds: 0.5, engine: .appleFM, changes: 1) == "Polished · 0.5s · Apple FM · 1 change")
        #expect(GrammarFast.summary(seconds: 0.5, engine: .sonnet, changes: 0).hasSuffix("no changes"))
    }
    @Test func rowDetailNamesTheEngines() {
        #expect(ToolRows.detail(id: GrammarFast.actionID) == "polish text · Sonnet · Haiku · Apple FM")
    }

    func entry(_ n: Int, _ e: GrammarEngine = .haiku) -> GrammarHistory.Entry {
        .init(id: "id\(n)", createdAt: Date(timeIntervalSince1970: Double(1_000 + n)), engine: e, original: "orig \(n)\nsecond", polished: "pol \(n)", durationSeconds: 1.5)
    }
    @Test func historyIsNewestFirstAndCapped() {
        var h = GrammarHistory()
        for n in 1...35 { h.add(entry(n)) }
        #expect(h.entries.count == GrammarHistory.cap && GrammarHistory.cap == 30)
        #expect(h.entries.first?.id == "id35" && h.entries.last?.id == "id6", "the five oldest fell off")
        #expect(GrammarHistory(entries: (1...40).map { entry($0) }).entries.count == 30)
        h.remove(id: "id35"); #expect(h.entries.first?.id == "id34")
        #expect(entry(1).title == "orig 1")
    }
    @Test func historyPersistsEveryField() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lens-grammar-history-\(UUID().uuidString)/grammar-history.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(GrammarHistory.load(from: url).entries.isEmpty, "no file: empty, no crash")
        var h = GrammarHistory(); h.add(entry(1, .sonnet)); h.add(entry(2, .appleFM))
        #expect(h.save(to: url))   // creates the folder
        let back = GrammarHistory.load(from: url)
        #expect(back == h)
        #expect(back.entries.map(\.engine) == [.appleFM, .sonnet] && back.entries[1].original == "orig 1\nsecond" && back.entries[1].durationSeconds == 1.5)
        try "not json".write(to: url, atomically: true, encoding: .utf8)
        #expect(GrammarHistory.load(from: url).entries.isEmpty, "a broken file is an empty history")
    }

    @Test func draftsAutoSaveExpireAt48HoursAndRemoveCleanly() throws {
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        var h = GrammarHistory()
        // Blank text never creates a draft
        #expect(h.upsertDraft(id: nil, text: "   \n", engine: .haiku, now: now) == nil)
        // New draft created
        let rawID1 = h.upsertDraft(id: nil, text: "Hi team, quick update", engine: .haiku, now: now)
        let id1 = try #require(rawID1)
        #expect(h.entries.count == 1 && h.entries[0].isDraft && h.entries[0].original == "Hi team, quick update")
        // Editing the same draft updates it in place (no duplicate)
        let id1b = h.upsertDraft(id: id1, text: "Hi team, quick update v2", engine: .sonnet, now: now.addingTimeInterval(60))
        #expect(id1b == id1 && h.entries.count == 1 && h.entries[0].original == "Hi team, quick update v2" && h.entries[0].engine == .sonnet)
        // Add an old polished entry (>48h) and an old draft (>48h)
        h.add(GrammarHistory.Entry(id: "old-polish", createdAt: now.addingTimeInterval(-72 * 3600), engine: .haiku, original: "old", polished: "Old", durationSeconds: 1, isDraft: false))
        h.add(GrammarHistory.Entry(id: "old-draft", createdAt: now.addingTimeInterval(-49 * 3600), engine: .haiku, original: "stale", polished: "", durationSeconds: 0, isDraft: true))
        let pruned = h.pruneExpiredDrafts(now: now)
        #expect(pruned == 1)
        #expect(!h.entries.contains { $0.id == "old-draft" }, "draft > 48h expires")
        #expect(h.entries.contains { $0.id == "old-polish" }, "completed polish > 48h stays")
        #expect(h.entries.contains { $0.id == id1 }, "fresh draft < 48h stays")
        // Simple × delete removes immediately
        h.remove(id: id1)
        #expect(!h.entries.contains { $0.id == id1 })
    }
}
