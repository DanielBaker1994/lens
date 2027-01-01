import Foundation

/// "Grammar fast…": paste a block (or start from the draft in Outlook / Outlook Web / Gmail / Webex), Sonnet or Haiku polishes it in the window; the result is a file and the
/// copy buttons (`GrammarCopy`) put it on the clipboard. Pure rules: which apps show the row, the guard on the agent's file, the orb's phase,
/// the agent's settings. The app side is `GrammarAgent`.
public enum GrammarFast {
    public static let actionID = "grammar-fast"
    public static let run = "lens:grammar-fast"
    /// an Activity row for a run carries `subject = subjectPrefix + the history entry id`: a click opens that entry in the window
    public static let subjectPrefix = "grammar:"
    public static func entryID(fromSubject subject: String?) -> String? {
        guard let subject, subject.hasPrefix(subjectPrefix) else { return nil }
        return String(subject.dropFirst(subjectPrefix.count))
    }
    public static let title = "Grammar fast…"
    public static let menuTitle = "Grammar Fast…"
    /// the Tools row's one-line detail
    public static let detail = "polish your draft or the clipboard · Sonnet · Haiku"
    public static let footer = "⌘⏎ Polish   ⌃C Copy   Tab Engine"
    public static let promptFooter = "Esc Close preview"
    /// the footer while a thread was captured (Outlook): `⌘T` switches the thread context
    public static let threadFooter = footer + "   ⌘T Thread"
    /// the clipboard is untouched until a copy: said under the box (the keys are in the footer, not here)
    public static let hint = "The clipboard is not touched until you copy"

    // MARK: one way in

