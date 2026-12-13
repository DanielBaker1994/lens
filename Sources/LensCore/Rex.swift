import Foundation

/// Reads the JSON and text of Rex's CLI (`rex ls|new|split|session inspect|capture --json`, `rex block call process`).
/// Rex words: session, window (= tab), block (= pane). Pure parsing; the calls themselves live in `SSHSpaces` and
/// `ContextCapture`. Recorded samples: `Tests/LensCoreTests/fixtures/rex-*`.
/// Usage: `Rex.focusedBlock(sessionInspectJSON)` → (session, block); `Rex.foregroundIsSSH(processJSON: j, args: ps)`
public enum Rex {
    /// Rex.app's bundle id (a terminal for every rule that lists terminals).
    public static let bundleID = "com.superlogical.rex"

    /// Where `rex` lives when it is not on PATH: the owner's Mac (the server the app installed), then the app's own helper.
    public static let fallbackPaths = [
        "~/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
        "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex",
    ]

    private static func json(_ text: String) -> [String: Any]? {
        text.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    // MARK: sessions and blocks

    public struct Session: Sendable, Equatable {
        public let id: String
        public let label: String
    }

    /// `rex ls --json`
    public static func sessions(_ lsJSON: String) -> [Session] {
        (json(lsJSON)?["sessions"] as? [[String: Any]] ?? []).compactMap { s in
            guard let id = s["session_id"] as? String else { return nil }
            return Session(id: id, label: s["label"] as? String ?? "")
        }
    }

    /// Ids of the sessions labelled `label` (case-sensitive, as Rex shows it).
    public static func sessionIDs(labelled label: String, in lsJSON: String) -> [String] {
        sessions(lsJSON).filter { $0.label == label }.map(\.id)
    }

    /// The Rex app's client id in `rex client ls --json` (a connected `kind: app` client), to ask it to show a session.
    public static func appClient(_ clientsJSON: String) -> String? {
        let list = json(clientsJSON)?["clients"] as? [[String: Any]] ?? []
        return list.first { c in
            (c["info"] as? [String: Any])?["kind"] as? String == "app" && (c["connection_state"] as? String) == "connected"
        }?["client_id"] as? String
    }

    /// `rex new --json` → (session id, first window id, its block id).
    public static func created(_ newJSON: String) -> (session: String, window: String, block: String)? {
        guard let root = json(newJSON), let s = root["session_id"] as? String,
              let w = (root["initial_windows"] as? [[String: Any]])?.first,
              let wid = w["window_id"] as? String, let b = (w["block_ids"] as? [String])?.first else { return nil }
        return (s, wid, b)
    }

    /// `rex split|run|window new --json` → the new block's id.
    public static func newBlock(_ json: String) -> String? {
        (Self.json(json)?["block_ids"] as? [String])?.first
    }

    /// The block the user is typing into in a session: the focused block of its active window (`rex session inspect --json`).
    public static func focusedBlock(_ inspectJSON: String) -> (session: String, label: String, block: String)? {
        guard let root = json(inspectJSON), let session = root["session_id"] as? String,
              let active = root["active_window_id"] as? String,
              let w = (root["windows"] as? [[String: Any]])?.first(where: { ($0["window_id"] as? String) == active }),
              let block = w["focused_block_id"] as? String, !block.isEmpty else { return nil }
        return (session, root["label"] as? String ?? "", block)
    }

    public struct Candidate: Sendable, Equatable {
        public let session: String
        public let label: String
        public let block: String
        public init(session: String, label: String, block: String) { self.session = session; self.label = label; self.block = block }
    }

    /// Whether a session's focused block is the terminal screen in front. `onScreen`: does its recent text appear on that
    /// screen (nil: no screen text to compare). A block with nothing on it proves nothing by absence: it used to pass for
    /// any terminal (Terminal.app, iTerm), so a blank Rex session's folder and paths leaked into it (audit 03). Only the
    /// window title naming that session then counts.
    public static func isFrontBlock(recentText: String, onScreen: Bool?, titledFirst: Bool, candidates: Int) -> Bool {
        if recentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return titledFirst }
        if let onScreen { return onScreen }
        return titledFirst || candidates <= 1
    }

