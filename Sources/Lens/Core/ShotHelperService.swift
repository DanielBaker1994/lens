import Foundation
import LensCore

/// lens-shot's socket client: `$TMPDIR/lens-shot.sock`, blocking with a 1 s limit (call off the main thread).
/// Usage: `ShotHelperClient.send(.screenshot(["--recents"]))`; nil = nobody answered.
enum ShotHelperClient {
    static func path() -> String { ProcessInfo.processInfo.environment["LENS_SHOT_SOCK"] ?? ShotHelper.socketPath() }

    static func send(_ request: ShotHelper.Request, path: String = path(), seconds: Int = 1) -> ShotHelper.Reply? {
        UnixSocket.exchange(ShotHelper.line(request), path: path, seconds: seconds).map(ShotHelper.parse)
    }

    static func state(path: String = path()) -> ShotHelper.State? {
        UnixSocket.exchange(ShotHelper.line(.state), path: path).flatMap(ShotHelper.parseState)
    }
}

/// Lens starts `lens-shot` itself with `Process` (never launchd or `open`: macOS then judges the helper by Lens's own
/// Screen Recording grant, Phase 0 spike S1), restarts it when it exits (1 s, 5 s, then gives up and says so) and
/// keeps `~/Library/Application Support/Lens/lens-shot.toml` in step with settings.toml.
/// Usage: `ShotHelperService.shared.start(config:)` at launch, `.reload(config:)` on Reload, `.stop()` at quit.
@MainActor
final class ShotHelperService {
    static let shared = ShotHelperService()

    static var binaryURL: URL {
        if let p = ProcessInfo.processInfo.environment["LENS_SHOT_BIN"] { return URL(fileURLWithPath: p) }
        return Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/lens-shot")
    }
    static var configURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Lens/lens-shot.toml")
    }

    private var process: Process?
    private var startedAt: Date?
    private var exits = 0
    private var stopping = false
    private(set) var gaveUp = false
    private var section: [String: [String: TOMLValue]] = [:]

    var isRunning: Bool { process?.isRunning == true }
    var pid: Int32? { isRunning ? process?.processIdentifier : nil }
    /// A row for lens-shot is usable while the helper runs; before the first start finishes it is given the benefit of the doubt.
    var usable: Bool { !gaveUp }

    /// Writes the config file, then starts the helper (once; a running helper keeps running).
    func start(config: Config) {
        writeConfig(config)
        guard !isRunning else { return }
        stopping = false
        gaveUp = false
        exits = 0
        launch()
    }

    /// A picture needs lens-shot (popup, editor): answers true when it answers on its socket, starting it first when it is down or gave up
    /// (a new attempt resets the back-off), waiting up to `seconds`. False = say so on the list; never fall back to the Preview app.
    func ensureRunning(seconds: Double = 2) async -> Bool {
        func answers() async -> Bool { await Task.detached { ShotHelperClient.state() != nil }.value }
        if await answers() { return true }
        if !isRunning {
            stopping = false
            gaveUp = false
            exits = 0
            Log.info("shot", "a picture needs lens-shot and it is down: starting it")
            launch()
        }
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            try? await Task.sleep(for: .milliseconds(100))
            if await answers() { return true }
        }
        Log.error("shot", "lens-shot did not answer within \(seconds) s")
        return false
    }

    /// Screen Recording was just granted: a running helper keeps its old answer until it starts again.
    func restart() {
        guard isRunning else { return }
        Log.info("shot", "Screen Recording granted: restarting lens-shot")
        stop()
        stopping = false; gaveUp = false; exits = 0
        launch()
    }

    /// settings.toml changed (Reload): rewrite the file; the helper re-reads it on every request.
    func reload(config: Config) { writeConfig(config) }

    func stop() {
        stopping = true
        guard let p = process, p.isRunning else { return }
        _ = ShotHelperClient.send(.quit, seconds: 1)
        if p.isRunning { p.terminate() }
        Log.info("shot", "stopped pid \(p.processIdentifier)")
    }

    private func writeConfig(_ config: Config) {
        let text = ShotHelper.configToml(config.shotSections)
        let url = Self.configURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? String(contentsOf: url, encoding: .utf8)) != text { try? text.write(to: url, atomically: true, encoding: .utf8) }
    }

    private func launch() {
        let bin = Self.binaryURL
        guard FileManager.default.isExecutableFile(atPath: bin.path) else {
            gaveUp = true
            Log.error("shot", "lens-shot is missing at \(bin.path): rebuild with make")
            return
        }
        // A helper left by a Lens that crashed still holds the socket and the lock: ask it to go first.
        if ShotHelperClient.state() != nil {
            _ = ShotHelperClient.send(.quit)
            for _ in 0..<20 where ShotHelperClient.state() != nil { Thread.sleep(forTimeInterval: 0.05) }
        }
        let p = Process()
        p.executableURL = bin
        p.arguments = ["--config", Self.configURL.path]
        var env = ProcessInfo.processInfo.environment
        env["LENS_VERSION"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] done in
            let status = done.terminationStatus, reason = done.terminationReason, pid = done.processIdentifier
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.exited(pid: pid, status: status, signaled: reason == .uncaughtSignal) } }
        }
        do {
            try p.run()
            process = p
            startedAt = Date()
            Log.info("shot", "started lens-shot pid \(p.processIdentifier)")
        } catch {
            Log.error("shot", "could not start \(bin.path): \(error)")
            exited(pid: 0, status: -1, signaled: false)
        }
    }

    private func exited(pid: Int32, status: Int32, signaled: Bool) {
        if pid != 0, pid != process?.processIdentifier { return }   // an older helper's exit
        process = nil
        if stopping { return }
        if let t = startedAt, Date().timeIntervalSince(t) >= ShotHelper.stableSeconds { exits = 0 }
        exits += 1
        Log.error("shot", "lens-shot pid \(pid) exited (\(signaled ? "signal" : "status") \(status)), exit #\(exits) in a row")
        guard let delay = ShotHelper.restartDelay(afterExit: exits) else {
            gaveUp = true
            Log.error("shot", ShotHelper.gaveUpMessage)
            return
        }
        Log.info("shot", "restarting in \(Int(delay)) s")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.stopping, !self.isRunning else { return }
            self.launch()
        }
    }
}