    /// `Grammar fast…` is the one way into the window. With Outlook, Outlook Web, Gmail or Webex in front and text in the draft (or
    /// selected) it takes that text and polishes at once; otherwise the box holds the clipboard and waits for ⌘⏎.
    public static func readsDraft(bundleID: String, url: String?) -> Bool {
        DefaultActions.isEmailContext(bundleID: bundleID, url: url) || bundleID == "Cisco-Systems.Spark"
    }
    /// Where the text in the box came from, said above it: `From your Outlook draft`, `From your Webex selection`, `From the clipboard`.
    public static func originLine(app: String?, selection: Bool = false) -> String {
        guard let app, !app.isEmpty else { return "From the clipboard" }
        return "From your \(app) \(selection ? "selection" : "draft")"
    }
    /// the new draft text was loaded while a finished result you have not seen waits: it stays in the history, dot and all
    public static let lastResultInHistory = "Your last result is in the history (⌘H)"
    /// Which text the window shows when it opens over an unseen result: that result only when nothing new came in (`draft` nil =
    /// the clipboard) or when the new text is the very text the result was made from; any other draft text loads and polishes now.
    public static func showsUnseenResult(draft: String?, resultOriginal: String) -> Bool {
        guard let draft else { return true }
        let norm = { (t: String) in t.trimmingCharacters(in: .whitespacesAndNewlines) }
        return norm(draft) == norm(resultOriginal)
    }
    /// The focused element is the message body itself, the only thing `Grammar fast…` may read and send by itself: an editable,
    /// multi-line text area. A search box, To / Cc / Subject (text fields, combo boxes, or a one-line area), the reading pane
    /// and every non-editable element are not (the clipboard then, waiting for ⌘⏎). An unknown height is not a body.
    public static let minBodyHeight = 50.0
    public static func isDraftBody(role: String?, editable: Bool, height: Double?) -> Bool {
        guard editable, role == "AXTextArea", let height else { return false }
        return height >= minBodyHeight
    }
    /// the app has a draft box but Lens could not read it: the clipboard is in the box instead
    public static func unreadable(app: String) -> String {
        "Lens couldn't read your \(app) text: this is the clipboard. Paste your text (⌘V) if that is not it."
    }
    public static let copiedMessage = "Copied ✓"
    /// Clipboard text that a password manager or the system marks secret is never loaded into the box.
    public static let secretPasteboardTypes: Set<String> = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
    public static func isSecretClipboard(types: [String]) -> Bool { types.contains { secretPasteboardTypes.contains($0) } }
    /// What to save when the window closes: only text that was typed or edited (the box differs from what was loaded into it).
    /// Opening with the clipboard and closing unchanged saves nothing.
    public static func savesDraft(text: String, loaded: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text != loaded
    }
    /// said under the box when the clipboard was marked secret and so was not loaded
    public static let secretClipboard = "The clipboard holds something marked secret (a password?): it was not loaded. Type or paste your text."
    /// said when ⌘⏎ is pressed for a text that is already being polished
    public static let alreadyRunning = "This text is already being polished: this is that run."
    /// the paste box: 720 pt wide, at least 10 lines
    public static let boxWidth = 768
    public static let boxLines = 16
    /// ⌘⏎ on an empty box: said under the box instead of doing nothing
    public static let emptyMessage = "Nothing to polish: the box is empty"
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
    /// Sonnet / Haiku (and the test stub) may reword, split and join lines, and add Markdown structure when the text has some: only empty / preface /
    /// front matter and a 30 %–250 % length (300 % for a Markdown result; texts over 40 chars) are refused.
    /// Usage: `GrammarFast.check(original: text, result: out)` → `.ok(t)` / `.refused(why)`
    /// With `thread` (a polish that got the email thread): notes may grow into a whole reply, so no length ratio; a trailing echo of the
    /// thread is stripped, a reply that still repeats it is refused (`ThreadContext.cleanReply`).
    public static func check(original: String, result: String, thread: String? = nil) -> Verdict {
        var t = stripWrapper(result, original: original)
        if !original.hasSuffix("\n") { while t.hasSuffix("\n") { t.removeLast() } }
        if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .refused("the agent's file is empty") }
        let low = t.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowOrig = original.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let p = prefaces.first(where: { low.hasPrefix($0) && !lowOrig.hasPrefix($0) }) {
            return .refused("starts with a preface (“\(p)…”) the text did not have")
        }
        if t.hasPrefix("---\n") && !original.hasPrefix("---") { return .refused("adds front matter") }
        // an old prompt that says "reply done" must never turn into a result that is only the word done
        let bare = low.trimmingCharacters(in: CharacterSet(charactersIn: ".!…\"'` "))
        if bare == "done", lowOrig.trimmingCharacters(in: CharacterSet(charactersIn: ".!…\"'` ")) != "done" { return .refused("the answer is only “done”") }
        if let thread {
            let c = ThreadContext.cleanReply(t, thread: thread, original: original)
            if c.leaked { return .refused("the reply repeats the quoted thread") }
            if c.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .refused("the agent's file is empty") }
            return .ok(c.text)
        }
        let n = original.count
        if n > 40 {
            let r = Double(t.count) / Double(n)
            if r < 0.3 { return .refused("much shorter than the text (\(Int(r * 100)) %)") }
            if r > (MarkdownDetect.isMarkdown(t) ? 3.0 : 2.5) { return .refused("much longer than the text (\(Int(r * 100)) %)") }
        }
        return .ok(t)
    }

    // MARK: orb phase

    public enum Phase: Equatable, Sendable {
        case idle
        case working
        case polished(since: Date)
        case failed(since: Date)
    }

    /// What the orb shows: working while ANY polish runs, then green ✓ / red ✕ (of the one that ended last) until you next use Lens or 2 minutes pass.
    public struct State: Equatable, Sendable {
        public private(set) var phase: Phase = .idle
        /// polishes going on now
        public private(set) var runs = 0
        public init() {}
        public mutating func start() { runs += 1; phase = .working }
        public mutating func finish(_ verdict: Verdict, at now: Date = Date()) {
            runs = max(0, runs - 1)
            if runs > 0 { phase = .working; return }   // another run is still going: the orb keeps working
            phase = verdict.text != nil ? .polished(since: now) : .failed(since: now)
        }
        /// a run was cancelled: no ✕, and the orb goes quiet when no other run is going
        public mutating func cancel() {
            runs = max(0, runs - 1)
            if runs > 0 { phase = .working } else { phase = .idle }
        }
        /// you opened Lens: an outcome is acknowledged (working carries on)
        public mutating func used() { if runs == 0, phase != .working { phase = .idle } }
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

    /// How many places the polish changed: word-level, an edited word counts once (insert + delete pair).
    /// Usage: `GrammarFast.changeCount(original: "teh cat", polished: "the cat")` → 1
    public static func changeCount(original: String, polished: String) -> Int {
        let a = original.split(whereSeparator: \.isWhitespace).map(String.init)
        let b = polished.split(whereSeparator: \.isWhitespace).map(String.init)
        var removed = 0, inserted = 0
        for c in b.difference(from: a) {
            switch c { case .remove: removed += 1; case .insert: inserted += 1 }
        }
        return max(removed, inserted)
    }

    /// `Polished · 1.2s · Sonnet · 3 changes` (the summary under the result).
    public static func summary(seconds: Double, engine: GrammarEngine, changes: Int) -> String {
        summary(seconds: seconds, engineTitle: engine.title, changes: changes)
    }
    public static func summary(seconds: Double, engineTitle: String, changes: Int) -> String {
        "Polished · " + String(format: "%.1f", seconds) + "s · \(engineTitle) · " + (changes == 0 ? "no changes" : changes == 1 ? "1 change" : "\(changes) changes")
    }

    /// `Replied with thread · 2.4s · Sonnet · 4 messages` (the summary under a reply written from the thread).
    public static func replySummary(seconds: Double, engine: GrammarEngine, messages: Int?) -> String {
        var s = "Replied with thread · " + String(format: "%.1f", seconds) + "s · \(engine.title)"
        if let n = messages { s += " · \(n) message\(n == 1 ? "" : "s")" }
        return s
    }

}


