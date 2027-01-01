import Foundation
import LensCore

/// Grammar fast's engines: Sonnet / Haiku, one fresh `claude -p` per polish (`GrammarDirect` has the rules). There is NO warm process and NO
/// session: the text goes to claude on stdin inside `<text>` tags, the answer comes back on stdout (`--output-format json`). No shell string
/// is built from user text, no request files, no agent folder, no settings file, no `~/.claude.json` write and no Claude transcript
/// (`--no-session-persistence`). Every grammar entry point (Grammar fast…, the orb) comes through `polish`.
///
/// Test switches (env): `LENS_GRAMMAR_AGENT=stub` fixes "teh" → "the" without claude; `stub-preface` writes a preface (the guard refuses it);
/// `stub-md` answers with Markdown (the three copy buttons); `stub-fail` / `stub-offline` fail like an offline claude; `stub-signedout`;
/// `stub-hang` never answers (the timeout ends it); `stub-fail-once` fails the first attempt of every polish and then succeeds;
/// `stub-leak` / `stub-copy` echo the thread. `LENS_CLAUDE=/path` runs that executable instead of `claude` (a path that is not executable
/// = claude is missing), `LENS_GRAMMAR_TIMEOUT=3` shortens the timeout, `LENS_GRAMMAR_STUB_DELAY=22` slows the stub,
/// `LENS_GRAMMAR_STUB_DIR` is where the stub writes `last-message.txt` / `last-system.txt` (default /tmp/lens-grammar-stub).
@MainActor
enum GrammarAgent {
    static var stubMode: String? {
        let v = ProcessInfo.processInfo.environment["LENS_GRAMMAR_AGENT"] ?? ""
        return v.isEmpty ? nil : v
    }

    struct Reply { var text: String; var way: String; var attempts: Int }

    /// At most three polishes run at once; the next ones wait in this line.
    static let gate = GrammarGate()

    /// Where the results live (`Show Files`).
    static var resultsFolder: URL { GrammarResults.folder }

    /// The claude to run: `LENS_CLAUDE` (tests), else `claude` on PATH. nil = missing.
    static func claudePath() -> String? {
        if let p = ProcessInfo.processInfo.environment["LENS_CLAUDE"], !p.isEmpty {
            return FileManager.default.isExecutableFile(atPath: p) ? p : nil
        }
        return Executor.findExecutable("claude")
    }

    /// The prompt Markdown the Claude engines follow: your file when it exists, else the bundled default.
    static func promptMarkdown() -> String { GrammarPrompt.currentText() }
    /// What the Prompt preview shows: its source on the first line, then the prompt Markdown Sonnet and Haiku follow.
    static func prompt(for engine: GrammarEngine) -> String {
        "Source: \(GrammarPrompt.sourceLabel) (Sonnet and Haiku)\n\n" + promptMarkdown()
    }

    /// Runs one polish with `engine`: waits for a free place (`onWaiting`), one attempt, and one automatic retry for a timeout, a network
    /// problem or a crash (`onAttempt(2)`). Never for not signed in, a usage limit or a missing claude. Cancelling the task kills claude.
    static func polish(_ text: String, engine: GrammarEngine = .sonnet, thread: ThreadContext? = nil,
                       onWaiting: @escaping @MainActor (Bool) -> Void = { _ in },
                       onAttempt: @escaping @MainActor (Int) -> Void = { _ in }) async -> Result<Reply, GrammarFailure> {
        let env = ProcessInfo.processInfo.environment
        let stub = stubMode
        var claude: String?
        if stub == nil {
            guard let c = claudePath() else { return .failure(.missingClaude) }
            claude = c
        }
        if await gate.isFull { onWaiting(true) }
        await gate.acquire()
        onWaiting(false)
        let result = await attempts(text, engine: engine, thread: thread, stub: stub, claude: claude, env: env, onAttempt: onAttempt)
        await gate.release()
        return result
    }

