import AppKit
import Darwin
import LensCore

/// "SSH to server…": a fresh herdr space labelled HOST, PANES panes stacked top to bottom, each running
/// `Lens ssh HOST` (+ `--handoff ID` for `[pam]` servers). The CLI twin is `Lens ssh-space HOST [PANES]`.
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

    /// herdr's environment for every call: HERDR_ENV=1 even when Lens itself is not inside herdr.
    static func herdrEnv(_ env: [String: String]) -> [String: String] { env.merging(["HERDR_ENV": "1"]) { _, new in new } }

    struct Opened { var workspace: String; var panes: [String]; var replaced: Int }

    /// Closes every space labelled `host`, makes a new one with `panes` stacked rows, starts `Lens ssh` in each.
    static func open(host: String, panes: Int, handoff: String?, env: [String: String]) async -> Result<Opened, SpaceError> {
        guard let herdr = Executor.findExecutable("herdr") else { return .failure(.message("Needs herdr: install it (herdr.dev), then try again.")) }
        let h = Template.quote(herdr)
        let e = herdrEnv(env)
        let quiet: @Sendable (String) -> Void = { _ in }
        func call(_ args: String) async -> Runner.Result {
            let r = await Runner.run("\(h) \(args)", env: e, timeout: 15, onOutput: quiet)
            if r.status != 0 { Log.error("ssh", "herdr \(args.prefix(80)) → exit \(r.status): \(AppContext.short(r.stderr, 200))") }
            return r
        }
        // always a new session: the old space of that name goes first
        let list = await call("workspace list")
        guard list.status == 0 else { return .failure(.message("herdr is not running (herdr workspace list: exit \(list.status)). Start herdr in your terminal first.")) }
        let old = SSHSpace.workspaceIDs(labelled: host, in: list.stdout)
        for id in old { _ = await call("workspace close \(Template.quote(id))") }
        // the panes read the same ssh.ini (and rc folder) as the Lens that made them ($LENS_SSH_INI: tests)
        let paneEnv = (["HERDR_ENV=1"] + (ProcessInfo.processInfo.environment["LENS_SSH_INI"].map { ["LENS_SSH_INI=\($0)"] } ?? []))
            .map { "--env \(Template.quote($0))" }.joined(separator: " ")
        let created = await call("workspace create --label \(Template.quote(host)) \(paneEnv) --focus")
        guard created.status == 0, let ids = SSHSpace.created(created.stdout) else {
            return .failure(.message("herdr could not make the space “\(host)”: \(AppContext.short(created.stderr, 200))"))
        }
        var paneIDs = [ids.pane]
        for ratio in SSHSpace.splitRatios(panes) {
            let r = await call("pane split \(Template.quote(paneIDs.last!)) --direction down --ratio \(String(format: "%.6f", ratio)) \(paneEnv) --no-focus")
            guard r.status == 0, let p = SSHSpace.splitPane(r.stdout) else {
                return .failure(.message("herdr could not split the space “\(host)”: \(AppContext.short(r.stderr, 200))"))
            }
            paneIDs.append(p)
        }
        let lens = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let line = SSHSpace.paneCommand(lens: lens, host: host, handoff: handoff)
        // a little apart: servers (and port forwards) that drop simultaneous logins see one at a time
        for (i, p) in paneIDs.enumerated() {
            if i > 0 { try? await Task.sleep(for: .milliseconds(400)) }
            _ = await call("pane run \(Template.quote(p)) \(Template.quote(line))")
        }
        Log.info("ssh", "space “\(host)” (\(ids.workspace)): \(paneIDs.count) panes stacked\(old.isEmpty ? "" : ", replaced \(old.count) old")\(handoff != nil ? ", password: (given)" : "")")
        return .success(Opened(workspace: ids.workspace, panes: paneIDs, replaced: old.count))
    }

    enum SpaceError: Error { case message(String) }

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

    /// `Lens ssh-space HOST [PANES]`: the palette row from a terminal; a `[pam]` server's password is read from stdin
    /// (no echo), served to the panes from this process until they took it or it expired (60 s).
    static func cliSpace(_ args: [String]) async -> Int32 {
        guard let host = args.first, SSHSpace.isValidHost(host) else {
            print("Lens ssh-space HOST [PANES]: HOST is an ssh name (no spaces, not starting with -)"); return 2
        }
        guard let panes = SSHSpace.panes(args.count > 1 ? args[1] : "") else { print("PANES is 1–\(SSHSpace.maxPanes) (empty = 2)"); return 2 }
        guard Executor.findExecutable("herdr") != nil else { print("Needs herdr (not found on PATH)"); return 1 }
        let r = rules
        var server: HandoffServer?
        var handoff: String?
        if r.isPAM(host) {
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
        let result = await open(host: host, panes: panes, handoff: handoff, env: Config.load().environment)
        History.shared.recordSSH(host: host)
        switch result {
        case .failure(.message(let m)):
            print(m); server?.stop(); return 1
        case .success(let o):
            print("\(host): \(o.panes.count) pane\(o.panes.count == 1 ? "" : "s") stacked in herdr space “\(host)” (\(o.workspace))\(o.replaced > 0 ? ", the old one closed" : "")\(handoff != nil ? ", password: (given)" : "")")
        }
        if let s = server, let id = handoff {
            let until = Date().addingTimeInterval(HandoffStore.ttl + 1)
            while s.store.remaining(id) > 0, Date() < until { try? await Task.sleep(for: .milliseconds(200)) }
            let left = s.store.remaining(id)
            s.stop()
            if left > 0 { print("\(left) pane\(left == 1 ? "" : "s") did not take the password in \(Int(HandoffStore.ttl)) s") }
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
        guard let handoff else { return execvp(ssh, ["ssh"] + SSHSpace.sshArguments(host: host, rc: rc?.text, pam: false)) }
        guard var secret = HandoffServer.fetch(handoff, folder: handoffFolder) else {
            print("The password for \(host) was already used or is older than \(Int(HandoffStore.ttl)) s: run SSH to server again.")
            return 1
        }
        let interactive = ["ssh"] + SSHSpace.sshArguments(host: host, rc: rc?.text, pam: true)
        guard let sshpass = Executor.findExecutable("sshpass") else {
            HandoffStore.zero(&secret)
            print("sshpass is not installed: type the password for \(host) yourself.")
            return execvp(ssh, interactive)
        }
        let code = runSSHPass(sshpass, args: SSHSpace.sshpassArguments(ssh: ssh, host: host, rc: rc?.text, prompt: r.prompt), secret: &secret)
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