/// What the window shows while a polish runs: the model, the seconds so far, `attempt 2` when it is retrying, or that it waits for a free place.
/// Usage: `GrammarRunStatus(engine: .sonnet, startedAt: t).text(now: Date())` → "Sonnet · 12 s"
public struct GrammarRunStatus: Equatable, Sendable {
    public var engine: GrammarEngine
    public var startedAt: Date
    public var attempt = 1
    /// all `GrammarDirect.maxRuns` places are taken: this polish starts when one is free
    public var waiting = false

    public init(engine: GrammarEngine, startedAt: Date, attempt: Int = 1, waiting: Bool = false) {
        self.engine = engine; self.startedAt = startedAt; self.attempt = attempt; self.waiting = waiting
    }

    public func text(now: Date) -> String {
        if waiting { return "\(engine.title) · waiting: \(GrammarDirect.maxRuns) polishes are running, this one starts when a place is free" }
        let s = max(0, Int(now.timeIntervalSince(startedAt)))
        return "\(engine.title) · \(s) s" + (attempt > 1 ? " · attempt \(attempt)" : "")
    }
}

/// The engine behind a polish: `claude -p` with Sonnet (the default for everyone) or Haiku. The last pick is kept in UserDefaults under a
/// NEW key (`grammarEngineV2`), so an older pick (Haiku, Apple FM) never carries over: everyone starts on Sonnet.
public enum GrammarEngine: String, CaseIterable, Codable, Sendable {
    case sonnet, haiku

    public static let defaultsKey = "grammarEngineV2"

