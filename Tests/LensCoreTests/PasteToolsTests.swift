import Testing
import Foundation
@testable import LensCore

@Suite struct PasteToolsTests {
    func tmp() -> String {
        let d = NSTemporaryDirectory() + "lens-pt-" + UUID().uuidString
        try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        return d
    }
    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ mi: Int = 5, _ s: Int = 7) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: mi, second: s))!
    }

    @Test func runIDsRoundTrip() {
        for t in PasteTool.allCases { #expect(PasteTool.tool(ofRun: t.run) == t) }
        #expect(PasteTool.tool(ofRun: "lens:bansho:filefast") == nil)
        #expect(PasteTool.tool(ofRun: "lens:tool:nope") == nil)
    }
    @Test func saveDirSetting() {
        let t: [String: [String: TOMLValue]] = ["filefast": ["save-dir": .string("~/notes")], "text-table": ["save-dir": .string("  ")]]
        #expect(PasteTool.createFile.saveDir(t) == NSHomeDirectory() + "/notes")
        #expect(PasteTool.createFile.saveDir([:]) == NSHomeDirectory() + "/Downloads/Lens", "Create File: ~/Downloads/Lens/<date>, never /tmp (macOS clears it)")
        #expect(PasteTool.formatText.saveDir(t) == FileFast.datedDir(root: NSHomeDirectory() + "/Downloads/Lens"), "Format Text saves per mode: FormatTextMode.saveDir")
    }

    @Test func defaultSaveFolderIsDownloadsLensDatedNotTmpDocumentsOrDesktop() throws {
        let d = date(2026, 12, 22)
        let dir = FileFast.datedDir(root: FileFast.downloadsRoot, date: d)
        #expect(dir == NSHomeDirectory() + "/Downloads/Lens/2026_12_22")
        for bad in ["/tmp", "/Documents", "/Desktop"] { #expect(!FileFast.downloadsRoot.contains(bad)) }
        for m in FormatTextMode.allCases {
            #expect(m.saveDir([:]).hasPrefix(NSHomeDirectory() + "/Downloads/Lens/"), "\(m): default folder")
        }
        // the folder is created when needed, under a root that does not exist yet
        let root = tmp() + "/Downloads/Lens"
        let p = try FileFast.save(name: "a.txt", contents: "x", root: root, date: d)
        #expect(p == root + "/2026_12_22/a.txt" && FileManager.default.fileExists(atPath: p))
        let pp = try PrettyPrint.save("{}", dir: root + "/2026_12_22/new", date: d)
        #expect(FileManager.default.fileExists(atPath: pp))
        #expect(TextTable.savePath(dir: "", stamp: "1") == FileFast.datedDir(root: FileFast.downloadsRoot) + "/table-1.md")
    }

    @Test func createFileDatedFolderAndNames() throws {
        let root = tmp()
        let d = date(2026, 12, 11)
        #expect(FileFast.datedDir(root: root + "/", date: d) == root + "/2026_12_11")
        #expect(FileFast.defaultName(d) == "note-090507.txt")
        #expect(FileFast.cleanName("../etc/x.txt", date: d) == "-etc-x.txt")
        #expect(FileFast.cleanName("  ", date: d) == "note-090507.txt")
        let a = try FileFast.save(name: "report.txt", contents: "one", root: root, date: d)
        #expect(a == root + "/2026_12_11/report.txt")
        #expect(try FileFast.save(name: "report.txt", contents: "one", root: root, date: d) == a, "same contents rewrite the same file")
        let b = try FileFast.save(name: "report.txt", contents: "two", root: root, date: d)
        #expect(b.hasSuffix("/report-2.txt"))
        #expect(try String(contentsOfFile: a, encoding: .utf8) == "one")
        let c = try FileFast.save(name: "Makefile", contents: "x", root: root, date: d)
        let c2 = try FileFast.save(name: "Makefile", contents: "y", root: root, date: d)
        #expect(c.hasSuffix("/Makefile") && c2.hasSuffix("/Makefile-2"))
    }

    @Test func prettyKindExtAndPath() throws {
        #expect(PrettyPrint.ext(" {\"a\":1}") == "json" && PrettyPrint.ext("[1]") == "json")
        #expect(PrettyPrint.ext("\n<a/>") == "xml" && PrettyPrint.ext("hello") == "txt" && PrettyPrint.ext("") == "txt")
        let root = tmp()
        let p = PrettyPrint.savePath(dir: root + "/", contents: "{}", date: date(2026, 12, 11))
        #expect(p == root + "/prettyprint-20261211-090507.json")
        let saved = try PrettyPrint.save("{}", dir: root + "/sub", date: date(2026, 12, 11))
        #expect(FileManager.default.fileExists(atPath: saved))
    }
    @Test func foundationJSONFallback() {
        #expect(PrettyPrint.foundationJSON("{\"b\":1,\"a\":\"x/y\"}") == "{\n  \"a\" : \"x/y\",\n  \"b\" : 1\n}\n")
        #expect(PrettyPrint.foundationJSON("{oops") == nil)
    }
    func words(_ s: String, _ spans: [PrettyPrint.Span]) -> [String] {
        spans.map { "\($0.token):" + (s as NSString).substring(with: $0.range) }
    }
    @Test func jsonHighlight() {
        let s = "{\n  \"k\": [1, -2.5e3, true, null, \"v\\\"q\"]\n}"
        #expect(words(s, PrettyPrint.highlight(s)) == ["punct:{", "key:\"k\"", "punct::", "punct:[", "number:1", "punct:,", "number:-2.5e3", "punct:,",
                                                       "literal:true", "punct:,", "literal:null", "punct:,", "string:\"v\\\"q\"", "punct:]", "punct:}"])
    }
    @Test func xmlHighlight() {
        let s = "<?xml version=\"1.0\"?><a id='1'><!-- c --><b/>t</a>"
        let w = words(s, PrettyPrint.highlight(s))
        #expect(w == ["tag:<?xml", "attribute:version", "string:\"1.0\"", "tag:?>", "tag:<a", "attribute:id", "string:'1'", "tag:>",
                      "comment:<!-- c -->", "tag:<b", "tag:/>", "tag:</a", "tag:>"])
    }
    @Test func plainTextHasNoSpans() { #expect(PrettyPrint.highlight("hello {not json").isEmpty) }

    // MARK: Find Window
    typealias W = FindWindow.RawWindow
    @Test func candidatesMergeByPidAndSkipSelf() {
        let ws = [
            W(pid: 50, owner: "Lens", title: "me", width: 700, height: 400),
            W(pid: 10, owner: "Ghostty", title: "zsh", x: 0, y: 0, width: 800, height: 600),
            W(pid: 20, owner: "Orphan", title: "", layer: 3, alpha: 0, x: 100, y: 100, width: 28, height: 40),
            W(pid: 30, owner: "Dock", width: 50, height: 50),
            W(pid: 40, owner: "Clock", layer: 25, y: 5, width: 60, height: 20),
        ]
        let c = FindWindow.candidates(windows: ws, mouse: (110, 110), focused: (10, "Ghostty"), front: (50, "Lens"), exclude: 50) { $0 == 20 ? ["not an app"] : [] }
        #expect(c.map(\.pid) == [10, 20], "pointer rows first, in window order; the menu-bar item and Lens itself stay out")
        #expect(c.first { $0.pid == 20 }?.kind == .underPointer)
        #expect(c.first { $0.pid == 20 }?.note == "invisible, layer 3, not an app")
        #expect(c.first { $0.pid == 10 }?.kind == .underPointer, "pointer beats focused")
        #expect(c.first { $0.pid == 10 }?.title == "zsh")
        #expect(!c.contains { $0.pid == 50 || $0.pid == 30 })
    }
    @Test func menuBarItemsStayOut() {
        let ws = [W(pid: 40, owner: "Clock", layer: 25, y: 5, width: 60, height: 20)]
        #expect(FindWindow.candidates(windows: ws, mouse: (900, 900), focused: nil, front: nil, exclude: 1).isEmpty)
    }
    @Test func theRowSaysItQuitsTheWholeApp() {
        #expect(FindWindow.title == "Quit a Stuck App" && PasteTool.findWindow.title == "Quit a Stuck App")
        #expect(FindWindow.detail == "point at its window; quits the whole app")
        let row = ToolRows.rows[4]
        #expect(row.title == "Quit a Stuck App" && row.detail == FindWindow.detail && row.tool == .findWindow, "Tools row 5")
        #expect(row.keywords.contains("find window") && row.keywords.contains("kill"))
        #expect(ToolRows.detail(id: "tool-find-window") == FindWindow.detail)
        let c = FindWindow.Candidate(kind: .underPointer, pid: 7, app: "Pages", title: "", size: "", note: "")
        #expect(FindWindow.confirm(c) == "Quit all of Pages (pid 7)?")
        #expect(!PasteTool.findWindow.footer.contains("Kill") && PasteTool.findWindow.footer.contains("Quit"))
    }
    @Test func refusals() {
        #expect(FindWindow.refusal(pid: 1, own: 9) != nil && FindWindow.refusal(pid: 9, own: 9) != nil && FindWindow.refusal(pid: 10, own: 9) == nil)
        #expect(FindWindow.countdown(2) == "Point at the window: 2 s")
    }
}

