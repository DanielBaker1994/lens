import Foundation
import LensCore

/// Grammar fast's engines: Haiku / Sonnet (headless `claude -p` with its own rules) (`Contents/Resources/grammar-agent/`), run in
/// `~/Library/Application Support/Lens/grammar-agent/`. Runs `claude -p` headless (there is no warm agent any more).
/// Contract: write the text to a new file there, ask the agent to `polish FILE`, read the file back; the chat reply is ignored.
/// Test stub: `LENS_GRAMMAR_AGENT=stub` fixes "teh" → "the"; `stub-preface` writes a preface (the guard must refuse it).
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

    /// Copies CLAUDE.md and settings.json from the bundle (settings.json with this folder filled in) when they differ.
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
        sync("CLAUDE.md", to: folder.appendingPathComponent("CLAUDE.md"))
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
    }

    /// The prompt Markdown the Claude engines follow: the installed copy, else the one in the app bundle.
    static func promptMarkdown() -> String {
        let installed = folder.appendingPathComponent("CLAUDE.md")
        if let t = try? String(contentsOf: installed, encoding: .utf8), !t.isEmpty { return t }
        if let b = Bundle.main.resourceURL?.appendingPathComponent("grammar-agent/CLAUDE.md"), let t = try? String(contentsOf: b, encoding: .utf8) { return t }
        return "The grammar agent's CLAUDE.md was not found (\(installed.path))."
    }
    /// What ⌘P shows for `engine`: CLAUDE.md for Haiku / Sonnet, `LocalAI`'s instructions for Apple FM.
    static func prompt(for engine: GrammarEngine) -> String {
        engine.runsClaude ? promptMarkdown() : LocalAI.emailGrammarInstructions
    }

    /// Runs one polish with `engine`. `LENS_GRAMMAR_AGENT=stub` answers for every engine (tests stay offline).
    static func polish(_ text: String, note: String? = nil, engine: GrammarEngine = .haiku, config: Config = Config.load()) async -> Result<Reply, Failure> {
        if stubMode == nil, engine == .appleFM {
            switch await LocalAI.fixGrammar(text, webex: false, config: config) {
            case .success(let out): return .success(Reply(file: nil, text: out, way: "Apple FM", warm: false))
            case .failure(let e): return .failure(.message(e.message, file: nil))
            }
        }
        install()
        prune()
        let file = folder.appendingPathComponent("req-\(Int(Date().timeIntervalSince1970 * 1000)).md")
        do { try text.write(to: file, atomically: true, encoding: .utf8) } catch {
            return .failure(.message("could not write \(file.path): \(error.localizedDescription)", file: nil))
        }
        let quiet: @Sendable (String) -> Void = { _ in }
        if let mode = stubMode {
            let out: String
            if mode == "stub-preface" { out = "Here's the polished text:\n" + text }
            else { out = text.replacingOccurrences(of: "teh", with: "the").replacingOccurrences(of: "recieve", with: "receive") }
            try? await Task.sleep(for: .milliseconds(300))
            try? out.write(to: file, atomically: true, encoding: .utf8)
            return .success(Reply(file: file, text: out, way: "stub", warm: true))
        }
        guard let claude = Executor.findExecutable("claude") else {
            return .failure(.message("needs claude on PATH", file: file))
        }
        let cmd = "cd \(Template.quote(folder.path)) && \(Template.quote(claude)) " + GrammarFast.claudeArgs(file: file.path, note: note, model: engine).map(Template.quote).joined(separator: " ")
        let r = await Runner.run(cmd, env: ProcessInfo.processInfo.environment, timeout: 180, onOutput: quiet)
        guard r.status == 0, let out = try? String(contentsOf: file, encoding: .utf8) else {
            return .failure(.message("claude -p (\(engine.title)) failed (exit \(r.status)): \(AppContext.short(r.stderr.isEmpty ? r.stdout : r.stderr, 200))", file: file))
        }
        return .success(Reply(file: file, text: out, way: "claude -p", warm: false))
    }
}
