import CoreGraphics
import Foundation

/// Terminal screen text: the cell under the mouse, the split pane at a column, the shell prompt's folder, and the
/// file paths in a pane's recent output (absolute, `~`, or relative to the folder the prompt showed at that point).
/// Usage: `TerminalText.recentPaths(paneText, cwd: "/Users/me/src/lens", fileExists: fm.fileExists)`
public enum TerminalText {
    /// Characters terminal multiplexers (herdr, tmux, zellij) draw between split panes.
    static let borders: Set<Character> = ["│", "┃", "║", "▕", "▏", "╎", "╏", "┆", "┇", "┊", "┋"]

    public static func lines(_ text: String) -> [String] {
        var ls = text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        if ls.last == "" { ls.removeLast() }
        return ls
    }

    /// Row and column (in characters) under `point`, for a text area showing `text` one screen row per line in `frame`.
    public static func cell(text: String, frame: CGRect, point: CGPoint) -> (row: Int, column: Int)? {
        let ls = lines(text)
        guard !ls.isEmpty, frame.width > 0, frame.height > 0, frame.contains(point) else { return nil }
        let cols = max(1, ls.map(\.count).max() ?? 1)
        let row = min(ls.count - 1, Int((point.y - frame.minY) / (frame.height / CGFloat(ls.count))))
        let col = min(cols - 1, Int((point.x - frame.minX) / (frame.width / CGFloat(cols))))
        return (max(0, row), max(0, col))
    }

    /// The part of a screen row between split-pane borders that holds `column` (the whole row when there are none).
    public static func paneSegment(_ line: String, column: Int) -> String {
        var start = 0
        let chars = Array(line)
        for (idx, c) in chars.enumerated() where borders.contains(c) {
            if idx >= column { return String(chars[start..<idx]).trimmingCharacters(in: .whitespaces) }
            start = idx + 1
        }
        return String(chars[min(start, chars.count)...]).trimmingCharacters(in: .whitespaces)
    }

    /// Every row split at pane borders into its pieces (for a whole-screen dump that holds several panes).
    public static func splitPanes(_ text: String) -> [String] {
        lines(text).flatMap { $0.split(whereSeparator: { borders.contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) } }
            .filter { !$0.isEmpty }
    }

    /// The whitespace-delimited word at `column` of `line`, quotes and trailing punctuation trimmed (nil on a blank).
    public static func word(in line: String, at column: Int) -> String? {
        let chars = Array(line)
        guard chars.indices.contains(column), !chars[column].isWhitespace, !borders.contains(chars[column]) else { return nil }
        var a = column, b = column
        let stop: (Character) -> Bool = { $0.isWhitespace || borders.contains($0) }
        while a > 0, !stop(chars[a - 1]) { a -= 1 }
        while b < chars.count - 1, !stop(chars[b + 1]) { b += 1 }
        var w = String(chars[a...b])
        w = w.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`()[]{}<>,;"))
        while let last = w.last, ".,;:!?".contains(last) { w.removeLast() }
        return w.isEmpty ? nil : w
    }

    private static let userHostPrompt = try! NSRegularExpression(pattern: #"^\s*\[?[\w.-]+@[\w.-]+[: ]\s*((?:~|/)[^\s$#%>\]]*)\]?\s*[$#%>❯]"#)
    private static let pathThenPrompt = try! NSRegularExpression(pattern: #"^\s*((?:~|/)[\w./@+~-]*)\s+[❯➜λ$%#>](?:\s|$)"#)
    private static let pathOnly = try! NSRegularExpression(pattern: #"^\s*((?:~|/)[\w./@+~-]*)(?:\s{2,}\S.*|\s*)$"#)
    private static let promptLine = try! NSRegularExpression(pattern: #"[❯➜λ]|^\s*[$%#>](?:\s|$)"#)

    private static func first(_ re: NSRegularExpression, _ s: String) -> String? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1,
              m.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// The folder a shell prompt shows on `line` (`me@host:~/src$`, `~/src ❯`, or a starship-style `~/src  main`
    /// line when `next` is the prompt line under it), as written (`~` not expanded).
    public static func promptFolder(_ line: String, next: String? = nil) -> String? {
        if let p = first(userHostPrompt, line) ?? first(pathThenPrompt, line) { return p }
        if let next, let p = first(pathOnly, line),
           promptLine.firstMatch(in: next, range: NSRange(location: 0, length: (next as NSString).length)) != nil { return p }
        return nil
    }

    /// The folder of the last prompt in `text`, as written.
    public static func lastPromptFolder(_ text: String) -> String? {
        let ls = lines(text)
        for i in ls.indices.reversed() {
            if let p = promptFolder(ls[i], next: i + 1 < ls.count ? ls[i + 1] : nil) { return p }
        }
        return nil
    }

    /// `~` → `home`; a trailing slash dropped.
    public static func expand(_ path: String, home: String) -> String {
        var p = path == "~" ? home : path.hasPrefix("~/") ? home + path.dropFirst() : path
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// Relative file tokens in `text` (`CLAUDE.md`, `docs/a.md`, `./x.txt`) joined to `cwd`, kept when `accept` says so.
    public static func relativePaths(in text: String, cwd: String, accept: (String) -> Bool) -> [String] {
        let base = cwd.hasSuffix("/") && cwd.count > 1 ? String(cwd.dropLast()) : cwd
        var out: [String] = []
        let tokens = text.split(whereSeparator: { $0.isWhitespace || "\"'`<>()[]{},;:".contains($0) || borders.contains($0) })
        for raw in tokens {
            var tok = String(raw)
            while let last = tok.last, ".,;:!?".contains(last) { tok.removeLast() }
            guard !tok.isEmpty, !tok.hasPrefix("/"), !tok.hasPrefix("~"), !tok.hasPrefix("-"), !tok.contains("://"),
                  tok.contains(".") || tok.contains("/") else { continue }
            if tok.hasPrefix("./") { tok = String(tok.dropFirst(2)) }
            guard !tok.isEmpty, tok != ".", tok != ".." else { continue }
            let full = (base == "/" ? "" : base) + "/" + tok
            if accept(full), !out.contains(full) { out.append(full) }
        }
        return out
    }

