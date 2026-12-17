import Foundation
import Testing
@testable import LensCore

@Suite struct PreviewFindTests {
    @Test func caseInsensitiveMatchesAndCounter() {
        let f = PreviewFind(text: "Id id ID iD x", query: "id")
        #expect(f.count == 4 && f.current == 0 && f.counter == "1 / 4")
        #expect(f.offsets == [0..<2, 3..<5, 6..<8, 9..<11])
    }
    @Test func emptyQueryAndZeroMatches() {
        #expect(PreviewFind(text: "abc", query: "").counter == "" && PreviewFind(text: "abc", query: "").count == 0)
        let none = PreviewFind(text: "abc", query: "zz")
        #expect(none.counter == "0 matches" && none.currentRange == nil && none.currentLine == nil)
        var n = none; n.next(); n.previous()
        #expect(n.current == 0, "no crash, no movement on zero matches")
        #expect(PreviewFind(text: "", query: "a").counter == "0 matches")
    }
    @Test func nextAndPreviousWrap() {
        var f = PreviewFind(text: "a a a", query: "a")
        f.previous(); #expect(f.current == 2 && f.counter == "3 / 3")
        f.next(); #expect(f.current == 0)
        f.next(); f.next(); #expect(f.current == 2)
        f.next(); #expect(f.current == 0)
    }
    @Test func newQueryJumpsToFirstMatchAndMatchesDoNotOverlap() {
        var f = PreviewFind(text: "aaaa bb", query: "a")
        f.next(); f.next()
        f.setQuery("aa"); #expect(f.count == 2 && f.current == 0)
        f.setQuery("bb"); #expect(f.count == 1 && f.counter == "1 / 1")
    }
    @Test func textChangeKeepsTheCurrentMatchWhenItStillExists() {
        var f = PreviewFind(text: "a a a", query: "a")
        f.next(); f.next()
        f.setText("a a"); #expect(f.current == 1 && f.count == 2)
    }
    @Test func currentLineAndSegments() {
        var f = PreviewFind(text: "{\n  \"id\": 1,\n  \"name\": \"id\"\n}", query: "id")
        #expect(f.currentLine == 1)
        f.next(); #expect(f.currentLine == 2)
        // line 2 starts after "{\n" (2) + `  "id": 1,\n` (11) = 13
        let m = f.matches(segmentStart: 13, length: 14)
        #expect(m.count == 1 && m[0].index == 1)
    }
    @Test func bucketsMapMatchesOntoLinesAndCells() {
        let text = "ab\nxab\n\nab ab"
        var f = PreviewFind(text: text, query: "ab")
        let b = f.buckets(segmentLengths: text.split(separator: "\n", omittingEmptySubsequences: false).map(\.count))
        #expect(b.count == 4 && b[0].map(\.index) == [0] && b[1].map(\.index) == [1] && b[2].isEmpty && b[3].map(\.index) == [2, 3])
        #expect(b[1][0].range == 1..<3 && b[3][1].range == 3..<5)
        f.select(99); #expect(f.current == 3); f.select(-4); #expect(f.current == 0)
    }
    @Test func keysWorkTheSameInEverySurface() {
        func k(_ c: String, _ code: UInt16, cmd: Bool = false, ctrl: Bool = false, shift: Bool = false) -> KeyStroke { KeyStroke(keyCode: code, characters: c, cmd: cmd, ctrl: ctrl, shift: shift) }
        #expect(FormatPreviewKey.intent(k("f", 3, cmd: true), findOpen: false, saveOpen: false) == .openFind)
        #expect(FormatPreviewKey.intent(k("\u{06}", 3, ctrl: true), findOpen: false, saveOpen: false) == .openFind)
        #expect(FormatPreviewKey.intent(k("\r", 36), findOpen: false, saveOpen: false) == nil, "⏎ is the box's own while Find is closed")
        #expect(FormatPreviewKey.intent(k("\r", 36), findOpen: true, saveOpen: false) == .findNext)
        #expect(FormatPreviewKey.intent(k("\r", 36, shift: true), findOpen: true, saveOpen: false) == .findPrevious)
        #expect(FormatPreviewKey.intent(k("g", 5, cmd: true), findOpen: true, saveOpen: false) == .findNext)
        #expect(FormatPreviewKey.intent(k("g", 5, cmd: true, shift: true), findOpen: true, saveOpen: false) == .findPrevious)
        #expect(FormatPreviewKey.intent(k("g", 5, cmd: true), findOpen: false, saveOpen: false) == nil, "⌘G stays To Grep's chip")
        #expect(FormatPreviewKey.intent(k("\u{1b}", 53), findOpen: true, saveOpen: false) == .closeFind)
        #expect(FormatPreviewKey.intent(k("\u{1b}", 53), findOpen: false, saveOpen: false) == nil)
        #expect(FormatPreviewKey.intent(k("s", 1, cmd: true), findOpen: false, saveOpen: false) == .openSave)
        #expect(FormatPreviewKey.intent(k("s", 1, cmd: true), findOpen: false, saveOpen: true) == .confirmSave)
        #expect(FormatPreviewKey.intent(k("\r", 36), findOpen: false, saveOpen: true) == .confirmSave)
        #expect(FormatPreviewKey.intent(k("\u{1b}", 53), findOpen: true, saveOpen: true) == .cancelSave)
        #expect(FormatPreviewKey.intent(k("a", 0), findOpen: false, saveOpen: true) == nil, "typing a name is not ours")
    }
}