    public var title: String {
        switch self { case .haiku: "Haiku"; case .sonnet: "Sonnet" }
    }
    /// `⌘1` Sonnet, `⌘2` Haiku
    public var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }
    /// the `claude --model` value
    public var claudeModel: String {
        switch self { case .haiku: "haiku"; case .sonnet: "sonnet" }
    }
    public static func forNumber(_ n: Int) -> GrammarEngine? { allCases.first { $0.number == n } }

    /// Tab / ⇧Tab: Sonnet ↔ Haiku.
    public func cycled(forward: Bool) -> GrammarEngine {
        let i = Self.allCases.firstIndex(of: self) ?? 0
        let n = Self.allCases.count
        return Self.allCases[(i + (forward ? 1 : n - 1)) % n]
    }

    /// The remembered engine (Sonnet when none, or when the stored value is unknown).
    public static func stored(_ defaults: UserDefaults = .standard) -> GrammarEngine {
        defaults.string(forKey: defaultsKey).flatMap(GrammarEngine.init(rawValue:)) ?? .sonnet
    }
    public func store(_ defaults: UserDefaults = .standard) { defaults.set(rawValue, forKey: Self.defaultsKey) }
}

/// The polishes you made, running and failed ones included: newest first, at most 30, kept in
/// `~/Library/Application Support/lens/grammar-history.json` (tests: `LENS_GRAMMAR_HISTORY=/tmp/x.json`). Every entry point (Grammar fast…,
/// the orb, Activity) lands here. Each finished result is also a file (`GrammarResults`), named in `resultFile`.
/// Unpolished drafts auto-expire after 48 hours (`draftTTL`) and can be removed with one click (no save prompt).
/// Old files load: an entry made by Apple FM (removed) keeps its text and shows "Apple FM" (`engineTitle`).
public struct GrammarHistory: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var createdAt: Date
        public var engine: GrammarEngine
        /// "Apple FM" (or any engine name this Lens doesn't know) from an older history file: shown, never run
        public var legacyEngine: String?
        public var original: String
        public var polished: String
        public var durationSeconds: Double
        public var isDraft: Bool
        /// the polish was written with the email thread as context (the thread itself is never stored)
        public var usedThread: Bool
        /// which thread that was (`ThreadContext.key`, a hash): the same note under another email is another source, never the same entry
        public var threadKey: String?
        /// the run is going on now (the rail shows it as running; it survives closing the window)
        public var isRunning: Bool
        /// why a run did not produce a result: the text stays here as a draft
        public var error: String?
        /// the result file's name in `GrammarResults.folder` (`<timestamp>.md`); every copy button is made from it
        public var resultFile: String?
        /// where it started: the app's display name ("Outlook Web", "Webex"), nil = typed or pasted in the window
        public var source: String?
        /// the app in front when it started, for the default copy button: "email" (Outlook, Outlook Web, Gmail), "webex", else nil (`GrammarCopy.target`)
        public var target: String?
        /// the run ended while the window was closed and nobody has looked at it yet (the rail marks it; the next plain opening shows it)
        public var unseen: Bool

        public init(id: String = UUID().uuidString, createdAt: Date = Date(), engine: GrammarEngine,
                    original: String, polished: String, durationSeconds: Double, isDraft: Bool = false, usedThread: Bool = false,
                    isRunning: Bool = false, error: String? = nil, resultFile: String? = nil, source: String? = nil, target: String? = nil, unseen: Bool = false, threadKey: String? = nil) {
            self.unseen = unseen; self.threadKey = threadKey
            self.id = id; self.createdAt = createdAt; self.engine = engine
            self.original = original; self.polished = polished; self.durationSeconds = durationSeconds
            self.isDraft = isDraft; self.usedThread = usedThread
            self.isRunning = isRunning; self.error = error; self.resultFile = resultFile; self.source = source; self.target = target
        }

        enum CodingKeys: String, CodingKey { case id, createdAt, engine, original, polished, durationSeconds, isDraft, usedThread, isRunning, error, resultFile, source, target, unseen, threadKey }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            createdAt = try c.decode(Date.self, forKey: .createdAt)
            let raw = (try? c.decodeIfPresent(String.self, forKey: .engine)) ?? nil
            if let raw, let e = GrammarEngine(rawValue: raw) { engine = e; legacyEngine = nil }
            else { engine = .sonnet; legacyEngine = raw.map { $0 == "appleFM" ? "Apple FM" : $0 } }
            original = try c.decode(String.self, forKey: .original)
            polished = try c.decode(String.self, forKey: .polished)
            durationSeconds = try c.decode(Double.self, forKey: .durationSeconds)
            isDraft = try c.decodeIfPresent(Bool.self, forKey: .isDraft) ?? false
            usedThread = try c.decodeIfPresent(Bool.self, forKey: .usedThread) ?? false
            isRunning = try c.decodeIfPresent(Bool.self, forKey: .isRunning) ?? false
            error = try c.decodeIfPresent(String.self, forKey: .error)
            resultFile = try c.decodeIfPresent(String.self, forKey: .resultFile)
            source = try c.decodeIfPresent(String.self, forKey: .source)
            target = try c.decodeIfPresent(String.self, forKey: .target)
            unseen = try c.decodeIfPresent(Bool.self, forKey: .unseen) ?? false
            threadKey = try c.decodeIfPresent(String.self, forKey: .threadKey)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(createdAt, forKey: .createdAt)
            try c.encode(legacyEngine == "Apple FM" ? "appleFM" : (legacyEngine ?? engine.rawValue), forKey: .engine)
            try c.encode(original, forKey: .original)
            try c.encodeIfPresent(threadKey, forKey: .threadKey)
            try c.encode(polished, forKey: .polished)
            try c.encode(durationSeconds, forKey: .durationSeconds)
            try c.encode(isDraft, forKey: .isDraft)
            try c.encode(usedThread, forKey: .usedThread)
            try c.encode(isRunning, forKey: .isRunning)
            try c.encodeIfPresent(error, forKey: .error)
            try c.encodeIfPresent(resultFile, forKey: .resultFile)
            try c.encodeIfPresent(source, forKey: .source)
            try c.encodeIfPresent(target, forKey: .target)
            if unseen { try c.encode(true, forKey: .unseen) }
        }

        /// the name shown for the engine ("Apple FM" for an old entry)
        public var engineTitle: String { legacyEngine ?? engine.title }

        /// the rail's one line: the first non-empty line of the original
        public var title: String {
            let line = original.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? original
            let t = line.trimmingCharacters(in: .whitespaces)
            return t.count > 40 ? String(t.prefix(40)) + "…" : t
        }
    }

    public static let cap = 30
    /// Drafts older than 48 hours expire automatically so old scratch text doesn't pile up.
    public static let draftTTL: TimeInterval = 48 * 3600
    public private(set) var entries: [Entry]
    public init(entries: [Entry] = []) { self.entries = Array(entries.prefix(Self.cap)) }

    /// Newest first; the 31st oldest falls off.
    public mutating func add(_ entry: Entry) {
        entries.insert(entry, at: 0)
        if entries.count > Self.cap { entries.removeLast(entries.count - Self.cap) }
    }
    public mutating func remove(id: String) { entries.removeAll { $0.id == id } }
    public func entry(_ id: String) -> Entry? { entries.first { $0.id == id } }
    /// the runs going on now (up to `GrammarDirect.maxRuns` at once, newest first)
    public var runningEntries: [Entry] { entries.filter(\.isRunning) }
    /// the newest run going on now
    public var running: Entry? { entries.first { $0.isRunning } }
    /// Two texts are "the same source text" when they match after trimming the ends.
    public static func sameText(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespacesAndNewlines) == b.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// the run going on for exactly this text (a second start of the same text joins it)
    public func running(original: String, threadKey: String? = nil) -> Entry? { entries.first { $0.isRunning && Self.sameSource($0, original, threadKey) } }
    /// The same text AND the same email thread. A short note ("thanks", or nothing at all) is the same text under many emails: each thread is its
    /// own source, and a threaded entry from before `threadKey` matches nothing.
    static func sameSource(_ e: Entry, _ text: String, _ threadKey: String?) -> Bool {
        sameText(e.original, text) && e.threadKey == threadKey && e.usedThread == (threadKey != nil)
    }
    /// the newest result (or failure) that ended while the window was closed and has not been looked at
    public var unseenResult: Entry? { entries.first { $0.unseen && !$0.isRunning } }
    public mutating func setUnseen(id: String, _ value: Bool) {
        guard let i = entries.firstIndex(where: { $0.id == id }), entries[i].unseen != value else { return }
        entries[i].unseen = value
    }

    /// A run starts: a running entry at the top (a draft with the same id or text is taken over, never doubled).
    /// Usage: `let id = h.startRun(original: text, engine: .sonnet, usedThread: false, source: "Outlook", replacing: draftID)`
    @discardableResult
    public mutating func startRun(original: String, engine: GrammarEngine, usedThread: Bool, source: String?, target: String? = nil, threadKey: String? = nil, replacing draftID: String? = nil, now: Date = Date()) -> String {
        if let draftID { remove(id: draftID) }
        entries.removeAll { $0.isDraft && !$0.isRunning && Self.sameSource($0, original, threadKey) }   // a finished result stays until this run has a better one
        let e = Entry(createdAt: now, engine: engine, original: original, polished: "", durationSeconds: 0, usedThread: usedThread, isRunning: true, source: source, target: target, threadKey: threadKey)
        add(e)
        return e.id
    }
    /// The run produced a result (saved as `file`): it takes the place of older entries of the same source.
    public mutating func finishRun(id: String, polished: String, seconds: Double, file: String?) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].polished = polished; entries[i].durationSeconds = seconds; entries[i].resultFile = file
        entries[i].isRunning = false; entries[i].isDraft = false; entries[i].error = nil
        let done = entries[i]
        entries.removeAll { $0.id != id && !$0.isRunning && Self.sameSource($0, done.original, done.threadKey) }
    }
    /// The result file was (re)made for an entry that had none (an old history entry).
    public mutating func setResultFile(id: String, file: String) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].resultFile = file
    }
    /// The run failed or was refused: the user's text stays, as a draft that says why.
    public mutating func failRun(id: String, message: String, seconds: Double = 0) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].isRunning = false; entries[i].isDraft = true; entries[i].error = message; entries[i].durationSeconds = seconds
    }

    /// Drops any draft older than `draftTTL` (48 hours); completed polishes stay untouched.
    @discardableResult
    public mutating func pruneExpiredDrafts(now: Date = Date()) -> Int {
        let before = entries.count
        entries.removeAll { $0.isDraft && now.timeIntervalSince($0.createdAt) > Self.draftTTL }
        return before - entries.count
    }

    /// Saves or updates an unpolished draft silently (no prompt). Returns the entry's id, or nil if `text` is blank.
    /// The same source text as an entry that exists (draft or finished, not running) updates that entry and moves it to the top: no duplicate.
    @discardableResult
    public mutating func upsertDraft(id: String?, text: String, engine: GrammarEngine, now: Date = Date()) -> String? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        pruneExpiredDrafts(now: now)
        if let id, let idx = entries.firstIndex(where: { $0.id == id && $0.isDraft && !$0.isRunning }) {
            var e = entries.remove(at: idx)
            e.original = text; e.engine = engine; e.createdAt = now
            entries.removeAll { !$0.isRunning && Self.sameSource($0, text, nil) }
            entries.insert(e, at: 0)
            return e.id
        }
        if let idx = entries.firstIndex(where: { !$0.isRunning && Self.sameSource($0, text, nil) }) {
            var e = entries.remove(at: idx)
            e.createdAt = now
            if e.isDraft { e.engine = engine; e.original = text }
            entries.insert(e, at: 0)
            return e.id
        }
        let draft = Entry(createdAt: now, engine: engine, original: text, polished: "", durationSeconds: 0, isDraft: true)
        add(draft)
        return draft.id
    }

    public static var defaultURL: URL {
        if let p = ProcessInfo.processInfo.environment["LENS_GRAMMAR_HISTORY"], !p.isEmpty { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/lens/grammar-history.json")
    }
    static func coder() -> (JSONEncoder, JSONDecoder) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return (e, d)
    }
    /// A missing or unreadable file is an empty history (never a crash, never a thrown error at the UI). A run that was going on when Lens
    /// quit (`running` in the file, `inFlight` false) becomes a draft that says so: its text is kept.
    public static func load(from url: URL = defaultURL, now: Date = Date(), inFlight: Bool = false) -> GrammarHistory {
        guard let data = try? Data(contentsOf: url), var h = try? coder().1.decode(GrammarHistory.self, from: data) else { return GrammarHistory() }
        if !inFlight {
            for i in h.entries.indices where h.entries[i].isRunning {
                h.entries[i].isRunning = false; h.entries[i].isDraft = true
                h.entries[i].error = "Lens quit while this was running. Your text is kept: press ⌘⏎ to run it again."
            }
        }
        h.pruneExpiredDrafts(now: now)
        return GrammarHistory(entries: h.entries)
    }
    /// Saves the history, then removes result files no entry names any more (history and files are pruned together).
    @discardableResult
    public func save(to url: URL = defaultURL, results: URL = GrammarResults.folder) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.coder().0.encode(self).write(to: url, options: .atomic)
            GrammarResults.prune(keeping: Set(entries.compactMap(\.resultFile)), in: results)
            return true
        } catch { return false }
    }
}

