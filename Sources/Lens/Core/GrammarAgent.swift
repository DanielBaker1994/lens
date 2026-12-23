import Foundation
import LensCore

/// Grammar fast's engines: Sonnet / Haiku (headless `claude -p` following the prompt file, see `GrammarPrompt`) (`Contents/Resources/grammar-agent/`), run in
/// `~/Library/Application Support/Lens/grammar-agent/`. Runs `claude -p` headless (there is no warm agent any more). Every grammar entry point
/// (Grammar fast…, Fix Writing…, the orb, the Review Drawer) comes through `polish`; if claude is missing or fails the caller says so and keeps the text.
/// Contract: write the text to a new file there, ask the agent to `polish FILE`, read the file back; the chat reply is ignored.
/// Test stub: `LENS_GRAMMAR_AGENT=stub` fixes "teh" → "the"; `stub-preface` writes a preface (the guard must refuse it); `stub-md` answers with a
/// Markdown list and a heading (a result that needs the three copy buttons); `stub-fail` fails like an offline claude.
@MainActor
enum GrammarAgent {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Lens/grammar-agent")
    }
    static var stubMode: String? {
        let v = ProcessInfo.processInfo.environment["LENS_GRAMMAR_AGENT"] ?? ""
        return v.isEmpty ? nil : v
    }

    struct Reply { var file: URL?; var text: String; var way: String; var warm: Bool }
    enum Failure: Error { case message(String, file: URL?) }

    /// Copies CLAUDE.md (your `grammar-prompt.md` when it exists, else the bundled one) and settings.json (this folder filled in) when they differ.
    /// Runs before every polish, so an edit of the prompt file takes effect on the next run.
    static func install() {
        let fm = FileManager.default
        guard let res = Bundle.main.resourceURL?.appendingPathComponent("grammar-agent") else { return }
        try? fm.createDirectory(at: folder.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        func sync(_ from: String, to dest: URL, transform: (String) -> String = { $0 }) {
            guard let src = try? String(contentsOf: res.appendingPathComponent(from), encoding: .utf8) else { return }
            let want = transform(src)
            if (try? String(contentsOf: dest, encoding: .utf8)) != want {
                try? want.write(to: dest, atomically: true, encoding: .utf8)
                Log.info("grammar", "installed \(dest.lastPathComponent)")
            }
        }
        if GrammarPrompt.userFileExists, let mine = try? String(contentsOf: GrammarPrompt.userURL, encoding: .utf8),
           !mine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let dest = folder.appendingPathComponent("CLAUDE.md")
            if (try? String(contentsOf: dest, encoding: .utf8)) != mine {
                try? mine.write(to: dest, atomically: true, encoding: .utf8)
                Log.info("grammar", "installed your prompt \(GrammarPrompt.userURL.path) as CLAUDE.md")
            }
        } else {
            sync("CLAUDE.md", to: folder.appendingPathComponent("CLAUDE.md"))
        }
        sync(ThreadContext.instructionsFile, to: folder.appendingPathComponent(ThreadContext.instructionsFile))   // how to use CTXFILE: bundled, never the owner's prompt
        trustFolder()
        sync("settings.json", to: folder.appendingPathComponent(".claude/settings.json")) { GrammarFast.settingsJSON(template: $0, folder: folder.path) }
    }

    /// Marks the folder trusted in ~/.claude.json (`hasTrustDialogAccepted`), as mdgen does for its email agent, so the
    /// first start never waits on claude's "trust this folder?" dialog. Leaves the file alone when it can't parse it.
    private static func trustFolder() {
        let env = ProcessInfo.processInfo.environment
        let cfg = env["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0).appendingPathComponent(".claude.json") }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
        let fm = FileManager.default
        var data: [String: Any] = [:]
        if fm.fileExists(atPath: cfg.path) {
            guard let raw = try? Data(contentsOf: cfg),
                  let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else { return }
            data = obj
        }
        let key = folder.resolvingSymlinksInPath().path
        var projects = data["projects"] as? [String: Any] ?? [:]
        var proj = projects[key] as? [String: Any] ?? [:]
        if proj["hasTrustDialogAccepted"] as? Bool == true { return }
        proj["hasTrustDialogAccepted"] = true
        projects[key] = proj
        data["projects"] = projects
        let mode = (try? fm.attributesOfItem(atPath: cfg.path)[.posixPermissions] as? Int) ?? 0o600
        guard let out = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted]) else { return }
        let tmp = cfg.deletingLastPathComponent().appendingPathComponent(".claude.json.lens-\(getpid()).tmp")
        do {
            try out.write(to: tmp)
            try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: tmp.path)
            if fm.fileExists(atPath: cfg.path) { _ = try fm.replaceItemAt(cfg, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: cfg) }
            Log.info("grammar", "trusted \(key) in \(cfg.path)")
        } catch {
            try? fm.removeItem(at: tmp)
            Log.error("grammar", "could not trust \(key): \(error.localizedDescription)")
        }
    }

    /// Request files older than the newest 30 go.
    private static func prune() {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("req-") }
            .sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for f in files.dropFirst(30) { try? fm.removeItem(at: f) }
        // a thread file is deleted right after its run; one left behind by a crash goes too
        for f in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix("ctx-") { try? fm.removeItem(at: f) }
    }

    /// The prompt Markdown the Claude engines follow: your file when it exists, else the bundled default.
    static func promptMarkdown() -> String { GrammarPrompt.currentText() }
    /// What the Prompt preview shows: its source on the first line, then the prompt Markdown Sonnet and Haiku follow.
    static func prompt(for engine: GrammarEngine) -> String {
        "Source: \(GrammarPrompt.sourceLabel) (Sonnet and Haiku)\n\n" + promptMarkdown()
    }

    /// Runs one polish with `engine`. `LENS_GRAMMAR_AGENT=stub` answers for every engine (tests stay offline).
    /// `thread`: the email thread goes to the agent as `ctx-<ts>.md` (`polish FILE with context CTXFILE`). The context file is deleted after the run and must come back unchanged, else the run is refused.
    /// The stub keeps `last-request.txt` (the request line) and `last-context.md` (the context file) in the agent folder for tests.
    static func polish(_ text: String, note: String? = nil, engine: GrammarEngine = .sonnet, thread: ThreadContext? = nil, config: Config = Config.load()) async -> Result<Reply, Failure> {
        install()
        prune()
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let file = folder.appendingPathComponent("req-\(stamp).md")
        do { try text.write(to: file, atomically: true, encoding: .utf8) } catch {
            return .failure(.message("could not write \(file.path): \(error.localizedDescription)", file: nil))
        }
        var ctxFile: URL?
        var ctxText = ""
        if let thread {
            ctxText = thread.fileText
            let f = folder.appendingPathComponent("ctx-\(stamp).md")
            do { try ctxText.write(to: f, atomically: true, encoding: .utf8) } catch {
                return .failure(.message("could not write \(f.path): \(error.localizedDescription)", file: nil))
            }
            ctxFile = f
        }
        defer { if let ctxFile { try? FileManager.default.removeItem(at: ctxFile) } }
        let request = GrammarFast.request(file: file.path, note: note, context: ctxFile?.path)
        let quiet: @Sendable (String) -> Void = { _ in }
        if let mode = stubMode {
            try? request.write(to: folder.appendingPathComponent("last-request.txt"), atomically: true, encoding: .utf8)
            if ctxFile != nil { try? ctxText.write(to: folder.appendingPathComponent("last-context.md"), atomically: true, encoding: .utf8) }
            else { try? FileManager.default.removeItem(at: folder.appendingPathComponent("last-context.md")) }
            let fixed = text.replacingOccurrences(of: "teh", with: "the").replacingOccurrences(of: "recieve", with: "receive")
            let out: String
            if mode == "stub-fail" { return .failure(.message("claude -p (\(engine.title)) failed (exit 1): could not reach the API (offline?)", file: nil)) }
            if mode == "stub-preface" { out = "Here's the polished text:\n" + text }
            else if mode == "stub-md" { out = "## Status\n\n" + fixed + "\n\n- Done: the draft\n- Next: the review\n- Later: the release" }
            else if mode == "stub-leak", let thread { out = fixed + "\n\n---\n\n" + thread.text }   // echoes the thread under the reply: stripped
            else if mode == "stub-copy", let thread { out = fixed + "\n\n" + thread.text }            // copies it into the reply: refused
            else if thread != nil { out = "Hi,\n\n" + fixed + "\n\nThanks" }                          // notes → a longer reply
            else { out = fixed }
            let extra = Double(ProcessInfo.processInfo.environment["LENS_GRAMMAR_STUB_DELAY"] ?? "") ?? 0   // tests: a slow run to close the window on
            try? await Task.sleep(for: .milliseconds(300 + Int(extra * 1000)))
            try? out.write(to: file, atomically: true, encoding: .utf8)
            return .success(Reply(file: file, text: out, way: "stub", warm: true))
        }
        guard let claude = Executor.findExecutable("claude") else {
            return .failure(.message("needs claude on PATH", file: file))
        }
        let cmd = "cd \(Template.quote(folder.path)) && \(Template.quote(claude)) " + GrammarFast.claudeArgs(file: file.path, note: note, model: engine, context: ctxFile?.path).map(Template.quote).joined(separator: " ")
        let r = await Runner.run(cmd, env: ProcessInfo.processInfo.environment, timeout: 180, onOutput: quiet)
        if let ctxFile, (try? String(contentsOf: ctxFile, encoding: .utf8)) != ctxText {
            return .failure(.message("the agent changed the thread file (only your text may be edited)", file: file))
        }
        guard r.status == 0, let out = try? String(contentsOf: file, encoding: .utf8) else {
            return .failure(.message("claude -p (\(engine.title)) failed (exit \(r.status)): \(AppContext.short(r.stderr.isEmpty ? r.stdout : r.stderr, 200))", file: file))
        }
        return .success(Reply(file: file, text: out, way: "claude -p", warm: false))
    }
}

