import Testing
import Foundation
@testable import LensCore

/// Port of Bansho's `Tests/test_text_table.py` (Detect, Normalize, Formats; the CLI part is not ported).
@Suite struct TextTableTests {
    static let sample = "Name\tPoints\nA|b\t5\n<x>\t12\n"

    @Test func tabKeepsEmptyCells() {
        let t = TextTable.parse("Name\tStatus\tOwner\nDocs\t\tLee\n")
        #expect(t.delimiter == "tab")
        #expect(t.header == ["Name", "Status", "Owner"])
        #expect(t.rows == [["Docs", "", "Lee"]])
    }
    @Test func markdownPipeTable() {
        let t = TextTable.parse("| Name | Status |\n|------|:------:|\n| a | b \\| c |\n")
        #expect(t.delimiter == "pipe")
        #expect(t.rows == [["a", "b | c"]])
        #expect(t.warnings.contains("dropped 1 separator row"))
    }
    @Test func colonIgnoresTimesAndUrls() {
        let t = TextTable.parse("Field: Value\nDue: 10:30 today\nLink: https://a.b/c\n")
        #expect(t.delimiter == "colon")
        #expect(t.rows == [["Due", "10:30 today"], ["Link", "https://a.b/c"]])
    }
    @Test func dashRuns() {
        let t = TextTable.parse("Item —— Cost\nCoffee —— 3.50\n————————\nBagel -- 2.25\n")
        #expect(t.delimiter == "dashes")
        #expect(t.rows == [["Coffee", "3.50"], ["Bagel", "2.25"]])
    }
    @Test func multiSpaceColumns() {
        let t = TextTable.parse("Name      Status        Owner\nLogin     In Progress   Dan\n")
        #expect(t.delimiter == "spaces")
        #expect(t.rows == [["Login", "In Progress", "Dan"]])
    }
    @Test func consistencyBeatsFrequency() {
        #expect(TextTable.parse("Name\tNotes\nA\tred, green, blue, cyan\nB\tone\nC\tx, y\n").delimiter == "tab")
    }
    @Test func csvQuoting() {
        let t = TextTable.parse("name,desc\n\"Widget, large\",big\n")
        #expect(t.delimiter == "comma")
        #expect(t.rows == [["Widget, large", "big"]])
    }
    @Test func proseIsOneColumn() {
        let t = TextTable.parse("Just a sentence.\nAnd another, with a comma.\n")
        #expect(t.delimiter == nil)
        #expect(t.columns == 1)
    }
    @Test func forcedDelimiter() {
        #expect(TextTable.parse("a b c\nd e f\n", delimiter: "space").header == ["a", "b", "c"])
    }
    @Test func raggedRowsPadAndFold() {
        let t = TextTable.parse("A\tB\tC\n1\t2\n3\t4\t5\t6\n7\t8\t9\n")
        #expect(t.rows == [["1", "2", ""], ["3", "4", "5 6"], ["7", "8", "9"]])
        #expect(t.warnings.contains { $0.contains("padded") })
        #expect(t.warnings.contains { $0.contains("joined") })
    }
    @Test func ocrNoise() {
        let t = TextTable.parse("\u{FEFF}Name \tOwner  \r\n\r\nA\u{200B}\t  Dan   Baker\r\n")
        #expect(t.header == ["Name", "Owner"])
        #expect(t.rows == [["A", "Dan Baker"]])
    }
    @Test func noHeader() {
        let t = TextTable.parse("1\t2\n3\t4\n", hasHeader: false)
        #expect(t.header == ["Column 1", "Column 2"])
        #expect(t.rows.count == 2)
    }
    @Test func emptyInput() {
        let t = TextTable.parse("  \n\n")
        #expect(t.isEmpty)
        #expect(TextTable.render(t, .outlook) == "")
    }
    @Test func ruleRows() {
        for s in ["---", "|---|:--:|", "+----+----+", "======", "——————", "-----"] { #expect(TextTable.isRuleRow(s), "\(s)") }
        for s in ["a---b", "--", "| a | b |", "Total —— 5"] { #expect(!TextTable.isRuleRow(s), "\(s)") }
    }

    @Test func everyFormatRenders() {
        let t = TextTable.parse(Self.sample)
        for f in TextTable.Format.allCases { #expect(!TextTable.render(t, f).isEmpty, "\(f)") }
        #expect(TextTable.Format.outlook.fallback == .markdown)
    }
    @Test func markdownEscapesAndAlignsNumbers() {
        let md = TextTable.render(TextTable.parse(Self.sample), .markdown).components(separatedBy: "\n")
        #expect(md[0] == "| Name | Points |")
        #expect(md[1] == "| ---- | -----: |")
        #expect(md[2] == "| A\\|b |      5 |")
    }
    @Test func outlookIsInlineStyledAndEscaped() {
        let h = TextTable.render(TextTable.parse(Self.sample), .outlook)
        #expect(h.contains("<meta charset=\"utf-8\">"))
        #expect(h.contains("&lt;x&gt;"))
        #expect(!h.contains("<style") && !h.contains("class="))
        #expect(h.components(separatedBy: "<th style=").count - 1 == 2)
        #expect(h.contains("text-align:right"))
    }
    @Test func tsvCsvGridJira() {
        let t = TextTable.parse(Self.sample)
        #expect(TextTable.render(t, .tsv) == "Name\tPoints\nA|b\t5\n<x>\t12\n")
        #expect(TextTable.render(t, .csv).components(separatedBy: "\n")[1] == "A|b,5")
        #expect(TextTable.render(t, .grid).hasPrefix("+------+--------+\n| Name | Points |"))
        #expect(TextTable.render(t, .jira).components(separatedBy: "\n")[1] == "|A\\|b|5|")
    }
    @Test func savePath() {
        #expect(TextTable.savePath(dir: "/tmp/x/", stamp: "1") == "/tmp/x/table-1.md")
    }
    @Test func looksLikeTable() {
        #expect(TextTable.looksLikeTable("Name\tPoints\nA\t5\nB\t12\n"))
        #expect(TextTable.looksLikeTable("| a | b |\n|---|---|\n| 1 | 2 |"))
        #expect(TextTable.looksLikeTable("a,b\n1,2\n3,4"))
        #expect(!TextTable.looksLikeTable("Just one line\twith a tab"), "one line is not a table")
        #expect(!TextTable.looksLikeTable("Hi Dan,\n\nThanks for the quick reply. See you Monday."), "prose")
        #expect(!TextTable.looksLikeTable("one two\nthree four"), "a lone space never counts")
        #expect(!TextTable.looksLikeTable(""))
    }
}
