import Foundation

/// ssh_config-style host patterns: `*` any run, `?` one character, case-insensitive; a space-separated list matches
/// when one pattern matches and no `!pattern` does. Usage: `SSHHostPattern.matches("prod* !prod-db", host: "prod-web")`
public enum SSHHostPattern {
    public static func matches(_ list: String, host rawHost: String) -> Bool {
        let host = rawHost.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else { return false }
        // `user@server`: the server name decides, as in ssh_config's Host
        let names = Set([host, host.split(separator: "@").last.map(String.init) ?? host].map { $0.lowercased() })
        var hit = false
        for raw in list.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," }) {
            let negated = raw.hasPrefix("!")
            let pattern = (negated ? String(raw.dropFirst()) : String(raw)).lowercased()
            guard !pattern.isEmpty, names.contains(where: { glob(pattern, $0) }) else { continue }
            if negated { return false }
            hit = true
        }
        return hit
    }

    /// `*` and `?` over the whole name (no character classes, as in ssh_config).
    static func glob(_ pattern: String, _ text: String) -> Bool {
        let p = Array(pattern), t = Array(text)
        var pi = 0, ti = 0, star = -1, mark = 0
        while ti < t.count {
            if pi < p.count, p[pi] == "?" || p[pi] == t[ti] { pi += 1; ti += 1 }
            else if pi < p.count, p[pi] == "*" { star = pi; mark = ti; pi += 1 }
            else if star >= 0 { pi = star + 1; mark += 1; ti = mark }
            else { return false }
        }
        while pi < p.count, p[pi] == "*" { pi += 1 }
        return pi == p.count
    }
}

/// The `[rc]` and `[pam]` sections of ssh.ini. Usage: `let r = SSHRules.parse(text); r.rcFile(for: "prod-1"); r.isPAM("legacy")`
///
///     [rc]
///     prod*    = prod.bashrc      # files in ~/external/lens/rc/
///     uat dev  = work.bashrc
///     *        = default.bashrc
///     [pam]
///     legacy-* bastion
///     prompt = assword
public struct SSHRules: Sendable, Equatable {
    public struct RC: Sendable, Equatable {
        public var patterns: String
        public var file: String
        public init(patterns: String, file: String) { self.patterns = patterns; self.file = file }
    }

    /// `[rc]` lines in file order: the first whose patterns match the server wins.
    public var rc: [RC] = []
    /// `[pam]` pattern lines: servers that log in with a typed password.
    public var pam: [String] = []
    /// `[pam] prompt = TEXT`: what sshpass waits for (`sshpass -P`); nil = sshpass's default, "assword".
    public var pamPrompt: String?

    public init(rc: [RC] = [], pam: [String] = [], pamPrompt: String? = nil) {
        self.rc = rc; self.pam = pam; self.pamPrompt = pamPrompt
    }

    /// The rc file name for `host` (first matching `[rc]` line), or nil: plain ssh.
    public func rcFile(for host: String) -> String? {
        rc.first { SSHHostPattern.matches($0.patterns, host: host) }?.file
    }

    /// True when `host` matches a `[pam]` line: SSH to server… asks its password, transfers too.
    public func isPAM(_ host: String) -> Bool {
        pam.contains { SSHHostPattern.matches($0, host: host) }
    }

    /// The prompt sshpass looks for.
    public var prompt: String { pamPrompt.flatMap { $0.isEmpty ? nil : $0 } ?? "assword" }

    /// Reads only `[rc]` and `[pam]` (comments: `#` / `;` at the start or after whitespace; CRLF is fine).
    public static func parse(_ text: String) -> SSHRules {
        var r = SSHRules()
        var section = ""
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if let c = line.range(of: #"[ \t][#;]"#, options: .regularExpression) { line = line[..<c.lowerBound].trimmingCharacters(in: .whitespaces) }
            if line.hasPrefix("[") {
                section = line.hasSuffix("]") ? line.dropFirst().dropLast().trimmingCharacters(in: .whitespaces).lowercased() : ""
                continue
            }
            switch section {
            case "rc":
                guard let eq = line.lastIndex(of: "=") else { continue }
                let patterns = line[..<eq].trimmingCharacters(in: .whitespaces)
                let file = unquote(line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces))
                if !patterns.isEmpty, !file.isEmpty { r.rc.append(RC(patterns: patterns, file: file)) }
            case "pam":
                if let eq = line.firstIndex(of: "="), line[..<eq].trimmingCharacters(in: .whitespaces).lowercased() == "prompt" {
                    r.pamPrompt = unquote(line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces))
                } else {
                    r.pam.append(line)
                }
            default: continue
            }
        }
        return r
    }

    static func unquote(_ s: String) -> String {
        guard s.count >= 2, let f = s.first, f == s.last, f == "\"" || f == "'" else { return s }
        return String(s.dropFirst().dropLast())
    }
}

