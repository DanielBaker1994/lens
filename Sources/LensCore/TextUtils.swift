import Foundation

/// Multi-token fuzzy matcher: every whitespace-separated word must match (in any order) via word prefix,
/// substring, or subsequence. Usage: `FuzzyMatch.filter(items, query: "jira q3", text: \.title)`
public enum FuzzyMatch {
    public static func score(_ query: String, in text: String) -> Int? {
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return 0 }
        let hay = text.lowercased()
        let chars = Array(hay)
        var total = 0
        for token in tokens {
            guard let s = scoreToken(token, in: hay, chars: chars) else { return nil }
            total += s
        }
        return total
    }

    public static func filter<T>(_ items: [T], query: String, text: (T) -> String) -> [T] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        var ranked: [(index: Int, score: Int, item: T)] = []
        for (i, item) in items.enumerated() {
            if let s = score(trimmed, in: text(item)) {
                ranked.append((i, s, item))
            }
        }
        return ranked.sorted { l, r in l.score != r.score ? l.score > r.score : l.index < r.index }.map(\.item)
    }

    private static func scoreToken(_ token: String, in hay: String, chars: [Character]) -> Int? {
        let tChars = Array(token)
        guard !tChars.isEmpty else { return 0 }
        // 1. Word-prefix match (highest priority)
        if let wordPos = findWordPrefix(tChars, in: chars) {
            return 120 - min(wordPos, 60)
        }
        // 2. Contiguous substring match
        if let range = hay.range(of: token) {
            let pos = hay.distance(from: hay.startIndex, to: range.lowerBound)
            return 80 - min(pos, 50)
        }
        // 3. Ordered subsequence match
        var ti = 0
        var lastMatch = -1
        var bonus = 0
        for (i, ch) in chars.enumerated() {
            if ch == tChars[ti] {
                if i == 0 || !chars[i - 1].isLetter && !chars[i - 1].isNumber { bonus += 6 }
                if lastMatch >= 0 && i == lastMatch + 1 { bonus += 4 }
                lastMatch = i
                ti += 1
                if ti == tChars.count { return max(1, 25 + bonus - (lastMatch / 6)) }
            }
        }
        return nil
    }

    private static func findWordPrefix(_ token: [Character], in chars: [Character]) -> Int? {
        guard token.count <= chars.count else { return nil }
        for i in 0...(chars.count - token.count) {
            if i > 0 && (chars[i - 1].isLetter || chars[i - 1].isNumber) { continue }
            var match = true
            for j in 0..<token.count where chars[i + j] != token[j] { match = false; break }
            if match { return i }
        }
        return nil
    }
}

/// Token-level diff for replace previews (words, spaces, newlines).
/// Usage: `TextDiff.diff(original: old, revised: new)`
public enum TextDiff {
    public enum Segment: Sendable, Equatable {
        case same(String)
        case removed(String)
        case added(String)
    }

    public static func diff(original: String, revised: String) -> [Segment] {
        if original == revised { return original.isEmpty ? [] : [.same(original)] }
        let a = tokenize(original)
        let b = tokenize(revised)
        let changes = b.difference(from: a)
        var removed = Set<Int>()
        var inserted: [Int: String] = [:]
        for change in changes {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, let el, _): inserted[offset] = el
            }
        }
        var raw: [Segment] = []
        var ai = 0, bi = 0
        while ai < a.count || bi < b.count {
            if ai < a.count && removed.contains(ai) {
                raw.append(.removed(a[ai]))
                ai += 1
            } else if let ins = inserted[bi] {
                raw.append(.added(ins))
                bi += 1
            } else if ai < a.count && bi < b.count {
                raw.append(.same(a[ai]))
                ai += 1
                bi += 1
            } else if ai < a.count {
                raw.append(.removed(a[ai]))
                ai += 1
            } else {
                raw.append(.added(b[bi]))
                bi += 1
            }
        }
        // coalesce adjacent segments of the same kind
        var out: [Segment] = []
        for seg in raw {
            switch (out.last, seg) {
            case (.same(let x), .same(let y)): out[out.count - 1] = .same(x + y)
            case (.removed(let x), .removed(let y)): out[out.count - 1] = .removed(x + y)
            case (.added(let x), .added(let y)): out[out.count - 1] = .added(x + y)
            default: out.append(seg)
            }
        }
        return out
    }

    static func tokenize(_ s: String) -> [String] {
        var tokens: [String] = []
        var cur = ""
        enum Kind { case word, space, other }
        var curKind: Kind?
        for ch in s {
            if ch == "\n" {
                if !cur.isEmpty { tokens.append(cur); cur = ""; curKind = nil }
                tokens.append("\n")
                continue
            }
            let k: Kind = (ch.isLetter || ch.isNumber || ch == "'") ? .word : (ch.isWhitespace ? .space : .other)
            if k == curKind && k != .other {
                cur.append(ch)
            } else {
                if !cur.isEmpty { tokens.append(cur) }
                cur = String(ch)
                curKind = k
            }
        }
        if !cur.isEmpty { tokens.append(cur) }
        return tokens
    }
}

