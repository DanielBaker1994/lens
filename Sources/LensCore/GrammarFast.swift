import Foundation

/// "Grammar fast…": paste a block, an engine (Sonnet · Haiku · Apple FM) polishes it in the window; Copy puts it on the clipboard. Pure rules: which apps
/// show the row, the guard on the agent's file, the orb's phase, the agent's settings. The app side is `GrammarAgent`.
public enum GrammarFast {
    public static let actionID = "grammar-fast"
    public static let run = "lens:grammar-fast"
    public static let title = "Grammar fast…"
    public static let menuTitle = "Grammar Fast…"
    /// the Tools row's one-line detail
    public static let detail = "polish text · Sonnet · Haiku · Apple FM"
    public static let footer = "⌘⏎ Polish   ⌃C Copy   Tab Engine"
    public static let promptFooter = "Esc Close preview"
    /// the footer while a thread was captured (Outlook): `⌘T` switches the thread context
    public static let threadFooter = footer + "   ⌘T Thread"
    /// Apple FM's rules (small and strict: it needs them). The Claude engines follow the prompt file instead (`GrammarPrompt`).
    public static let sharedRules = """
    Fix spelling, grammar, punctuation, capitalisation, missing or doubled words, run-on sentences, dictation slips, and broken Markdown (`code', **bold*, [text](url). \
    Never change names, @mentions, email addresses, links, file paths, commands, code spans, or technical names (camelCase, PascalCase, snake_case, kebab-case). \
    Keep the meaning, voice, tone, spelling variety, and every line break and blank line in place; never add prefaces, quotes, code fences, or new Markdown to plain text. \
    Output ONLY the polished text.
    """
    /// the clipboard is untouched until a copy: said under the box
    public static let hint = "⌘⏎ polishes here · the clipboard stays as it is until you copy (⌃C)"
    public static let copiedMessage = "Copied ✓"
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
    /// Claude engines (and the test stub) may reword, split and join lines: only empty / preface / front matter and a 30 %–250 % length
    /// (texts over 40 chars) are refused. Apple FM keeps the strict line shape and 50–150 %.
    /// Usage: `GrammarFast.check(original: text, result: out, engine: .appleFM)` → `.ok(t)` / `.refused(why)`
    /// With `thread` (a polish that got the email thread): notes may grow into a whole reply, so no length ratio; a trailing echo of the
    /// thread is stripped, a reply that still repeats it is refused (`ThreadContext.cleanReply`).
    public static func check(original: String, result: String, engine: GrammarEngine = .sonnet, thread: String? = nil) -> Verdict {
        let strict = !engine.runsClaude && thread == nil
        var t = stripWrapper(result, original: original)
        if !original.hasSuffix("\n") { while t.hasSuffix("\n") { t.removeLast() } }
        if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .refused("the agent's file is empty") }
        let low = t.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowOrig = original.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let p = prefaces.first(where: { low.hasPrefix($0) && !lowOrig.hasPrefix($0) }) {
            return .refused("starts with a preface (“\(p)…”) the text did not have")
        }
        if t.hasPrefix("---\n") && !original.hasPrefix("---") { return .refused("adds front matter") }
        if let thread {
            let c = ThreadContext.cleanReply(t, thread: thread, original: original)
            if c.leaked { return .refused("the reply repeats the quoted thread") }
            if c.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .refused("the agent's file is empty") }
            return .ok(c.text)
        }
        if strict, let shape = shapeProblem(original: original, result: t) { return .refused(shape) }
        let n = original.count
        if n > 40 {
            let r = Double(t.count) / Double(n)
            if r < (strict ? 0.5 : 0.3) { return .refused("much shorter than the text (\(Int(r * 100)) %)") }
            if r > (strict ? 1.5 : 2.5) { return .refused("much longer than the text (\(Int(r * 100)) %)") }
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

    /// The retry's extra instruction after a shape refusal (Apple FM's strict rules only): the exact shape to keep.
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

    /// What the orb shows: working while the engine runs, green ✓ / red ✕ until you next use Lens or 2 minutes pass.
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

    /// `claude -p` arguments (same prompt and tools); `model` picks `--model sonnet` / `--model haiku` (Apple FM never runs claude: Sonnet's args).
    public static func claudeArgs(file: String, note: String? = nil, model: GrammarEngine = .sonnet, context: String? = nil) -> [String] {
        ["-p", request(file: file, note: note, context: context), "--permission-mode", "auto", "--tools", "Read,Edit", "--strict-mcp-config",
         "--disable-slash-commands", "--no-chrome", "--model", model.claudeModel ?? GrammarEngine.sonnet.claudeModel!]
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
        "Polished · " + String(format: "%.1f", seconds) + "s · \(engine.title) · " + (changes == 0 ? "no changes" : changes == 1 ? "1 change" : "\(changes) changes")
    }

    /// `Replied with thread · 2.4s · Sonnet · 4 messages` (the summary under a reply written from the thread). `fellBackFrom`: Apple FM was
    /// chosen but cannot use the thread, so this run used Sonnet.
    public static func replySummary(seconds: Double, engine: GrammarEngine, messages: Int?, fellBackFrom: GrammarEngine? = nil) -> String {
        var s = "Replied with thread · " + String(format: "%.1f", seconds) + "s · \(engine.title)"
        if let f = fellBackFrom { s += " (\(f.title) can't use the thread)" }
        if let n = messages { s += " · \(n) message\(n == 1 ? "" : "s")" }
        return s
    }

    /// The one-line request: `polish FILE`, with the thread file named when there is one
    /// (`polish FILE with context CTXFILE (read thread-context.md for how to use CTXFILE)`), plus ` — NOTE` on a retry.
    public static func request(file: String, note: String? = nil, context: String? = nil) -> String {
        "polish \(file)"
            + (context.map { " with context \($0) (read \(ThreadContext.instructionsFile) for how to use \($0))" } ?? "")
            + (note.map { " — \($0)" } ?? "")
    }
}