    private static func attempts(_ text: String, engine: GrammarEngine, thread: ThreadContext?, stub: String?, claude: String?, env: [String: String],
                                 onAttempt: @escaping @MainActor (Int) -> Void) async -> Result<Reply, GrammarFailure> {
        var attempt = 1
        while true {
            if Task.isCancelled { return .failure(.cancelled) }
            onAttempt(attempt)
            let r: Result<String, GrammarFailure>
            if let stub { r = await stubAttempt(stub, text: text, thread: thread, attempt: attempt, env: env, engine: engine) }
            else { r = await attemptClaude(claude!, text: text, engine: engine, thread: thread, env: env) }
            switch r {
            case .success(let out): return .success(Reply(text: out, way: stub != nil ? "stub" : "claude -p", attempts: attempt))
            case .failure(let f):
                if Task.isCancelled { return .failure(.cancelled) }
                if f.autoRetry, attempt < GrammarDirect.maxAttempts {
                    Log.info("grammar", "attempt \(attempt) failed (\(f.kind.rawValue): \(f.detail)): trying once more")
                    attempt += 1
                    continue
                }
                return .failure(f)
            }
        }
    }

    /// One `claude -p` run.
    private static func attemptClaude(_ claude: String, text: String, engine: GrammarEngine, thread: ThreadContext?, env: [String: String]) async -> Result<String, GrammarFailure> {
        let system = GrammarDirect.systemPrompt(base: promptMarkdown())
        let message = GrammarDirect.userMessage(text: text, thread: thread)
        let timeout = GrammarDirect.timeout(forChars: text.count + (thread?.text.count ?? 0), environment: env)
        let out = await ClaudeProcess.run(path: claude, args: GrammarDirect.arguments(model: engine, systemPrompt: system),
                                          env: GrammarDirect.environment(from: env), stdin: Data(message.utf8), timeout: timeout)
        if out.cancelled { return .failure(.cancelled) }
        if out.spawnFailed { return .failure(.missingClaude) }
        return GrammarDirect.interpret(stdout: out.stdout, stderr: out.stderr, exitCode: out.status, signaled: out.signaled, timedOut: out.timedOut, timeout: timeout)
    }

    /// The test stub: no process, same answers and failures.
    private static func stubAttempt(_ mode: String, text: String, thread: ThreadContext?, attempt: Int, env: [String: String], engine: GrammarEngine) async -> Result<String, GrammarFailure> {
        let dir = URL(fileURLWithPath: env["LENS_GRAMMAR_STUB_DIR"] ?? "/tmp/lens-grammar-stub")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? GrammarDirect.userMessage(text: text, thread: thread).write(to: dir.appendingPathComponent("last-message.txt"), atomically: true, encoding: .utf8)
        try? GrammarDirect.systemPrompt(base: promptMarkdown()).write(to: dir.appendingPathComponent("last-system.txt"), atomically: true, encoding: .utf8)
        try? GrammarDirect.arguments(model: engine, systemPrompt: "…").joined(separator: "\n").write(to: dir.appendingPathComponent("last-args.txt"), atomically: true, encoding: .utf8)
        try? "\(attempt)".write(to: dir.appendingPathComponent("last-attempt.txt"), atomically: true, encoding: .utf8)
        let extra = Double(env["LENS_GRAMMAR_STUB_DELAY"] ?? "") ?? 0
        do { try await Task.sleep(for: .milliseconds(300 + Int(extra * 1000))) } catch { return .failure(.cancelled) }
        let fixed = text.replacingOccurrences(of: "teh", with: "the").replacingOccurrences(of: "recieve", with: "receive")
        switch mode {
        case "stub-fail", "stub-offline": return .failure(GrammarDirect.classify("could not reach the API (offline?)"))
        case "stub-signedout": return .failure(GrammarDirect.classify("Not logged in · Please run /login"))
        case "stub-fail-once": if attempt == 1 { return .failure(GrammarDirect.classify("connection error: socket hang up")) }
        case "stub-hang":
            let t = GrammarDirect.timeout(forChars: text.count, environment: env)
            do { try await Task.sleep(for: .seconds(t)) } catch { return .failure(.cancelled) }
            return .failure(.timeout(seconds: t))
        default: break
        }
        if mode == "stub-preface" { return .success("Here's the polished text:\n" + text) }
        if mode == "stub-md" { return .success("## Status\n\n" + fixed + "\n\n- Done: the draft\n- Next: the review\n- Later: the release") }
        if mode == "stub-leak", let thread { return .success(fixed + "\n\n---\n\n" + thread.text) }   // echoes the thread under the reply: stripped
        if mode == "stub-copy", let thread { return .success(fixed + "\n\n" + thread.text) }          // copies it into the reply: refused
        if thread != nil { return .success("Hi,\n\n" + fixed + "\n\nThanks") }                         // notes → a longer reply
        return .success(fixed)
    }

    /// What Test Claude sends: one tiny fixed sample; never enters the history.
    static let testSample = "teh cat sat on the mat"