/// Picks a non-overwriting path in `directory`: `name.ext`, then `name (2).ext`, `name (3).ext`…
/// Usage: `UniquePath.next(in: dir, name: "report.pdf", exists: FileManager.default.fileExists)`
public enum UniquePath {
    /// Strips directory traversal, slashes, null bytes, and `.`/`..` from a filename.
    public static func sanitize(_ name: String, fallback: String = "download") -> String {
        let stripped = name.replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return fallback }
        let leaf = (stripped as NSString).lastPathComponent
            .replacingOccurrences(of: "/", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if leaf.isEmpty || leaf == "." || leaf == ".." { return fallback }
        return leaf
    }

    /// Safe single-level subfolder name (replaces `/` with `-`, blocks `.`/`..` and null bytes).
    public static func sanitizeFolder(_ name: String, fallback: String = "chat") -> String {
        let cleaned = name.replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." { return fallback }
        return cleaned
    }

    /// Safe local download name for a remote scp path (falls back to "download" for `.`, `..`, `~`, or `/`).
    public static func scpDownloadName(for remotePath: String) -> String {
        var trimmed = remotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.count > 1 && trimmed.hasSuffix("/") { trimmed.removeLast() }
        let baseName = (trimmed as NSString).lastPathComponent
        if baseName.isEmpty || baseName == "." || baseName == ".." || baseName == "~" || baseName == "/" {
            return "download"
        }
        return sanitize(baseName, fallback: "download")
    }

    public static func next(in directory: String, name: String, exists: (String) -> Bool) -> String {
        let clean = sanitize(name, fallback: "download")
        let base = directory.hasSuffix("/") ? String(directory.dropLast()) : directory
        var candidate = "\(base)/\(clean)"
        guard exists(candidate) else { return candidate }
        let ns = clean as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        var n = 2
        while true {
            let nextName = ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
            candidate = "\(base)/\(nextName)"
            if !exists(candidate) { return candidate }
            n += 1
        }
    }
}

/// Lines from a web editor ("Hi Sarah,\nThanks…", one "\n" per typed line) as Markdown paragraphs, so a rewrite keeps
/// them; text that already has blank lines is left alone. Usage: `EmailText.paragraphs("Hi\nThanks")` → "Hi\n\nThanks"
public enum EmailText {
    public static func paragraphs(_ s: String) -> String {
        s.contains("\n\n") ? s : s.replacingOccurrences(of: "\n", with: "\n\n")
    }

    /// True when a rewrite should go back as Outlook HTML: the text you wrote or the result is Markdown.
    /// Plain text in and out stays plain. Usage: `EmailText.wantsHTML(original: mine, produced: fixed)`
    public static func wantsHTML(original: String, produced: String) -> Bool {
        MarkdownDetect.isMarkdown(original) || MarkdownDetect.isMarkdown(produced)
    }
}

/// Wraps text in a Markdown fenced code block, widening the fence when the text contains ```.
/// Usage: `CodeBlock.wrap("echo hi\n")` → "```\necho hi\n```"
public enum CodeBlock {
    public static func wrap(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        var body = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        while body.hasSuffix("\n") { body.removeLast() }
        guard !body.isEmpty else { return "" }
        var maxRun = 0
        var run = 0
        for ch in body {
            if ch == "`" {
                run += 1
                if run > maxRun { maxRun = run }
            } else {
                run = 0
            }
        }
        let fence = String(repeating: "`", count: max(3, maxRun + 1))
        return "\(fence)\n\(body)\n\(fence)"
    }
}

