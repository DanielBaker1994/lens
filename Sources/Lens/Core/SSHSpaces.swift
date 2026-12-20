import AppKit
import Darwin
import LensCore

/// "SSH to server…": a fresh Rex session labelled HOST, PANES blocks stacked top to bottom, each running
/// `Lens ssh HOST` (+ `--handoff ID` for `[pam]` servers), then the `[run]` / Then run commands typed once each
/// pane shows its prompt (`typeRun`). The CLI twin is `Lens ssh-space HOST [PANES] [--run "CMD | CMD"]`.
/// Usage: `await SSHSpaces.open(host: "utm", panes: 3, handoff: nil, env: config.environment)`
@MainActor
enum SSHSpaces {
    /// `~/Library/Caches/lens/handoff/` (0700): the password handoff sockets of the app and of CLI runs.
    static let handoffFolder = Executor.cache.appendingPathComponent("handoff")
    /// `~/external/lens/rc/` (next to ssh.ini): the rc files `[rc]` names.
    static var rcFolder: URL { History.serversINI.deletingLastPathComponent().appendingPathComponent("rc") }

    /// The app's handoff socket, started on first use and kept for the session.
    private static var appServer: HandoffServer?
    static func appHandoff() throws -> HandoffServer {
        if let s = appServer { return s }
        let s = try HandoffServer(store: HandoffStore(), folder: handoffFolder)
        s.start()
        appServer = s
        return s
    }

    static var rules: SSHRules { History.servers().rules }

