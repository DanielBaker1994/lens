import Foundation

/// The email thread Grammar fast sends along when the polish is a reply: the quoted chain below the text in a reply
/// compose body, or the open message / conversation in the reading pane. Pure logic: parsing the chain (messages, names),
/// trimming to the newest messages, the context file, the status line and the guard against a reply that repeats the thread.
/// Capture (Accessibility) is `ThreadCapture` in the app.
/// Usage: `let t = ThreadContext.make(raw: quoted, source: .composeQuote, owner: "Dan Baker")`; `t.statusLine`; `t.fileText`
public struct ThreadContext: Equatable, Sendable {
    public enum Source: String, Equatable, Sendable {
        case composeQuote = "compose quote"
        case readingPane = "reading pane"
    }

    public var source: Source
    /// the thread as sent to the agent, newest messages first, already trimmed
    public var text: String
    /// nil when the chain could not be split into messages
    public var messageCount: Int?
    /// first names / display names in order of first appearance; the owner is "you"
    public var names: [String]
    public var wordCount: Int
    /// older messages were cut to stay under `limit`
    public var trimmed: Bool
    /// the owner's name as handed to the agent ("who is you"), empty when unknown
    public var owner: String

    /// newest characters kept (about 10k tokens)
    public static let limit = 40_000

