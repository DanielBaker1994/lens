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
    /// the clipboard's text splits into a table (`TextTable.looksLikeTable`): offers `Paste clipboard as table`
    public var clipboardHasTable = false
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
    /// Terminal context (from `rex` when available): active pane's working directory and ssh host.
    public var terminalCwd: String?
    public var terminalSSHHost: String?
    /// The Rex block (`block:…`) the terminal context was read from: Pane Shot captures that one.
    public var terminalBlock: String?
    /// The focused terminal pane's last screenful (`rex capture`, else the focused text area), for paths in recent output.
    public var terminalRecent: String?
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

    /// `capabilities` entry set when Lens has pinned or recent server folders (gates `needs = "saved-remote-dirs"`).
    public static let savedRemoteDirsCapability = "saved-remote-dirs"
    /// True when "Download from saved folder…" has folders to offer; keeps the terminal palette clear until then.
    public var hasSavedRemoteDirs: Bool {
        get { capabilities.contains(Self.savedRemoteDirsCapability) }
        set {
            capabilities.removeAll { $0 == Self.savedRemoteDirsCapability }
            if newValue { capabilities.append(Self.savedRemoteDirsCapability) }
            updateDownloadCapability()
        }
    }

    /// Set in an ssh pane or once Lens knows server folders: gates "SCP remote → local".
    public static let downloadCapability = "download-ready"
    public mutating func updateDownloadCapability() {
        capabilities.removeAll { $0 == Self.downloadCapability }
        if inRemoteShell || hasSavedRemoteDirs { capabilities.append(Self.downloadCapability) }
    }

    /// `capabilities` entry set when the terminal screen shows files or folders (gates "Mark files on screen…").
    public static let screenFilesCapability = "screen-files"
    /// Set when a local (not ssh) terminal screen shows files: gates "SCP local → remote".
    public static let localScreenFilesCapability = "local-screen-files"
    /// `capabilities` entry set when at least one file set exists (gates "Attach a file set…").
    public static let fileSetsCapability = "file-sets"
    /// the orb found writing issues in the field in front (the palette's "Review N issues" row)
    public static let writingIssuesCapability = "writing-issues"

    /// The files and folders the terminal screen shows, with the path Lens keeps for each (see `ScreenFiles`).
    public func screenFiles(home: String = NSHomeDirectory(),
                            kind: (String) -> ScreenFiles.Kind? = AppContext.diskKind) -> [ScreenFile] {
        guard DefaultActions.terminalIDs.contains(bundleID), let text = terminalRecent, !text.isEmpty else { return [] }
        let remote = inRemoteShell
        let cwd = remote ? nil : terminalCwd
        return ScreenFiles.find(text, cwd: cwd, home: home, host: remote ? terminalSSHHost : nil, kind: kind)
    }

    public static func diskKind(_ path: String) -> ScreenFiles.Kind? {
        var d: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &d) else { return nil }
        return d.boolValue ? .folder : .file
    }

    /// True in a terminal whose focused pane runs `ssh`: paths there are on the server, not this Mac.
    public var inRemoteShell: Bool {
        DefaultActions.terminalIDs.contains(bundleID) && !(terminalSSHHost ?? "").isEmpty
    }

    /// Entities from the selection, then the text under the mouse, then (terminals) file paths in the focused pane's
    /// recent output. Relative names resolve against the pane's folder: Rex's cwd or the last prompt locally; in an
    /// ssh pane only the remote prompt's folder, unchecked.
    public mutating func refreshEntities(home: String = NSHomeDirectory(),
                                         fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
                                         isFolder: (String) -> Bool = { p in
                                             var d: ObjCBool = false
                                             return FileManager.default.fileExists(atPath: p, isDirectory: &d) && d.boolValue
                                         }) {
        var all: [Entity] = []
        let remote = inRemoteShell
        let prompt = (terminalRecent ?? underMouse).flatMap(TerminalText.lastPromptFolder)
        let folder: String? = remote ? prompt : (terminalCwd.flatMap { $0.isEmpty ? nil : $0 } ?? prompt.map { TerminalText.expand($0, home: home) })
        for text in [selection, underMouse].compactMap({ $0 }).filter({ !$0.isEmpty }) {
            all += Entities.detect(text)
            guard let f = folder, f.hasPrefix("/") || (remote && f.hasPrefix("~")) else { continue }
            let rel = TerminalText.relativePaths(in: text, cwd: f) { remote ? TerminalText.looksLikeFile($0) : fileExists($0) }
            all += rel.map { Entity(.path, $0) }
        }
        if let recent = terminalRecent, !recent.isEmpty {
            // recent output: files only (not folders such as the prompt's own, nor /dev/null)
            all += TerminalText.recentPaths(recent, cwd: folder, home: home, remote: remote,
                                            fileExists: { fileExists($0) && !isFolder($0) && !$0.hasPrefix("/dev/") })
                .filter { !$0.hasPrefix("/dev/") && !$0.hasPrefix("/proc/") && $0 != folder }
                .map { Entity(.path, $0) }
        }
        var seen = Set<Entity>()
        entities = all.filter { seen.insert($0).inserted }
        capabilities.removeAll { $0 == Self.screenFilesCapability || $0 == Self.localScreenFilesCapability }
        if !screenFiles(home: home, kind: { p in fileExists(p) ? (isFolder(p) ? .folder : .file) : nil }).isEmpty {
            capabilities.append(Self.screenFilesCapability)
            if !inRemoteShell { capabilities.append(Self.localScreenFilesCapability) }
        }
        updateDownloadCapability()
    }

    /// Diagnostic one-liner for `Lens probe` CLI.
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

    /// The app as the palette names it ("Outlook Web", not "Google Chrome"; "Webex"): headers and Activity alike.
    public var displayAppName: String {
        if DefaultActions.isEmailContext(bundleID: bundleID, url: url) {
            if bundleID == "com.microsoft.Outlook" { return "Outlook" }
            if let u = url?.lowercased(), u.contains("mail.google.com") { return "Gmail" }
            return "Outlook Web"
        }
        if bundleID == "Cisco-Systems.Spark" { return "Webex" }
        return appName.isEmpty ? bundleID : appName
    }

    /// Clean, task-aware header for the popup UI (never dumps hostnames or terminal scrollback counts).
    public var headerSummary: String {
        let appLabel = appName.isEmpty ? bundleID : appName
        if DefaultActions.isEmailContext(bundleID: bundleID, url: url) {
            var parts = [displayAppName]
            if focusedRole == "AXTextArea" && focusedEditable {
                parts.append(hasQuotedThread ? "Reply draft" : "New message")
            }
            if hasSelection { parts.append("Selection") }
            if clipboardHasMarkdown { parts.append("Markdown on clipboard") }
            else if clipboardHasTable { parts.append("Table on clipboard") }
            return parts.joined(separator: " · ")
        }
        if bundleID == "Cisco-Systems.Spark" {
            var parts = ["Webex"]
            if hasSelection { parts.append("Selection") }
            else if focusedEditable { parts.append("Message draft") }
            return parts.joined(separator: " · ")
        }
        if DefaultActions.terminalIDs.contains(bundleID) {
            var parts = [appLabel]
            if let host = terminalSSHHost, !host.isEmpty { parts.append("ssh \(host)") }
            if let e = entities.first {
                let label = e.kind == .path ? URL(fileURLWithPath: e.target).lastPathComponent : Self.short(e.value, 32)
                parts.append(label)
            } else if hasSelection {
                parts.append("Selection")
            }
            return parts.joined(separator: " · ")
        }
        if bundleID == "com.apple.finder" {
            if selectedFiles.count == 1 {
                return "Finder · \(URL(fileURLWithPath: selectedFiles[0]).lastPathComponent)"
            } else if selectedFiles.count > 1 {
                let folders = selectedFiles.filter { Self.diskKind($0) == .folder }.count   // folders are items, not files
                let noun = folders == 0 ? "files" : folders == selectedFiles.count ? "folders" : "items"
                return "Finder · \(selectedFiles.count) \(noun) selected"
            }
            return "Finder"
        }
        var parts = [appLabel]
        if let h = host { parts.append(h) }
        if let e = entities.first {
            let label = e.kind == .path ? URL(fileURLWithPath: e.target).lastPathComponent : Self.short(e.value, 32)
            parts.append(label)
        } else if hasSelection {
            parts.append("Selection")
        }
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
        /// Trailing email signature block preserved untouched (not rewritten).
        public var signature: String
        public var rest: String
        /// UTF-16 length of `mine` as it sits at the start of the body (what to select before pasting)
        public var mineLength: Int
        /// True when no clean reply header was found but the body looks like it may contain a quoted thread.
        public var uncertain: Bool

        public init(mine: String, signature: String = "", rest: String, mineLength: Int, uncertain: Bool = false) {
            self.mine = mine
            self.signature = signature
            self.rest = rest
            self.mineLength = mineLength
            self.uncertain = uncertain
        }
    }

    private static let header = try! NSRegularExpression(
        pattern: #"^(?:From|Van|De|Von|Da|Från|Fra|Od)[ \t]?:[ \t\u00A0]*\S[^\r\n]*$"#, options: [.anchorsMatchLines])
    private static let followers = try! NSRegularExpression(
        pattern: #"^(?:Sent|Date|To|Subject|Cc|Envoyé|Gesendet|Verzonden|Enviado|Enviada em|Inviato|Skickat|Sendt|Datum|Data|Fecha|À|An|Aan|Para|A|Betreff|Onderwerp|Asunto|Assunto|Oggetto|Objet|Ämne|Emne)[ \t]?:\s"#,
        options: [.anchorsMatchLines])
    private static let markers = [
        #"^-{2,}\s*(?:Original Message|Forwarded message|Weitergeleitete Nachricht|Message d'origine)\s*-{2,}"#,
        #"^_{5,}[ \t]*\r?$"#,
        #"^[─━—–]{5,}[ \t]*\r?$"#,
        #"^On [^\r\n]{4,240}wrote:[ \t]*\r?$"#,
        #"^On [^\r\n]{4,180}\r?\n[^\r\n]{1,180}wrote:[ \t]*\r?$"#,
        #"^Begin forwarded message:[ \t]*\r?$"#,
        // Outlook Web header flattened onto one line: "From: Sam <s@x.com> Sent: Friday … To: Dan …"
        #"^(?:From|Van|De|Von)[ \t]?:[^\r\n]{1,300}?\s(?:Sent|Date|Envoyé|Gesendet|Verzonden|Enviado|Inviato)[ \t]?:\s[^\r\n]{1,200}?\s(?:To|À|An|Aan|Para|A)[ \t]?:\s"#,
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
        var signature = ""
        let (bodyWithoutSig, sig) = splitSignature(mine)
        if !sig.isEmpty {
            mine = bodyWithoutSig
            signature = sig
        }
        // `mine` is always a UTF-16 prefix of `body`: selecting 0..<mineLength selects exactly it
        return Parts(mine: mine, signature: signature, rest: ns.substring(from: cut), mineLength: (mine as NSString).length, uncertain: uncertain)
    }

    // MARK: signature, app footer and disclaimer isolation

    private struct Line {
        let range: NSRange      // without the line terminator
        let trimmed: String     // invisible characters removed, whitespace trimmed
        /// Only invisible characters (an Outlook inline logo `\u{FFFC}`, zero-width spaces): blank, but no paragraph gap.
        let isFiller: Bool
        var isBlank: Bool { trimmed.isEmpty }
    }

    /// Characters Outlook HTML signatures leave in plain text: inline images, zero-width marks, soft hyphens.
    private static let invisibles = CharacterSet(charactersIn: "\u{FFFC}\u{200B}\u{200C}\u{200D}\u{2060}\u{FEFF}\u{00AD}")

    /// Line text without invisible characters, non-breaking spaces as spaces, trimmed.
    static func cleanLine(_ s: String) -> String {
        var scalars = String.UnicodeScalarView()
        for u in s.unicodeScalars where !invisibles.contains(u) { scalars.append(u == "\u{00A0}" ? " " : u) }
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }

    private static func lines(_ ns: NSString) -> [Line] {
        var out: [Line] = []
        var loc = 0
        while loc < ns.length {
            var start = 0, end = 0, contentsEnd = 0
            ns.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: loc, length: 0))
            let r = NSRange(location: start, length: contentsEnd - start)
            let raw = ns.substring(with: r)
            let trimmed = cleanLine(raw)
            out.append(Line(range: r, trimmed: trimmed, isFiller: trimmed.isEmpty && !raw.trimmingCharacters(in: .whitespaces).isEmpty))
            loc = max(end, loc + 1)
        }
        return out
    }

    private static let closing = try! NSRegularExpression(
        pattern: #"^(?:Best|Best regards|Best wishes|Kind regards|Kindest regards|Warm regards|Warmest regards|Warm wishes|Regards|Many thanks|Thanks|Thank you|Thanks again|Thanks so much|Thanks a lot|Thx|Cheers|Sincerely|Yours sincerely|Yours truly|Yours|All the best|Respectfully|Respectfully yours|Sincerely yours|Talk soon|Take care|Thanks in advance|Thank you in advance|Thanks and regards|Thank you so much|Appreciate it|Much appreciated|With gratitude|With thanks|With best regards|Kindest|Warmly|Warmest|Cordially|See you soon|Talk to you soon|Speak soon)[ \t]*[,.!]?$"#,
        options: [.caseInsensitive])
    private static let appFooter = try! NSRegularExpression(
        pattern: #"^(?:Sent from my [^\r\n]{2,60}|Sent from (?:Outlook|Mail|Yahoo Mail|Gmail|Samsung|Proton ?Mail|Spark|Superhuman|Windows Mail)\b[^\r\n]{0,60}|Get (?:<[^>\r\n]+>[ \t]*)?Outlook for (?:iOS|Android|Mac|Windows)\b[^\r\n]{0,80}|Sent via [^\r\n]{2,40}|Please consider the environment before printing[^\r\n]{0,80})$"#,
        options: [.caseInsensitive])
    private static let disclaimerHeader = try! NSRegularExpression(
        pattern: #"^\**[ \t]*(?:CONFIDENTIALITY(?: NOTICE| NOTE| STATEMENT| WARNING| DISCLAIMER)?|PRIVILEGED (?:AND|&) CONFIDENTIAL|CONFIDENTIAL(?: NOTICE| COMMUNICATION| INFORMATION)?|(?:LEGAL |E-?MAIL |IMPORTANT )?DISCLAIMER|IMPORTANT NOTICE|NOTICE)[ \t]*\**[ \t]*[:\-–—]"#,
        options: [.caseInsensitive])
    private static let disclaimerSentence = try! NSRegularExpression(
        pattern: #"^(?:This (?:e-?mail|message|communication|transmission|electronic (?:mail|message|communication)|correspondence)\b|The (?:information|content|contents) (?:contained |transmitted )?in this (?:e-?mail|message|communication|transmission)|If you (?:are not|have received this) |Any (?:views|opinions) expressed in this (?:e-?mail|message))"#,
        options: [.caseInsensitive])
    /// Distinct legal-boilerplate cues; a disclaimer needs several of them.
    private static let disclaimerCues = [
        #"confidential"#,
        #"privileged"#,
        #"intended (?:solely |only )?(?:for|recipient)|not the intended|addressee"#,
        #"unauthori[sz]ed|prohibited|strictly forbidden"#,
        #"(?:notify|contact|inform|reply to) (?:the )?sender"#,
        #"(?:delete|destroy|discard) (?:it|this|the|all|any)"#,
        #"disclos|distribut|dissemin|copying"#,
        #"virus|malware"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    private static let contactEmail = try! NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#)
    private static let contactURL = try! NSRegularExpression(
        pattern: #"(?:https?://|www\.)\S+|\b[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.(?:com|org|net|io|dev|co|uk|de|fr|nl|eu|edu|gov|ai|app|us|ca|au)\b(?:/\S*)?"#,
        options: [.caseInsensitive])
    private static let contactPhone = try! NSRegularExpression(pattern: #"\+?\(?\d[\d \t().\-]{5,}\d(?:[ \t]*(?:x|ext\.?)[ \t]*\d{1,5})?"#)
    /// "M: +1 555 0100", "Tel. 020 7946 0958", "LinkedIn: /in/dbaker": a short contact label and a value.
    private static let labeledContact = try! NSRegularExpression(
        pattern: #"^(?:P|T|M|C|F|O|E|W|Ph|Tel|Phone|Mob|Mobile|Cell|Direct|Office|Fax|Email|E-mail|Mail|Web|Website|LinkedIn|Twitter|X)\.?[ \t]*[:|][ \t]*(\S[^\r\n]{0,59})$"#,
        options: [.caseInsensitive])
    /// Postal address lines: "123 King St W, Suite 400", "Toronto, ON M5V 2T6", "New York, NY 10001", "London EC2N 4AY".
    private static let addressLines = [
        #"^\d{1,6}[A-Za-z]?[ \t]+(?:[A-Z][A-Za-z.'\-]*[ \t]+){0,5}(?:St|Street|Ave|Avenue|Rd|Road|Blvd|Boulevard|Dr|Drive|Ln|Lane|Way|Ct|Court|Pl|Place|Pkwy|Parkway|Sq|Square|Ter|Terrace|Hwy|Highway|Cres|Crescent|Row|Wharf)\b\.?(?:[ \t]+(?:N|S|E|W|NE|NW|SE|SW)\b\.?)?(?:,?[ \t]*(?:Suite|Ste\.?|Floor|Fl\.?|Level|Unit|#)[ \t]*[A-Za-z0-9\-]+)?[ \t]*$"#,
        #"^[A-Z][A-Za-z.' \-]{1,40},[ \t]*[A-Z]{2}[ \t]+\d{5}(?:-\d{4})?$"#,
        #"^[A-Z][A-Za-z.' \-]{1,40},[ \t]*[A-Z]{2}[ \t]+[A-Z]\d[A-Z][ \t]?\d[A-Z]\d$"#,
        #"^[A-Z][A-Za-z.'\-]+(?:[ \t][A-Z][A-Za-z.'\-]+){0,2},?[ \t]+[A-Z]{1,2}\d[A-Z\d]?[ \t]?\d[A-Z]{2}$"#,
    ].map { try! NSRegularExpression(pattern: $0) }
    private static let pronounLine = try! NSRegularExpression(
        pattern: #"^\(?(?:he|she|they)/(?:him|her|them)(?:/(?:his|hers|theirs))?\)?$"#, options: [.caseInsensitive])
    private static let greeting = try! NSRegularExpression(
        pattern: #"^(?:hi|hello|hey|hiya|dear|greetings|good (?:morning|afternoon|evening)|morning|afternoon)\b"#, options: [.caseInsensitive])
    private static let nameConnectors: Set<String> = [
        "of", "and", "the", "for", "at", "&", "de", "van", "von", "la", "le", "du", "da", "di", "der", "den", "to", "in", "on", "y", "e",
    ]
    private static let abbreviations: Set<String> = ["inc.", "ltd.", "co.", "corp.", "llc.", "jr.", "sr.", "phd.", "esq.", "plc.", "gmbh."]

    private static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    private static func wordCount(_ s: String) -> Int {
        s.split(whereSeparator: { $0.isWhitespace || "|·•,:;/()–—".contains($0) }).filter { $0.contains(where: \.isLetter) }.count
    }

    /// Email, URL, phone number or labeled contact ("M: +1 555 123 4567", "E: dan@x.com") with at most a few
    /// other words: "Please cc bob@corp.com on the invite tomorrow." is prose, not contact.
    static func isContactLine(_ raw: String) -> Bool {
        let t = cleanLine(raw)
        let ns = t as NSString
        let all = NSRange(location: 0, length: ns.length)
        if matches(contactEmail, t) || matches(contactURL, t) {
            var rest = contactEmail.stringByReplacingMatches(in: t, range: all, withTemplate: " ")
            rest = contactURL.stringByReplacingMatches(in: rest, range: NSRange(location: 0, length: (rest as NSString).length), withTemplate: " ")
            return wordCount(rest) <= 4
        }
        if let m = labeledContact.firstMatch(in: t, range: all), m.numberOfRanges > 1 {
            let value = ns.substring(with: m.range(at: 1))
            if value.filter(\.isNumber).count >= 3 || value.contains("/") { return true }
        }
        guard let m = contactPhone.firstMatch(in: t, range: all) else { return false }
        let digits = ns.substring(with: m.range).filter(\.isNumber).count
        let letters = t.filter(\.isLetter).count
        return digits >= 7 && letters <= 25 && wordCount(t) <= 5
    }

    /// A street, city/region/postcode line of a postal address.
    static func isAddressLine(_ raw: String) -> Bool {
        let t = cleanLine(raw)
        return (t as NSString).length <= 60 && addressLines.contains { matches($0, t) }
    }

    // MARK: pipe / bullet signature bars

    private static let pipeSeparators: Set<Character> = ["|", "•", "·", "¦"]
    private static let markdownSeparatorRow = try! NSRegularExpression(
        pattern: #"^\|?[ \t]*:?-{3,}:?[ \t]*(?:\|[ \t]*:?-{3,}:?[ \t]*)+\|?$"#)
    /// Postcodes inside one segment: Canada "M5V 2T6", UK "EC2N 4AY", US "10001" / "NY 10001-1234" (at the end).
    private static let postalCodes = [
        #"\b[A-Z]\d[A-Z][ \t]?\d[A-Z]\d\b"#,
        #"\b[A-Z]{1,2}\d[A-Z\d]?[ \t]?\d[A-Z]{2}\b"#,
        #"(?:^|\b[A-Z]{2}[ \t]+)\d{5}(?:-\d{4})?$"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    private static let streetSegment = try! NSRegularExpression(
        pattern: #"^\d{1,6}[A-Za-z]?[ \t]+(?:[A-Za-z.'\-]+[ \t]+){0,5}(?:St|Street|Ave|Avenue|Rd|Road|Blvd|Boulevard|Dr|Drive|Ln|Lane|Way|Ct|Court|Pl|Place|Pkwy|Parkway|Sq|Square|Ter|Terrace|Hwy|Highway|Cres|Crescent|Row|Wharf)\b"#,
        options: [.caseInsensitive])
    private static let sentenceOpeners = ["please ", "we ", "i ", "let's ", "lets ", "thanks for ", "hi ", "hello "]

    /// Email, URL, phone or labeled contact that is (almost) the whole segment: "dan@x.com", "M: +1 555 0100".
    private static func isClearContactSegment(_ seg: String) -> Bool {
        let ns = seg as NSString
        let all = NSRange(location: 0, length: ns.length)
        if matches(contactEmail, seg) || matches(contactURL, seg) {
            var rest = contactEmail.stringByReplacingMatches(in: seg, range: all, withTemplate: " ")
            rest = contactURL.stringByReplacingMatches(in: rest, range: NSRange(location: 0, length: (rest as NSString).length), withTemplate: " ")
            return wordCount(rest) <= 2
        }
        if let m = labeledContact.firstMatch(in: seg, range: all), m.numberOfRanges > 1 {
            let value = ns.substring(with: m.range(at: 1))
            if value.filter(\.isNumber).count >= 3 || value.contains("/") || matches(contactEmail, value) { return true }
        }
        guard let m = contactPhone.firstMatch(in: seg, range: all) else { return false }
        return ns.substring(with: m.range).filter(\.isNumber).count >= 7 && seg.filter(\.isLetter).count <= 12
    }

    /// Contact, street address or postcode in one segment.
    private static func isContactOrAddressSegment(_ seg: String) -> Bool {
        isClearContactSegment(seg) || isAddressLine(seg) || matches(streetSegment, seg) || postalCodes.contains { matches($0, seg) }
    }

    /// One-line Outlook signature bar: "collin powell  |  Acme Corp  |  M5V 2T6  |  collin@acme.com",
    /// "Dan Baker • Lead • +1 555 010 0199". Needs 3+ segments with a contact/address/postcode, or 2 segments with a
    /// clear contact plus a short name/title. Markdown table rows and prose that happens to hold a `|` are rejected.
    static func isPipeSignatureLine(_ raw: String) -> Bool {
        let t = cleanLine(raw)
        let len = (t as NSString).length
        guard (1...220).contains(len), t.contains(where: { pipeSeparators.contains($0) }) else { return false }
        if (t.hasPrefix("|") && t.hasSuffix("|")) || matches(markdownSeparatorRow, t) { return false }
        let segments = t.split(whereSeparator: { pipeSeparators.contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard segments.count >= 2 else { return false }
        for seg in segments {
            let lower = seg.lowercased()
            guard (seg as NSString).length <= 65, wordCount(seg) <= 10,
                  let last = seg.last, last != "?", last != "!",
                  !sentenceOpeners.contains(where: { lower.hasPrefix($0) }) else { return false }
        }
        if segments.count >= 3 { return segments.contains(where: isContactOrAddressSegment) }
        let (a, b) = (segments[0], segments[1])
        return (isClearContactSegment(a) && wordCount(b) <= 6) || (isClearContactSegment(b) && wordCount(a) <= 6)
    }

    /// A line that looks like a signature: name, title, company, phone, email, URL or pronouns (not a sentence).
    static func isSignatureLine(_ raw: String) -> Bool {
        let t = cleanLine(raw)
        let len = (t as NSString).length
        guard len > 0 else { return false }
        if isPipeSignatureLine(t) { return true }
        guard len <= 80 else { return false }
        if isContactLine(t) || isAddressLine(t) || matches(pronounLine, t) { return true }
        guard len <= 60, let last = t.last, !"?!:;,".contains(last), !matches(greeting, t) else { return false }
        let bare = t.replacingOccurrences(of: #"\((?:he|she|they)/[a-z/]+\)"#, with: "", options: [.regularExpression, .caseInsensitive])
        let words = bare.split(whereSeparator: { $0.isWhitespace || "|·•,/–—()".contains($0) }).filter { $0.contains(where: \.isLetter) }
        guard !words.isEmpty, words.count <= 8 else { return false }
        if last == "." {
            let lw = String(words.last!).lowercased()
            let initial = lw.count == 2 && lw.first!.isLetter
            guard abbreviations.contains(lw) || initial else { return false }
        }
        let content = words.filter { !nameConnectors.contains($0.lowercased()) }
        guard !content.isEmpty else { return false }
        let capitalised = content.filter { w in w.first(where: \.isLetter)?.isUppercase ?? false }.count
        return Double(capitalised) >= 0.6 * Double(content.count)
    }

    private static func isDash(_ t: String) -> Bool { t == "--" || t == "—" || t == "-- " }
    private static let ruleLine = try! NSRegularExpression(pattern: #"^(?:-{3,40}|_{2,40}|[—–─━]{2,40})$"#)
    /// A short horizontal rule ("---", "___", "———") that sits above a signature block.
    private static func isRule(_ t: String) -> Bool { matches(ruleLine, t) }

    private static func cueCount(_ s: String) -> Int {
        disclaimerCues.filter { matches($0, s) }.count
    }

    /// Splits trailing protected text off `text`: legal disclaimer, "Get Outlook for iOS"-style app footers, and a
    /// sign-off (`-- ` block, "Best,\nName\nTitle\nPhone", or a name + contact block). Returns ("", text) when the
    /// field holds nothing but footers, so no rewrite can touch them.
    private static func splitSignature(_ text: String) -> (body: String, signature: String) {
        let ns = text as NSString
        let ls = lines(ns)
        guard !ls.isEmpty else { return (text, "") }
        var end = ls.count
        var footerCut: Int?

        func prevNonBlank(_ i: Int) -> Int? {
            var j = i - 1
            while j >= 0 && ls[j].isBlank { j -= 1 }
            return j >= 0 ? j : nil
        }
        func followsSignOff(_ i: Int) -> Bool {
            guard let p = prevNonBlank(i) else { return false }
            let t = ls[p].trimmed
            return isSignatureLine(t) || matches(appFooter, t) || matches(closing, t)
        }

        // 1. legal disclaimer: a paragraph opener with enough boilerplate cues; runs to the end
        for i in ls.indices where !ls[i].isBlank && (i == 0 || ls[i - 1].isBlank || followsSignOff(i)) {
            let t = ls[i].trimmed
            let tail = ns.substring(from: ls[i].range.location)
            let isHeader = matches(disclaimerHeader, t) && cueCount(tail) >= 2
            let isSentence = matches(disclaimerSentence, t) && cueCount(tail) >= (followsSignOff(i) ? 2 : 3)
            if isHeader || isSentence { footerCut = i; end = i; break }
        }

        // 2. app footers ("Get Outlook for iOS", "Sent from my iPhone") right above it
        var j = end - 1
        while j >= 0 {
            if ls[j].isBlank { j -= 1; continue }
            guard matches(appFooter, ls[j].trimmed) else { break }
            footerCut = j; end = j; j -= 1
        }

        // 3. sign-off block ending at `end`: a `-- ` / rule line or a closing above signature-like lines (≤ 12 lines),
        //    or a name + contact block (2–10 lines) that starts after a blank line. A name block may hold one blank
        //    line, only when the part below it is all contact/address lines and the part above has 2+ lines.
        var signOff: Int?
        var substantial = false    // clearly a signature (not "Best,\nDan"), so a body-less draft may skip it
        var after = 0              // non-blank lines between the candidate and `end`
        var allSig = true          // all of them look like signature lines
        var contactSeen = false
        var gaps = 0               // blank runs between non-blank lines seen so far
        var group = 0              // non-blank lines in the topmost paragraph so far
        var firstGroupAllContact = true
        var pendingGap = false
        j = end - 1
        while j >= 0 && after <= 12 {
            let line = ls[j]
            if line.isBlank {
                if after > 0 && !line.isFiller { pendingGap = true }
                j -= 1
                continue
            }
            if pendingGap { gaps += 1; group = 0; pendingGap = false }
            let t = line.trimmed
            if isDash(t) && after >= 1 { signOff = j; substantial = true; break }
            if isRule(t) && allSig && after >= 1 { signOff = j; substantial = true; break }
            if matches(closing, t) && allSig && (1...11).contains(after) {
                signOff = j
                substantial = contactSeen || after >= 3
                break
            }
            let sigLike = isSignatureLine(t)
            let pipeBar = isPipeSignatureLine(t)
            let contact = pipeBar || isContactLine(t)
            group += 1
            let gapOK = gaps == 0 || (gaps == 1 && group >= 2 && firstGroupAllContact)
            if sigLike && allSig && contactSeen && !contact && gapOK && (1...9).contains(after),
               j == 0 || ls[j - 1].isBlank {
                signOff = j
                substantial = true
            }
            // A one-line "name | company | postcode | email" bar is a whole signature on its own (even as the last
            // or only line, or right below a single-Enter body line when 3+ segments); keep scanning so any
            // name/title/closing directly above it joins the signature too.
            if pipeBar && allSig && after <= 9 {
                let prevIsTableSep = j > 0 && matches(markdownSeparatorRow, ls[j - 1].trimmed)
                let segCount = t.split(whereSeparator: { pipeSeparators.contains($0) }).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
                if !prevIsTableSep && (j == 0 || ls[j - 1].isBlank || segCount >= 3) {
                    signOff = j
                    substantial = true
                }
            }
            if !sigLike { allSig = false }
            if contact { contactSeen = true }
            if gaps == 0 && !contact && !isAddressLine(t) { firstGroupAllContact = false }
            after += 1
            j -= 1
        }

        /// Cut before line `i`, taking any logo-only lines right above it into the signature (nothing is lost).
        func cutAt(_ i: Int) -> (body: String, signature: String) {
            var start = i
            var k = i - 1
            while k >= 0 && ls[k].isBlank {
                if ls[k].isFiller { start = k }
                k -= 1
            }
            let loc = ls[start].range.location
            var body = ns.substring(to: loc)
            while let last = body.unicodeScalars.last, CharacterSet.whitespacesAndNewlines.contains(last) { body.unicodeScalars.removeLast() }
            return (body, ns.substring(from: loc))
        }
        if let s = signOff {
            let r = cutAt(s)
            if !r.body.isEmpty { return r }
            // Draft holding only Outlook's auto-inserted signature: nothing of yours to check or rewrite.
            if substantial { return ("", text) }
        }
        if let f = footerCut {
            let r = cutAt(f)
            if !r.body.isEmpty { return r }
            return ("", text)       // nothing but footers: never rewrite them
        }
        return (text, "")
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
        return ReplyTidy.tidy(stripped ? out.trimmingCharacters(in: .whitespacesAndNewlines) : out)
    }
}
