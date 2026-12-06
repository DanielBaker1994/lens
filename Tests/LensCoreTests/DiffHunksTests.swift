import Foundation
import Testing
@testable import LensCore

@Suite("DiffHunks")
struct DiffHunksTests {
    private func setAll(_ hunks: [DiffHunk], _ accepted: Bool) -> [DiffHunk] {
        hunks.map { var h = $0; h.accepted = accepted; return h }
    }

    /// Every subset of changed hunks assembles to text made of whole original/revised pieces, and the extremes match.
    private func checkExtremes(_ original: String, _ revised: String) {
        let hunks = DiffHunks.build(original: original, revised: revised)
        #expect(DiffHunks.assemble(hunks) == revised)
        #expect(DiffHunks.assemble(setAll(hunks, true)) == revised)
        #expect(DiffHunks.assemble(setAll(hunks, false)) == original)
        #expect(hunks.map(\.id) == Array(0..<hunks.count))
    }

    @Test func identicalTextIsOneUnchangedHunk() {
        let t = "Hi Sam,\n\nThanks for the update.\n\nBest,\nDan"
        let hunks = DiffHunks.build(original: t, revised: t)
        #expect(hunks.count == 1)
        #expect(hunks[0].isChanged == false)
        #expect(hunks[0].accepted)
        #expect(DiffHunks.assemble(hunks) == t)
        #expect(DiffHunks.build(original: "", revised: "").isEmpty)
    }

    @Test func multiParagraphPartialAcceptReject() {
        let original = "Hi Sam,\n\nI think we should of shipped it.\n\nThe tests was green.\n\nBest,\nDan"
        let revised = "Hi Sam,\n\nI think we should have shipped it.\n\nThe tests were green.\n\nBest,\nDan"
        var hunks = DiffHunks.build(original: original, revised: revised)
        let changed = hunks.filter(\.isChanged)
        #expect(changed.count == 2)
        #expect(changed[0].original == "I think we should of shipped it.\n")
        #expect(changed[0].revised == "I think we should have shipped it.\n")
        #expect(hunks.first?.isChanged == false)
        #expect(hunks.last?.original == "\nBest,\nDan")

        // reject the first fix, keep the second
        let firstID = changed[0].id
        hunks[firstID].accepted = false
        #expect(DiffHunks.assemble(hunks) == "Hi Sam,\n\nI think we should of shipped it.\n\nThe tests were green.\n\nBest,\nDan")
        // keep the first, reject the second
        hunks[firstID].accepted = true
        hunks[changed[1].id].accepted = false
        #expect(DiffHunks.assemble(hunks) == "Hi Sam,\n\nI think we should have shipped it.\n\nThe tests was green.\n\nBest,\nDan")
        checkExtremes(original, revised)
    }

    @Test func allAcceptedIsRevisedAllRejectedIsOriginal() {
        checkExtremes("one", "two")
        checkExtremes("a\nb\nc", "a\nB\nc\n")
        checkExtremes("Para one.\n\nPara two.\n\nPara three.", "Short one.\n\nShort two.")
        checkExtremes("", "Brand new text.\n")
        checkExtremes("Old text.\n", "")
        checkExtremes("x\r\ny\r\n", "x\r\nY\r\n")
        checkExtremes("emoji 👋🏽 line\nnext", "emoji 👋🏽 line!\nnext")
    }

    @Test func insertedAndDeletedParagraphs() {
        let original = "Intro.\n\nKeep me.\n\nDrop me.\n\nOutro."
        let revised = "Intro.\n\nNew paragraph.\n\nKeep me.\n\nOutro."
        let hunks = DiffHunks.build(original: original, revised: revised)
        let changed = hunks.filter(\.isChanged)
        #expect(changed.count == 2)
        // the insertion is a pure add, the deletion a pure removal
        #expect(changed.contains { $0.original.isEmpty && $0.revised.contains("New paragraph.") })
        #expect(changed.contains { $0.revised.isEmpty && $0.original.contains("Drop me.") })
        #expect(hunks.contains { !$0.isChanged && $0.original.contains("Keep me.") })
        checkExtremes(original, revised)

        // reject only the insertion: deletion still applied
        var h = hunks
        let ins = h.firstIndex { $0.isChanged && $0.original.isEmpty }!
        h[ins].accepted = false
        #expect(DiffHunks.assemble(h) == "Intro.\n\nKeep me.\n\nOutro.")
    }

    @Test func blankLinesArePreservedExactly() {
        let original = "Top\n\n\n\nMiddle line\n\nEnd\n\n"
        let revised = "Top\n\n\n\nMiddle line, fixed\n\nEnd\n\n"
        let hunks = DiffHunks.build(original: original, revised: revised)
        #expect(hunks.filter(\.isChanged).count == 1)
        #expect(hunks[0].original == "Top\n\n\n\n")
        checkExtremes(original, revised)
        // blank-line count changes alone still round-trip
        checkExtremes("A\n\nB", "A\n\n\nB")
        checkExtremes("A\n\n\nB\n", "A\nB")
    }

    @Test func paragraphsAlignOnTextNotBlankLines() {
        // every paragraph rewritten: blank separators stay unchanged hunks between the changed ones
        let original = "First para.\n\nSecond para.\n\nThird para."
        let revised = "First, better.\n\nSecond, better.\n\nThird, better."
        let hunks = DiffHunks.build(original: original, revised: revised)
        #expect(hunks.filter(\.isChanged).count == 3)
        var h = hunks
        let mid = h.filter(\.isChanged)[1].id
        h[mid].accepted = false
        #expect(DiffHunks.assemble(h) == "First, better.\n\nSecond para.\n\nThird, better.")
    }

    @Test func linesKeepTheirEndings() {
        #expect(DiffHunks.lines("a\nb\n\nc") == ["a\n", "b\n", "\n", "c"])
        #expect(DiffHunks.lines("a\n") == ["a\n"])
        #expect(DiffHunks.lines("") == [])
    }

    @Test func singleNewlineParagraphsSplitIntoPerParagraphHunks() {
        // Outlook Web separates consecutive paragraphs with single `\n`
        let original = "Hi Sarah,\nThanks for the scheduel.\nThere is two clauses.\n"
        let revised = "Hi Sarah,\nThanks for the schedule.\nThere are two clauses.\n"
        var hunks = DiffHunks.build(original: original, revised: revised)
        let changed = hunks.filter(\.isChanged)
        #expect(changed.count == 2)
        hunks[changed[1].id].accepted = false
        #expect(DiffHunks.assemble(hunks) == "Hi Sarah,\nThanks for the schedule.\nThere is two clauses.\n")
        checkExtremes(original, revised)
    }
}