/// The engine behind a polish: Sonnet and Haiku run `claude -p` with that model, Apple FM runs on-device (`LocalAI`).
/// The last choice is kept in UserDefaults (`GrammarEngine.stored`); the default is Sonnet.
public enum GrammarEngine: String, CaseIterable, Codable, Sendable {
    case sonnet, haiku, appleFM

    public static let defaultsKey = "grammarFastEngine"

    public var title: String {
        switch self { case .haiku: "Haiku"; case .sonnet: "Sonnet"; case .appleFM: "Apple FM" }
    }
    /// `⌘1` Sonnet, `⌘2` Haiku, `⌘3` Apple FM
    public var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }
    /// the `claude --model` value (nil for Apple FM, which never runs claude)
    public var claudeModel: String? {
        switch self { case .haiku: "haiku"; case .sonnet: "sonnet"; case .appleFM: nil }
    }
    public var runsClaude: Bool { claudeModel != nil }
    public static func forNumber(_ n: Int) -> GrammarEngine? { allCases.first { $0.number == n } }

    /// Tab (`forward`) / ⇧Tab: Sonnet → Haiku → Apple FM → Sonnet; without Apple FM only Sonnet ↔ Haiku.
    /// Usage: `GrammarEngine.haiku.cycled(forward: true, appleFMAvailable: false)` → `.sonnet`
    public func cycled(forward: Bool, appleFMAvailable: Bool) -> GrammarEngine {
        let pool = Self.allCases.filter { $0 != .appleFM || appleFMAvailable }
        guard let i = pool.firstIndex(of: self) else { return forward ? pool[0] : pool[pool.count - 1] }   // Apple FM chosen but gone: back into the ring
        return pool[(i + (forward ? 1 : pool.count - 1)) % pool.count]
    }

    /// The remembered engine (Sonnet when none, or when the stored value is unknown).
    public static func stored(_ defaults: UserDefaults = .standard) -> GrammarEngine {
        defaults.string(forKey: defaultsKey).flatMap(GrammarEngine.init(rawValue:)) ?? .sonnet
    }
    public func store(_ defaults: UserDefaults = .standard) { defaults.set(rawValue, forKey: Self.defaultsKey) }
}