/// Each finished result as a file: `<timestamp>.md` (0600) in `~/Library/Application Support/lens/grammar-results/` (tests:
/// `LENS_GRAMMAR_RESULTS=/tmp/x`). The copy buttons read this file, never the screen.
public enum GrammarResults {
    public static var folder: URL {
        if let p = ProcessInfo.processInfo.environment["LENS_GRAMMAR_RESULTS"], !p.isEmpty { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/lens/grammar-results")
    }
    /// Writes `text` as `<ms since 1970>.md` (a taken name gets the next number); nil when it can't be written.
    public static func save(_ text: String, in dir: URL = folder, now: Date = Date()) -> String? {
        let fm = FileManager.default
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) } catch { return nil }
        var stamp = Int(now.timeIntervalSince1970 * 1000)
        while fm.fileExists(atPath: dir.appendingPathComponent("\(stamp).md").path) { stamp += 1 }
        let name = "\(stamp).md"
        let url = dir.appendingPathComponent(name)
        guard fm.createFile(atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else { return nil }
        return name
    }
    public static func read(_ name: String, in dir: URL = folder) -> String? {
        guard !name.contains("/") else { return nil }
        return try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
    }
    public static func url(_ name: String, in dir: URL = folder) -> URL { dir.appendingPathComponent(name) }
    /// Removes every `<digits>.md` in `dir` that `keep` doesn't name.
    public static func prune(keeping keep: Set<String>, in dir: URL = folder) {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where !keep.contains(f) && f.hasSuffix(".md") && Int(f.dropLast(3)) != nil {
            try? fm.removeItem(at: dir.appendingPathComponent(f))
        }
    }
}