/// Grammar fast's prompt for the Claude engines: `grammar-prompt.md` in ~/external/lens (yours, made by "Edit Grammar Prompt…"),
/// else the bundled `grammar-agent/CLAUDE.md`. Delete the file to get the default back.
/// Usage: `GrammarPrompt.ensureUserFile(); TextFiles.open(GrammarPrompt.userURL)`
enum GrammarPrompt {
    static var userURL: URL { Config.url.deletingLastPathComponent().appendingPathComponent("grammar-prompt.md") }
    static var userFileExists: Bool { FileManager.default.fileExists(atPath: userURL.path) }
    static let header = "<!-- Lens: the prompt Grammar fast gives Sonnet and Haiku. Edit it freely; it applies on the next polish. Delete this file to restore the built-in default. -->\n"

    static var bundledText: String {
        if let b = Bundle.main.resourceURL?.appendingPathComponent("grammar-agent/CLAUDE.md"), let t = try? String(contentsOf: b, encoding: .utf8) { return t }
        return "The built-in grammar prompt was not found in the app."
    }
    static func currentText() -> String {
        if let t = try? String(contentsOf: userURL, encoding: .utf8), !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return t }
        return bundledText
    }
    /// "built-in default" or the user file's path (with ~).
    static var sourceLabel: String {
        userFileExists ? userURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") : "built-in default"
    }
    /// Creates `grammar-prompt.md` from the bundled default when missing.
    @discardableResult
    static func ensureUserFile() -> URL {
        if !userFileExists {
            try? FileManager.default.createDirectory(at: userURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? (header + "\n" + bundledText).write(to: userURL, atomically: true, encoding: .utf8)
            Log.info("grammar", "created \(userURL.path) from the built-in prompt")
        }
        return userURL
    }
}