@Suite struct FormatSaveNameTests {
    private let date = Date(timeIntervalSince1970: 1_797_175_094)   // fixed instant; the stamp is local time, so compare the shape
    @Test func defaultNamePerMode() {
        let json = FormatSaveName.defaultName(mode: .prettyPrint, contents: "{\"a\":1}", date: date)
        #expect(json.hasPrefix("pretty-") && json.hasSuffix(".json"))
        #expect(json.range(of: #"^pretty-\d{4}-\d{2}-\d{2}-\d{6}\.json$"#, options: .regularExpression) != nil)
        #expect(FormatSaveName.defaultName(mode: .prettyPrint, contents: "<a/>", date: date).hasSuffix(".xml"))
        #expect(FormatSaveName.defaultName(mode: .prettyPrint, contents: "plain", date: date).hasSuffix(".txt"))
        #expect(FormatSaveName.defaultName(mode: .table, contents: "", date: date).hasPrefix("table-") && FormatSaveName.defaultName(mode: .table, contents: "", date: date).hasSuffix(".md"))
        #expect(FormatSaveName.defaultName(mode: .toGrep, contents: "", date: date).hasPrefix("grep-") && FormatSaveName.defaultName(mode: .toGrep, contents: "", date: date).hasSuffix(".txt"))
        #expect(FormatSaveName.defaultName(mode: .toSQL, contents: "", date: date).hasPrefix("sql-") && FormatSaveName.defaultName(mode: .toSQL, contents: "", date: date).hasSuffix(".sql"))
        #expect(FormatSaveName.defaultName(mode: .timestamp, contents: "", date: date).hasPrefix("timestamp-") && FormatSaveName.defaultName(mode: .timestamp, contents: "", date: date).hasSuffix(".sql"))
    }
    @Test func overrideKeepsOrHonoursTheExtension() {
        let d = "pretty-2026-12-13-153814.json"
        #expect(FormatSaveName.resolve(typed: d, default: d) == .ok(d))
        #expect(FormatSaveName.resolve(typed: "", default: d) == .ok(d), "an emptied box saves under the default")
        #expect(FormatSaveName.resolve(typed: "orders", default: d) == .ok("orders.json"))
        #expect(FormatSaveName.resolve(typed: "  orders  ", default: d) == .ok("orders.json"))
        #expect(FormatSaveName.resolve(typed: "orders.txt", default: d) == .ok("orders.txt"))
        #expect(FormatSaveName.resolve(typed: ".env", default: d) == .ok(".env"))
        if case .invalid = FormatSaveName.resolve(typed: "a/b", default: d) {} else { Issue.record("a slash is refused") }
        if case .invalid = FormatSaveName.resolve(typed: "..", default: d) {} else { Issue.record(".. is refused") }
    }
    @Test func tildeAndStem() {
        #expect(FormatSaveName.tilde(NSHomeDirectory() + "/Documents") == "~/Documents" && FormatSaveName.tilde("/tmp") == "/tmp")
        #expect(RecentRename.stemRange("pretty-2026-12-13-153814.json").length == "pretty-2026-12-13-153814".count)
    }
}