@Suite struct FormatTextTests {
    @Test func modesTabOrderAndWrap() {
        #expect(FormatTextMode.allCases.map(\.title) == ["Pretty Print", "Table", "To Grep", "To SQL", "Timestamp"])
        #expect(FormatTextMode.allCases.map(\.rawValue) == ["pretty-print", "table", "to-grep", "to-sql", "timestamp"])
        #expect(FormatTextMode.prettyPrint.next == .table && FormatTextMode.toSQL.next == .timestamp && FormatTextMode.timestamp.next == .prettyPrint)
        #expect(FormatTextMode.prettyPrint.previous == .timestamp && FormatTextMode.table.previous == .prettyPrint)
        #expect(FormatTextMode.mode(digit: 1) == .prettyPrint && FormatTextMode.mode(digit: 4) == .toSQL && FormatTextMode.mode(digit: 5) == .timestamp)
        #expect(FormatTextMode.mode(digit: 0) == nil && FormatTextMode.mode(digit: 6) == nil)
        #expect(FormatTextMode.stripTitle == "Pretty Print · Table · To Grep · To SQL · Timestamp")
    }

    @Test func rowIsOneFormatTextRowWithKeywords() {
        let a = ToolRows.actions(for: .tools, rex: true)
        let f = a.first { $0.title == "Format Text" }!
        #expect(f.id == "tool-format-text" && f.run == "lens:tool:format-text" && f.icon == "text.alignleft")
        #expect(ToolRows.detail(id: f.id) == "Pretty Print · Table · To Grep · To SQL · Timestamp")
        #expect(PasteTool.tool(ofRun: f.run) == .formatText)
        #expect(!a.contains { $0.title == "Pretty Print" || $0.title == "Text to Table" })
        for q in ["format", "pretty", "json", "xml", "table", "grep", "sql", "in", "timestamp", "trunc", "interval", "between"] {
            let items = a.map { PaletteItem(action: $0, entity: nil, score: 0) }
            #expect(ActionMatcher.filter(items, query: q).contains { $0.title == "Format Text" }, "`\(q)` finds Format Text")
        }
    }