/// The polishes and auto-saved drafts you made: newest first, at most 30, kept in
/// `~/Library/Application Support/lens/grammar-history.json` (tests: `LENS_GRAMMAR_HISTORY=/tmp/x.json`).
/// Unpolished drafts auto-expire after 48 hours (`draftTTL`) and can be removed with one click (no save prompt).
public struct GrammarHistory: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var createdAt: Date
        public var engine: GrammarEngine
        public var original: String
        public var polished: String
        public var durationSeconds: Double
        public var isDraft: Bool
        /// the polish was written with the email thread as context (the thread itself is never stored)
        public var usedThread: Bool

        public init(id: String = UUID().uuidString, createdAt: Date = Date(), engine: GrammarEngine,
                    original: String, polished: String, durationSeconds: Double, isDraft: Bool = false, usedThread: Bool = false) {
            self.id = id; self.createdAt = createdAt; self.engine = engine
            self.original = original; self.polished = polished; self.durationSeconds = durationSeconds
            self.isDraft = isDraft; self.usedThread = usedThread
        }

        enum CodingKeys: String, CodingKey { case id, createdAt, engine, original, polished, durationSeconds, isDraft, usedThread }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            createdAt = try c.decode(Date.self, forKey: .createdAt)
            engine = try c.decode(GrammarEngine.self, forKey: .engine)
            original = try c.decode(String.self, forKey: .original)
            polished = try c.decode(String.self, forKey: .polished)
            durationSeconds = try c.decode(Double.self, forKey: .durationSeconds)
            isDraft = try c.decodeIfPresent(Bool.self, forKey: .isDraft) ?? false
            usedThread = try c.decodeIfPresent(Bool.self, forKey: .usedThread) ?? false
        }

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

    /// Drops any draft older than `draftTTL` (48 hours); completed polishes stay untouched.
    @discardableResult
    public mutating func pruneExpiredDrafts(now: Date = Date()) -> Int {
        let before = entries.count
        entries.removeAll { $0.isDraft && now.timeIntervalSince($0.createdAt) > Self.draftTTL }
        return before - entries.count
    }

    /// Saves or updates an unpolished draft silently (no prompt). Returns the draft's id, or nil if `text` is blank.
    @discardableResult
    public mutating func upsertDraft(id: String?, text: String, engine: GrammarEngine, now: Date = Date()) -> String? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        pruneExpiredDrafts(now: now)
        if let id, let idx = entries.firstIndex(where: { $0.id == id && $0.isDraft }) {
            var e = entries.remove(at: idx)
            e.original = text; e.engine = engine; e.createdAt = now
            entries.insert(e, at: 0)
            return e.id
        }
        if let idx = entries.firstIndex(where: { $0.isDraft && $0.original == text }) {
            var e = entries.remove(at: idx)
            e.engine = engine; e.createdAt = now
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
    /// A missing or unreadable file is an empty history (never a crash, never a thrown error at the UI).
    public static func load(from url: URL = defaultURL, now: Date = Date()) -> GrammarHistory {
        guard let data = try? Data(contentsOf: url), var h = try? coder().1.decode(GrammarHistory.self, from: data) else { return GrammarHistory() }
        h.pruneExpiredDrafts(now: now)
        return GrammarHistory(entries: h.entries)
    }
    @discardableResult
    public func save(to url: URL = defaultURL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.coder().0.encode(self).write(to: url, options: .atomic)
            return true
        } catch { return false }
    }
}
