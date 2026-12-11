import Foundation

/// ~/external/lens/ssh.ini: common SSH hosts (in order) and each host's common remote folders.
/// Usage: `let ini = SSHServersINI.parse(text); ini.hosts; ini.paths["mediaserver"]`
public struct SSHServersINI: Sendable, Equatable {
    /// `[hosts]` lines first, then every other section name, in file order.
    public var hosts: [String] = []
    /// Remote folders per host (`[mediaserver]` lines), in file order.
    public var paths: [String: [String]] = [:]
    /// `[rc]`, `[pam]`, `[run]`, `[ssh]`: a host's rc file, password logins, commands typed after login, ssh options.
    public var rules = SSHRules()

    /// Section names that are settings, never hosts.
    public static let reservedSections: Set<String> = ["hosts", "rc", "pam", "run", "ssh"]

    public init(hosts: [String] = [], paths: [String: [String]] = [:], rules: SSHRules = SSHRules()) {
        self.hosts = hosts
        self.paths = paths
        self.rules = rules
    }

    /// Bare lines are values; `#`/`;` start comments (whole-line, or after whitespace); `key = value` takes the value
    /// (only when the key is a plain word, so `/srv/a=b` stays a path); quotes are stripped; CRLF is fine.
    /// Hosts and section names are case-insensitive (first spelling wins); folders are trimmed and lose a trailing `/`.
    public static func parse(_ text: String) -> SSHServersINI {
        var listed: [String] = [], sections: [String] = []
        var paths: [String: [String]] = [:]
        var section: String?
        let rules = SSHRules.parse(text)
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if let c = line.range(of: #"[ \t][#;]"#, options: .regularExpression) { line = line[..<c.lowerBound].trimmingCharacters(in: .whitespaces) }
            if line.hasPrefix("[") {
                guard line.hasSuffix("]") else { section = nil; continue }   // malformed header: drop its lines, not the previous section's
                let name = line.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                section = name.isEmpty ? nil : name
                if let s = section, !reservedSections.contains(s.lowercased()), !sections.contains(where: { same($0, s) }) { sections.append(s) }
                continue
            }
            if let s = section, s.lowercased() != "hosts", reservedSections.contains(s.lowercased()) { continue }   // SSHRules reads these
            if let eq = line.firstIndex(of: "=") {
                let key = line[..<eq].trimmingCharacters(in: .whitespaces)
                if !key.isEmpty, !key.contains(where: { $0 == "/" || $0 == "~" || $0 == " " || $0 == "\t" }) {
                    line = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                }
            }
            if line.count >= 2, let f = line.first, f == line.last, f == "\"" || f == "'" { line = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces) }
            guard !line.isEmpty, let s = section else { continue }
            if s.lowercased() == "hosts" {
                if !listed.contains(where: { same($0, line) }) { listed.append(line) }
            } else {
                let key = sections.first { same($0, s) } ?? s
                let dir = normalizedDir(line)
                if !(paths[key] ?? []).contains(dir) { paths[key, default: []].append(dir) }
            }
        }
        return SSHServersINI(hosts: SSHChoices.unique(listed + sections), paths: paths, rules: rules)
    }

    private static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    /// `/srv/media/` → `/srv/media`; `/` and `~/` keep meaning.
    static func normalizedDir(_ d: String) -> String {
        var d = d.trimmingCharacters(in: .whitespaces)
        while d.count > 1, d.hasSuffix("/"), d != "~/" { d.removeLast() }
        return d == "~/" ? "~" : d
    }

    /// The file Lens writes when there is none yet.
    public static let template = """
    # ~/external/lens/ssh.ini: servers Lens offers in "SCP remote → local" / "SCP local → remote" (this Mac only, never in a repo).
    # Hosts are ssh names (aliases from ~/.ssh/config work). ~/.ssh/config and recently used hosts are listed too.

    # [hosts]
    # mediaserver
    # pve-226

    # One section per host: folders offered in its Remote path list, after the paths you copied (you can still type any path).
    # [mediaserver]
    # /srv/media
    # /root/scripts

    # [pve-226]
    # /etc/pve
    # /tmp

    # SSH to server… (terminals): the rc file each server's shell loads, from ~/external/lens/rc/ (first match wins;
    # ssh_config-style globs, space-separated; nothing is written on the server). No match: plain ssh.
    # [rc]
    # prod*    = prod.bashrc
    # uat dev  = work.bashrc
    # *        = default.bashrc

    # Servers that log in with a password (typed every time, never stored); prompt = what sshpass waits for.
    # [pam]
    # legacy-* bastion
    # prompt = assword

    # SSH to server…: typed into each pane once the server's prompt shows (first match wins; the form's "Then run"
    # box starts with it). " | " (spaces around) = per pane: pane 1 | pane 2 …; one command = every pane; a|b stays a
    # pipe. Only " #" starts a comment here. prompt = the regex for "logged in" (the cursor line), this is the default.
    # [run]
    # prod*  = sudo -iu appsvc | tail -f /var/log/app.log
    # uat    = cd /srv/app
    # prompt = [$#%>❯] ?$

    # Extra ssh options for SSH to server… (first match wins; quotes work as in a shell). Options and their values
    # only: a bare word would become the server or a command, so that line is refused (Lens doctor says which).
    # Transfers (SCP lines) don't use these: put such options in ~/.ssh/config.
    # [ssh]
    # prod*  = -A -J bastion
    # *      = -o ServerAliveInterval=30

    """
}

