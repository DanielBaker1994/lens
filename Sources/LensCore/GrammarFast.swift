import Foundation

/// "Grammar fast…": paste a block, Haiku polishes it headless, the clipboard gets the result. Pure rules: which apps
/// show the row, the guard on the agent's file, the orb's phase, the agent's settings. The app side is `GrammarAgent`.
public enum GrammarFast {
    public static let actionID = "grammar-fast"
    public static let run = "lens:grammar-fast"
    public static let title = "Grammar fast…"
    public static let menuTitle = "Grammar Fast…"
    public static let footer = "⌘⏎ Polish → clipboard   ⌘E Outlook draft   ⌘V Paste   Esc"
    /// herdr workspace and agent name of the warm agent
    public static let agentName = "lens-grammar"
    public static let toastTitle = "Polished text copied"
    public static let toastSubtitle = "⌘V to paste"
    /// the paste box: 720 pt wide, at least 10 lines
    public static let boxWidth = 720
    public static let boxLines = 10
    /// the orb stays green / red this long when you don't use Lens first
    public static let outcomeSeconds: TimeInterval = 120

    /// Every app where Lens writes text: email + webmail, Webex, browsers, Slack, Teams, Notes, TextEdit, Messages, terminals.
    public static let appIDs: [String] = {
        var ids = DefaultActions.mailAppIDs + DefaultActions.browserIDs + ["Cisco-Systems.Spark"]
        ids += ["com.tinyspeck.slackmacgap", "com.microsoft.teams2", "com.microsoft.teams", "com.apple.Notes", "com.apple.TextEdit", "com.apple.MobileSMS"]
        ids += DefaultActions.terminalIDs
        return ids
    }()
    public static func isOffered(bundleID: String) -> Bool { appIDs.contains(bundleID) }

    // MARK: guard

    public enum Verdict: Equatable, Sendable {
        case ok(String)
        case refused(String)
        public var text: String? { if case .ok(let t) = self { return t } else { return nil } }
        public var reason: String? { if case .refused(let r) = self { return r } else { return nil } }
    }

    static let prefaces = ["here's", "here is", "sure", "i've", "polished"]

    /// One wrapping ``` fence, or one pair of wrapping quotes (unless the original is quoted itself).
    public static func stripWrapper(_ text: String, original: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = false
        let lines = t.components(separatedBy: "\n")
        if lines.count >= 2, lines[0].hasPrefix("```"), lines.last!.trimmingCharacters(in: .whitespaces) == "```", !original.hasPrefix("```") {
            t = lines.dropFirst().dropLast().joined(separator: "\n")
            changed = true
        }
        let o = original.trimmingCharacters(in: .whitespacesAndNewlines)
        for (a, b) in [("\"", "\""), ("“", "”"), ("'", "'")] where t.count >= 2 && t.hasPrefix(a) && t.hasSuffix(b) && !(o.hasPrefix(a) && o.hasSuffix(b)) {
            t = String(t.dropFirst(a.count).dropLast(b.count))
            changed = true
            break
        }
        return changed ? t : text
    }

    /// The agent's file text → what may go to the clipboard, or why not. Line breaks stay as the agent wrote them; a
    /// trailing newline only stays when the original had one.
    public static func check(original: String, result: String) -> Verdict {
        var t = stripWrapper(result, original: original)
        if !original.hasSuffix("\n") { while t.hasSuffix("\n") { t.removeLast() } }
        if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .refused("the agent's file is empty") }
        let low = t.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowOrig = original.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let p = prefaces.first(where: { low.hasPrefix($0) && !lowOrig.hasPrefix($0) }) {
            return .refused("starts with a preface (“\(p)…”) the text did not have")
        }
        if t.hasPrefix("---\n") && !original.hasPrefix("---") { return .refused("adds front matter") }
        if let shape = shapeProblem(original: original, result: t) { return .refused(shape) }
        let n = original.count
        if n > 40 {
            let r = Double(t.count) / Double(n)
            if r < 0.5 { return .refused("much shorter than the text (\(Int(r * 100)) %)") }
            if r > 1.5 { return .refused("much longer than the text (\(Int(r * 100)) %)") }
        }
        return .ok(t)
    }

    /// Each line blank or not, the last newline ignored: the shape the agent must keep ("text\n\nmore" → [F, T, F]).
    public static func lineShape(_ text: String) -> [Bool] {
        var t = text
        if t.hasSuffix("\n") { t.removeLast() }
        return t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Why the result's lines don't match the text's (count, or where the blank lines are), else nil.
    public static func shapeProblem(original: String, result: String) -> String? {
        let a = lineShape(original), b = lineShape(result)
        if a.count != b.count { return "changed the lines (\(a.count) → \(b.count))" }
        if a != b { return "moved the blank lines" }
        return nil
    }

    /// The retry's extra instruction after a shape refusal: the exact shape to keep.
    public static func shapeNote(_ original: String) -> String {
        let shape = lineShape(original)
        let blanks = shape.indices.filter { shape[$0] }.map { String($0 + 1) }
        return "keep every line in place: exactly \(shape.count) lines" + (blanks.isEmpty ? "" : ", blank at line \(blanks.joined(separator: ", "))")
            + "; never drop or join a line, a sentence or a phrase"
    }

    // MARK: orb phase

    public enum Phase: Equatable, Sendable {
        case idle
        case working
        case polished(since: Date)
        case failed(since: Date)
    }

    /// What the orb shows: working while Haiku runs, green ✓ / red ✕ until you next use Lens or 2 minutes pass.
    public struct State: Equatable, Sendable {
        public private(set) var phase: Phase = .idle
        public init() {}
        public mutating func start() { phase = .working }
        public mutating func finish(_ verdict: Verdict, at now: Date = Date()) {
            phase = verdict.text != nil ? .polished(since: now) : .failed(since: now)
        }
        /// you opened Lens: an outcome is acknowledged (working carries on)
        public mutating func used() { if phase != .working { phase = .idle } }
        public mutating func expire(now: Date = Date()) {
            switch phase {
            case .polished(let s), .failed(let s): if now.timeIntervalSince(s) >= GrammarFast.outcomeSeconds { phase = .idle }
            default: break
            }
        }
        public var isWorking: Bool { phase == .working }
        public var glyph: String? {
            switch phase { case .polished: "✓"; case .failed: "✕"; default: nil }
        }
    }

    // MARK: agent settings (`Contents/Resources/grammar-agent/settings.json` with __FOLDER__ filled in)

    public static func settingsJSON(template: String, folder: String) -> String {
        template.replacingOccurrences(of: "__FOLDER__", with: folder)
    }

    /// the herdr command that starts the warm agent
    public static func herdrStartArgs(pane: String) -> [String] {
        ["agent", "start", agentName, "--kind", "claude", "--pane", pane, "--timeout", "90000", "--", "--model", "haiku",
         "--permission-mode", "auto", "--tools", "Read,Edit",
         "--strict-mcp-config", "--disable-slash-commands", "--no-chrome"]
    }

    /// `claude -p` fallback arguments (same rules and tools)
    public static func claudeArgs(file: String, note: String? = nil) -> [String] {
        ["-p", request(file: file, note: note), "--permission-mode", "auto", "--tools", "Read,Edit", "--strict-mcp-config",
         "--disable-slash-commands", "--no-chrome", "--model", "haiku"]
    }

    /// The one-line request: `polish FILE`, plus ` — NOTE` on a retry.
    public static func request(file: String, note: String? = nil) -> String {
        "polish \(file)" + (note.map { " — \($0)" } ?? "")
    }
}