/// Detects whether plain text looks like Markdown (headings, **bold**, lists, links, tables, blockquotes, code).
/// Usage: `MarkdownDetect.isMarkdown(clipboardString)`
public enum MarkdownDetect {
    private static let heading = try! NSRegularExpression(
        pattern: #"^[ \t]{0,3}#{1,6}[ \t]+\S"#,
        options: [.anchorsMatchLines]
    )
    private static let bold = try! NSRegularExpression(
        pattern: #"(?<!\*)\*\*[^\s*](?:[^*\n]{0,200}?[^\s*])?\*\*(?!\*)"#
    )
    private static let bulletItem = try! NSRegularExpression(
        pattern: #"^[ \t]*[-*+][ \t]+\S"#,
        options: [.anchorsMatchLines]
    )
    private static let orderedItem = try! NSRegularExpression(
        pattern: #"^[ \t]*\d{1,3}\.[ \t]+\S"#,
        options: [.anchorsMatchLines]
    )
    private static let taskItem = try! NSRegularExpression(
        pattern: #"^[ \t]*[-*+][ \t]+\[[ xX]\][ \t]+\S"#,
        options: [.anchorsMatchLines]
    )
    private static let link = try! NSRegularExpression(
        pattern: #"\[[^\]\n]+\]\((?:https?://|mailto:)[^\s)\n]+\)"#
    )
    private static let codeFenceLine = try! NSRegularExpression(
        pattern: #"^[ \t]{0,3}(`{3,}|~{3,})([^\n]*)$"#,
        options: [.anchorsMatchLines]
    )
    private static let inlineCode = try! NSRegularExpression(
        pattern: #"(?<![\w`])`[^`\n]+`(?![\w`])"#
    )
    private static let blockquote = try! NSRegularExpression(
        pattern: #"^[ \t]{0,3}>[ \t]+\S"#,
        options: [.anchorsMatchLines]
    )
    private static let tableSeparator = try! NSRegularExpression(
        pattern: #"^[ \t]*\|?[ \t]*:?-{2,}:?[ \t]*(?:\|[ \t]*:?-{2,}:?[ \t]*)+\|?[ \t]*$"#,
        options: [.anchorsMatchLines]
    )

    public static func isMarkdown(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let sample = trimmed.count > 65_536 ? String(trimmed.prefix(65_536)) : trimmed
        let ns = sample as NSString
        let all = NSRange(location: 0, length: ns.length)

        if heading.firstMatch(in: sample, range: all) != nil { return true }
        if bold.firstMatch(in: sample, range: all) != nil { return true }
        if link.firstMatch(in: sample, range: all) != nil { return true }
        if taskItem.firstMatch(in: sample, range: all) != nil { return true }
        if inlineCode.firstMatch(in: sample, range: all) != nil { return true }
        if blockquote.firstMatch(in: sample, range: all) != nil { return true }
        if tableSeparator.firstMatch(in: sample, range: all) != nil { return true }
        if hasCodeFence(sample, ns: ns, range: all) { return true }
        if bulletItem.numberOfMatches(in: sample, range: all) >= 2 { return true }
        if orderedItem.numberOfMatches(in: sample, range: all) >= 2 { return true }
        return false
    }

    private static func hasCodeFence(_ sample: String, ns: NSString, range: NSRange) -> Bool {
        let matches = codeFenceLine.matches(in: sample, range: range)
        guard matches.count >= 2 else { return false }
        var openChar: Character?
        var openCount = 0
        for m in matches {
            let marker = ns.substring(with: m.range(at: 1))
            let tail = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let ch = marker.first else { continue }
            if let open = openChar {
                if ch == open && marker.count >= openCount && tail.isEmpty { return true }
            } else {
                openChar = ch
                openCount = marker.count
            }
        }
        return false
    }
}

/// Expands a user's `prompt = "..."` action into the `mdgen polish` replace flow (mine_only + Outlook HTML for email apps).
/// Usage: `let spec = PromptAction.expand(prompt: "turn this into a status update", apps: a.apps, url: a.url)`
public enum PromptAction {
    public struct Expanded: Sendable, Equatable {
        public var run: String
        public var input: Action.Input
        public var output: Action.Output
        public var okExit: [Int32]
        public var mineOnly: Bool
        public var role: String?
        public var htmlRun: String?
    }