    @Test func keysAreDocumentedAndNeverShadowQuit() {
        let keys = LensKeys.table.filter { $0.scope == "tool" }.map(\.keys)
        for k in ["⌘G", "⌘I", "⌘'", "⌘F  ⌃F", "⇧Tab", "Tab"] { #expect(keys.contains(k), Comment(rawValue: "\(k) is on the key sheet")) }
        #expect(!keys.contains("⌘Q"))
        for m in FormatTextMode.allCases {   // docs/RAYCAST-UI-PRINCIPLES.md §1: four quiet anchors
            #expect(m.footer.hasSuffix("⌘S Save   ⌘F Find   Tab Mode") && m.footer.hasPrefix("⌘⏎ Copy") && !m.footer.contains("⌘1") && m.footer.components(separatedBy: "   ").count == 4)
        }
        #expect(FormatTextMode.table.footer.hasPrefix("⌘⏎ Copy for Outlook") && FormatTextMode.prettyPrint.footer.hasPrefix("⌘⏎ Copy & close"))
        #expect(FormatTextMode.allCases.allSatisfy { !$0.footer.contains("⌘Q") })
    }

    @Test func eachToolSheetShowsItsOwnKeys() {
        #expect(PasteTool.createFile.keyScope == .createFile && PasteTool.formatText.keyScope == .tool && PasteTool.findWindow.keyScope == .findWindow)
        let create = LensKeys.rows(for: .createFile).map(\.keys), find = LensKeys.rows(for: .findWindow).map(\.keys)
        #expect(!create.contains("⌘G") && !create.contains("⌘F  ⌃F"), "Create File's sheet has no Format Text keys")
        #expect(find.contains("⌘R") && find.contains("Esc"))
        #expect(LensKeys.rows(for: .grammarFast).map(\.keys).contains("Tab  ⇧Tab"))
        #expect(LensKeys.rows(for: .grammarFast).map(\.keys).contains("⌃C  ⌘⇧C") && LensKeys.rows(for: .grammarFast).map(\.keys).contains("⌘P"))
        let tools = LensKeys.rows(for: .tools).map(\.does).joined()
        #expect(tools.contains("3 Format Text") && tools.contains("4 File Sets") && tools.contains("5 Quit a Stuck App") && tools.contains("7 Chrome Tabs & Bookmarks") && tools.contains("Pane Shot") && !tools.contains("7 Pane Shot"))
    }

    @Test func filterPicksTheMode() {
        #expect(FormatTextMode.mode(forQuery: "grep") == .toGrep)
        #expect(FormatTextMode.mode(forQuery: "to SQL") == .toSQL)
        #expect(FormatTextMode.mode(forQuery: "table") == .table)
        for q in ["pretty", "json", "xml"] { #expect(FormatTextMode.mode(forQuery: q) == .prettyPrint) }
        for q in ["timestamp", "trunc", "interval", "between", "sql time"] { #expect(FormatTextMode.mode(forQuery: q) == .timestamp) }
        #expect(FormatTextMode.mode(forQuery: "") == nil && FormatTextMode.mode(forQuery: "in") == nil && FormatTextMode.mode(forQuery: "format") == nil)
        // the filter beats the clipboard
        #expect(FormatTextMode.initial(query: "sql", clipboard: "{\"a\":1}") == .toSQL)
        #expect(FormatTextMode.initial(query: "trunc", clipboard: "{\"a\":1}") == .timestamp)
    }

    @Test func autoDetectSmartBranches() {
        #expect(FormatTextMode.autoDetect(clipboard: "2026-12-17 15:48:25.123") == .timestamp, "SQL timestamp")
        #expect(FormatTextMode.autoDetect(clipboard: "2026-12-17T15:48:25.123Z") == .timestamp, "ISO-8601 timestamp")
        #expect(FormatTextMode.autoDetect(clipboard: "2026-12-17") == .timestamp, "date-only auto-detects Timestamp")
        #expect(FormatTextMode.autoDetect(clipboard: "1001\n1002\n1003") == .toSQL, "numbers list")
        #expect(FormatTextMode.autoDetect(clipboard: "12, 34, 56") == .toSQL)
        #expect(FormatTextMode.autoDetect(clipboard: "42") == .prettyPrint, "one number is not a list")
        #expect(FormatTextMode.autoDetect(clipboard: "web-01\nweb-02\ndb-01") == .toGrep, "ids / hosts")
        #expect(FormatTextMode.autoDetect(clipboard: "a.txt\nb.txt") == .toGrep)
        #expect(FormatTextMode.autoDetect(clipboard: "This is a sentence.\nAnd another one.") == .prettyPrint, "prose")
        #expect(FormatTextMode.autoDetect(clipboard: "one two three four\nfive six") == .prettyPrint, "a line with > 3 words")
        #expect(FormatTextMode.autoDetect(clipboard: String(repeating: "x", count: 60) + "\nshort") == .prettyPrint, "a line over 48 chars")
        #expect(FormatTextMode.autoDetect(clipboard: "{\"a\":1}") == .prettyPrint)
        #expect(FormatTextMode.autoDetect(clipboard: "<a><b/></a>") == .prettyPrint)
        #expect(FormatTextMode.autoDetect(clipboard: "id\tname\n1\tAda\n2\tBob") == .table, "TSV beats numbers")
        #expect(FormatTextMode.autoDetect(clipboard: "id,name\n1,Ada\n2,Bob") == .table, "CSV")
        #expect(FormatTextMode.initial(query: "grep", clipboard: "1\n2\n3") == .toGrep, "the filter still wins")
        #expect(FormatTextMode.initial(query: "", clipboard: "1\n2\n3") == .toSQL)
    }

    @Test func autoDetectFromTheClipboard() {
        #expect(FormatTextMode.autoDetect(clipboard: "{\"a\":1}") == .prettyPrint)
        #expect(FormatTextMode.autoDetect(clipboard: "  [1,2]") == .prettyPrint)
        #expect(FormatTextMode.autoDetect(clipboard: "<a><b/></a>") == .prettyPrint)
        #expect(FormatTextMode.autoDetect(clipboard: "Name\tPoints\nAda\t5\nBob\t12\n") == .table)
        #expect(FormatTextMode.autoDetect(clipboard: "") == .prettyPrint)
        #expect(FormatTextMode.autoDetect(clipboard: "foo bar baz") == .prettyPrint, "arbitrary text lands on tab 1")
        #expect(FormatTextMode.initial(query: "", clipboard: "Name\tPoints\nAda\t5\n") == .table)
    }

    @Test func saveDirsKeepTheOldSettings() {
        let t: [String: [String: TOMLValue]] = ["prettyprint": ["save-dir": .string("~/pp")], "text-table": ["save-dir": .string("/var/tt")]]
        #expect(FormatTextMode.prettyPrint.saveDir(t) == NSHomeDirectory() + "/pp")
        #expect(FormatTextMode.toGrep.saveDir(t) == NSHomeDirectory() + "/pp" && FormatTextMode.toSQL.saveDir(t) == NSHomeDirectory() + "/pp")
        #expect(FormatTextMode.table.saveDir(t) == "/var/tt")
        let dated = FileFast.datedDir(root: NSHomeDirectory() + "/Downloads/Lens")
        #expect(FormatTextMode.prettyPrint.saveDir([:]) == dated && FormatTextMode.toGrep.saveDir([:]) == dated)
        #expect(FormatTextMode.table.saveDir([:]) == dated)
        let d = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9, minute: 5, second: 7))!
        #expect(FormatTextMode.toGrep.listSavePath(dir: "/tmp/", date: d) == "/tmp/to-grep-20261213-090507.txt")
        #expect(FormatTextMode.toSQL.listSavePath(dir: "/tmp", date: d) == "/tmp/to-sql-20261213-090507.sql")
        #expect(FormatTextMode.timestamp.listSavePath(dir: "/tmp", date: d) == "/tmp/timestamp-20261213-090507.sql")
    }

    // MARK: To Grep

    @Test func grepJoinsAndWraps() {
        let r = FormatText.toGrep("foo bar\nbaz\t qux  ")
        #expect(r.output == "grep -E 'foo|bar|baz|qux'" && r.count == 4 && r.dupesRemoved == 0)
        #expect(FormatText.toGrep("12345\n67890", wrapCommand: false).output == "12345|67890")
    }
    @Test func grepDedupesInFirstSeenOrder() {
        let r = FormatText.toGrep("b a b c a b", wrapCommand: false)
        #expect(r.output == "b|a|c" && r.count == 3 && r.dupesRemoved == 3)
        let k = FormatText.toGrep("b a b", wrapCommand: false, dedupe: false)
        #expect(k.output == "b|a|b" && k.count == 3 && k.dupesRemoved == 0)
    }
    @Test func grepEmptyAndShellQuoting() {
        for e in ["", "  \n\t "] { let r = FormatText.toGrep(e); #expect(r.output == "" && r.count == 0) }
        #expect(FormatText.toGrep("it's ok", wrapCommand: true).output == "grep -E 'it'\\''s|ok'")
        // raw by default: a dot or bracket is the user's regex
        #expect(FormatText.toGrep("10.0.0.1 err[1]", wrapCommand: false).output == "10.0.0.1|err[1]")
        #expect(FormatText.toGrep("10.0.0.1 err[1]", wrapCommand: false, escapeRegex: true).output == "10\\.0\\.0\\.1|err\\[1\\]")
    }

    @Test func grepStripsPriorDelimiters() {
        #expect(FormatText.toGrep("101, 102; 103 | 104", wrapCommand: false).output == "101|102|103|104")
        #expect(FormatText.toGrep("- prod-web1\n- prod-web2\n• prod-web3", wrapCommand: false).output == "prod-web1|prod-web2|prod-web3")
        #expect(FormatText.toGrep("('alpha', 'beta')", wrapCommand: false).output == "alpha|beta")
    }

    // MARK: To SQL

    @Test func sqlDefaultsToQuotedForBulletproofNumbers() {
        let r = FormatText.toSQL("101\n102\n103")
        #expect(r.output == "IN ('101', '102', '103')" && r.count == 3 && r.quoted)
        #expect(FormatText.toSQL("101,102 , 103", includeIN: false).output == "('101', '102', '103')")
        #expect(FormatText.toSQL("- 101\n- 102 | 103; 104").output == "IN ('101', '102', '103', '104')")
        // Auto mode still keeps clean numbers unquoted when explicitly chosen
        #expect(FormatText.toSQL("-5 0 0.5 12.25", quoteMode: .auto).output == "IN (-5, 0, 0.5, 12.25)")
    }
    @Test func sqlLeadingZerosAreStrings() {
        let r = FormatText.toSQL("00123 45", quoteMode: .auto)
        #expect(r.output == "IN ('00123', '45')" && r.quoted, "one non-number quotes them all")
        for t in ["00123", "007", "-007", "01.5", "1.", ".5", "1e5", "+1", "0x1F"] { #expect(!FormatText.isCleanNumber(t), Comment(rawValue: t)) }
        for t in ["0", "0.5", "-0.25", "10", "9007199254740993"] { #expect(FormatText.isCleanNumber(t), Comment(rawValue: t)) }
    }
    @Test func sqlQuotesAndEscapes() {
        let r = FormatText.toSQL("abc def O'Brien")
        #expect(r.output == "IN ('abc', 'def', 'O''Brien')" && r.quoted)
        #expect(FormatText.toSQL("1 2", quoteMode: .quoted).output == "IN ('1', '2')")
        #expect(FormatText.toSQL("abc def", quoteMode: .unquoted, includeIN: false).output == "(abc, def)")
        #expect(FormatText.toSQL("abc", quoteMode: .auto, includeIN: false).output == "('abc')")
    }
    @Test func sqlTokenizesAlreadyQuotedLists() {
        #expect(FormatText.sqlTokens("'123', '456'") == ["123", "456"])
        #expect(FormatText.sqlTokens("\"a\",\"b\"\n\"c\"") == ["a", "b", "c"])
        #expect(FormatText.sqlTokens(" , ,\n''  ") == [])
        #expect(FormatText.toSQL("'123', '456'").output == "IN ('123', '456')")
        #expect(FormatText.toSQL("'123', '456'", quoteMode: .auto).output == "IN (123, 456)")
    }
    @Test func sqlDedupeAndEmpty() {
        let r = FormatText.toSQL("1\n2\n1\n1,3")
        #expect(r.output == "IN ('1', '2', '3')" && r.count == 3 && r.dupesRemoved == 2)
        #expect(FormatText.toSQL("1 1", dedupe: false).output == "IN ('1', '1')")
        let e = FormatText.toSQL("")
        #expect(e.output == "" && e.count == 0 && !e.quoted)
    }
    @Test func quoteModeCycle() {
        #expect(SQLQuoteMode.auto.next == .quoted && SQLQuoteMode.quoted.next == .unquoted && SQLQuoteMode.unquoted.next == .auto)
        #expect(SQLQuoteMode.allCases.map(\.title) == ["Auto", "Quoted", "Unquoted"])
    }

    // MARK: Timestamp

    @Test func timestampSQLWindow() {
        let r = FormatText.timestampSQL("2026-12-17 15:48:25.123")
        #expect(r.parsed == "2026-12-17 15:48:25.123" && r.precision == .timestamp)
        #expect(r.output == "BETWEEN TO_TIMESTAMP('2026-12-17 15:48:25.123', 'YYYY-MM-DD HH24:MI:SS.FF3') - INTERVAL '10' MINUTE\n    AND TO_TIMESTAMP('2026-12-17 15:48:25.123', 'YYYY-MM-DD HH24:MI:SS.FF3') + INTERVAL '10' MINUTE")
        let r30 = FormatText.timestampSQL("2026-12-17T15:48:25.123456Z", interval: .m30)
        #expect(r30.parsed == "2026-12-17 15:48:25.123" && r30.precision == .timestamp)
        #expect(r30.output.contains("- INTERVAL '30' MINUTE") && r30.output.contains("+ INTERVAL '30' MINUTE"))
        let single = FormatText.timestampSQL("2026-12-17 15:48:25", style: .single)
        #expect(single.output == "TO_TIMESTAMP('2026-12-17 15:48:25.000', 'YYYY-MM-DD HH24:MI:SS.FF3')")

        // Date-only (no time precision) switches to ±1 DAY and YYYY-MM-DD
        let d = FormatText.timestampSQL("2026-12-17")
        #expect(d.parsed == "2026-12-17" && d.precision == .dateOnly)
        #expect(d.output == "BETWEEN TO_TIMESTAMP('2026-12-17', 'YYYY-MM-DD') - INTERVAL '1' DAY\n    AND TO_TIMESTAMP('2026-12-17', 'YYYY-MM-DD') + INTERVAL '1' DAY")
        let d7 = FormatText.timestampSQL("2026/12/17", dayInterval: .d7)
        #expect(d7.output.contains("- INTERVAL '7' DAY") && d7.output.contains("+ INTERVAL '7' DAY"))
        #expect(FormatText.timestampSQL("2026-12-17", style: .single).output == "TO_TIMESTAMP('2026-12-17', 'YYYY-MM-DD')")
    }

    @Test func timestampNormalizesFormatsAndLogLines() {
        #expect(FormatText.extractTimestamp("2026/12/17 9:05:07,5") == "2026-12-17 09:05:07.500")
        #expect(FormatText.extractTimestamp("2026-12-17 15:48") == "2026-12-17 15:48:00.000")
        #expect(FormatText.extractTimestamp("[2026-12-17 15:48:25.987] ERROR timeout") == "2026-12-17 15:48:25.987")
        #expect(FormatText.extractTimestamp("2026-12-17") == "2026-12-17")
        #expect(FormatText.extractTimestamp("2026-12-17", requireTime: true) == nil)
        #expect(FormatText.extractTimestamp("not a timestamp") == nil)
        #expect(FormatText.timestampSQL("not a timestamp").output == "")
        #expect(TimestampInterval.m5.next == .m10 && TimestampInterval.m10.next == .m15 && TimestampInterval.m60.next == .m5)
        #expect(TimestampDayInterval.d1.next == .d2 && TimestampDayInterval.d2.next == .d7 && TimestampDayInterval.d30.next == .d1)
    }
}
