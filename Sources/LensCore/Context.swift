import CoreGraphics
import Foundation

/// What Lens knows about the app it was invoked over. Filled by Lens's ContextCapture; printed by `Lens probe --json`.
public struct AppContext: Sendable, Codable, Equatable {
    public var bundleID: String = ""
    public var appName: String = ""
    public var pid: Int32 = 0
    public var windowTitle: String?
    /// Focused window and field frames (Accessibility: top-left origin of the primary display), for placing the popup.
    public var windowFrame: CGRect?
    public var fieldFrame: CGRect?
    /// Page URL for browsers (AXWebArea's AXURL).
    public var url: String?
    public var focusedRole: String?
    public var focusedEditable = false
    /// Characters in the focused field, when it exposes its value.
    public var fieldLength: Int?
    /// True when EmailSplit found a quoted reply/forward thread in the focused field.
    public var hasQuotedThread = false
    /// True when the clipboard holds plain text detected as Markdown (headings, **bold**, lists, links, code fences).
    public var clipboardHasMarkdown = false
    public var selection: String?
    /// UTF-16 range of `selection` in the focused field (restored before pasting over it).
    public var selectionRange: NSRange?
    /// True when the focused element answered the selected-text query, so an empty selection is real.
    public var selectionReliable = false
    public var underMouse: String?
    /// "ax" or "ocr".
    public var underMouseSource: String?
    public var entities: [Entity] = []
    /// what is set up on this Mac, for `needs` ("webex" = a Webex token is stored, "jira_url" = configured)
    public var capabilities: [String] = []
    /// Finder selected file paths (from Accessibility when available).
    public var selectedFiles: [String] = []
    /// True when Finder answered the selected-files query (so empty really means nothing selected).
    public var selectedFilesReliable = false
    /// Accessibility granted to this process.
    public var axTrusted = false
    /// How web accessibility was switched on for this app ("manual", "enhanced", "none").
    public var webAX: String?
    public var notes: [String] = []

    public init() {}

    public var host: String? {
        guard let url, let u = URL(string: url) else { return nil }
        return u.host
    }

    public var hasSelection: Bool { !(selection ?? "").isEmpty }

    /// Entities from the selection first, then the text under the mouse.
    public mutating func refreshEntities() {
        var all: [Entity] = []
        if let s = selection, !s.isEmpty { all += Entities.detect(s) }
        if let m = underMouse, !m.isEmpty { all += Entities.detect(m) }
        var seen = Set<Entity>()
        entities = all.filter { seen.insert($0).inserted }
    }

    /// One line for the palette header: "Google Chrome · outlook.live.com · 312 chars selected".
    public var summary: String {
        var parts = [appName.isEmpty ? bundleID : appName]
        if let h = host { parts.append(h) } else if let t = windowTitle, !t.isEmpty { parts.append(String(t.prefix(40))) }
        if let s = selection, !s.isEmpty {
            parts.append("\(s.count) chars selected")
        } else if focusedEditable {
            parts.append(fieldLength.map { "field, \($0) chars" } ?? "text field")
        }
        if let e = entities.first { parts.append("\(e.kind.rawValue) \(Self.short(e.value))") }
        return parts.joined(separator: " · ")
    }

    public static func short(_ s: String, _ n: Int = 48) -> String {
        s.count <= n ? s : "…" + s.suffix(n - 1)
    }
}

/// Splits a leading `---` YAML block off agent output (mdgen's email agent adds a subject there).
/// Usage: `let (meta, body) = Frontmatter.split(text)`
public enum Frontmatter {
    public static func split(_ text: String) -> (meta: String?, body: String) {
        let t = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        guard t.hasPrefix("---\n") else { return (nil, text) }
        let rest = t.dropFirst(4)
        guard let end = rest.range(of: "\n---\n") ?? rest.range(of: "\n---", options: .anchored.union(.backwards)) else { return (nil, text) }
        let meta = String(rest[..<end.lowerBound])
        var body = String(rest[end.upperBound...])
        while body.hasPrefix("\n") { body.removeFirst() }
        return (meta, body)
    }
}

/// Splits an email body into what you wrote and the quoted thread below it (reply/forward headers).
/// Usage: `let s = EmailSplit.split(body, windowTitle: ctx.windowTitle); s.mine`, `s.rest`, `s.uncertain`
public enum EmailSplit {
    public struct Parts: Sendable, Equatable {
        public var mine: String
        public var rest: String
        /// UTF-16 length of `mine` as it sits at the start of the body (what to select before pasting)
        public var mineLength: Int
        /// True when no clean reply header was found but the body looks like it may contain a quoted thread.
        public var uncertain: Bool

        public init(mine: String, rest: String, mineLength: Int, uncertain: Bool = false) {
            self.mine = mine
            self.rest = rest
            self.mineLength = mineLength
            self.uncertain = uncertain
        }
    }