    /// A name that reads like a file (`notes.md`, `.bashrc`, `docs/a.txt`): for remote panes, where nothing can be checked.
    public static func looksLikeFile(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        return name.range(of: #"^(?:\.[\w-]+|[\w@+-][\w.@+-]*\.[A-Za-z][A-Za-z0-9]{0,7})$"#, options: .regularExpression) != nil
            && name.range(of: #"^(?:e\.g|i\.e|etc|v?\d+(?:\.\d+)+)$"#, options: [.regularExpression, .caseInsensitive]) == nil
    }

    /// Secrets that are never *suggested* from recent output (still offered when you select or point at them):
    /// ~/.ssh, ~/.gnupg, ~/.aws, keys and certificates, .env files, .netrc.
    public static func isSensitive(_ path: String) -> Bool {
        let p = path.lowercased()
        let name = (p as NSString).lastPathComponent
        if p.contains("/.ssh/") || p.contains("/.gnupg/") || p.contains("/.aws/") || p.contains("/.kube/") { return true }
        if name == ".netrc" || name == ".env" || name.hasPrefix(".env.") || name.hasPrefix("id_") { return true }
        return [".pem", ".key", ".p12", ".pfx", ".keychain", ".keychain-db"].contains { name.hasSuffix($0) }
    }

    /// File paths in a pane's recent output, newest first: absolute and `~` paths, plus relative names resolved
    /// against the folder of the prompt above them (else `cwd`). Local panes keep only paths that exist;
    /// `remote` panes keep only absolute/`~` paths (nothing there can be checked from this Mac).
    public static func recentPaths(_ text: String, cwd: String?, home: String = NSHomeDirectory(), remote: Bool = false,
                                   limit: Int = 3, fileExists: (String) -> Bool) -> [String] {
        let ls = lines(text)
        var folder = cwd.map { remote ? $0 : expand($0, home: home) }
        var found: [String] = []
        for (i, line) in ls.enumerated() {
            let prompt = promptFolder(line, next: i + 1 < ls.count ? ls[i + 1] : nil)
            if let prompt { folder = remote ? prompt : expand(prompt, home: home) }
            var here: [(at: Int, path: String)] = []
            let ns = line as NSString
            for e in Entities.detect(line) where e.kind == .path && !e.isUNC && e.value != prompt {
                let p = remote ? e.value : expand(e.value, home: home)
                if remote || fileExists(p) { here.append((ns.range(of: e.value).location, p)) }
            }
            if !remote, let f = folder, f.hasPrefix("/") {
                for p in relativePaths(in: line, cwd: f, accept: { $0 != f && fileExists($0) }) {
                    let rel = String(p.dropFirst(f == "/" ? 1 : f.count + 1))
                    let at = ns.range(of: rel).location
                    here.append((at == NSNotFound ? ns.length : at, p))
                }
            }
            found += here.sorted { $0.at < $1.at }.map(\.path)   // left to right: reversed below, rightmost is newest
        }
        var seen = Set<String>()
        return Array(found.reversed().filter { !isSensitive($0) && seen.insert($0).inserted }.prefix(limit))
    }
}