/// "SSH to server…": one herdr space per server, its panes stacked, each running `Lens ssh HOST`.
/// Usage: `SSHSpace.splitRatios(3)` → [1/3, 1/2]; `SSHSpace.sshArguments(host: "prod", rc: text, pam: false)`
public enum SSHSpace {
    public static let defaultPanes = 2
    public static let maxPanes = 8

    /// The Panes box: empty = 2, 1…8, anything else nil (the step says so).
    public static func panes(_ typed: String) -> Int? {
        let t = typed.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return defaultPanes }
        guard let n = Int(t), (1...maxPanes).contains(n) else { return nil }
        return n
    }

    /// `--ratio` of each `herdr pane split --direction down`, splitting the newest (bottom) pane each time: the pane
    /// that is split keeps the ratio, so 1/(rows left) gives rows of equal height. 3 panes → [1/3, 1/2].
    public static func splitRatios(_ panes: Int) -> [Double] {
        guard panes > 1 else { return [] }
        return (0..<(panes - 1)).map { 1.0 / Double(panes - $0) }
    }

    /// A server name Lens passes on as one word: an ssh alias, `host`, `user@host`, `host.domain`, IPv4/IPv6.
    /// Never an option (`-oProxyCommand=…`), never spaces, quotes or shell characters.
    public static func isValidHost(_ host: String) -> Bool {
        guard let first = host.first, first != "-", host.count <= 253 else { return false }
        return host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-@:%[]+".contains($0)) }
    }

    /// What the server runs: bash with the rc file as its rc, decoded from base64 on the server (no quoting
    /// problems whatever the file holds, nothing written on the server).
    public static func remoteCommand(rc: String) -> String {
        "exec bash --rcfile <(echo \(Data(rc.utf8).base64EncodedString()) | base64 -d) -i"
    }

    /// The rc file back out of `remoteCommand` (tests and the log's check); nil when it holds none.
    public static func rcFromRemoteCommand(_ command: String) -> String? {
        guard let a = command.range(of: "<(echo "), let b = command.range(of: " | base64 -d)", range: a.upperBound..<command.endIndex),
              let data = Data(base64Encoded: String(command[a.upperBound..<b.lowerBound])) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Options that make ssh log in with the typed password only (sshpass answers the prompt).
    public static let passwordOptions = ["-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=keyboard-interactive,password"]

    /// ssh's arguments (after `ssh`): with an rc file, `-t HOST 'exec bash --rcfile <(…) -i'`; else just `HOST`.
    public static func sshArguments(host: String, rc: String?, pam: Bool) -> [String] {
        (pam ? passwordOptions : []) + (rc.map { ["-t", host, remoteCommand(rc: $0)] } ?? [host])
    }

    /// sshpass's arguments (after `sshpass`), the password in $SSHPASS of that process only; `-v` lets Lens see the
    /// prompts it reads (SSHPassMonitor), never shown.
    public static func sshpassArguments(ssh: String, host: String, rc: String?, prompt: String) -> [String] {
        ["-v", "-e", "-P", prompt, ssh] + sshArguments(host: host, rc: rc, pam: true)
    }

    /// The line typed into each pane (its shell runs it): `'…/Lens' ssh 'HOST' [--handoff 'ID']`.
    public static func paneCommand(lens: String, host: String, handoff: String?) -> String {
        ([Template.quote(lens), "ssh", Template.quote(host)] + (handoff.map { ["--handoff", Template.quote($0)] } ?? []))
            .joined(separator: " ")
    }

    // MARK: herdr's JSON

    private static func json(_ text: String) -> [String: Any]? {
        text.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// Ids of the workspaces labelled `label` in `herdr workspace list` (case-sensitive, as herdr shows it).
    public static func workspaceIDs(labelled label: String, in listJSON: String) -> [String] {
        let list = (json(listJSON)?["result"] as? [String: Any])?["workspaces"] as? [[String: Any]] ?? []
        return list.filter { ($0["label"] as? String) == label }.compactMap { $0["workspace_id"] as? String }
    }

    /// `herdr workspace create` → (workspace id, root pane id).
    public static func created(_ createJSON: String) -> (workspace: String, pane: String)? {
        guard let r = json(createJSON)?["result"] as? [String: Any],
              let w = (r["workspace"] as? [String: Any])?["workspace_id"] as? String,
              let p = (r["root_pane"] as? [String: Any])?["pane_id"] as? String else { return nil }
        return (w, p)
    }

    /// `herdr pane split` → the new pane's id.
    public static func splitPane(_ splitJSON: String) -> String? {
        ((json(splitJSON)?["result"] as? [String: Any])?["pane"] as? [String: Any])?["pane_id"] as? String
    }

    /// `herdr pane layout` → the panes' (id, y, height), top to bottom.
    public static func paneRows(_ layoutJSON: String) -> [(id: String, y: Int, height: Int, x: Int)] {
        let panes = ((json(layoutJSON)?["result"] as? [String: Any])?["layout"] as? [String: Any])?["panes"] as? [[String: Any]] ?? []
        return panes.compactMap { p in
            guard let id = p["pane_id"] as? String, let r = p["rect"] as? [String: Any],
                  let y = r["y"] as? Int, let h = r["height"] as? Int else { return nil }
            return (id, y, h, r["x"] as? Int ?? 0)
        }.sorted { $0.y < $1.y }
    }
}

/// Reads `sshpass -v`'s stderr: its own `SSHPASS:` lines are swallowed (never shown or logged: they echo what the
/// terminal read), everything else passes through. After the password went out, a further prompt that is not the
/// password again (a one-time code, a yes/no question) means sshpass can't finish the login: Lens falls back to
/// plain ssh. Usage: `var m = SSHPassMonitor(); for ev in m.feed(chunk) { … }`
public struct SSHPassMonitor: Sendable {
    public enum Event: Sendable, Equatable {
        /// text for the terminal (ssh's own messages)
        case output(String)
        /// sshpass answered the password prompt
        case sentPassword
        /// the server asks for more than the password (OTP …): switch to interactive ssh
        case extraPrompt
    }

    private var pending = ""
    private(set) public var passwordSent = false
    /// the password prompt sshpass waits for: seeing it again means a wrong password (sshpass exits 5 by itself)
    private let prompt: String
    /// true when `text` is the password itself (a server that echoes it); such a line is never an extra prompt
    private let isSecret: @Sendable (String) -> Bool

    public init(prompt: String = "assword", isSecret: @escaping @Sendable (String) -> Bool = { _ in false }) {
        self.prompt = prompt
        self.isSecret = isSecret
    }

    public mutating func feed(_ chunk: String) -> [Event] {
        pending += chunk
        var out: [Event] = []
        while let nl = pending.firstIndex(where: { $0 == "\n" || $0 == "\r\n" }) {
            let line = String(pending[..<nl])
            pending = String(pending[pending.index(after: nl)...])
            out += handle(line, complete: true)
        }
        // a partial line that isn't sshpass's own: pass it on now (ssh's prompts may lack a newline)
        if !pending.isEmpty, !"SSHPASS:".hasPrefix(String(pending.prefix(8))), !pending.hasPrefix("SSHPASS:") {
            out.append(.output(pending))
            pending = ""
        }
        return out
    }

    private mutating func handle(_ line: String, complete: Bool) -> [Event] {
        guard line.hasPrefix("SSHPASS:") else { return [.output(line + (complete ? "\n" : ""))] }
        if line.contains("detected prompt") && line.contains("Sending password") {
            passwordSent = true
            return [.sentPassword]
        }
        guard passwordSent, let r = line.range(of: "SSHPASS: read: ") else { return [] }
        let read = line[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !read.isEmpty, !read.contains(prompt), !isSecret(read) else { return [] }
        return [.extraPrompt]
    }
}