    /// A window that is a fresh compose ("New message - Mail - Outlook", desktop "Untitled", "(No subject)"): it replies to nothing, so with no quoted
    /// chain there is no thread, and the window's other text (folders, ribbon, form labels) must never be read as one.
    public static func isNewMessage(windowTitle: String?) -> Bool {
        let t = (windowTitle ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        return ["new message", "untitled", "(no subject)", "new email", "new mail"].contains { t == $0 || t.hasPrefix($0 + " ") || t.hasPrefix($0 + "-") || t.hasPrefix($0 + " -") || t.hasPrefix($0 + " –") }
    }
    public static let trimmedNote = "older messages trimmed"
    public static let tip = "Thread context needs Sonnet or Haiku"
    public static let previewTitle = "Thread context · what is sent with your text"

    // MARK: parsing

    /// where each message starts: "From:" header blocks (also flattened onto one line), "On … wrote:", "-----Original Message-----",
    /// and Outlook Web's "Name <address>" line over a "To:" line
    private static let fromLine = try! NSRegularExpression(pattern: #"^[ \t>]*(?:From|Van|De|Von)[ \t]?:[ \t ]*(\S[^\r\n]*)$"#,
                                                           options: [.anchorsMatchLines, .caseInsensitive])
    private static let followLine = try! NSRegularExpression(pattern: #"^[ \t>]*(?:Sent|Date|To|Cc|Subject|Envoyé|Gesendet|Verzonden|Enviado|Inviato)[ \t]?:\s"#,
                                                             options: [.anchorsMatchLines, .caseInsensitive])
    private static let wroteLine = try! NSRegularExpression(pattern: #"^[ \t>]*On [^\r\n]{4,240}?wrote:[ \t]*\r?$"#,
                                                            options: [.anchorsMatchLines, .caseInsensitive])
    private static let wroteSplit = try! NSRegularExpression(pattern: #"^[ \t>]*On [^\r\n]{4,180}\r?\n[^\r\n]{1,180}wrote:[ \t]*\r?$"#,
                                                             options: [.anchorsMatchLines, .caseInsensitive])
    private static let addressLine = try! NSRegularExpression(pattern: #"^[ \t]*([^\r\n<>:]{2,80}?)[ \t]*<[^<>@\s]+@[^<>\s]+>[^\r\n]{0,120}$"#,
                                                              options: [.anchorsMatchLines])
    private static let originalMarker = try! NSRegularExpression(pattern: #"^-{2,}\s*Original Message\s*-{2,}[ \t]*\r?$"#,
                                                                 options: [.anchorsMatchLines, .caseInsensitive])
    private static let flattened = try! NSRegularExpression(
        pattern: #"^[ \t>]*(?:From|Van|De|Von)[ \t]?:\s*([^\r\n]{1,300}?)\s(?:Sent|Date|Envoyé|Gesendet)[ \t]?:\s[^\r\n]{1,200}?\s(?:To|À|An|Aan|Para)[ \t]?:\s"#,
        options: [.anchorsMatchLines, .caseInsensitive])

    /// One message found in the chain: where it starts (UTF-16) and who wrote it.
    struct Boundary: Equatable { var location: Int; var name: String }

    static func boundaries(in text: String) -> [Boundary] {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var found: [Boundary] = []
        func add(_ loc: Int, _ name: String) {
            if let last = found.last, loc < last.location + 3 { return }   // the same message seen by two patterns
            found.append(Boundary(location: loc, name: name))
        }
        // flattened "From: X Sent: … To: …" first (it also matches `fromLine`)
        var flat = Set<Int>()
        for m in flattened.matches(in: text, range: all) {
            flat.insert(m.range.location)
            found.append(Boundary(location: m.range.location, name: personName(ns.substring(with: m.range(at: 1)))))
        }
        for m in fromLine.matches(in: text, range: all) where !flat.contains(m.range.location) {
            // an Outlook header: Sent: / Date: / To: / Subject: within the next lines (a prose line starting "From:" is not one)
            let tail = ns.substring(from: NSMaxRange(m.range))
            let next = tail.split(separator: "\n", maxSplits: 5, omittingEmptySubsequences: false).dropFirst().prefix(4).joined(separator: "\n")
            guard followLine.firstMatch(in: next, range: NSRange(location: 0, length: (next as NSString).length)) != nil else { continue }
            found.append(Boundary(location: m.range.location, name: personName(ns.substring(with: m.range(at: 1)))))
        }
        for m in wroteLine.matches(in: text, range: all) { found.append(Boundary(location: m.range.location, name: nameBeforeWrote(ns.substring(with: m.range)))) }
        for m in wroteSplit.matches(in: text, range: all) { found.append(Boundary(location: m.range.location, name: nameBeforeWrote(ns.substring(with: m.range)))) }
        // Outlook Web reading pane: "Anna Lee <anna@x.com>" over a "To:" line
        for m in addressLine.matches(in: text, range: all) {
            let after = ns.substring(from: NSMaxRange(m.range)).split(separator: "\n", maxSplits: 3, omittingEmptySubsequences: true).prefix(2).joined(separator: "\n")
            guard after.range(of: #"^[ \t]*(?:To|Cc)[ \t]?:"#, options: [.regularExpression, .caseInsensitive]) != nil
                    || after.range(of: #"\n[ \t]*(?:To|Cc)[ \t]?:"#, options: [.regularExpression, .caseInsensitive]) != nil else { continue }
            found.append(Boundary(location: m.range.location, name: personName(ns.substring(with: m.range(at: 1)))))
        }
        for m in originalMarker.matches(in: text, range: all) { found.append(Boundary(location: m.range.location, name: "")) }
        // sort, merge the ones within a few characters (one message seen by two patterns); an "Original Message" marker
        // right above its own "From:" block is one message
        found.sort { $0.location < $1.location }
        var merged: [Boundary] = []
        for b in found {
            if let last = merged.last {
                let gap = b.location - last.location
                if gap < 3 || (last.name.isEmpty && gap < 120) {
                    if last.name.isEmpty { merged[merged.count - 1].name = b.name }
                    continue
                }
            }
            merged.append(b)
        }
        return merged
    }

    /// "Anna Lee <anna@x.com>" → "Anna Lee"; "Lee, Anna" stays; quotes and trailing stuff dropped; an address alone stays as it is
    static func personName(_ raw: String) -> String {
        var s = raw
        if let lt = s.firstIndex(of: "<") { let before = s[..<lt].trimmingCharacters(in: .whitespaces); s = before.isEmpty ? String(s[lt...]).trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) : before }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'“”;,"))
        if let r = s.range(of: #"\s{2,}"#, options: .regularExpression) { s = String(s[..<r.lowerBound]) }   // "Anna Lee   Mon 12/3 …"
        if s.count > 60 { s = String(s.prefix(60)) }
        return s
    }

    /// "On Mon, 3 Dec 2026, Anna <a@x> wrote:" / "On Mon, Dec 1, 2026 at 9:00 AM Sarah Connor wrote:" → the name at the end
    static func nameBeforeWrote(_ line: String) -> String {
        var s = line.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: " ")
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "> \t"))
        guard let w = s.range(of: "wrote:", options: [.caseInsensitive, .backwards]) else { return "" }
        s = String(s[..<w.lowerBound])
        var email = ""
        if let r = s.range(of: #"<[^<>]*>"#, options: .regularExpression) { email = String(s[r]).trimmingCharacters(in: CharacterSet(charactersIn: "<>")); s.removeSubrange(r) }
        let stop: Set<String> = ["am", "pm", "at", "on", "mon", "tue", "wed", "thu", "fri", "sat", "sun", "monday", "tuesday", "wednesday", "thursday", "friday",
                                 "saturday", "sunday", "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec", "january",
                                 "february", "march", "april", "june", "july", "august", "september", "october", "november", "december"]
        var tokens: [String] = []
        for tok in s.split(whereSeparator: { $0 == " " || $0 == "\t" }).reversed() {
            let t = String(tok)
            if t.contains(where: \.isNumber) || stop.contains(t.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.:"))) { break }
            if t.hasSuffix(",") && !tokens.isEmpty { break }
            tokens.insert(t.trimmingCharacters(in: CharacterSet(charactersIn: ",\"“”")), at: 0)
            if tokens.count >= 4 { break }
        }
        let name = tokens.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? email : name
    }

    /// Splits the chain into its messages (text before the first boundary is one more message when `leadingIsMessage`).
    static func messages(in text: String, leadingIsMessage: Bool) -> [(name: String, text: String)] {
        let ns = text as NSString
        let bs = boundaries(in: text)
        guard let first = bs.first else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [("", text)]
        }
        var out: [(name: String, text: String)] = []
        let lead = ns.substring(to: first.location)
        let hasLead = !lead.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // a lead counts as a message only when it looks like a body (several lines or long), not a subject line / toolbar text
        let leadLines = lead.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        let leadIsBody = leadLines > 1 || lead.trimmingCharacters(in: .whitespacesAndNewlines).count > 80
        let leadAsMessage = hasLead && leadingIsMessage && leadIsBody
        if leadAsMessage { out.append(("", lead)) }
        for (i, b) in bs.enumerated() {
            let end = i + 1 < bs.count ? bs[i + 1].location : ns.length
            let start = (i == 0 && hasLead && !leadAsMessage) ? 0 : b.location   // stray text above the first header goes with it
            out.append((b.name, ns.substring(with: NSRange(location: start, length: end - start))))
        }
        return out
    }

    // MARK: building

    /// Parses and trims `raw` (`source` says where it came from; `owner` = the user's name, shown as "you").
    /// nil when there is nothing but whitespace.
    public static func make(raw: String, source: Source, owner: String = "", limit: Int = ThreadContext.limit) -> ThreadContext? {
        let cleaned = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let msgs0 = messages(in: cleaned, leadingIsMessage: source == .readingPane)
        let boundaryCount = boundaries(in: cleaned).count
        var trimmed = false
        // keep the newest messages (the chain reads newest first) up to `limit` characters, cut at a message boundary
        var kept: [(name: String, text: String)] = []
        var size = 0
        for m in msgs0 {
            if size + m.text.count > limit && !kept.isEmpty { trimmed = true; break }
            kept.append(m); size += m.text.count
        }
        if kept.count == 1, let only = kept.first, only.text.count > limit {   // one huge message: cut at a paragraph, never mid-word
            let cut = String(only.text.prefix(limit))
            let atPara = cut.range(of: "\n\n", options: .backwards).map { String(cut[..<$0.lowerBound]) } ?? cut
            kept = [(only.name, atPara)]; trimmed = true
        }
        let msgs = kept
        let body = msgs.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let count: Int? = (boundaryCount == 0 && source == .readingPane) || msgs.isEmpty ? nil : msgs.count
        var names: [String] = []
        let me = ownerTokens(owner)
        for m in msgs where !m.name.isEmpty {
            let n = isOwner(m.name, tokens: me) ? "you" : m.name
            if !names.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { names.append(n) }
        }
        let words = body.split(whereSeparator: \.isWhitespace).count
        return ThreadContext(source: source, text: body, messageCount: count, names: names, wordCount: words, trimmed: trimmed, owner: owner)
    }

    static func ownerTokens(_ owner: String) -> [String] {
        owner.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 1 }
    }
    /// every part of the sender's name is a part of the owner's name ("Dan Baker" = "Baker, Dan", "Dan"; "Daniel Smith" is not)
    static func isOwner(_ name: String, tokens: [String]) -> Bool {
        guard !tokens.isEmpty else { return false }
        let parts = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 1 && $0 != "via" }
        return !parts.isEmpty && parts.allSatisfy { tokens.contains($0) }
    }

    // MARK: what the panel and the agent see

    /// `Thread: 4 messages · Anna, Raj, you · 1.2k words`; parts that are unknown are left out
    public var statusLine: String {
        var parts: [String] = []
        if let n = messageCount { parts.append("\(n) message\(n == 1 ? "" : "s")" + (trimmed ? " (older trimmed)" : "")) }
        if !names.isEmpty { parts.append(names.prefix(6).joined(separator: ", ") + (names.count > 6 ? "…" : "")) }
        parts.append(Self.words(wordCount))
        return "Thread: " + parts.joined(separator: " · ")
    }

    static func words(_ n: Int) -> String {
        n >= 1000 ? String(format: "%.1fk words", Double(n) / 1000) : "\(n) word\(n == 1 ? "" : "s")"
    }
    /// Which thread this is: a stable hash of its text (FNV-1a), kept in the history instead of the thread itself.
    public var key: String { Self.hashKey(text) }
    static func hashKey(_ text: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in text.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 16)
    }

    /// The file the agent reads (`ctx-<ts>.md`): a few facts about the owner and the source, then the thread, newest first.
    public var fileText: String {
        var head = "# Thread context (read only: never return it)\n\n"
        head += "- Owner (\"you\" in the thread, the person you write the reply for): " + (owner.isEmpty ? "not known: work it out from the thread" : owner) + "\n"
        head += "- Source: \(source.rawValue)" + (source == .composeQuote ? " (the quoted chain under the reply being written)" : " (the message open in the reading pane)") + "\n"
        if let n = messageCount { head += "- Messages: \(n), newest first\n" }
        if trimmed { head += "- Note: \(Self.trimmedNote) (only the newest are here)\n" }
        return head + "\n---\n\n" + text + "\n" + (trimmed ? "\n[\(Self.trimmedNote)]\n" : "")
    }

    /// The thread text shown in the preview overlay: exactly what the agent gets.
    public var previewText: String { fileText }

    /// Log line: never the thread text
    public var logSummary: String {
        "source=\(source.rawValue) messages=\(messageCount.map(String.init) ?? "?") chars=\(text.count) \(trimmed ? "trimmed" : "whole")"
    }

    // MARK: guard

    private static let headerBlock = try! NSRegularExpression(
        pattern: #"^[ \t>]*From[ \t]?:[ \t]*\S[^\r\n]*\r?\n(?:[ \t>]*\r?\n)?[ \t>]*(?:Sent|Date|To|Subject|Cc)[ \t]?:|^[ \t>]*On [^\r\n]{4,240}wrote:[ \t]*\r?$|^-{2,}\s*Original Message\s*-{2,}"#,
        options: [.anchorsMatchLines, .caseInsensitive])

    /// A reply that repeats the thread: an echoed header block ("From: … Sent: …", "On … wrote:", "Original Message") the box
    /// did not have, or two or more long lines copied from the thread. `ReplyTidy.tidy` has stripped a trailing echo before.
    public static func leaksThread(reply: String, thread: String, original: String) -> Bool {
        let ns = reply as NSString
        let range = NSRange(location: 0, length: ns.length)
        if headerBlock.firstMatch(in: reply, range: range) != nil {
            let o = original as NSString
            if headerBlock.firstMatch(in: original, range: NSRange(location: 0, length: o.length)) == nil { return true }
        }
        func norm(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }
        let replyN = norm(reply), originN = norm(original)
        var copied = 0
        var seen = Set<String>()
        for line in thread.components(separatedBy: "\n") {
            let l = norm(line)
            guard l.count >= 40, seen.insert(l).inserted, !originN.contains(l) else { continue }
            if replyN.contains(l) { copied += 1 }
            if copied >= 2 { return true }
        }
        return false
    }

    /// The reply from a polish with thread context: a trailing echoed thread stripped, then nil-or-reason for a copy of it left.
    public static func cleanReply(_ reply: String, thread: String, original: String) -> (text: String, leaked: Bool) {
        let tidy = ReplyTidy.tidy(reply)
        return (tidy, leaksThread(reply: tidy, thread: thread, original: original))
    }
}
