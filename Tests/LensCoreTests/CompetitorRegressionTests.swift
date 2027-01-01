import CoreGraphics
import Foundation
import Testing
@testable import LensCore

/// Regression armor built from bugs other writing / palette tools shipped and then fixed (LanguageTool, Grammarly, Raycast). Each group names the source; a test here must keep passing forever.
@Suite("Competitor regressions")
struct CompetitorRegressionTests {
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
