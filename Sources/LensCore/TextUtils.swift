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

/// Outlook Web URL matching and compose deeplink resolution (pure helpers shared by Chrome/TextIO).
/// Usage: `OutlookWeb.composeURL(customURL: nil, bookmarkURLs: urls)`
public enum OutlookWeb {
    public static let defaultComposeURL = "https://outlook.cloud.microsoft/mail/deeplink/compose"

    /// True when `url` is an Outlook Web page (or matches a configured `customURL` host/path prefix).
    public static func matchesURL(_ url: String, customURL: String? = nil) -> Bool {
        if DefaultActions.isOutlookWebURL(url) { return true }
        guard let custom = customURL?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty,
              let target = URL(string: url), let expected = URL(string: custom),
              let tHost = target.host?.lowercased(), let eHost = expected.host?.lowercased(),
              tHost == eHost, target.port == expected.port else { return false }
        let ePath = expected.path
        if ePath.isEmpty || ePath == "/" { return true }
        return target.path == ePath || target.path.hasPrefix(ePath + "/")
    }

    /// True when a URL points directly to an Outlook Web compose view.
    public static func isComposeURL(_ url: String) -> Bool {
        url.lowercased().contains("/compose")
    }

    /// Picks the Outlook Web compose URL to open when no Outlook Web tab is already open in Chrome.
    public static func composeURL(customURL: String? = nil, bookmarkURLs: [String] = []) -> String {
        if let custom = customURL?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            if DefaultActions.isOutlookWebURL(custom), let u = URL(string: custom), let host = u.host {
                let p = u.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
                if p.isEmpty || p == "mail" || p == "mail/0" {
                    return "https://\(host)/mail/deeplink/compose"
                }
            }
            return custom
        }
        if let bm = bookmarkURLs.first(where: { DefaultActions.isOutlookWebURL($0) }),
           let host = URL(string: bm)?.host {
            return "https://\(host)/mail/deeplink/compose"
        }
        return defaultComposeURL
    }
}

/// Detects whether plain text looks like Markdown (headings, **bold**, lists, links, or fenced code).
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

    private static let emailAppNames: Set<String> = Set(DefaultActions.mailAppIDs + ["Microsoft Outlook", "Mail"])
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

/// AppleScript that attaches POSIX paths (argv) to Outlook desktop's frontmost draft or a new draft; never sends.
public enum OutlookAppleScript {
    public static let attachSource = """
    on run argv
        set fileList to {}
        repeat with p in argv
            set end of fileList to POSIX file (p as text)
        end repeat
        tell application id "com.microsoft.Outlook"
            set msg to missing value
            set draftWin to missing value
            repeat with w in windows
                try
                    if class of w is draft window then
                        set msg to object of w
                        set draftWin to w
                        exit repeat
                    end if
                end try
            end repeat
            if msg is missing value then
                set msg to make new outgoing message
            end if
            repeat with f in fileList
                make new attachment at msg with properties {file:(contents of f)}
            end repeat
            if draftWin is missing value then
                open msg
            else
                try
                    set index of draftWin to 1
                end try
            end if
            activate
            if draftWin is missing value then
                return "new"
            else
                return "draft"
            end if
        end tell
    end run
    """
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