    private static let emailAppNames: Set<String> = Set(DefaultActions.mailAppIDs + ["Microsoft Outlook"])
    private static let webexAppNames: Set<String> = ["Cisco-Systems.Spark", "Webex"]
    private static let emailSampleURLs = [
        "https://outlook.live.com/mail/0/",
        "https://outlook.office.com/mail/0/",
        "https://outlook.office365.com/mail/0/",
        "https://outlook.office365.us/mail/0/",
        "https://outlook.cloud.microsoft/mail/0/",
        "https://outlook.cloud.com/mail/0/",
        "https://mail.google.com/mail/u/0/",
    ]
    private static let nonEmailSampleURL = "https://example.com/"

    /// True when the action's `apps` or `url` targets Outlook, Mail, Outlook Web, or Gmail.
    public static func targetsEmail(apps: [String], url: String?) -> Bool {
        if apps.contains(where: { emailAppNames.contains($0) }) { return true }
        guard let url, !url.isEmpty else { return false }
        if nonEmailSampleURL.range(of: url, options: .regularExpression) != nil { return false }
        return emailSampleURLs.contains { $0.range(of: url, options: .regularExpression) != nil }
    }

    /// True when the action targets Webex (and not an email app).
    public static func targetsWebex(apps: [String], url: String?) -> Bool {
        !targetsEmail(apps: apps, url: url) && apps.contains(where: { webexAppNames.contains($0) })
    }

    /// Builds a safely shell-quoted `mdgen polish {file} --note ...` command (supporting `{input}` if present).
    public static func polishCommand(instruction: String, webex: Bool = false) -> String {
        let suffix = webex
            ? "; a Webex chat message, not an email: keep the markdown valid in Webex (lists, **bold**, `code`, ```blocks```, links); no greeting or sign-off added; body only, no front matter or subject"
            : "; goes back into an email/message box: body only, no front matter or subject"
        let full = instruction + suffix
        let quoted = full.components(separatedBy: "{input}").map(Template.quote).joined(separator: "{input}")
        return "mdgen polish {file} --note \(quoted)"
    }

    public static func expand(prompt: String, apps: [String], url: String?) -> Expanded {
        let isEmail = targetsEmail(apps: apps, url: url)
        let isWebex = targetsWebex(apps: apps, url: url)
        return Expanded(
            run: polishCommand(instruction: prompt, webex: isWebex),
            input: .selectionOrField,
            output: .replace,
            okExit: [0, 4],
            mineOnly: isEmail,
            role: isEmail ? "AXTextArea" : nil,
            htmlRun: isEmail ? DefaultActions.emailHTMLRun : nil
        )
    }
}

/// Extracts compact before → after pairs from a text revision for the post-apply diff toast next to the Lens orb.
/// Usage: `ChangeDiff.pairs(original: old, revised: new)`
public enum ChangeDiff {
    public struct Pair: Sendable, Equatable, Identifiable {
        public let id: Int
        public let before: String
        public let after: String
        public init(id: Int = 0, before: String, after: String) {
            self.id = id
            self.before = before
            self.after = after
        }
    }

    public static func pairs(original: String, revised: String, limit: Int = 20) -> [Pair] {
        guard original != revised else { return [] }
        let segs = TextDiff.diff(original: original, revised: revised)
        var out: [Pair] = []
        var rem = ""
        var add = ""
        var pending = false

        func flush() {
            guard pending else { return }
            defer { rem = ""; add = ""; pending = false }
            let b = rem.trimmingCharacters(in: .whitespacesAndNewlines)
            let a = add.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !b.isEmpty || !a.isEmpty, b != a else { return }
            out.append(Pair(id: out.count, before: compact(b), after: compact(a)))
        }

        for seg in segs {
            switch seg {
            case .same(let s):
                // Coalesce tiny punctuation/space bridges (e.g. inside `make test' -> `make test`) into one readable change
                if pending && !s.contains("\n") && s.count <= 2 && s.allSatisfy({ $0.isWhitespace || "`'\"()[]*".contains($0) }) {
                    rem += s
                    add += s
                } else {
                    flush()
                }
            case .removed(let s):
                pending = true
                rem += s
            case .added(let s):
                pending = true
                add += s
            }
        }
        flush()
        return Array(out.prefix(limit))
    }

    private static func compact(_ s: String, maxLen: Int = 44) -> String {
        let single = s.replacingOccurrences(of: "\n", with: " ⏎ ")
        guard single.count > maxLen else { return single }
        return String(single.prefix(maxLen - 1)) + "…"
    }
}

