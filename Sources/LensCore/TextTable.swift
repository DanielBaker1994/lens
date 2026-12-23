import Foundation

/// Text to Table: OCR / pasted text → a normalized table → Outlook HTML, Markdown, TSV, CSV, grid, Jira, HTML.
/// A Swift port of Bansho's `pylib/text_table` (parse.py, formats.py, cli.py), so Lens needs no Python.
/// Pure and UI-free. Usage: `TextTable.render(TextTable.parse("a\tb\n1\t2"), .markdown)`.
public enum TextTable {
    // MARK: table

    public struct Table: Equatable, Sendable {
        public var header: [String]
        public var rows: [[String]]
        /// `Delimiter.name`, nil = single column
        public var delimiter: String?
        public var delimiterLabel = "none"
        public var warnings: [String] = []

        public static let empty = Table(header: [], rows: [])

        public var columns: Int { header.count }
        public var isEmpty: Bool { header.isEmpty && rows.isEmpty }

        /// Columns whose non-empty body cells all look numeric (right-aligned): `12`, `-3.5`, `1,234`, `$9.99`, `45%`.
        public var numericColumns: [Bool] {
            (0..<columns).map { i in
                let vals = rows.compactMap { i < $0.count && !$0[i].isEmpty ? $0[i] : nil }
                return !vals.isEmpty && vals.allSatisfy { TextTable.numeric.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
            }
        }
    }

    static let numeric = try! NSRegularExpression(pattern: #"^[\(\-+]?[$€£¥]?\s?\d[\d,]*(\.\d+)?\s?[%kKmMbB]?\)?$"#)

    // MARK: cleanup

    static let spaceScalars: Set<Unicode.Scalar> = ["\u{00A0}", "\u{2007}", "\u{202F}", "\u{2009}", "\u{200A}", "\u{2002}", "\u{2003}", "\u{3000}"]
    static let zeroWidth: Set<Unicode.Scalar> = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{FEFF}"]
    /// hyphen, en / em dash, minus, box-drawing horizontals, underscore
    static let dashes = "-‐‑‒–—―−─━┄┅┈┉╌╍═_"
    static let dashClass = "[" + NSRegularExpression.escapedPattern(for: dashes) + "]"
    static let ruleChars: Set<Character> = Set(dashes + "=|+:│┃┼╋╪╫╬├┤┬┴ \t")
    static let ruleRun = try! NSRegularExpression(pattern: "(?:" + dashClass + "|=){3,}")

    /// Whitespace oddities normalized, blank lines dropped (tabs stay: the strongest column signal).
    public static func cleanLines(_ text: String) -> [String] {
        let t = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var scalars = String.UnicodeScalarView()
        for u in t.unicodeScalars where !zeroWidth.contains(u) { scalars.append(spaceScalars.contains(u) ? " " : u) }
        return String(scalars).components(separatedBy: "\n").compactMap { line in
            var l = Substring(line)
            while let last = l.last, last.isWhitespace { l = l.dropLast() }
            return l.trimmingCharacters(in: .whitespaces).isEmpty ? nil : String(l)
        }
    }

    /// A separator row with no content: `|---|:--:|`, `-----`, `——`, `+----+----+`, `=====` (needs a run of 3+).
    public static func isRuleRow(_ line: String) -> Bool {
        let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, ruleRun.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil else { return false }
        return s.allSatisfy { ruleChars.contains($0) }
    }

    // MARK: delimiters

    public struct Delimiter: Sendable {
        public let name: String
        public let label: String
        public let priority: Double
        let split: @Sendable (String) -> [String]
    }

    /// Python's `re.split` for a pattern without groups: keeps empty first / last pieces.
    static func regexSplit(_ rx: NSRegularExpression, _ s: String) -> [String] {
        var out: [String] = []
        var last = s.startIndex
        for m in rx.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let r = Range(m.range, in: s) else { continue }
            out.append(String(s[last..<r.lowerBound]))
            last = r.upperBound
        }
        out.append(String(s[last...]))
        return out
    }

