import Foundation

/// Pure parser/serializer for `~/external/lens/dictionary.txt`: one word per line, `# comments`, blank lines ignored.
/// Words dedupe case-insensitively (first casing wins) and serialize sorted; comments are kept above the words.
/// Usage: `var f = DictionaryFile.parse(text); f.add("Proxmox"); try f.serialized().write(...)`
public struct DictionaryFile: Sendable, Equatable {
    public static let defaultHeader = "# Lens personal dictionary — one word per line (lines starting with # are ignored)"

    public private(set) var comments: [String]
    public private(set) var words: [String]

    public init(comments: [String] = [], words: [String] = []) {
        self.comments = comments
        self.words = []
        for w in words { _ = add(w) }
    }

    public static func parse(_ text: String) -> DictionaryFile {
        var comments: [String] = []
        var words: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("#") { comments.append(line) } else { words.append(line) }
        }
        return DictionaryFile(comments: comments, words: words)
    }

    /// Lowercased lookup keys.
    public var keys: Set<String> { Set(words.map { $0.lowercased() }) }

    public func contains(_ word: String) -> Bool {
        let key = Self.clean(word).lowercased()
        return !key.isEmpty && words.contains { $0.lowercased() == key }
    }

    /// True when the word was new.
    @discardableResult
    public mutating func add(_ word: String) -> Bool {
        let w = Self.clean(word)
        guard !w.isEmpty, !w.hasPrefix("#"), !contains(w) else { return false }
        words.append(w)
        return true
    }

    /// True when a word was removed (case-insensitive).
    @discardableResult
    public mutating func remove(_ word: String) -> Bool {
        let key = Self.clean(word).lowercased()
        let before = words.count
        words.removeAll { $0.lowercased() == key }
        return words.count != before
    }

    /// Header comments, then words sorted alphabetically (case-insensitive, ties by casing), trailing newline.
    public func serialized() -> String {
        let head = comments.isEmpty ? [Self.defaultHeader] : comments
        let sorted = words.sorted {
            let a = $0.lowercased(), b = $1.lowercased()
            return a == b ? $0 < $1 : a < b
        }
        return (head + sorted).joined(separator: "\n") + "\n"
    }

    private static func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
}