/// Normalizes copied/pasted email text for Strip Formatting: replaces NBSP with regular spaces, drops zero-width chars,
/// and normalizes CRLF/CR to LF while preserving every line break.
public enum PlainTextClean {
    public static func normalize(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{200C}", with: "")
            .replacingOccurrences(of: "\u{200D}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
    }

    /// Strip formatting in a web editor: Chrome's accessibility text drops blank lines (`<div><br></div>`), the text it
    /// copies keeps them. Returns the copied text (paragraph gaps kept, at most one blank line in a row) when it holds
    /// the same words as `expected`, else nil. `crossesLineEnd`: the copy ends in a line break `expected` doesn't, so
    /// the selection reaches into the next line (Delete would merge that line into the pasted text).
    public static func linesFromCopy(_ copied: String, expected: String) -> (text: String, crossesLineEnd: Bool)? {
        var c = normalize(copied)
        let e = normalize(expected)
        var crosses = false
        if c.hasSuffix("\n"), !e.hasSuffix("\n") {
            crosses = true
            while c.hasSuffix("\n") { c.removeLast() }
        }
        let squash = { (t: String) in t.filter { !$0.isWhitespace } }
        guard !c.isEmpty, squash(c) == squash(e) else { return nil }
        c = c.replacingOccurrences(of: "[ \t]+\n", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return (c, crosses)
    }

    /// Outlook's default compose font (new Outlook, Outlook Web): what typed text gets.
    public static let outlookFont = "Aptos, Aptos_EmbeddedFont, Aptos_MSFontService, Calibri, Helvetica, sans-serif"
    public static let outlookSizePt = 12

    /// Strip formatting: every line in one font, one size, one colour and nothing else (no bold, links, sizes,
    /// highlights, spans), like text pasted from a browser's address bar. One <div> per line, as Outlook writes typed text.
    public static func uniformHTML(_ text: String, font: String = outlookFont, sizePt: Int = outlookSizePt) -> String {
        let style = "font-family: \(font); font-size: \(sizePt)pt; color: rgb(0, 0, 0);"
        return normalize(text).components(separatedBy: "\n").map { line in
            let esc = line.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "  ", with: " &nbsp;")
            return "<div style=\"\(style)\">\(esc.isEmpty ? "<br>" : esc)</div>"
        }.joined()
    }
}

/// Formats a config hotkey string ("hyper+space", "cmd+shift+k") using readable macOS key glyphs.
public enum HotkeyFormat {
    public static func display(_ spec: String) -> String {
        let parts = spec.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !parts.isEmpty else { return spec }
        var mods = ""
        for p in parts.dropLast() {
            switch p {
            case "hyper": mods += "⌃⌥⇧⌘"
            case "ctrl", "control": mods += "⌃"
            case "opt", "option", "alt": mods += "⌥"
            case "shift": mods += "⇧"
            case "cmd", "command": mods += "⌘"
            default: mods += p + "+"
            }
        }
        let key: String = switch parts.last ?? "" {
        case "space": "Space"
        case "return", "enter": "⏎"
        case "tab": "⇥"
        case "escape", "esc": "⎋"
        default: (parts.last ?? "").uppercased()
        }
        return mods + key
    }

    /// Menu key equivalent for a hotkey spec; `mods` are raw `NSEvent.ModifierFlags` bits (LensCore has no AppKit).
    /// Usage: `HotkeyFormat.keyEquivalent("hyper+space")` → `(" ", ⌃⌥⇧⌘ bits)`; unknown key or modifier → `nil`.
    public static func keyEquivalent(_ spec: String) -> (key: String, mods: UInt)? {
        let shift: UInt = 1 << 17, control: UInt = 1 << 18, option: UInt = 1 << 19, command: UInt = 1 << 20
        let parts = spec.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.last else { return nil }
        var mods: UInt = 0
        for p in parts.dropLast() {
            switch p {
            case "hyper": mods |= control | option | shift | command
            case "ctrl", "control": mods |= control
            case "opt", "option", "alt": mods |= option
            case "shift": mods |= shift
            case "cmd", "command": mods |= command
            default: return nil
            }
        }
        let key: String
        switch last {
        case "space": key = " "
        case "return", "enter": key = "\r"
        case "tab": key = "\t"
        case "escape", "esc": key = "\u{1b}"
        default:
            guard last.count == 1 else { return nil }
            key = last.lowercased()
        }
        return (key, mods)
    }
}

/// MRU persistence model for rewrite instructions, SSH hosts, per-host remote directories, and the folders / files
/// Lens moved (`directories`, `recentFiles`; see DirectoryHistory.swift). Every field may be missing in the JSON, so an
/// older history.json decodes with nothing lost.
public struct HistoryStore: Sendable, Codable, Equatable {
    public var rewriteInstructions: [String] = []
    public var sshHosts: [String] = []
    public var remoteDirs: [String: [String]] = [:]
    public var directories: [DirectoryEntry] = []
    public var recentFiles: [RecentFileEntry] = []
    /// every path copied to or from a server, with direction and time (SCP lines' Remote path; absent in older files)
    public var remoteTransfers: [RemoteTransferEntry] = []
    /// SSH to server…'s "Then run" box per server (`SSHRun.key`), only when it differs from the server's `[run]` line
    /// (absent in older files)
    public var sshRun: [String: String] = [:]
    /// when each `sshRun` value was saved: older than `SSHRun.rememberedTTL` (or no time at all: an older file) it no
    /// longer prefills (absent in older files)
    public var sshRunAt: [String: Date] = [:]