    /// Test Claude: a tiny fixed sample through the same path. Returns the outcome (also saved as the last result, marked as a test).
    static func test(engine: GrammarEngine) async -> GrammarLastResult {
        let t0 = Date()
        let r = await polish(testSample, engine: engine)
        let secs = Date().timeIntervalSince(t0)
        var last: GrammarLastResult
        switch r {
        case .success(let reply):
            switch GrammarFast.check(original: testSample, result: reply.text) {
            case .ok: last = GrammarLastResult(model: engine.title, seconds: secs, ok: true, test: true, attempts: reply.attempts)
            case .refused(let why): last = GrammarLastResult(model: engine.title, seconds: secs, ok: false, reason: "the answer was refused: \(why)", test: true, attempts: reply.attempts)
            }
        case .failure(let f):
            last = GrammarLastResult(model: engine.title, seconds: secs, ok: false, reason: f.message, test: true)
        }
        last.save()
        Log.info("grammar", "Test Claude (\(engine.title)): \(last.line())")
        return last
    }

    /// The last polish or test: the one line Grammar ⚙, ⌘K and `Lens doctor` show.
    static func lastLine() -> String { GrammarLastResult.load()?.line() ?? GrammarLastResult.none }

    /// Every claude Lens started is killed when Lens quits (no child process left behind).
    static func killAllChildren() { ChildRegistry.shared.killAll() }
}

// MARK: running claude

/// Every live claude child (each in its own process group), so a quit or a cancel can leave none behind.
final class ChildRegistry: @unchecked Sendable {
    static let shared = ChildRegistry()
    private let lock = NSLock()
    private var groups = Set<pid_t>()
    private var closed = false   // Lens is quitting: a retry or a test that starts a claude now has it killed at once
    var count: Int { lock.lock(); defer { lock.unlock() }; return groups.count }
    func add(_ p: pid_t) { lock.lock(); groups.insert(p); let late = closed; lock.unlock(); if late { kill(-p, SIGKILL) } }
    func remove(_ p: pid_t) { lock.lock(); groups.remove(p); lock.unlock() }
    func killAll() {
        lock.lock(); closed = true; let all = groups; lock.unlock()
        for p in all { kill(-p, SIGKILL) }
    }
}

struct ProcessOutcome {
    var stdout = "", stderr = ""
    var status: Int32 = -1
    var signaled = false, timedOut = false, cancelled = false, spawnFailed = false
}

/// Runs an executable with stdin data, collects stdout / stderr, ends it after `timeout` or when the task is cancelled: the whole process
/// group is killed (claude may have children) and reaped. Usage: `await ClaudeProcess.run(path:args:env:stdin:timeout:)`.
enum ClaudeProcess {
    private final class Job: @unchecked Sendable {
        let lock = NSLock()
        var pid: pid_t = 0
        var cancelled = false
        var timedOut = false
        func cancel() {
            lock.lock(); cancelled = true; let p = pid; lock.unlock()
            if p > 0 { kill(-p, SIGKILL) }
        }
        func timeout() {
            lock.lock(); timedOut = true; let p = pid; lock.unlock()
            if p > 0 { kill(-p, SIGKILL) }
        }
    }