/// Ordering for the SSH host and remote-folder pick steps. Usage: `SSHChoices.hosts(active: "pve", configured: ini.hosts, recent: mru, sshConfig: cfg)`
public enum SSHChoices {
    /// Active terminal ssh host, then ssh.ini hosts, then recently used, then ~/.ssh/config: each host once (case-insensitive).
    public static func hosts(active: String?, configured: [String], recent: [String], sshConfig: [String]) -> [String] {
        unique(([active].compactMap { $0 } + configured + recent + sshConfig).map { $0.trimmingCharacters(in: .whitespaces) })
    }

    /// Recently used folders on `host`, then its ssh.ini folders, then `~`: each once (`/srv/x/` = `/srv/x`).
    public static func dirs(recent: [String], configured: [String]) -> [String] {
        var seen = Set<String>()
        return (recent + configured + ["~"]).map(SSHServersINI.normalizedDir).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The Server box's completions: names starting with what was typed first, then names containing it, in the
    /// given order (recent first); everything when nothing is typed. At most `limit`.
    public static func complete(_ all: [String], typed: String, limit: Int = 6) -> [String] {
        let t = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard !t.isEmpty else { return Array(all.prefix(limit)) }
        let prefix = all.filter { $0.lowercased().hasPrefix(t) }
        let inside = all.filter { !$0.lowercased().hasPrefix(t) && $0.lowercased().contains(t) }
        return Array((prefix + inside).prefix(limit))
    }

    /// Non-empty entries, first spelling of each (case-insensitive) kept.
    static func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

/// The host an `ssh` command line connects to. Usage: `SSHArgv.host(["ssh", "-p", "22", "root@pve"])` → "pve"
public enum SSHArgv {
    private static let takesArg: Set<String> = ["-B", "-b", "-c", "-D", "-E", "-e", "-F", "-I", "-i", "-J", "-L", "-l", "-m",
                                                "-O", "-o", "-P", "-p", "-Q", "-R", "-S", "-W", "-w"]

    public static func isSSH(_ argv: [String]) -> Bool {
        guard let first = argv.first else { return false }
        return first == "ssh" || first.hasSuffix("/ssh")
    }

    public static func host(_ argv: [String]) -> String? {
        guard isSSH(argv) else { return nil }
        var skip = false
        for tok in argv.dropFirst() {
            if skip { skip = false; continue }
            if takesArg.contains(tok) { skip = true; continue }
            if tok == "--" { continue }
            if tok.hasPrefix("-") { continue }
            var host = tok
            if host.hasPrefix("ssh://") { host = String(host.dropFirst(6)) }
            host = host.split(separator: "@").last.map(String.init) ?? host
            if let colon = host.firstIndex(of: ":"), !host.contains("[") { host = String(host[..<colon]) }
            return host.isEmpty ? nil : host
        }
        return nil
    }
}

/// Reads herdr's CLI JSON (`herdr pane list`, `herdr pane process-info --pane ID`).
/// Usage: `Herdr.focusedPane(listJSON)` → (id, cwd); `Herdr.sshHost(processInfoJSON)`
public enum Herdr {
    public struct Pane: Sendable, Equatable {
        public let id: String
        public let cwd: String?
    }

    private static func json(_ text: String) -> Any? {
        text.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) }
    }