    public init(rewriteInstructions: [String] = [], sshHosts: [String] = [], remoteDirs: [String: [String]] = [:],
                directories: [DirectoryEntry] = [], recentFiles: [RecentFileEntry] = []) {
        self.rewriteInstructions = rewriteInstructions
        self.sshHosts = sshHosts
        self.remoteDirs = remoteDirs
        self.directories = directories
        self.recentFiles = recentFiles
    }

    private enum CodingKeys: String, CodingKey {
        case rewriteInstructions, sshHosts, remoteDirs, directories, recentFiles, remoteTransfers, sshRun, sshRunAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rewriteInstructions = try c.decodeIfPresent([String].self, forKey: .rewriteInstructions) ?? []
        sshHosts = try c.decodeIfPresent([String].self, forKey: .sshHosts) ?? []
        remoteDirs = try c.decodeIfPresent([String: [String]].self, forKey: .remoteDirs) ?? [:]
        directories = (try? c.decodeIfPresent([DirectoryEntry].self, forKey: .directories)) ?? []
        recentFiles = (try? c.decodeIfPresent([RecentFileEntry].self, forKey: .recentFiles)) ?? []
        remoteTransfers = (try? c.decodeIfPresent([RemoteTransferEntry].self, forKey: .remoteTransfers)) ?? []
        sshRun = (try? c.decodeIfPresent([String: String].self, forKey: .sshRun)) ?? [:]
        sshRunAt = (try? c.decodeIfPresent([String: Date].self, forKey: .sshRunAt)) ?? [:]
    }

    /// Forgets rewrite instructions and servers (menu: Recent History ▸ Clear Recent History); folders and files
    /// have their own Clear rows under Directories & Paths.
    public mutating func clearRecentHistory() {
        rewriteInstructions = []
        sshHosts = []
        remoteDirs = [:]
        sshRun = [:]
        sshRunAt = [:]
    }

    /// "Then run" after ⏎ in SSH to server…: remembered for `host` when it differs from its `[run]` line (an empty box
    /// too: next time it opens empty); the same as `[run]` forgets it, so later ssh.ini edits show.
    public mutating func recordSSHRun(host: String, typed: String, configured: String?, now: Date = Date()) {
        let key = SSHRun.key(host)
        guard !key.isEmpty else { return }
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if t == (configured ?? "").trimmingCharacters(in: .whitespacesAndNewlines) {
            sshRun[key] = nil
            sshRunAt[key] = nil
        } else {
            // the same value again keeps its first time: carrying it over must not renew itself forever
            if sshRun[key] != t || sshRunAt[key] == nil { sshRunAt[key] = now }
            sshRun[key] = t
        }
    }

    /// The remembered "Then run" for `host` while it is fresh (saved within `SSHRun.rememberedTTL`); nil when none, expired
    /// or saved by an older Lens (no time on record).
    public func freshSSHRun(host: String, now: Date = Date()) -> String? {
        let key = SSHRun.key(host)
        guard let v = sshRun[key], let at = sshRunAt[key], now.timeIntervalSince(at) <= SSHRun.rememberedTTL else { return nil }
        return v
    }

    /// Every remembered "Then run" that is still fresh (what the form reads when it opens).
    public func freshSSHRuns(now: Date = Date()) -> [String: String] {
        sshRun.filter { k, _ in freshSSHRun(host: k, now: now) != nil }
    }

    /// Forgets the remembered "Then run" for `host` (the form's `×`).
    public mutating func forgetSSHRun(host: String) {
        let key = SSHRun.key(host)
        sshRun[key] = nil
        sshRunAt[key] = nil
    }

