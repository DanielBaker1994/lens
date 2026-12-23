import Foundation
import LensCore

/// `Lens doctor`: what works on this Mac and what does not, as data (`Report`) plus text.
/// Usage: `let r = await Doctor.run(config: .load(), benchmarkAI: true); print(Doctor.formatText(r))`
@MainActor
enum Doctor {
    typealias Report = DoctorReport

    static func run(config: Config, benchmarkAI: Bool = false) async -> Report {
        let status = LocalAI.status(config: config)
        var benchmark: Report.Benchmark?
        if benchmarkAI {
            benchmark = status.isUsable ? await benchmarkWarm(config: config)
                : Report.Benchmark(seconds: 0, passed: false, detail: status.summary)
        }

        let fm = FileManager.default
        let settingsExists = fm.fileExists(atPath: Config.url.path)
        let ini = fm.fileExists(atPath: History.serversINI.path)
            ? SSHServersINI.parse((try? String(contentsOf: History.serversINI, encoding: .utf8)) ?? "")
            : SSHServersINI()
        let cfgText = (try? String(contentsOf: History.sshConfig, encoding: .utf8)) ?? ""
        let sshHosts = SSHHosts.list(configText: cfgText, read: { try? String(contentsOfFile: $0, encoding: .utf8) })
            .filter { $0 != "github.com" }
        let dict = DictionaryFile.parse((try? String(contentsOf: PersonalDictionary.fileURL, encoding: .utf8)) ?? "")

        var report = Report(
            accessibility: false,   // main.swift fills in the running app's answer
            ai: .init(usable: status.isUsable, status: status.summary, benchmark: benchmark),
            mdgenPath: Executor.findExecutable("mdgen"),
            rexPath: Executor.findRex(),
            settings: .init(exists: settingsExists, actionCount: config.actions.count, errors: config.errors),
            dictionaryWords: dict.words.count,
            ssh: .init(iniExists: fm.fileExists(atPath: History.serversINI.path), iniHosts: ini.hosts.count,
                       iniFolders: ini.paths.values.reduce(0) { $0 + $1.count }, sshConfigHosts: sshHosts.count,
                       rcRules: ini.rules.rc.count,
                       rcMissing: ini.rules.rc.map(\.file).filter { f in
                           !fm.fileExists(atPath: f.hasPrefix("/") || f.hasPrefix("~") ? (f as NSString).expandingTildeInPath : SSHSpaces.rcFolder.appendingPathComponent(f).path)
                       },
                       pamRules: ini.rules.pam.count, sshpassPath: Executor.findExecutable("sshpass"),
                       copiedPaths: History.shared.store.remoteTransfers.count,
                       copiedServers: Set(History.shared.store.remoteTransfers.map { $0.host.lowercased() }).count,
                       runRules: ini.rules.run.count,
                       runPrompt: ini.rules.promptRegex == SSHRun.defaultPrompt ? nil : ini.rules.promptRegex,
                       sshRules: ini.rules.ssh.count, sshBad: ini.rules.badSSHLines),
            hotkey: config.hotkeys.summary
        )
        report.hotkeyProblems = config.hotkeys.problems
        report.retiredHotkeyLine = config.hasRetiredHotkeyLine
        report.version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        report.logPath = Log.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        report.grammarPromptFile = GrammarPrompt.userFileExists ? GrammarPrompt.userURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") : nil
        report.hotkeyClashes = SystemShortcuts.clashes(config.hotkeys)
        let photo = ThemeStore.current.activePhoto
        switch photo {
        case .off: report.photoSetting = ThemeStore.current.style == .card ? nil : "off (aurora only)"
        case .rotate: report.photoSetting = "rotate (\(PhotoStore.bundledNames.count) bundled photos)"
        case .file(let f): report.photoSetting = f
        }
        report.photoProblem = PhotoBackgrounds.problem(photo, bundled: PhotoStore.bundledNames, customReadable: PhotoStore.readable)
        report.keyCount = LensKeys.everything(plan: config.hotkeys).count
        report.toolJQ = PrettyFormatter.find(["jq"]) != nil
        report.toolXmllint = PrettyFormatter.find(["xmllint"]) != nil
        let state = await Task.detached { ShotHelperClient.state() }.value
        let own = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        report.shotHelper = .init(binaryExists: FileManager.default.isExecutableFile(atPath: ShotHelperService.binaryURL.path),
                                  state: state, ownVersion: own)
        report.recent = recentStatus(config: config)
        let hist = ShotsService.historyDir(config: config)
        report.shotHistory = ShotHistoryStatus(folder: hist.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                                               exists: FileManager.default.fileExists(atPath: hist), count: ShotList.scan(dir: hist, limit: 100_000).count)
        report.claudePath = Executor.findExecutable("claude")
        if let rex = report.rexPath { report.rexServer = await RexCLI.serverAnswers(rex: rex, env: ProcessInfo.processInfo.environment) }
        report.grammarStub = GrammarAgent.stubMode
        return report
    }

    /// The Recent pill: `recent.json` as saved (what the app last wrote) and, inside the app, whether the watcher runs.
    @MainActor static func recentStatus(config: Config) -> RecentStatus {
        let url = RecentService.storeURL
        let data = try? Data(contentsOf: url)
        var l = RecentLedger(home: NSHomeDirectory(), ignore: config.recent.ignoreRules, limit: config.recent.limit)
        if let data { l.load(data, now: Date().timeIntervalSince1970, days: config.recent.days) }
        let inApp = RecentService.shared.watch != nil
        return RecentStatus(storePath: url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), storeExists: data != nil,
                            entries: inApp ? RecentService.shared.entries.count : l.entries(now: Date().timeIntervalSince1970, days: config.recent.days).count,
                            ownIgnoreRules: config.recent.ignore.count, days: config.recent.days, watching: inApp ? RecentService.shared.running : nil,
                            misses: inApp ? (RecentService.shared.watch?.misses ?? l.misses) : l.misses, includes: config.recent.include.count)
    }

    static func formatText(_ report: Report) -> String { DoctorReport.formatText(report) }

    /// Times the retained prewarmed session on a short sentence (a second call would be warm too; one is enough).
    static func benchmarkWarm(config: Config) async -> Report.Benchmark {
        LocalAI.prewarmIfAvailable(config: config)
        try? await Task.sleep(for: .milliseconds(500))
        let input = "Ths is a shrot test sentense with a few mistakes."
        let start = Date()
        let result = await LocalAI.fixGrammar(input, webex: false, config: config)
        let secs = Date().timeIntervalSince(start)
        switch result {
        case .success(let fixed):
            let changed = fixed != input
            return .init(seconds: secs, passed: changed, detail: changed ? "fixed: \(fixed)" : "output unchanged")
        case .failure(let err):
            return .init(seconds: secs, passed: false, detail: "\(err)")
        }
    }
}