    static func splitter(_ pattern: String) -> @Sendable (String) -> [String] {
        let rx = try! NSRegularExpression(pattern: pattern)
        return { regexSplit(rx, $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    static let pipeRx = try! NSRegularExpression(pattern: #"(?<!\\)\|"#)

    static func splitPipe(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") && !s.hasSuffix("\\|") { s.removeLast() }
        return regexSplit(pipeRx, s).map { $0.replacingOccurrences(of: "\\|", with: "|") }
    }

    /// Python's `csv.reader` for one line (quote `"`, doubled quotes, `skipinitialspace`).
    static func csvRow(_ line: String, sep: Character) -> [String] {
        var fields: [String] = []
        var cur = ""
        var inQuotes = false
        var atStart = true     // at the start of a field
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { cur.append("\""); i += 1 } else { inQuotes = false }
                } else { cur.append(c) }
            } else if c == sep {
                fields.append(cur); cur = ""; atStart = true
            } else if atStart && c == " " {
                // skipinitialspace
            } else if atStart && c == "\"" {
                inQuotes = true; atStart = false
            } else {
                cur.append(c); atStart = false
            }
            i += 1
        }
        fields.append(cur)
        return fields
    }

    static func csvSplitter(_ sep: Character) -> @Sendable (String) -> [String] {
        { csvRow($0.trimmingCharacters(in: .whitespacesAndNewlines), sep: sep) }
    }

    /// An explicit tab beats a pipe beats a comma … beats a run of spaces, which beats a single space.
    public static let delimiters: [Delimiter] = [
        // one tab = one boundary: `a\t\tc` has an empty middle cell
        Delimiter(name: "tab", label: "tab", priority: 1.00, split: { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ")).components(separatedBy: "\t") }),
        Delimiter(name: "pipe", label: "| pipe", priority: 0.95, split: splitPipe),
        // spaced dash runs: `Name —— Value`, `a -- b`
        Delimiter(name: "dashes", label: "— dash run", priority: 0.85, split: splitter(#"\s*"# + dashClass + #"{2,}\s*"#)),
        Delimiter(name: "semicolon", label: "; semicolon", priority: 0.80, split: csvSplitter(";")),
        Delimiter(name: "comma", label: ", comma", priority: 0.75, split: csvSplitter(",")),
        // colon followed by space / end of line: `Owner: Dan`, never `10:30` or `https://`
        Delimiter(name: "colon", label: ": colon", priority: 0.70, split: splitter(#"\s*:(?=\s|$)\s*"#)),
        Delimiter(name: "spaced-dash", label: "spaced dash", priority: 0.60, split: splitter(#"\s+[\-–—•·]\s+"#)),
        Delimiter(name: "spaces", label: "2+ spaces", priority: 0.50, split: splitter(#"\s{2,}"#)),
        Delimiter(name: "space", label: "single space", priority: 0.10, split: splitter(#"\s+"#)),
    ]
    public static var delimiterNames: [String] { delimiters.map(\.name) }
    static let weak: Set<String> = ["comma", "semicolon", "colon", "spaced-dash", "dashes"]

    public struct Score {
        public let delimiter: Delimiter
        public let columns: Int
        public let consistency: Double
        public let coverage: Double
        public let headerFits: Bool
        public let value: Double
    }

    static func stripCells(_ cells: [String]) -> [String] {
        var c = cells.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        while c.count > 1, c.last == "" { c.removeLast() }   // `a, b,`: a trailing empty cell is noise
        return c
    }

    static func score(_ d: Delimiter, _ lines: [String], guardOn: Bool = true) -> Score? {
        let counts = lines.map { stripCells(d.split($0)).count }
        let splitCounts = counts.filter { $0 >= 2 }
        guard !splitCounts.isEmpty else { return nil }
        var freq: [Int: Int] = [:]
        for c in splitCounts { freq[c, default: 0] += 1 }
        let modal = freq.values.max()!
        let columns = freq.filter { $0.value == modal }.keys.max()!   // ties: the larger column count
        let n = Double(lines.count)
        let consistency = Double(counts.filter { $0 == columns }.count) / n
        let coverage = Double(splitCounts.count) / n
        let headerFits = counts[0] == columns
        let value = 0.60 * consistency + 0.25 * coverage + 0.05 * (headerFits ? 1 : 0) + 0.10 * d.priority
        let s = Score(delimiter: d, columns: columns, consistency: consistency, coverage: coverage, headerFits: headerFits, value: value)
        guard guardOn else { return s }
        if d.name == "space" && consistency < 1.0 { return nil }      // a single space only when perfectly regular
        if d.name == "spaces" && consistency < 0.5 { return nil }
        if weak.contains(d.name) && (!headerFits || consistency < 0.5) { return nil }
        return s
    }

    /// The best-scoring delimiter, or nil for single-column input.
    public static func detectDelimiter(_ lines: [String]) -> Score? {
        var best: Score?
        for d in delimiters {
            if let s = score(d, lines), best == nil || s.value > best!.value + 1e-9 { best = s }
        }
        return best
    }

    /// Does this look like a table worth offering a row for (Outlook "Paste clipboard as table")? At least two lines, two
    /// columns, every line split the same way (`consistency` 1), a clear delimiter (never a lone space).
    public static func looksLikeTable(_ text: String) -> Bool {
        guard text.count < 200_000 else { return false }
        let lines = cleanLines(text).filter { !isRuleRow($0) }
        guard lines.count >= 2, let s = detectDelimiter(lines), s.columns >= 2, s.consistency >= 1.0, s.delimiter.name != "space" else { return false }
        return true
    }

    // MARK: parse

    static let spaceRun = try! NSRegularExpression(pattern: " {2,}")
    static func normalizeCell(_ c: String) -> String {
        let t = c.trimmingCharacters(in: .whitespacesAndNewlines)
        return spaceRun.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: " ")
    }

    /// Parses OCR / pasted text. `delimiter` forces a candidate by name (an unknown name is detected instead, with a
    /// warning). Never fails on messy input: problems become `warnings`.
    public static func parse(_ text: String, hasHeader: Bool = true, delimiter: String? = nil) -> Table {
        var warnings: [String] = []
        var lines = cleanLines(text)
        let ruleCount = lines.filter(isRuleRow).count
        lines = lines.filter { !isRuleRow($0) }
        if ruleCount > 0 { warnings.append("dropped \(ruleCount) separator row\(ruleCount != 1 ? "s" : "")") }
        if lines.isEmpty { return Table(header: [], rows: [], warnings: warnings + ["no text"]) }

        var picked: Score?
        if let name = delimiter {
            if let d = delimiters.first(where: { $0.name == name }) {
                picked = score(d, lines, guardOn: false) ?? Score(delimiter: d, columns: 1, consistency: 1, coverage: 0, headerFits: true, value: 0)
            } else {
                warnings.append("unknown delimiter “\(name)”; detected one")
                picked = detectDelimiter(lines)
            }
        } else {
            picked = detectDelimiter(lines)
        }

        var cells: [[String]]
        var name: String?
        var label = "none"
        var ncols = 1
        if let p = picked {
            cells = lines.map { stripCells(p.delimiter.split($0)).map(normalizeCell) }
            name = p.delimiter.name; label = p.delimiter.label; ncols = max(p.columns, 1)
        } else {
            cells = lines.map { [normalizeCell($0)] }
            warnings.append("no column delimiter found; one column")
        }

        var padded = 0, merged = 0
        var rows: [[String]] = []
        for var r in cells {
            if r.count < ncols {
                r += Array(repeating: "", count: ncols - r.count); padded += 1
            } else if r.count > ncols {
                r = Array(r[..<(ncols - 1)]) + [r[(ncols - 1)...].filter { !$0.isEmpty }.joined(separator: " ")]; merged += 1
            }
            rows.append(r)
        }
        if padded > 0 { warnings.append("\(padded) short row\(padded != 1 ? "s" : "") padded") }
        if merged > 0 { warnings.append("\(merged) long row\(merged != 1 ? "s" : ""): extra cells joined into the last column") }

        let header: [String], body: [[String]]
        if hasHeader { header = rows[0]; body = Array(rows.dropFirst()) }
        else { header = (1...ncols).map { "Column \($0)" }; body = rows }
        return Table(header: header, rows: body, delimiter: name, delimiterLabel: label, warnings: warnings)
    }

    // MARK: formats

    public enum Format: String, CaseIterable, Sendable {
        case outlook, markdown, tsv, csv, grid, jira, html

        public var label: String {
            switch self {
            case .outlook: "Outlook"
            case .markdown: "Markdown"
            case .tsv: "TSV"
            case .csv: "CSV"
            case .grid: "Text grid"
            case .jira: "Jira wiki"
            case .html: "HTML"
            }
        }
        public var isHTML: Bool { self == .outlook || self == .html }
        /// the plain twin of a rich format (what a terminal or a plain-text field pastes)
        public var fallback: Format? { isHTML ? .markdown : nil }
    }

    /// Display width: East Asian wide / fullwidth characters take two cells.
    static func width(_ s: String) -> Int {
        s.unicodeScalars.reduce(0) { n, u in
            let v = u.value
            let wide = (0x1100...0x115F).contains(v) || (0x2E80...0xA4CF).contains(v) || (0xAC00...0xD7A3).contains(v) || (0xF900...0xFAFF).contains(v)
                || (0xFE30...0xFE6F).contains(v) || (0xFF00...0xFF60).contains(v) || (0xFFE0...0xFFE6).contains(v)
                || (0x1F300...0x1F64F).contains(v) || (0x1F900...0x1F9FF).contains(v) || (0x20000...0x3FFFD).contains(v)
            return n + (wide ? 2 : 1)
        }
    }

    static func pad(_ s: String, _ w: Int, right: Bool = false) -> String {
        let gap = String(repeating: " ", count: max(w - width(s), 0))
        return right ? gap + s : s + gap
    }

    static func colWidths(_ t: Table, minimum: Int = 3, _ cell: (String) -> String) -> [Int] {
        var w = t.header.map { max(minimum, width(cell($0))) }
        for r in t.rows { for (i, c) in r.enumerated() where i < w.count { w[i] = max(w[i], width(cell(c))) } }
        return w
    }

    static func mdCell(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "|", with: "\\|") }

    public static func markdown(_ t: Table) -> String {
        guard !t.isEmpty else { return "" }
        let num = t.numericColumns
        let w = colWidths(t, mdCell)
        func line(_ cells: [String]) -> String { "| " + cells.enumerated().map { pad(mdCell($1), w[$0], right: num[$0]) }.joined(separator: " | ") + " |" }
        let rule = "| " + w.enumerated().map { num[$0] ? String(repeating: "-", count: $1 - 1) + ":" : String(repeating: "-", count: $1) }.joined(separator: " | ") + " |"
        return ([line(t.header), rule] + t.rows.map(line)).joined(separator: "\n") + "\n"
    }

    // Outlook (new + legacy, Mac + Windows) keeps inline `style=""` but drops `<style>` blocks and classes.
    static let outlookTable = "border-collapse:collapse;border:1px solid #bfbfbf;font-family:Aptos,Calibri,Arial,sans-serif;font-size:11pt;"
    static let outlookTH = "border:1px solid #bfbfbf;padding:4px 8px;background:#f2f2f2;font-weight:bold;text-align:left;vertical-align:top;"
    static let outlookTD = "border:1px solid #bfbfbf;padding:4px 8px;vertical-align:top;"

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    static func htmlTable(_ t: Table, styled: Bool) -> String {
        guard !t.isEmpty else { return "" }
        let num = t.numericColumns
        func style(_ base: String, _ i: Int) -> String {
            if !styled { return num[i] ? " style=\"text-align:right\"" : "" }
            return " style=\"\(base)\(num[i] ? "text-align:right;" : "")\""
        }
        var out = [styled ? "<table style=\"\(outlookTable)\">" : "<table>", "<thead><tr>"]
        out += t.header.enumerated().map { "<th\(style(outlookTH, $0))>\(esc($1))</th>" }
        out += ["</tr></thead>", "<tbody>"]
        for r in t.rows {
            out.append("<tr>")
            out += r.enumerated().map { "<td\(style(outlookTD, $0))>\(esc($1))</td>" }
            out.append("</tr>")
        }
        out.append("</tbody></table>")
        return out.joined()
    }

    public static func outlook(_ t: Table) -> String {
        let body = htmlTable(t, styled: true)
        // a full document with a charset: some apps read the pasteboard's HTML flavor as Latin-1 without it
        return body.isEmpty ? "" : "<html><head><meta charset=\"utf-8\"></head><body>" + body + "</body></html>\n"
    }

    static func csvQuote(_ s: String, _ sep: String) -> String {
        s.contains(sep) || s.contains("\"") || s.contains("\n") || s.contains("\r") ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }

    public static func tsv(_ t: Table) -> String {
        guard !t.isEmpty else { return "" }
        let clean = { (s: String) in s.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ") }
        return ([t.header] + t.rows).map { $0.map(clean).joined(separator: "\t") }.joined(separator: "\n") + "\n"
    }

    public static func csv(_ t: Table) -> String {
        guard !t.isEmpty else { return "" }
        return ([t.header] + t.rows).map { $0.map { csvQuote($0, ",") }.joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    /// A monospace box table for plain-text mail, chat or a terminal.
    public static func grid(_ t: Table) -> String {
        guard !t.isEmpty else { return "" }
        let num = t.numericColumns
        let w = colWidths(t, minimum: 1) { $0 }
        let rule = "+" + w.map { String(repeating: "-", count: $0 + 2) }.joined(separator: "+") + "+"
        let headRule = "+" + w.map { String(repeating: "=", count: $0 + 2) }.joined(separator: "+") + "+"
        func line(_ cells: [String], _ align: Bool) -> String { "| " + cells.enumerated().map { pad($1, w[$0], right: align && num[$0]) }.joined(separator: " | ") + " |" }
        return ([rule, line(t.header, false), headRule] + t.rows.map { line($0, true) } + [rule]).joined(separator: "\n") + "\n"
    }

    /// Jira / Confluence wiki markup (`||head||` / `|cell|`).
    public static func jira(_ t: Table) -> String {
        guard !t.isEmpty else { return "" }
        let cell = { (s: String) -> String in let e = s.replacingOccurrences(of: "|", with: "\\|"); return e.isEmpty ? " " : e }
        return (["||" + t.header.map(cell).joined(separator: "||") + "||"] + t.rows.map { "|" + $0.map(cell).joined(separator: "|") + "|" }).joined(separator: "\n") + "\n"
    }

    public static func render(_ t: Table, _ f: Format = .outlook) -> String {
        switch f {
        case .outlook: outlook(t)
        case .markdown: markdown(t)
        case .tsv: tsv(t)
        case .csv: csv(t)
        case .grid: grid(t)
        case .jira: jira(t)
        case .html: { let b = htmlTable(t, styled: false); return b.isEmpty ? "" : b + "\n" }()
        }
    }

    /// `<dir>/table-<stamp>.md`, the Markdown file ⌘S writes.
    public static func savePath(dir: String, stamp: String) -> String {
        let base = (dir as NSString).expandingTildeInPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(base.isEmpty ? FileFast.datedDir(root: FileFast.downloadsRoot) : "/" + base)/table-\(stamp).md"
    }
}