    public mutating func recordRewrite(_ instruction: String, limit: Int = 6) {
        let t = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        rewriteInstructions = Self.bump(t, in: rewriteInstructions, limit: limit)
    }

    public mutating func recordSSH(host: String, remoteDir: String? = nil, limit: Int = 8) {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty else { return }
        sshHosts = Self.bump(h, in: sshHosts, limit: limit)
        if let dir = remoteDir?.trimmingCharacters(in: .whitespacesAndNewlines), !dir.isEmpty {
            remoteDirs[h] = Self.bump(dir, in: remoteDirs[h] ?? [], limit: limit)
        }
    }

    private static func bump(_ value: String, in list: [String], limit: Int) -> [String] {
        Array(([value] + list.filter { $0 != value }).prefix(limit))
    }
}

/// The word-level edits that turn `original` into `revised`, last first, so a fix can be applied in place (select the
/// words, type the new ones) and the app keeps its own paragraphs, fonts, links and signature.
/// Ranges are UTF-16 in `original`. A pure insertion takes the word before it along, so no edit is empty.
/// Usage: `for e in InPlaceEdits.edits(original: mine, revised: fixed) { select(e.range); type(e.replacement) }`
public enum InPlaceEdits {
    public struct Edit: Sendable, Equatable {
        public let range: NSRange
        public let replacement: String
        public init(range: NSRange, replacement: String) { self.range = range; self.replacement = replacement }
    }

    /// nil when the change isn't a set of small word edits (whitespace or line structure changed, or too many edits).
    public static func edits(original: String, revised: String, maxEdits: Int = 60) -> [Edit]? {
        var out: [Edit] = []
        var pos = 0                       // UTF-16 offset in original
        var pendingStart: Int?, removed = "", added = ""
        var lastSame = ""                 // the same-text before the pending change (for insertions)
        func flush() -> Bool {
            guard let start = pendingStart else { return true }
            defer { pendingStart = nil; removed = ""; added = "" }
            var loc = start, rem = removed, add = added
            // whitespace or line breaks changing alone: not a word edit
            if rem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && add.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return rem == add }
            if rem.contains("\n") || add.contains("\n") { return false }
            // drop whitespace both sides share at the ends
            while let r = rem.first, let a = add.first, r == a, r.isWhitespace { rem.removeFirst(); add.removeFirst(); loc += String(r).utf16.count }
            while let r = rem.last, let a = add.last, r == a, r.isWhitespace { rem.removeLast(); add.removeLast() }
            if rem.isEmpty {              // insertion: take the word before it along
                let gap = String(lastSame.reversed().prefix { $0 == " " || $0 == "\t" }.reversed())
                let word = String(lastSame.dropLast(gap.count).reversed().prefix { !$0.isWhitespace }.reversed())
                guard !word.isEmpty else { return false }
                loc -= (word + gap).utf16.count; rem = word + gap; add = word + gap + add
            }
            out.append(Edit(range: NSRange(location: loc, length: rem.utf16.count), replacement: add))
            return true
        }
        for seg in TextDiff.diff(original: original, revised: revised) {
            switch seg {
            case .same(let s):
                guard flush() else { return nil }
                lastSame = s; pos += s.utf16.count
            case .removed(let s):
                if pendingStart == nil { pendingStart = pos }
                removed += s; pos += s.utf16.count
            case .added(let s):
                if pendingStart == nil { pendingStart = pos }
                added += s
            }
        }
        guard flush(), out.count <= maxEdits else { return nil }
        return out.reversed()
    }
}

/// Maps positions between two texts that differ only in blanks (AXValue vs a web page's text) by counting non-blank
/// characters. Usage: `BlankCount.offset(in: page, nonBlank: BlankCount.nonBlank(prefix), startOfNext: true)`
public enum BlankCount {
    public static func nonBlank(_ s: String) -> Int { s.reduce(0) { $1.isWhitespace ? $0 : $0 + 1 } }

    /// UTF-16 offset in `text` after `n` non-blank characters: at the start of the next non-blank one (`startOfNext`),
    /// or right after the n-th. nil when `text` has fewer.
    public static func offset(in text: String, nonBlank n: Int, startOfNext: Bool) -> Int? {
        var seen = 0, pos = 0
        if n == 0 && !startOfNext { return 0 }
        for ch in text {
            if !ch.isWhitespace {
                if seen == n && startOfNext { return pos }
                seen += 1
                pos += ch.utf16.count
                if seen == n && !startOfNext { return pos }
            } else {
                pos += ch.utf16.count
            }
        }
        return seen == n && startOfNext ? pos : nil
    }
}

