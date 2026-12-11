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
        #expect(GrammarFast.check(original: long, result: "word").reason != nil)
        #expect(GrammarFast.check(original: long, result: long + long).reason != nil)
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

    @Test func droppedLineIsRefused() {   // seen with real Haiku: "new line here" dropped, blanks moved
        let r = "Hey, the deploy.\n\nAlso this.\n"
        #expect(GrammarFast.shapeProblem(original: orig, result: r) == "changed the lines (5 → 3)")
        #expect(GrammarFast.check(original: orig, result: r).reason == "changed the lines (5 → 3)")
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