    /// The focused pane; accepts `{"result":{"panes":[…]}}` (herdr ≥ 0.6) or a bare array (older builds).
    public static func focusedPane(_ listJSON: String) -> Pane? {
        let root = json(listJSON)
        let panes = ((root as? [String: Any])?["result"] as? [String: Any])?["panes"] as? [[String: Any]]
            ?? (root as? [String: Any])?["panes"] as? [[String: Any]]
            ?? root as? [[String: Any]] ?? []
        guard let p = panes.first(where: { ($0["focused"] as? Bool) == true || ($0["is_active"] as? Bool) == true }),
              let id = (p["pane_id"] ?? p["id"]).map({ "\($0)" }), !id.isEmpty else { return nil }
        let cwd = [p["foreground_cwd"], p["cwd"]].compactMap { $0 as? String }.first { !$0.isEmpty }
        return Pane(id: id, cwd: cwd)
    }

    /// True when the pane's foreground is a login in progress: `ssh`, `sshpass`, or `Lens ssh` before it execs ssh.
    /// False at the local shell (before the login starts, or after ssh ended), so its `%` prompt is never typed into.
    public static func foregroundIsSSH(_ processInfoJSON: String) -> Bool {
        let root = json(processInfoJSON) as? [String: Any]
        let info = (root?["result"] as? [String: Any])?["process_info"] as? [String: Any] ?? root
        let procs = info?["foreground_processes"] as? [[String: Any]] ?? []
        return procs.contains { p in
            let argv = p["argv"] as? [String] ?? []
            let names = [p["name"] as? String, p["argv0"] as? String, argv.first.map { ($0 as NSString).lastPathComponent }].compactMap { $0 }
            if names.contains(where: { $0 == "ssh" || $0 == "sshpass" }) { return true }
            return argv.count > 1 && argv[1] == "ssh" && (argv[0] as NSString).lastPathComponent == "Lens"
        }
    }

    /// `herdr pane wait-output`'s answer (JSON on stdout or stderr).
    public enum WaitResult: Sendable, Equatable {
        /// the line that matched
        case matched(String)
        case timeout
        /// anything else herdr said (a bad regex, a closed pane): its message
        case failed(String)
    }

    public static func waitResult(status: Int32, stdout: String, stderr: String) -> WaitResult {
        for text in [stdout, stderr] {
            guard let root = json(text) as? [String: Any] else { continue }
            if let r = root["result"] as? [String: Any] { return .matched(r["matched_line"] as? String ?? "") }
            if let e = root["error"] as? [String: Any] {
                return (e["code"] as? String) == "timeout" ? .timeout : .failed(e["message"] as? String ?? "herdr error")
            }
        }
        if status == 0 { return .matched("") }
        let said = (stderr.isEmpty ? stdout : stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        return .failed(said.isEmpty ? "herdr exited \(status)" : String(said.prefix(200)))
    }

    /// The host of an `ssh` running in the pane's foreground, if any.
    public static func sshHost(_ processInfoJSON: String) -> String? {
        let root = json(processInfoJSON) as? [String: Any]
        let info = (root?["result"] as? [String: Any])?["process_info"] as? [String: Any] ?? root
        var argvs: [[String]] = []
        if let procs = info?["foreground_processes"] as? [[String: Any]] { argvs += procs.compactMap { $0["argv"] as? [String] } }
        if let argv = info?["argv"] as? [String] { argvs.append(argv) }
        return argvs.lazy.compactMap(SSHArgv.host).first
    }
}