    /// The focused blocks of every session, the one whose label is in the front window's title first (Rex.app shows the
    /// session's name there); `titled` says whether such a session exists. Which one is really on screen is checked
    /// against the terminal's text afterwards (`ContextCapture.onScreen`).
    public static func ordered(_ candidates: [Candidate], windowTitle: String?) -> (list: [Candidate], titled: Bool) {
        let title = (windowTitle ?? "").lowercased()
        let hit = { (c: Candidate) in !c.label.isEmpty && title.contains(c.label.lowercased()) }
        let first = candidates.filter(hit), rest = candidates.filter { !hit($0) }
        return (first + rest, !first.isEmpty)
    }

    /// `--ratio` (percent, a whole number) of each `rex split --split=below`, splitting the newest (bottom) block each
    /// time: the new block gets what is left, so (rows left − 1)/rows left gives rows of equal height (rounded to
    /// whole percents, the most Rex takes). 3 blocks → [67, 50].
    public static func splitPercents(_ blocks: Int) -> [Int] {
        guard blocks > 1 else { return [] }
        return (0..<(blocks - 1)).map { Int((100.0 * Double(blocks - $0 - 1) / Double(blocks - $0)).rounded()) }
    }

    // MARK: what runs in a block (`rex block call -b ID process`)

    public struct Foreground: Sendable, Equatable {
        public let pid: Int
        public let name: String
        public let path: String
        public let argv0: String
        public let cwd: String?
    }

    /// The block's foreground process (the shell at its prompt, `ssh` while logged in).
    public static func foreground(_ processJSON: String) -> Foreground? {
        guard let f = json(processJSON)?["foreground"] as? [String: Any], let pid = f["pid"] as? Int else { return nil }
        let cwd = (f["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return Foreground(pid: pid, name: f["name"] as? String ?? "", path: f["path"] as? String ?? "",
                          argv0: f["argv0"] as? String ?? "", cwd: cwd)
    }

    /// A command line as `ps -ww -o args=` prints it, split on blanks (enough for `ssh -p 22 host`).
    public static func argv(_ commandLine: String) -> [String] {
        commandLine.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
    }

    /// The host of an `ssh` in the block's foreground, if any (`args` = its command line from `ps`).
    public static func sshHost(processJSON: String, args: String?) -> String? {
        guard let f = foreground(processJSON), isSSHProgram(f), let args else { return nil }
        return SSHArgv.host(argv(args))
    }

    private static func isSSHProgram(_ f: Foreground) -> Bool {
        [f.name, (f.argv0 as NSString).lastPathComponent, (f.path as NSString).lastPathComponent].contains("ssh")
    }

    /// True when the foreground is a login in progress: `ssh`, `sshpass`, or `Lens ssh` before it execs ssh.
    /// False at the local shell (before the login starts, or after ssh ended), so its `%` prompt is never typed into.
    public static func foregroundIsSSH(processJSON: String, args: String?) -> Bool {
        guard let f = foreground(processJSON) else { return false }
        if isSSHProgram(f) || f.name == "sshpass" || (f.path as NSString).lastPathComponent == "sshpass" { return true }
        guard (f.path as NSString).lastPathComponent == "Lens", let args, !f.path.isEmpty else { return false }
        return args == f.path + " ssh" || args.hasPrefix(f.path + " ssh ")
    }

    // MARK: the screen (`rex capture --trim`)

    /// The last non-blank line of a capture: where the cursor is once the shell shows its prompt.
    public static func lastLine(_ capture: String) -> String? {
        capture.split(separator: "\n", omittingEmptySubsequences: false).last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// True when the capture's cursor line matches the prompt regex (`[run] prompt =`; an invalid regex never matches).
    public static func promptShows(capture: String, regex: String) -> Bool {
        guard let line = lastLine(capture), let re = try? NSRegularExpression(pattern: regex) else { return false }
        return re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }
}
