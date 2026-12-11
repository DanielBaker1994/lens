import Foundation

/// The TOML subset ~/external/lens.toml uses: top-level `key = value`, `[[table]]` arrays,
/// strings ("basic" with escapes, 'literal'), ints, bools and arrays (may span lines).
/// Usage: `let doc = try MiniTOML.parse(text); doc.top["hotkey"]?.string`
public enum TOMLValue: Equatable, Sendable {
    case string(String)
    case int(Int)
    case bool(Bool)
    case array([TOMLValue])

    public var string: String? { if case .string(let s) = self { return s }; return nil }
    public var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    public var int: Int? { if case .int(let i) = self { return i }; return nil }
    public var strings: [String] {
        switch self {
        case .array(let a): return a.compactMap(\.string)
        case .string(let s): return [s]
        default: return []
        }
    }
    public var ints: [Int] {
        switch self {
        case .array(let a): return a.compactMap(\.int)
        case .int(let i): return [i]
        default: return []
        }
    }
}

public struct TOMLDoc: Sendable {
    public var top: [String: TOMLValue] = [:]
    /// `[[name]]` blocks in file order; a `[name]` block is stored as a one-element list.
    public var tables: [String: [[String: TOMLValue]]] = [:]
}

public struct TOMLError: Error, CustomStringConvertible, Sendable {
    public let line: Int
    public let message: String
    public var description: String { "line \(line): \(message)" }
}

public enum MiniTOML {
    public static func parse(_ text: String) throws -> TOMLDoc {
        var doc = TOMLDoc()
        var current: (name: String, index: Int)?
        let lines = text.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let lineNo = i + 1
            var line = lines[i]
            i += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            if trimmed.hasPrefix("[[") {
                guard trimmed.hasSuffix("]]") || stripComment(trimmed).hasSuffix("]]") else {
                    throw TOMLError(line: lineNo, message: "bad table header")
                }
                let name = stripComment(trimmed).dropFirst(2).dropLast(2).trimmingCharacters(in: .whitespaces)
                doc.tables[name, default: []].append([:])
                current = (name, doc.tables[name]!.count - 1)
                continue
            }
            if trimmed.hasPrefix("[") {
                let name = stripComment(trimmed).dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                doc.tables[name] = [[:]]
                current = (name, 0)
                continue
            }
            // a value may continue on the next lines while an array is open
            while bracketDepth(line) > 0 && i < lines.count {
                line += "\n" + lines[i]
                i += 1
            }
            guard let eq = line.firstIndex(of: "=") else {
                throw TOMLError(line: lineNo, message: "expected key = value")
            }
            var key = line[..<eq].trimmingCharacters(in: .whitespaces)
            if key.hasPrefix("\""), key.hasSuffix("\""), key.count >= 2 { key = String(key.dropFirst().dropLast()) }
            guard !key.isEmpty else { throw TOMLError(line: lineNo, message: "empty key") }
            var scanner = Scanner(Array(line[line.index(after: eq)...]), line: lineNo)
            let value = try scanner.value()
            try scanner.end()
            if let c = current {
                doc.tables[c.name]![c.index][key] = value
            } else {
                doc.top[key] = value
            }
        }
        return doc
    }

    private static func stripComment(_ s: String) -> String {
        guard let h = s.firstIndex(of: "#") else { return s }
        return s[..<h].trimmingCharacters(in: .whitespaces)
    }

    /// Open `[` count outside strings and comments (> 0 = the array continues on the next line).
    static func bracketDepth(_ s: String) -> Int {
        var depth = 0
        var quote: Character?
        var escape = false
        var comment = false
        for ch in s {
            if comment { if ch == "\n" { comment = false }; continue }
            if let q = quote {
                if escape { escape = false; continue }
                if ch == "\\" && q == "\"" { escape = true; continue }
                if ch == q { quote = nil }
                continue
            }
            if ch == "#" { comment = true; continue }
            if ch == "\"" || ch == "'" { quote = ch; continue }
            if ch == "[" { depth += 1 }
            if ch == "]" { depth -= 1 }
        }
        return depth
    }

    private struct Scanner {
        let chars: [Character]
        let line: Int
        var pos = 0
        init(_ chars: [Character], line: Int) { self.chars = chars; self.line = line }

        mutating func skipSpace() {
            while pos < chars.count {
                let c = chars[pos]
                if c == " " || c == "\t" || c == "\n" || c == "\r" { pos += 1; continue }
                if c == "#" { // comment to end of line (inside a multi-line array)
                    while pos < chars.count && chars[pos] != "\n" { pos += 1 }
                    continue
                }
                break
            }
        }

        mutating func end() throws {
            skipSpace()
            if pos < chars.count { throw TOMLError(line: line, message: "unexpected text after value") }
        }

        mutating func value() throws -> TOMLValue {
            skipSpace()
            guard pos < chars.count else { throw TOMLError(line: line, message: "missing value") }
            let c = chars[pos]
            if c == "\"" { return .string(try basicString()) }
            if c == "'" { return .string(try literalString()) }
            if c == "[" { return .array(try array()) }
            var word = ""
            while pos < chars.count, !" \t\n\r,]#".contains(chars[pos]) { word.append(chars[pos]); pos += 1 }
            if word == "true" { return .bool(true) }
            if word == "false" { return .bool(false) }
            if let n = Int(word.replacingOccurrences(of: "_", with: "")) { return .int(n) }
            if Double(word) != nil { return .string(word) }   // 0.14: kept as its text (lens-shot's [screenshot] has floats)
            throw TOMLError(line: line, message: "unsupported value '\(word)'")
        }

        mutating func basicString() throws -> String {
            pos += 1
            var out = ""
            while pos < chars.count {
                let c = chars[pos]
                pos += 1
                if c == "\"" { return out }
                if c == "\\" {
                    guard pos < chars.count else { break }
                    let e = chars[pos]
                    pos += 1
                    switch e {
                    case "n": out.append("\n")
                    case "t": out.append("\t")
                    case "\"": out.append("\"")
                    case "\\": out.append("\\")
                    default: out.append("\\"); out.append(e)
                    }
                    continue
                }
                out.append(c)
            }
            throw TOMLError(line: line, message: "unterminated string")
        }

        mutating func literalString() throws -> String {
            pos += 1
            var out = ""
            while pos < chars.count {
                let c = chars[pos]
                pos += 1
                if c == "'" { return out }
                out.append(c)
            }
            throw TOMLError(line: line, message: "unterminated string")
        }

        mutating func array() throws -> [TOMLValue] {
            pos += 1
            var out: [TOMLValue] = []
            while true {
                skipSpace()
                guard pos < chars.count else { throw TOMLError(line: line, message: "unterminated array") }
                if chars[pos] == "]" { pos += 1; return out }
                out.append(try value())
                skipSpace()
                if pos < chars.count && chars[pos] == "," { pos += 1 }
            }
        }
    }
}