/// The copy buttons of a finished result, and what each puts on the clipboard. The buttons follow the RESULT (`MarkdownDetect.isMarkdown`):
/// plain prose → one `Copy`; Markdown → `Copy for Email`, `Copy for Webex`, `Copy Markdown`. The default (⌃C / ⌘⇧C) follows the app in front.
public enum GrammarCopy {
    public enum Format: String, CaseIterable, Sendable {
        case plain, email, webex, markdown
        public var title: String {
            switch self { case .plain: "Copy"; case .email: "Copy for Email"; case .webex: "Copy for Webex"; case .markdown: "Copy Markdown" }
        }
    }
    public static func isMarkdown(_ result: String) -> Bool { MarkdownDetect.isMarkdown(result) }
    public static func buttons(forResult result: String) -> [Format] { isMarkdown(result) ? [.email, .webex, .markdown] : [.plain] }
    /// What the app in front is for a paste: "email" (Outlook, Outlook Web, Gmail), "webex", else nil. Kept on the history entry.
    public static func target(bundleID: String, url: String?) -> String? {
        if bundleID == "Cisco-Systems.Spark" { return "webex" }
        return DefaultActions.isEmailContext(bundleID: bundleID, url: url) ? "email" : nil
    }
    /// ⌃C / ⌘⇧C: Outlook (desktop, Outlook Web, Gmail) in front → Email, Webex → Webex, anything else → Markdown; plain prose → Copy.
    public static func defaultFormat(target: String?, result: String) -> Format {
        guard isMarkdown(result) else { return .plain }
        switch target { case "webex": return .webex; case "email": return .email; default: return .markdown }
    }
    public static func defaultFormat(bundleID: String, url: String?, result: String) -> Format {
        defaultFormat(target: target(bundleID: bundleID, url: url), result: result)
    }