    static func run(path: String, args: [String], env: [String: String], stdin: Data, timeout: TimeInterval) async -> ProcessOutcome {
        let job = Job()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<ProcessOutcome, Never>) in
                DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: execute(job, path: path, args: args, env: env, stdin: stdin, timeout: timeout)) }
            }
        } onCancel: { job.cancel() }
    }

    private static func execute(_ job: Job, path: String, args: [String], env: [String: String], stdin: Data, timeout: TimeInterval) -> ProcessOutcome {
        var out = ProcessOutcome()
        var inP: [Int32] = [0, 0], outP: [Int32] = [0, 0], errP: [Int32] = [0, 0]
        guard pipe(&inP) == 0, pipe(&outP) == 0, pipe(&errP) == 0 else { out.spawnFailed = true; return out }
        // close-on-exec everywhere: a claude started at the same moment never inherits this one's pipe ends (its EOF would wait for it)
        for fd in inP + outP + errP { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        _ = fcntl(inP[1], F_SETNOSIGPIPE, 1)

        var fa: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fa)
        posix_spawn_file_actions_adddup2(&fa, inP[0], 0)
        posix_spawn_file_actions_adddup2(&fa, outP[1], 1)
        posix_spawn_file_actions_adddup2(&fa, errP[1], 2)
        posix_spawn_file_actions_addchdir_np(&fa, NSTemporaryDirectory())
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attr, 0)
        defer { posix_spawn_file_actions_destroy(&fa); posix_spawnattr_destroy(&attr) }

        let argv: [UnsafeMutablePointer<CChar>?] = ([path] + args).map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }

        var pid: pid_t = 0
        let rc = posix_spawn(&pid, path, &fa, &attr, argv, envp)
        close(inP[0]); close(outP[1]); close(errP[1])
        guard rc == 0 else {
            close(inP[1]); close(outP[0]); close(errP[0])
            out.spawnFailed = true
            return out
        }
        ChildRegistry.shared.add(pid)
        job.lock.lock(); job.pid = pid; let already = job.cancelled; job.lock.unlock()
        if already { kill(-pid, SIGKILL) }

        let group = DispatchGroup()
        final class Sink: @unchecked Sendable {   // filled as it arrives, so what was read is there even if the pipe never closes
            private let lock = NSLock(); private var acc = Data()
            func add(_ b: UnsafeRawBufferPointer) { lock.lock(); acc.append(contentsOf: b); lock.unlock() }
            var data: Data { lock.lock(); defer { lock.unlock() }; return acc }
        }
        let outSink = Sink(), errSink = Sink()
        func drain(_ fd: Int32, _ sink: Sink) {
            group.enter()
            DispatchQueue.global().async {
                var buf = [UInt8](repeating: 0, count: 65536)
                while true {
                    let n = read(fd, &buf, buf.count)
                    if n > 0 { buf.withUnsafeBytes { sink.add(UnsafeRawBufferPointer(rebasing: $0[0..<n])) } } else if n < 0 && errno == EINTR { continue } else { break }
                }
                close(fd)
                group.leave()
            }
        }
        drain(outP[0], outSink)
        drain(errP[0], errSink)
        let inW = inP[1]
        group.enter()
        DispatchQueue.global().async {
            stdin.withUnsafeBytes { raw in
                var off = 0
                while off < raw.count {
                    let n = write(inW, raw.baseAddress! + off, raw.count - off)
                    if n > 0 { off += n } else if n < 0 && errno == EINTR { continue } else { break }
                }
            }
            close(inW)
            group.leave()
        }

        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler { job.timeout() }
        timer.resume()

        var st: Int32 = 0
        while waitpid(pid, &st, 0) < 0 && errno == EINTR {}
        timer.cancel()
        kill(-pid, SIGKILL)   // anything claude left running in its group goes with it (also lets the pipes reach EOF)
        ChildRegistry.shared.remove(pid)
        _ = group.wait(timeout: .now() + 2)   // claude is gone; a helper that left the group and holds the pipe open can't keep the polish waiting

        out.stdout = String(decoding: outSink.data, as: UTF8.self)
        out.stderr = String(decoding: errSink.data, as: UTF8.self)
        let sig = st & 0x7f
        out.signaled = sig != 0 && sig != 0x7f
        out.status = out.signaled ? -sig : (st >> 8) & 0xff
        job.lock.lock(); out.timedOut = job.timedOut; out.cancelled = job.cancelled; job.lock.unlock()
        return out
    }
}

/// Grammar fast's prompt for the Claude engines: `grammar-prompt.md` in ~/external/lens (yours, made by "Edit Grammar Prompt…"),
/// else the bundled `grammar-prompt/prompt.md`. Delete the file to get the default back. The fixed output contract
/// (`GrammarDirect.contract`) is appended to either, so an older prompt that talks about files still works.
/// Usage: `GrammarPrompt.ensureUserFile(); TextFiles.open(GrammarPrompt.userURL)`
enum GrammarPrompt {
    static var userURL: URL { Config.url.deletingLastPathComponent().appendingPathComponent("grammar-prompt.md") }
    static var userFileExists: Bool { FileManager.default.fileExists(atPath: userURL.path) }
    static let header = "<!-- Lens: the prompt Grammar fast gives Sonnet and Haiku. Edit it freely; it applies on the next polish. Delete this file to restore the built-in default. -->\n"

    static var bundledText: String {
        if let b = Bundle.main.resourceURL?.appendingPathComponent("grammar-prompt/prompt.md"), let t = try? String(contentsOf: b, encoding: .utf8) { return t }
        return "Polish the text. Fix spelling, grammar and punctuation; keep the writer's voice. Reply with only the polished text."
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