/// Removes what a model wraps around a drafted reply: a whole-reply code fence, a "Here is a draft reply:" lead-in, a
/// bare `Subject:` line, and an echoed `---` + `From:` / `On … wrote:` thread tail. Anything else comes back untouched.
/// Usage: `ReplyTidy.tidy("Here's your reply:\n\nHi Sarah,\n…")` → "Hi Sarah,\n…"
public enum ReplyTidy {
    private static let preamble = try! NSRegularExpression(
        pattern: #"^[*_ \t]*(?:(?:sure|certainly|of course)[!,.]?\s+)?(?:here(?:'s|’s| is| are)\s+(?:a |an |your |the |my )?(?:[a-z]+ ){0,2}(?:draft|reply|response)(?: [a-z]+){0,2}|(?:draft|suggested|proposed) (?:reply|response|email))[ \t]*:[*_ \t]*$"#,
        options: [.caseInsensitive]
    )
    private static let subject = try! NSRegularExpression(pattern: #"^Subject:[ \t]*\S.*$"#, options: [.caseInsensitive])
    private static let fence = try! NSRegularExpression(pattern: #"^[ \t]{0,3}(`{3,})[ \t]*([A-Za-z]*)[ \t]*$"#)
    private static let rule = try! NSRegularExpression(pattern: #"^[ \t]*(?:-{3,}|_{3,})[ \t]*$"#)
    private static let threadHead = try! NSRegularExpression(pattern: #"^(?:From:[ \t]*\S|On .{0,200}wrote:[ \t]*$)"#)

    private static func matches(_ re: NSRegularExpression, _ s: String) -> NSTextCheckingResult? {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }

    public static func tidy(_ text: String) -> String {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var changed = false
        func trimBlank() {
            while let f = lines.first, f.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
            while let l = lines.last, l.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeLast() }
        }
        trimBlank()
        guard lines.count > 1 else { return text }

        if matches(preamble, lines[0].trimmingCharacters(in: .whitespaces)) != nil {
            lines.removeFirst(); changed = true; trimBlank()
        }
        if lines.count > 2, matches(subject, lines[0]) != nil,
           lines[1].trimmingCharacters(in: .whitespaces).isEmpty {
            lines.removeFirst(); changed = true; trimBlank()
        }
        if let inner = unwrapped(lines) { lines = inner; changed = true; trimBlank() }
        // leaked thread: a rule line, then (after blanks) From: / On … wrote:
        for i in lines.indices.dropFirst() where matches(rule, lines[i]) != nil {
            var j = i + 1
            while j < lines.count, lines[j].trimmingCharacters(in: .whitespaces).isEmpty { j += 1 }
            guard j < lines.count else { break }
            let head = lines[j] + (lines[j].hasPrefix("On ") && !lines[j].contains("wrote:") && j + 1 < lines.count ? " " + lines[j + 1] : "")
            if matches(threadHead, head) != nil {
                lines = Array(lines[..<i]); changed = true; trimBlank(); break
            }
        }
        return changed ? lines.joined(separator: "\n") : text
    }

    /// The lines inside one fence that wraps the whole reply, nil when the fence is a genuine code block.
    private static func unwrapped(_ lines: [String]) -> [String]? {
        guard lines.count >= 3, let open = matches(fence, lines[0]), let close = matches(fence, lines[lines.count - 1]) else { return nil }
        let ns0 = lines[0] as NSString, ns1 = lines[lines.count - 1] as NSString
        let n = open.range(at: 1).length, lang = ns0.substring(with: open.range(at: 2)).lowercased()
        guard ns1.substring(with: close.range(at: 2)).isEmpty, close.range(at: 1).length >= n else { return nil }
        let inner = Array(lines[1..<(lines.count - 1)])
        let interior = inner.compactMap { matches(fence, $0)?.range(at: 1).length }
        if ["markdown", "md", "email", "plaintext"].contains(lang) {
            return interior.count % 2 == 0 ? inner : nil     // ```bash … ``` pairs inside are kept
        }
        guard lang.isEmpty || lang == "text" || lang == "plain" else { return nil }
        return interior.contains { $0 >= n } ? nil : inner
    }
}