    /// The rc file's text for `host` (`[rc]`, first match), or nil: plain ssh. A named file that is missing is logged.
    static func rcText(for host: String, rules: SSHRules) -> (name: String, text: String)? {
        guard let name = rules.rcFile(for: host) else { return nil }
        let url = name.hasPrefix("/") || name.hasPrefix("~")
            ? URL(fileURLWithPath: (name as NSString).expandingTildeInPath) : rcFolder.appendingPathComponent(name)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            Log.error("ssh", "rc file \(url.path) for \(host) is missing: plain ssh")
            return nil
        }
        return (name, text)
    }

    struct Opened { var session: String; var blocks: [String]; var replaced: Int }

    /// Closes every session labelled `host`, makes a new one with `panes` stacked blocks, starts `Lens ssh` in each.
    static func open(host: String, panes: Int, handoff: String?, env: [String: String]) async -> Result<Opened, SpaceError> {
        guard let rex = Executor.findRex() else { return .failure(.message("Needs Rex: install Rex.app, then try again.")) }
        let r = Template.quote(rex)
        let quiet: @Sendable (String) -> Void = { _ in }
        func call(_ args: String) async -> Runner.Result {
            let res = await Runner.run("\(r) \(args)", env: env, timeout: 15, onOutput: quiet)
            if res.status != 0 { Log.error("ssh", "rex \(args.prefix(80)) → exit \(res.status): \(AppContext.short(res.stderr, 200))") }
            return res
        }
        // always a new session: the old one of that name goes first
        let list = await call("ls --json")
        guard list.status == 0 else { return .failure(.message("Rex is not answering (rex ls: exit \(list.status)). Open Rex.app first.")) }
        let old = Rex.sessionIDs(labelled: host, in: list.stdout)
        if !old.isEmpty { _ = await call("kill " + old.map(Template.quote).joined(separator: " ")) }
        // the blocks read the same ssh.ini (and rc folder) as the Lens that made them ($LENS_SSH_INI: tests); an ssh agent carries over
        let blockEnv = (ProcessInfo.processInfo.environment["LENS_SSH_INI"].map { ["LENS_SSH_INI=\($0)"] } ?? [])
            + (env["SSH_AUTH_SOCK"] != nil ? ["SSH_AUTH_SOCK"] : [])
        let envArgs = blockEnv.map { "--env \(Template.quote($0))" }.joined(separator: " ")
        let created = await call("new \(Template.quote(host)) --window \(Template.quote(host)) \(envArgs) --json")
        guard created.status == 0, let ids = Rex.created(created.stdout) else {
            return .failure(.message("Rex could not make the session “\(host)”: \(AppContext.short(created.stderr, 200))"))
        }
        let session = Template.quote(ids.session)
        var blocks = [ids.block]
        for percent in Rex.splitPercents(panes) {
            let res = await call("split -s \(session) -b \(Template.quote(blocks.last!)) --split=below --ratio \(percent) \(envArgs) --focus=false --json")
            guard res.status == 0, let b = Rex.newBlock(res.stdout) else {
                return .failure(.message("Rex could not split the session “\(host)”: \(AppContext.short(res.stderr, 200))"))
            }
            blocks.append(b)
        }
        let lens = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let line = SSHSpace.paneCommand(lens: lens, host: host, handoff: handoff)
        // a little apart: servers (and port forwards) that drop simultaneous logins see one at a time
        for (i, b) in blocks.enumerated() {
            if i > 0 { try? await Task.sleep(for: .milliseconds(400)) }
            if await call("send -s \(session) -b \(Template.quote(b)) \(Template.quote(line))").status == 0 {
                _ = await call("send-key -s \(session) -b \(Template.quote(b)) enter")
            }
        }
        await showInApp(rex: rex, session: ids.session, env: env)
        Log.info("ssh", "session “\(host)” (\(ids.session)): \(blocks.count) blocks stacked\(old.isEmpty ? "" : ", replaced \(old.count) old")\(handoff != nil ? ", password: (given)" : "")")
        return .success(Opened(session: ids.session, blocks: blocks, replaced: old.count))
    }

    /// The open Rex sessions, label → session id (`rex --autostart=false ls --json`: never starts a server). Empty when
    /// Rex is not installed or not running.
    static func openSessions(env: [String: String]) async -> [String: String] {
        guard let rex = Executor.findRex() else { return [:] }
        let r = await Runner.run("\(Template.quote(rex)) --autostart=false ls --json", env: env, timeout: 3, onOutput: { _ in })
        guard r.status == 0 else { return [:] }
        var out: [String: String] = [:]
        for s in Rex.sessions(r.stdout) where !s.label.isEmpty && out[s.label] == nil { out[s.label] = s.id }
        return out
    }

    /// The focused block of each open session (`rex session inspect`), in `rex ls` order: Pane Shot's session picker.
    static func focusedBlocks(env: [String: String]) async -> [Rex.Candidate] {
        guard let rex = Executor.findRex() else { return [] }
        let r = Template.quote(rex)
        let list = await Runner.run("\(r) --autostart=false ls --json", env: env, timeout: 3, onOutput: { _ in })
        guard list.status == 0 else { return [] }
        let sessions = Rex.sessions(list.stdout)
        var found: [Int: Rex.Candidate] = [:]
        await withTaskGroup(of: (Int, Rex.Candidate?).self) { group in
            for (i, s) in sessions.enumerated() {
                group.addTask {
                    let o = await Runner.run("\(r) session inspect \(Template.quote(s.id)) --json", env: env, timeout: 3, onOutput: { _ in })
                    guard o.status == 0, let f = Rex.focusedBlock(o.stdout) else { return (i, nil) }
                    return (i, Rex.Candidate(session: f.session, label: s.label.isEmpty ? f.label : s.label, block: f.block))
                }
            }
            for await (i, c) in group { if let c { found[i] = c } }
        }
        return found.keys.sorted().compactMap { found[$0] }
    }

    /// ⏎ on an open session: Rex.app shows it and comes to the front. Nothing is closed or restarted.
    static func switchTo(session: String, host: String, pid: pid_t, windowTitle: String?, env: [String: String]) async {
        guard let rex = Executor.findRex() else { return }
        await showInApp(rex: rex, session: session, env: env)
        let rexApp = NSRunningApplication.runningApplications(withBundleIdentifier: Rex.bundleID).first
        await bringToFront(pid: rexApp?.processIdentifier ?? pid, windowTitle: rexApp == nil || rexApp?.processIdentifier == pid ? windowTitle : host, env: env)
        Log.info("ssh", "switched to the open session “\(host)” (\(session))")
    }

    /// `rex new` makes the session on the server only: ask the Rex app (when one is connected) to show it.
    private static func showInApp(rex: String, session: String, env: [String: String]) async {
        let r = Template.quote(rex)
        let clients = await Runner.run("\(r) client ls --json", env: env, timeout: 5, onOutput: { _ in })
        guard clients.status == 0, let app = Rex.appClient(clients.stdout) else { return }
        let res = await Runner.run("\(r) -C \(Template.quote(app)) do session.select session_id=\(Template.quote(session))", env: env, timeout: 5, onOutput: { _ in })
        if res.status != 0 { Log.info("ssh", "rex session.select: \(AppContext.short(res.stderr, 200)) (the session is on the server; open it in Rex.app)") }
    }

    enum SpaceError: Error { case message(String) }

    // MARK: [run] / "Then run": type into each pane once its prompt shows

    /// What happened in one block: typed, or why nothing was (no prompt in time, ssh ended, rex failed).
    struct RunOutcome: Sendable {
        var index: Int
        var pane: String
        var command: String
        var typed: Bool
        var reason: String?
    }

    /// For each block with a command, in parallel and off the main thread: wait until ssh is the block's foreground,
    /// then for `prompt` on the cursor line (polling `rex capture --trim`, past a [pam] password or a one-time code),
    /// check ssh is still in front (never the local shell's `%`), then `rex send` + `rex send-key enter` (visible, in
    /// the shell's history). Nothing in `timeout` → nothing typed.
    nonisolated static func typeRun(host: String, session: String, panes: [String], commands: [String?], prompt: String,
                                    rex: String, env: [String: String], timeout: TimeInterval = SSHRun.timeout) async -> [RunOutcome] {
        let jobs = panes.indices.compactMap { i -> (Int, String, String)? in
            guard i < commands.count, let c = commands[i] else { return nil }
            return (i, panes[i], c)
        }
        guard !jobs.isEmpty else { return [] }
        Log.info("ssh", "\(host): typing after login in \(jobs.count) block(s), prompt \(prompt), up to \(Int(timeout)) s")
        return await withTaskGroup(of: RunOutcome.self) { group in
            for (i, pane, command) in jobs {
                group.addTask {
                    await typeOne(host: host, session: session, index: i, pane: pane, command: command, prompt: prompt, rex: rex, env: env, timeout: timeout)
                }
            }
            var out: [RunOutcome] = []
            for await o in group { out.append(o) }
            return out.sorted { $0.index < $1.index }
        }
    }

    private nonisolated static func typeOne(host: String, session: String, index: Int, pane: String, command: String, prompt: String,
                                            rex: String, env: [String: String], timeout: TimeInterval) async -> RunOutcome {
        let quiet: @Sendable (String) -> Void = { _ in }
        let r = Template.quote(rex), s = Template.quote(session), b = Template.quote(pane)
        let deadline = Date().addingTimeInterval(timeout)
        func outcome(_ typed: Bool, _ reason: String?) -> RunOutcome {
            Log.info("ssh", "\(host) block \(index + 1) (\(pane)): " + (typed ? "typed its command" : "nothing typed: \(reason ?? "")"))
            return RunOutcome(index: index, pane: pane, command: command, typed: typed, reason: reason)
        }
        func sshInFront() async -> Bool {
            let p = await RexCLI.processInfo(rex: rex, session: session, block: pane, env: env, timeout: 5)
            return Rex.foregroundIsSSH(processJSON: p.json, args: p.args)
        }
        // 1. the login has started (before that, the screen shows the local shell's prompt)
        var started = false
        while Date() < deadline {
            if await sshInFront() { started = true; break }
            try? await Task.sleep(for: .milliseconds(300))
        }
        guard started else { return outcome(false, "ssh never started in \(Int(timeout)) s") }
        // 2. the server's prompt on the cursor line
        var shown = false
        while Date() < deadline {
            let c = await RexCLI.capture(rex: rex, session: session, block: pane, env: env, timeout: 5)
            if c.status != 0 { return outcome(false, "rex capture: exit \(c.status)") }
            if Rex.promptShows(capture: c.stdout, regex: prompt) { shown = true; break }
            try? await Task.sleep(for: .milliseconds(300))
        }
        guard shown else { return outcome(false, "no prompt in \(Int(timeout)) s") }
        // 3. still the server, not the local shell back after ssh ended (its `%` matches the default too)
        guard await sshInFront() else { return outcome(false, "ssh ended before a prompt showed") }
        // 4. typed like a person: visible, in the shell's history
        let t = await Runner.run("\(r) send -s \(s) -b \(b) \(Template.quote(command))", env: env, timeout: 10, onOutput: quiet)
        guard t.status == 0 else { return outcome(false, "rex send: exit \(t.status)") }
        let k = await Runner.run("\(r) send-key -s \(s) -b \(b) enter", env: env, timeout: 10, onOutput: quiet)
        guard k.status == 0 else { return outcome(false, "rex send-key: exit \(k.status)") }
        return outcome(true, nil)
    }

    /// The toast / CLI line for panes where nothing was typed; nil when every pane typed.
    nonisolated static func runFailure(host: String, _ outcomes: [RunOutcome], panes: Int) -> (title: String, detail: String)? {
        let failed = outcomes.filter { !$0.typed }
        guard !failed.isEmpty else { return nil }
        let which = failed.count == panes ? (panes == 1 ? "the pane" : "all \(panes) panes")
            : "pane" + (failed.count == 1 ? " " : "s ") + failed.map { "\($0.index + 1)" }.joined(separator: ", ")
        return ("Didn't see a prompt on \(host): nothing typed", "\(which): \(failed[0].reason ?? "")")
    }

    /// The terminal window back in front: AeroSpace's `focus --window-id` when it runs (its window of that app with
    /// the title Lens saw, else the app's first), otherwise macOS activation of the app.
    static func bringToFront(pid: pid_t, windowTitle: String?, env: [String: String]) async {
        let aero = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "bobko.aerospace" }
        if aero, let bin = Executor.findExecutable("aerospace") {
            let r = await Runner.run("\(Template.quote(bin)) list-windows --pid \(pid) --format '%{window-id}|%{window-title}'", env: env, timeout: 5, onOutput: { _ in })
            let rows = r.stdout.split(separator: "\n").compactMap { line -> (String, String)? in
                let parts = line.split(separator: "|", maxSplits: 1).map(String.init)
                return parts.count == 2 ? (parts[0], parts[1]) : (parts.first.map { ($0, "") })
            }
            if let id = (rows.first { $0.1 == windowTitle } ?? rows.first)?.0, Int(id) != nil {
                let f = await Runner.run("\(Template.quote(bin)) focus --window-id \(id)", env: env, timeout: 5, onOutput: { _ in })
                if f.status == 0 { Log.info("ssh", "AeroSpace focused window \(id)"); return }
            }
        }
        NSRunningApplication(processIdentifier: pid)?.activate()
    }

    // MARK: CLI

    /// `Lens ssh-space HOST [PANES] [--run "CMD | CMD"] [--password]`: the palette row from a terminal; a `[pam]` server's password
    /// (or any server's with `--password`, the form's `Log in with a password` box)
    /// is read from stdin (no echo), served to the panes from this process until they took it or it expired (60 s).
    /// `--run` = the form's Then run box (empty: nothing typed); without it the server's `[run]` line.
    static func cliSpace(_ rawArgs: [String]) async -> Int32 {
        var args = rawArgs
        var runArg: String?
        if let i = args.firstIndex(of: "--run") {
            guard i + 1 < args.count else { print("--run needs the commands: --run \"cd /srv | tail -f log\" (\"\" types nothing)"); return 2 }
            runArg = args[i + 1]
            args.removeSubrange(i...(i + 1))
        }
        var askPassword = false
        if let i = args.firstIndex(of: "--password") { askPassword = true; args.remove(at: i) }
        guard let host = args.first, SSHSpace.isValidHost(host) else {
            print("Lens ssh-space HOST [PANES] [--run \"CMD | CMD\"] [--password]: HOST is an ssh name (no spaces, not starting with -)"); return 2
        }
        guard let panes = SSHSpace.panes(args.count > 1 ? args[1] : "") else { print("PANES is 1–\(SSHSpace.maxPanes) (empty = 2)"); return 2 }
        guard Executor.findRex() != nil else { print("Needs Rex (rex not found: install Rex.app)"); return 1 }
        let r = rules
        var server: HandoffServer?
        var handoff: String?
        if r.isPAM(host) || askPassword {
            guard var secret = readSecret(prompt: "Password for \(host): ") else { print("no password given"); return 1 }
            defer { HandoffStore.zero(&secret) }
            do {
                let s = try HandoffServer(store: HandoffStore(), folder: handoffFolder)
                s.start()
                server = s
                handoff = s.store.issue(secret, uses: panes)
            } catch {
                print("password handoff: \(error)"); return 1
            }
        }
        let env = Config.load().environment
        let result = await open(host: host, panes: panes, handoff: handoff, env: env)
        History.shared.recordSSH(host: host)
        var typing: Task<[RunOutcome], Never>?
        switch result {
        case .failure(.message(let m)):
            print(m); server?.stop(); return 1
        case .success(let o):
            print("\(host): \(o.blocks.count) pane\(o.blocks.count == 1 ? "" : "s") stacked in Rex session “\(host)” (\(o.session))\(o.replaced > 0 ? ", the old one closed" : "")\(handoff != nil ? ", password: (given)" : "")")
            let line = runArg ?? r.runLine(for: host) ?? ""
            let commands = SSHRun.commands(line, panes: o.blocks.count)
            if let rex = Executor.findRex(), commands.contains(where: { $0 != nil }) {
                print("then run: \(line) (once the prompt shows, up to \(Int(SSHRun.timeout)) s)")
                let prompt = r.promptRegex, session = o.session, ids = o.blocks
                typing = Task.detached { await typeRun(host: host, session: session, panes: ids, commands: commands, prompt: prompt, rex: rex, env: env) }
            }
        }
        if let s = server, let id = handoff {
            let until = Date().addingTimeInterval(HandoffStore.ttl + 1)
            while s.store.remaining(id) > 0, Date() < until { try? await Task.sleep(for: .milliseconds(200)) }
            let left = s.store.remaining(id)
            s.stop()
            if left > 0 { print("\(left) pane\(left == 1 ? "" : "s") did not take the password in \(Int(HandoffStore.ttl)) s") }
        }
        if let typing {
            let outcomes = await typing.value
            if let f = runFailure(host: host, outcomes, panes: outcomes.count) { print("\(f.title) (\(f.detail))"); return 3 }
            print("typed in \(outcomes.count) pane\(outcomes.count == 1 ? "" : "s")")
        }
        return 0
    }

    /// A password from stdin: no echo on a terminal, else one line from the pipe. nil when empty.
    static func readSecret(prompt: String) -> [UInt8]? {
        let tty = isatty(STDIN_FILENO) == 1
        var old = termios()
        if tty {
            FileHandle.standardError.write(Data(prompt.utf8))
            tcgetattr(STDIN_FILENO, &old)
            var quiet = old
            quiet.c_lflag &= ~tcflag_t(ECHO)
            tcsetattr(STDIN_FILENO, TCSAFLUSH, &quiet)
        }
        defer { if tty { tcsetattr(STDIN_FILENO, TCSAFLUSH, &old); FileHandle.standardError.write(Data("\n".utf8)) } }
        var out = [UInt8]()
        var b: UInt8 = 0
        while read(STDIN_FILENO, &b, 1) == 1, b != 10 { out.append(b) }
        if out.last == 13 { out.removeLast() }
        return out.isEmpty ? nil : out
    }

    /// `Lens ssh HOST [--handoff ID]`, what each pane runs: plain ssh (with the server's rc file), or for a `[pam]`
    /// server sshpass with the password fetched from the handoff socket into this process's SSHPASS only.
    static func cliSSH(_ rawArgs: [String]) -> Int32 {
        var args = rawArgs
        var handoff: String?
        if let i = args.firstIndex(of: "--handoff"), i + 1 < args.count { handoff = args[i + 1]; args.removeSubrange(i...(i + 1)) }
        guard let host = args.first, SSHSpace.isValidHost(host) else { print("Lens ssh HOST [--handoff ID]"); return 2 }
        let r = rules
        let rc = rcText(for: host, rules: r)
        let ssh = Executor.findExecutable("ssh") ?? "/usr/bin/ssh"
        if rc != nil { Log.info("ssh", "\(host): rc file \(rc!.name)") }
        // [ssh]: extra options; a line with a word that is no option is refused whole (never a second host or a command)
        var flags: [String] = []
        if let f = r.sshFlags(for: host) {
            if f.problems.isEmpty {
                flags = f.words
                Log.info("ssh", "\(host): [ssh] \(f.patterns) → \(f.words.joined(separator: " "))")
            } else {
                let why = f.problems.joined(separator: "; ")
                print("ssh.ini [ssh] \(f.patterns): \(why). Connecting without that line (Lens doctor lists it).")
                Log.error("ssh", "\(host): [ssh] \(f.patterns) refused: \(why)")
            }
        }
        guard let handoff else { return execvp(ssh, ["ssh"] + SSHSpace.sshArguments(host: host, rc: rc?.text, pam: false, flags: flags)) }
        guard var secret = HandoffServer.fetch(handoff, folder: handoffFolder) else {
            print("The password for \(host) was already used or is older than \(Int(HandoffStore.ttl)) s: run SSH to server again.")
            return 1
        }
        let interactive = ["ssh"] + SSHSpace.sshArguments(host: host, rc: rc?.text, pam: true, flags: flags)
        guard let sshpass = Executor.findExecutable("sshpass") else {
            HandoffStore.zero(&secret)
            print("sshpass is not installed: type the password for \(host) yourself.")
            return execvp(ssh, interactive)
        }
        let code = runSSHPass(sshpass, args: SSHSpace.sshpassArguments(ssh: ssh, host: host, rc: rc?.text, prompt: r.prompt, flags: flags), secret: &secret)
        switch code {
        case .exit(5):
            print("Wrong password for \(host): run SSH to server again")
            return 5
        case .exit(6):
            print("\(host)'s host key is new: confirm it and type the password in plain ssh.")
            return execvp(ssh, interactive)
        case .extraPrompt:
            print("\(host) asks for more than the password (a one-time code?): continuing in plain ssh, type the password again.")
            return execvp(ssh, interactive)
        case .exit(let c):
            return c
        }
    }

    /// `Lens pam-run --handoff ID -- ssh …` (Lens's transfers to a [pam] server): the password from the handoff
    /// socket into SSHPASS of this process, then `exec sshpass -e -P prompt ssh …`; exit 5 = wrong password.
    static func cliPamRun(_ rawArgs: [String]) -> Int32 {
        guard let i = rawArgs.firstIndex(of: "--handoff"), i + 1 < rawArgs.count, let dash = rawArgs.firstIndex(of: "--"), dash + 1 < rawArgs.count
        else { print("Lens pam-run --handoff ID -- ssh ARGS…"); return 2 }
        guard var secret = HandoffServer.fetch(rawArgs[i + 1], folder: handoffFolder) else {
            FileHandle.standardError.write(Data("the password was already used or expired\n".utf8)); return 1
        }
        guard let sshpass = Executor.findExecutable("sshpass") else {
            HandoffStore.zero(&secret)
            FileHandle.standardError.write(Data("sshpass is not installed (needed for [pam] servers)\n".utf8)); return 1
        }
        for k in AskPass.variables { unsetenv(k) }   // ssh's password prompt must reach sshpass's pty, not a panel
        setenv("SSHPASS", String(decoding: secret, as: UTF8.self), 1)
        HandoffStore.zero(&secret)
        var cmd = Array(rawArgs[(dash + 1)...])
        if cmd.first == "ssh" { cmd[0] = Executor.findExecutable("ssh") ?? "/usr/bin/ssh" }
        return execvp(sshpass, ["sshpass", "-e", "-P", rules.prompt] + cmd)
    }

    enum SSHPassEnd { case exit(Int32), extraPrompt }

    /// Runs sshpass with SSHPASS set for it alone (zeroed here once it started), reading its `-v` stderr through
    /// SSHPassMonitor: its own lines are dropped, ssh's pass through; an extra prompt after the password stops it.
    private static func runSSHPass(_ sshpass: String, args: [String], secret: inout [UInt8]) -> SSHPassEnd {
        let pass = String(decoding: secret, as: UTF8.self)
        let err = Pipe()
        var env = ProcessInfo.processInfo.environment
        env["SSHPASS"] = pass
        var envp: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        var argv: [UnsafeMutablePointer<CChar>?] = (["sshpass"] + args).map { strdup($0) } + [nil]
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_adddup2(&actions, err.fileHandleForWriting.fileDescriptor, STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, err.fileHandleForReading.fileDescriptor)
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, sshpass, &actions, nil, argv, envp)
        posix_spawn_file_actions_destroy(&actions)
        // the password leaves this process's memory as far as Lens controls it
        for p in envp {
            if let p { memset_s(p, strlen(p), 0, strlen(p)); free(p) }
        }
        envp.removeAll()
        for p in argv { free(p) }
        argv.removeAll()
        HandoffStore.zero(&secret)
        guard rc == 0 else { print("could not start sshpass: \(String(cString: strerror(rc)))"); return .exit(1) }
        try? err.fileHandleForWriting.close()
        signal(SIGINT, SIG_IGN)
        signal(SIGQUIT, SIG_IGN)
        let monitor = MonitorBox(SSHPassMonitor(isSecret: { $0 == pass }))
        let reader = err.fileHandleForReading
        while true {
            let data = reader.availableData
            if data.isEmpty { break }
            for ev in monitor.feed(String(decoding: data, as: UTF8.self)) {
                switch ev {
                case .output(let s): FileHandle.standardError.write(Data(s.utf8))
                case .sentPassword: break
                case .extraPrompt:
                    kill(pid, SIGTERM)
                    var st: Int32 = 0
                    waitpid(pid, &st, 0)
                    return .extraPrompt
                }
            }
        }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        signal(SIGINT, SIG_DFL)
        signal(SIGQUIT, SIG_DFL)
        let exited = (status & 0x7f) == 0
        return .exit(exited ? (status >> 8) & 0xff : 128 + (status & 0x7f))
    }

    private final class MonitorBox: @unchecked Sendable {
        var m: SSHPassMonitor
        init(_ m: SSHPassMonitor) { self.m = m }
        func feed(_ s: String) -> [SSHPassMonitor.Event] { m.feed(s) }
    }

    @discardableResult
    private static func execvp(_ path: String, _ argv: [String]) -> Int32 {
        var c: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
        Darwin.execv(path, &c)
        print("could not start \(path): \(String(cString: strerror(errno)))")
        return 127
    }
}