    private static let header = try! NSRegularExpression(pattern: #"^(?:From|Van|De|Von):\s[^\r\n]+\r?$"#, options: [.anchorsMatchLines])
    private static let followers = try! NSRegularExpression(pattern: #"^(?:Sent|Date|To|Subject|Cc|Envoyé|Gesendet|Verzonden):\s"#, options: [.anchorsMatchLines])
    private static let markers = [
        #"^-{2,}\s*(?:Original Message|Forwarded message|Weitergeleitete Nachricht|Message d'origine)\s*-{2,}"#,
        #"^_{5,}[ \t]*\r?$"#,
        #"^[─━—–]{5,}[ \t]*\r?$"#,
        #"^On [^\r\n]{4,240}wrote:[ \t]*\r?$"#,
        #"^On [^\r\n]{4,180}\r?\n[^\r\n]{1,180}wrote:[ \t]*\r?$"#,
        #"^Begin forwarded message:[ \t]*\r?$"#,
        #"^>{1,3}\s*On [^\r\n]{4,240}wrote:[ \t]*\r?$"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.anchorsMatchLines, .caseInsensitive]) }

    private static let weakClues = [
        #"^>\s*\S"#,
        #"wrote:[ \t]*\r?$"#,
        #"\b(?:Original Message|Forwarded message)\b"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.anchorsMatchLines, .caseInsensitive]) }
    private static let midBodyHeader = try! NSRegularExpression(pattern: #"^(?:From|Sent|Date|To|Subject|Cc|Envoyé|Gesendet|Verzonden):\s"#, options: [.anchorsMatchLines])
    private static let replyTitle = try! NSRegularExpression(pattern: #"(?:^|\b)(?:re|fwd?):\s"#, options: [.caseInsensitive])
    private static let paraBreak = try! NSRegularExpression(pattern: #"\r?\n[ \t]*\r?\n"#)
    /// Sender/timestamp header patterns inside a reply tail (avoids bare prose times like "2:30 PM" or inline emails).
    private static let replyTailClues = [
        #"<[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}>"#,
        #"^[ \t]*[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}[ \t]*\r?$"#,
        #"(?:(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)\w*,?\s+)?(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\w*\.?\s+\d{1,2},?\s+\d{2,4}[^\r\n]{0,20}\d{1,2}:\d{2}"#,
        #"\b\d{4}-\d{2}-\d{2}[ T]\d{1,2}:\d{2}\b"#,
        #"\b\d{1,2}/\d{1,2}/\d{2,4},?\s+\d{1,2}:\d{2}\b"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.anchorsMatchLines, .caseInsensitive]) }

    public static func split(_ body: String, windowTitle: String? = nil) -> Parts {
        let ns = body as NSString
        let all = NSRange(location: 0, length: ns.length)
        var cut = ns.length
        for re in markers { if let m = re.firstMatch(in: body, range: all) { cut = min(cut, m.range.location) } }
        // "From: …" counts only when Sent:/Date:/To: follows within the next few lines (an Outlook reply header)
        for m in header.matches(in: body, range: all) where m.range.location < cut {
            let after = NSRange(location: m.range.location, length: min(450, ns.length - m.range.location))
            if followers.firstMatch(in: body, range: after) != nil { cut = m.range.location; break }
        }
        var uncertain = false
        if cut == ns.length && ns.length > 0 {
            if weakClues.contains(where: { $0.firstMatch(in: body, range: all) != nil }) {
                uncertain = true
            } else if let m = midBodyHeader.firstMatch(in: body, range: all), m.range.location > 0 {
                uncertain = true
            } else if let title = windowTitle,
                      replyTitle.firstMatch(in: title, range: NSRange(location: 0, length: (title as NSString).length)) != nil,
                      let br = paraBreak.firstMatch(in: body, range: all) {
                let tailLoc = br.range.location + br.range.length
                let tailRange = NSRange(location: tailLoc, length: ns.length - tailLoc)
                if replyTailClues.contains(where: { $0.firstMatch(in: body, range: tailRange) != nil }) { uncertain = true }
            }
        }
        var mine = ns.substring(to: cut)
        while let last = mine.unicodeScalars.last, CharacterSet.whitespacesAndNewlines.contains(last) { mine.unicodeScalars.removeLast() }
        return Parts(mine: mine, rest: ns.substring(from: cut), mineLength: (mine as NSString).length, uncertain: uncertain)
    }

    /// True when `body` contains a cleanly located quoted reply/forward thread below the user's part.
    public static func hasQuotedThread(_ body: String) -> Bool {
        !split(body).rest.isEmpty
    }
}

/// Builds and cleans the temp-file prompt sent to `mdgen polish` for "Draft reply from my notes".
/// Usage: `let fileText = ReplyPrompt.format(notes: parts.mine, thread: parts.rest)`
public enum ReplyPrompt {
    public static let notesHeading = "# MY NOTES"
    public static let threadHeading = "# THREAD (context, do not rewrite)"

    private static let leakedThread = try! NSRegularExpression(
        pattern: #"(?:^|\r?\n)[ \t]*#+\s*THREAD\s*\(context,\s*do not rewrite\)[ \t]*(?:\r?\n|$)"#,
        options: [.caseInsensitive]
    )
    private static let leakedNotes = try! NSRegularExpression(
        pattern: #"^\s*#+\s*MY NOTES[ \t]*(?:\r?\n|$)"#,
        options: [.caseInsensitive]
    )

    public static func format(notes: String, thread: String) -> String {
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedThread = thread.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        \(notesHeading)

        \(trimmedNotes)

        ---

        \(threadHeading)

        \(trimmedThread)
        """
    }

    /// Strips leaked prompt headings or thread section if the agent left them in place; clean replies pass through untouched.
    public static func cleanOutput(_ text: String) -> String {
        var out = text
        var stripped = false
        let ns = out as NSString
        if let m = leakedThread.firstMatch(in: out, range: NSRange(location: 0, length: ns.length)) {
            out = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            stripped = true
            if out.hasSuffix("\n---") {
                out = String(out.dropLast(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else if out.hasSuffix("\r\n---") {
                out = String(out.dropLast(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else if out == "---" {
                out = ""
            }
        }
        let ns2 = out as NSString
        if let m = leakedNotes.firstMatch(in: out, range: NSRange(location: 0, length: ns2.length)) {
            out = ns2.substring(from: m.range.location + m.range.length)
            stripped = true
        }
        return stripped ? out.trimmingCharacters(in: .whitespacesAndNewlines) : out
    }
}
