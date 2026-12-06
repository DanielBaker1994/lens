import Foundation

/// ~/external/lens/ssh.ini: common SSH hosts (in order) and each host's common remote folders.
/// Usage: `let ini = SSHServersINI.parse(text); ini.hosts; ini.paths["mediaserver"]`
public struct SSHServersINI: Sendable, Equatable {
    /// `[hosts]` lines first, then every other section name, in file order.
    public var hosts: [String] = []
    /// Remote folders per host (`[mediaserver]` lines), in file order.
    public var paths: [String: [String]] = [:]

    public init(hosts: [String] = [], paths: [String: [String]] = [:]) {
        self.hosts = hosts
        self.paths = paths
    }

    /// Bare lines are values; `#`/`;` start comments; `key = value` takes the value; quotes are stripped.
    public static func parse(_ text: String) -> SSHServersINI {
        var listed: [String] = [], sections: [String] = []
        var paths: [String: [String]] = [:]
        var section: String?
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("["), line.hasSuffix("]") {
                let name = line.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                section = name.isEmpty ? nil : name
                if let s = section, s.lowercased() != "hosts", !sections.contains(s) { sections.append(s) }
                continue
            }
            if let hash = line.range(of: " #") ?? line.range(of: "\t#") { line = line[..<hash.lowerBound].trimmingCharacters(in: .whitespaces) }
            if let eq = line.firstIndex(of: "=") { line = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces) }
            if line.count >= 2, let f = line.first, f == line.last, f == "\"" || f == "'" { line = String(line.dropFirst().dropLast()) }
            guard !line.isEmpty, let s = section else { continue }
            if s.lowercased() == "hosts" {
                if !listed.contains(line) { listed.append(line) }
            } else if !(paths[s] ?? []).contains(line) {
                paths[s, default: []].append(line)
            }
        }
        var seen = Set<String>()
        return SSHServersINI(hosts: (listed + sections).filter { seen.insert($0).inserted }, paths: paths)
    }

    /// The file Lens writes when there is none yet.
    public static let template = """
    # ~/external/lens/ssh.ini: servers Lens offers for "Upload/Download … to server" (this Mac only, never in a repo).
    # Hosts are ssh names (aliases from ~/.ssh/config work). ~/.ssh/config and recently used hosts are listed too.

    # [hosts]
    # mediaserver
    # pve-226

    # One section per host: the folders offered as the upload destination (you can still type any path).
    # [mediaserver]
    # /srv/media
    # /root/scripts

    # [pve-226]
    # /etc/pve
    # /tmp

    """
}

/// Ordering for the SSH host and remote-folder pick steps. Usage: `SSHChoices.hosts(active: "pve", configured: ini.hosts, recent: mru, sshConfig: cfg)`
public enum SSHChoices {
    /// Active terminal ssh host, then ssh.ini hosts, then recently used, then ~/.ssh/config: each host once.
    public static func hosts(active: String?, configured: [String], recent: [String], sshConfig: [String]) -> [String] {
        var seen = Set<String>()
        return ([active].compactMap { $0 } + configured + recent + sshConfig)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Recently used folders on `host`, then its ssh.ini folders, then `~`: each once.
    public static func dirs(recent: [String], configured: [String]) -> [String] {
        var seen = Set<String>()
        return (recent + configured + ["~"]).filter { !$0.isEmpty && seen.insert($0).inserted }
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
