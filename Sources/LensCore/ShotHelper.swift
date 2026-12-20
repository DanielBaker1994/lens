import Foundation

/// Lens → lens-shot (the Rust screenshot helper Lens starts itself): pure half. One line per request on
/// `$TMPDIR/lens-shot.sock`, the restart policy, the helper's config file and the palette rows that go there.
/// Usage: `ShotHelper.line(.screenshot(["--recents"]))` → `"screenshot\t--recents\n"`; `ShotHelper.restartDelay(afterExit: 1)` → 1.
public enum ShotHelper {
    public enum Request: Equatable, Sendable {
        case ping, state, quit
        case screenshot([String])      // words: --recents, --region WxH+X+Y, --copy …
        case paneShot([String])
        case edit(String)
        case merge([String])
        case copyText([String])
        /// the floating picture preview (`file_popup`): the reply comes when the preview closes (Esc or a click elsewhere)
        case preview(String)
    }

    public static func socketPath(tmpdir: String? = ProcessInfo.processInfo.environment["TMPDIR"]) -> String {
        var dir = tmpdir ?? "/tmp"
        if !dir.hasSuffix("/") { dir += "/" }
        return dir + "lens-shot.sock"
    }

    /// The bytes sent, newline-terminated (the helper reads one line; words and paths are tab separated).
    public static func line(_ r: Request) -> String {
        func join(_ verb: String, _ words: [String]) -> String { ([verb] + words).joined(separator: "\t") + "\n" }
        switch r {
        case .ping: return "ping\n"
        case .state: return "state\n"
        case .quit: return "quit\n"
        case .screenshot(let w): return join("screenshot", w)
        case .paneShot(let w): return join("pane-shot", w)
        case .edit(let p): return join("edit", [p])
        case .merge(let p): return join("merge", p)
        case .copyText(let p): return join("copy-text", p)
        case .preview(let p): return join("preview", [p])
        }
    }

    public enum Reply: Equatable, Sendable {
        case ok
        case failed(String)
    }

    /// `ok`, `pong` or nothing (ping and screenshot close without a reply) are fine; `error: …` is the helper's refusal.
    public static func parse(_ raw: String) -> Reply {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("error") {
            return .failed(t.dropFirst(5).drop(while: { $0 == ":" || $0 == " " }).description)
        }
        return .ok
    }

    /// The `state` reply: `{"agent":"lens-shot","pid":1,"ppid":2,"version":"0.1.0","lensVersion":"1.0.5","screenshotBusy":false,…}`.
    public struct State: Equatable, Sendable, Encodable {
        public var pid: Int
        public var ppid: Int?
        public var version: String
        public var lensVersion: String
        public var busy: Bool
    }

    public static func parseState(_ raw: String) -> State? {
        guard let data = raw.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              o["agent"] as? String == "lens-shot", let pid = o["pid"] as? Int else { return nil }
        return State(pid: pid, ppid: o["ppid"] as? Int, version: o["version"] as? String ?? "",
                     lensVersion: o["lensVersion"] as? String ?? "", busy: o["screenshotBusy"] as? Bool ?? false)
    }

    // MARK: supervision

    /// How long to wait before restarting after the `n`th exit in a row: 1 s, then 5 s, then nil (give up and say so).
    public static func restartDelay(afterExit n: Int) -> TimeInterval? {
        switch n {
        case ...1: 1
        case 2: 5
        default: nil
        }
    }

    /// A helper that ran this long counts as healthy: the next exit starts the back-off again at 1 s.
    public static let stableSeconds: TimeInterval = 30

    public static let gaveUpMessage = "Screenshot helper stopped 3 times in a row: not restarting (Lens doctor shows why)"
    public static let notRunningWarning = "Screenshot helper isn't running: no screenshot"
    public static let notRunning = "Screenshot helper is not running: Lens doctor"
    public static let needsHelper = "Needs the screenshot helper"

    // MARK: config file (`~/Library/Application Support/Lens/lens-shot.toml`)

    /// The settings.toml tables lens-shot reads (Bansho's keys; the Rust side holds the defaults).
    public static let configSections = ["screenshot", "pane-shot"]

    public static let defaultHistoryDir = "~/Library/Application Support/Lens/screenshots"

    /// lens-shot.toml from the user's `[screenshot]` / `[pane-shot]` tables: only what the user set, plus the history
    /// folder (the key Lens owns a default for). Strings are quoted; bools and ints are bare; arrays are not used.
    public static func configToml(_ sections: [String: [String: TOMLValue]]) -> String {
        var out = "# Written by Lens from settings.toml [screenshot] / [pane-shot] at start and on Reload. Do not edit.\n"
        var shot = sections["screenshot"] ?? [:]
        if shot["history-dir"] == nil { shot["history-dir"] = .string(defaultHistoryDir) }
        var all = sections
        all["screenshot"] = shot
        for name in configSections.sorted() {
            guard let t = all[name], !t.isEmpty else { continue }
            out += "\n[\(name)]\n"
            for k in t.keys.sorted() {
                guard let v = render(t[k]!) else { continue }
                out += "\(k) = \(v)\n"
            }
        }
        return out
    }

    static func render(_ v: TOMLValue) -> String? {
        switch v {
        case .bool(let b): return b ? "true" : "false"
        case .int(let n): return String(n)
        case .string(let s):
            let esc = s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            return "\"\(esc)\""
        case .array: return nil
        }
    }

    // MARK: palette rows (Tools `Pane Shot`; Hyper+X is the screenshot key)

    public static let runPrefix = "lens:shot:"

    /// The request a row's `run` stands for (`lens:shot:screenshot-recents` → `--recents`), else nil.
    public static func request(ofRun run: String) -> Request? {
        guard run.hasPrefix(runPrefix) else { return nil }
        switch String(run.dropFirst(runPrefix.count)) {
        case "screenshot": return .screenshot([])
        case "screenshot-recents": return .screenshot(["--recents"])
        case "pane-shot": return .paneShot([])
        default: return nil
        }
    }

    /// What `Lens doctor` knows (it asks the helper's socket: the CLI is another process than the app).
    public struct Status: Equatable, Sendable, Encodable {
        public var binaryExists: Bool
        public var state: State?          // nil = nothing answered on the socket
        public var ownVersion: String     // this Lens's CFBundleShortVersionString
        public init(binaryExists: Bool, state: State?, ownVersion: String) {
            self.binaryExists = binaryExists; self.state = state; self.ownVersion = ownVersion
        }

        /// `ok` / `--` / `!!` and the line.
        public var doctorLine: (mark: String, text: String) {
            guard let s = state else {
                return binaryExists
                    ? ("!!", "not answering on \(socketPath()): Hyper+X, Pane Shot and the picture preview say the helper isn't running (Lens restarts it after 1 s, then 5 s, then stops)")
                    : ("!!", "lens-shot is missing from the bundle: rebuild with make (needs cargo)")
            }
            var text = "running, pid \(s.pid)" + (s.ppid.map { ", started by pid \($0)" } ?? "") + ", socket \(socketPath())"
            var mark = "ok"
            if s.lensVersion.isEmpty {
                text += "; version \(s.version) (not started by this Lens: restart Lens)"
                mark = "--"
            } else if s.lensVersion != ownVersion {
                text += "; built for Lens \(s.lensVersion), this is \(ownVersion): restart Lens"
                mark = "!!"
            } else {
                text += "; version \(s.version), same Lens build"
            }
            return (mark, text)
        }
    }
}