    /// Webex's message box takes Markdown (formatting icon → "Markdown enabled": bold, italic, quotes, lists, headings `#`–`###`, links, code),
    /// and has no table syntax; text pasted from rich apps is converted to Webex's own styles. So: Markdown text, a table becomes a code
    /// block (columns stay aligned), a heading deeper than `###` becomes `###`.
    public static func webexMarkdown(_ md: String) -> String {
        let lines = md.components(separatedBy: "\n")
        var out: [String] = []
        var inFence = false
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") || t.hasPrefix("~~~") { inFence.toggle(); out.append(line); i += 1; continue }
            if inFence { out.append(line); i += 1; continue }
            if let end = tableEnd(lines, from: i) {   // header + separator + its rows
                out.append("```"); out += lines[i..<end]; out.append("```")
                i = end; continue
            }
            if let r = line.range(of: #"^\s{0,3}#{4,6}(?=\s)"#, options: .regularExpression) { out.append("###" + line[r.upperBound...]); i += 1; continue }
            out.append(line); i += 1
        }
        return out.joined(separator: "\n")
    }

    /// A Markdown table starts at `from` when that line has a `|`, the next line is a separator (`|---|:--:|`) with as many cells, and
    /// the rows follow while they still hold a `|`. Returns the index after the last row; nil for anything else (prose with a `|`, a shell pipe).
    static func tableEnd(_ lines: [String], from: Int) -> Int? {
        guard from + 1 < lines.count, lines[from].contains("|") else { return nil }
        func cells(_ l: String) -> [String] {
            var t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("|") { t.removeFirst() }
            if t.hasSuffix("|") { t.removeLast() }
            return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        let sep = lines[from + 1]
        guard sep.contains("|") || sep.contains("-") else { return nil }
        let sc = cells(sep)
        guard sc.allSatisfy({ $0.range(of: #"^:?-+:?$"#, options: .regularExpression) != nil }), sc.count == cells(lines[from]).count, sc.count >= 1,
              sep.contains("|") || sc.count > 1 else { return nil }
        var end = from + 2
        while end < lines.count, lines[end].contains("|"), !lines[end].trimmingCharacters(in: .whitespaces).hasPrefix("```") { end += 1 }
        return end
    }

    /// The plain-text fallback that goes with the Email HTML: Markdown marks removed, links as `text (url)`, list dashes kept.
    public static func plainText(fromMarkdown md: String) -> String {
        var s = md.replacingOccurrences(of: #"\[([^\]\n]+)\]\(((?:https?://|mailto:)[^\s)]+)\)"#, with: "$1 ($2)", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^[ \t]{0,3}#{1,6}[ \t]+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\*\*([^*\n]+)\*\*"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^[ \t]{0,3}>[ \t]?"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^[ \t]{0,3}(```|~~~).*\n?"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<![\w`])`([^`\n]+)`(?![\w`])"#, with: "$1", options: .regularExpression)
        return s
    }
}
