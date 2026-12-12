import Foundation
import LensCore

/// Calls to the `rex` CLI that more than one feature makes (terminal context, SSH to server…, Pane Shot's twin).
/// Outside a Rex pane `rex` has no default session, so every call names its block (`-b`) or session (`-s`).
/// Usage: `let p = await RexCLI.processInfo(rex: path, block: id, env: env)`
enum RexCLI {
    private static let quiet: @Sendable (String) -> Void = { _ in }

    /// `rex block call -b BLOCK process` plus the foreground's command line from `ps` (Rex gives no argv).
    static func processInfo(rex: String, block: String, env: [String: String], timeout: TimeInterval = 3) async -> (json: String, args: String?) {
        let r = await Runner.run("\(Template.quote(rex)) block call -b \(Template.quote(block)) process", env: env, timeout: timeout, onOutput: quiet)
        guard r.status == 0, let fg = Rex.foreground(r.stdout) else { return (r.stdout, nil) }
        let ps = await Runner.run("/bin/ps -ww -o args= -p \(fg.pid)", env: env, timeout: timeout, onOutput: quiet)
        let args = ps.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return (r.stdout, ps.status == 0 && !args.isEmpty ? args : nil)
    }

    /// `rex capture -b BLOCK --trim`: the block's screen and scrollback, trailing blank lines dropped.
    static func capture(rex: String, block: String, env: [String: String], timeout: TimeInterval = 3) async -> Runner.Result {
        await Runner.run("\(Template.quote(rex)) capture -b \(Template.quote(block)) --trim", env: env, timeout: timeout, onOutput: quiet)
    }

    /// True when the Rex server answers (`rex whoami`, never starting one).
    static func serverAnswers(rex: String, env: [String: String]) async -> Bool {
        await Runner.run("\(Template.quote(rex)) --autostart=false whoami --json", env: env, timeout: 3, onOutput: quiet).status == 0
    }
}
