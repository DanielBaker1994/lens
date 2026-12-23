import Foundation

/// Plain data + text formatting for `Lens doctor` (the live checks are in the app's Doctor.swift).
/// Usage: `print(DoctorReport.formatText(report))`
/// What `Lens doctor` says about Recent Files: the saved list and its rules (the CLI is not the app, so it cannot see the watcher).
public struct RecentStatus: Encodable, Sendable, Equatable {
    public var storePath: String
    public var storeExists: Bool
    public var entries: Int
    public var ownIgnoreRules: Int
    public var days: Int
    /// nil = this process does not run the watcher (the CLI)
    public var watching: Bool?
    /// files the 5-minute Spotlight cross-check found that the watcher had missed (since the first run; nil = never saved)
    public var misses: Int?
    /// `[recent] include` entries
    public var includes: Int = 0
    public init(storePath: String, storeExists: Bool, entries: Int, ownIgnoreRules: Int, days: Int, watching: Bool? = nil, misses: Int? = nil, includes: Int = 0) {
        self.storePath = storePath; self.storeExists = storeExists; self.entries = entries
        self.ownIgnoreRules = ownIgnoreRules; self.days = days; self.watching = watching; self.misses = misses; self.includes = includes
    }
    public var doctorLine: (mark: String, text: String) {
        if watching == false { return ("!!", "the file watcher is not running: Recent Files stays empty") }
        let rules = ownIgnoreRules == 0 ? "default ignore rules" : "default + \(ownIgnoreRules) own ignore rule\(ownIgnoreRules == 1 ? "" : "s") ([recent] ignore)"
        guard storeExists else { return ("--", "no \(storePath) yet (the app writes it a few seconds after files change); \(rules), last \(days) days") }
        let inc = includes == 0 ? "" : ", \(includes) [recent] include"
        let miss = misses.map { m in m == 0 ? "; Spotlight cross-check: 0 misses" : "; Spotlight cross-check: \(m) miss\(m == 1 ? "" : "es") (files the watcher had not seen, now added; see lens.log)" } ?? ""
        return (misses ?? 0) > 0 && watching != false
            ? ("!!", "\(entries) file\(entries == 1 ? "" : "s") in \(storePath); \(rules)\(inc), last \(days) days\(watching == true ? "; watching ~, cloud folders, /private/tmp" : "")\(miss)")
            : ("ok", "\(entries) file\(entries == 1 ? "" : "s") in \(storePath); \(rules)\(inc), last \(days) days\(watching == true ? "; watching ~, cloud folders, /private/tmp" : "")\(miss)")
    }
}

/// What `Lens doctor` says about Recent Screenshots: the screenshot history folder it lists.
public struct ShotHistoryStatus: Encodable, Sendable, Equatable {
    public var folder: String
    public var exists: Bool
    public var count: Int
    public init(folder: String, exists: Bool, count: Int) { self.folder = folder; self.exists = exists; self.count = count }
    public var doctorLine: (mark: String, text: String) {
        guard exists else { return ("--", "\(folder) does not exist yet (the first Hyper+X screenshot creates it); Recent Screenshots is empty") }
        return ("ok", "\(count) picture\(count == 1 ? "" : "s") in \(folder) (Recent Screenshots lists the newest \(ShotList.limit))")
    }
}

public struct DoctorReport: Encodable, Sendable, Equatable {
    public struct Benchmark: Encodable, Sendable, Equatable {
        public var seconds: Double
        public var passed: Bool
        public var detail: String
        public init(seconds: Double, passed: Bool, detail: String) {
            self.seconds = seconds; self.passed = passed; self.detail = detail
        }
    }
    public struct AI: Encodable, Sendable, Equatable {
        public var usable: Bool
        public var status: String
        public var benchmark: Benchmark?
        public init(usable: Bool, status: String, benchmark: Benchmark? = nil) {
            self.usable = usable; self.status = status; self.benchmark = benchmark
        }
    }
    public struct Settings: Encodable, Sendable, Equatable {
        public var exists: Bool
        public var actionCount: Int
        public var errors: [String]
        public init(exists: Bool, actionCount: Int, errors: [String] = []) {
            self.exists = exists; self.actionCount = actionCount; self.errors = errors
        }
    }
    public struct SSH: Encodable, Sendable, Equatable {
        public var iniExists: Bool
        public var iniHosts: Int
        public var iniFolders: Int
        public var sshConfigHosts: Int
        /// ssh.ini `[rc]` lines, and the rc files they name that are missing from the rc folder
        public var rcRules: Int
        public var rcMissing: [String]
        /// ssh.ini `[pam]` pattern lines (servers that log in with a typed password: need sshpass)
        public var pamRules: Int
        public var sshpassPath: String?
        /// SCP lines: paths Lens remembers copying (Remote path history) and on how many servers
        public var copiedPaths: Int
        public var copiedServers: Int
        /// ssh.ini `[run]` lines (typed after login) and a `prompt =` regex other than the default (nil = default)
        public var runRules: Int
        public var runPrompt: String?
        /// ssh.ini `[ssh]` lines (extra ssh options), and the refused ones (`patterns: problem`): such a line is not used
        public var sshRules: Int
        public var sshBad: [String]
        public init(iniExists: Bool, iniHosts: Int, iniFolders: Int, sshConfigHosts: Int,
                    rcRules: Int = 0, rcMissing: [String] = [], pamRules: Int = 0, sshpassPath: String? = nil,
                    copiedPaths: Int = 0, copiedServers: Int = 0,
                    runRules: Int = 0, runPrompt: String? = nil, sshRules: Int = 0, sshBad: [String] = []) {
            self.iniExists = iniExists; self.iniHosts = iniHosts; self.iniFolders = iniFolders; self.sshConfigHosts = sshConfigHosts
            self.rcRules = rcRules; self.rcMissing = rcMissing; self.pamRules = pamRules; self.sshpassPath = sshpassPath
            self.copiedPaths = copiedPaths; self.copiedServers = copiedServers
            self.runRules = runRules; self.runPrompt = runPrompt; self.sshRules = sshRules; self.sshBad = sshBad
        }
    }

    public var accessibility: Bool
    /// What the running app says about all four permissions (nil = not asked, or the app is not running: see `appRunning`).
    public var permissions: PermissionSnapshot?
    /// false = `Lens doctor` found no running Lens, so no permission state is known (the terminal's own grants are not Lens's).
    public var appRunning: Bool = true
    public var ai: AI
    public var mdgenPath: String?
    public var rexPath: String?
    /// the Rex server answered `rex whoami` (nil = not checked, or Rex not found)
    public var rexServer: Bool?
    public var settings: Settings
    public var dictionaryWords: Int
    public var ssh: SSH
    public var hotkey: String
    /// one line per `[hotkeys]` key that cannot be used (bad spec, same key twice)
    public var hotkeyProblems: [String] = []
    /// Lens global keys that equal a macOS shortcut (`SystemShortcuts.clashes`) and how many keys the `⌘/` sheet lists
    public var hotkeyClashes: [String] = []
    public var keyCount: Int = 0
    /// an old `hotkey = …` / `[hotkeys] here = …` line is still in the config file (ignored)
    public var retiredHotkeyLine = false
    /// Lens's version and where the log is (`Lens logs` prints it too); nil = not checked
    public var version: String?
    public var logPath: String?
    /// where Grammar fast's prompt comes from: the user's file path, or nil = the built-in default
    public var grammarPromptFile: String?
    /// `[theme] photo` as set, and why it is not used (nil = fine; `PhotoBackgrounds.problem`)
    public var photoSetting: String?
    public var photoProblem: String?
    /// Create File / Format Text / Find Window: which helpers are on this Mac (`jq`, `xmllint`)
    public var toolJQ: Bool?
    public var toolXmllint: Bool?
    /// the Screenshot helper (lens-shot) as the CLI sees it (nil = not checked)
    public var shotHelper: ShotHelper.Status?
    /// The Recent Files list (nil = not checked)
    public var recent: RecentStatus?
    /// The Recent Screenshots folder (nil = not checked)
    public var shotHistory: ShotHistoryStatus?
    /// `claude` on PATH (Grammar fast runs `claude -p`)
    public var claudePath: String?
    /// LENS_GRAMMAR_AGENT test stub in effect
    public var grammarStub: String?

    /// How Grammar fast will run: the stub, `claude -p` headless, or not at all.
    public var grammarWay: (mark: String, text: String) {
        if let s = grammarStub { return ("--", "test stub “\(s)” (LENS_GRAMMAR_AGENT)") }
        if let c = claudePath { return ("ok", "claude -p headless (\(c))") }
        return ("!!", "needs claude on PATH")
    }

    public init(accessibility: Bool, ai: AI, mdgenPath: String?, rexPath: String?, settings: Settings,
                dictionaryWords: Int, ssh: SSH, hotkey: String) {
        self.accessibility = accessibility; self.ai = ai; self.mdgenPath = mdgenPath; self.rexPath = rexPath
        self.settings = settings; self.dictionaryWords = dictionaryWords; self.ssh = ssh; self.hotkey = hotkey
    }

    public var haikuReady: Bool { mdgenPath != nil && rexPath != nil }

    /// One line per check: `ok`/`!!`/`--` marker, label, detail.
    public static func formatText(_ r: DoctorReport) -> String {
        var out: [String] = []
        func line(_ mark: String, _ label: String, _ detail: String) { out.append("\(mark) \(label.padding(toLength: max(14, label.count), withPad: " ", startingAt: 0)) \(detail)") }
        if let v = r.version { line("ok", "Version", v) }
        if let l = r.logPath { line("ok", "Log", l + " (Lens logs; the menu bar's View Logs…)") }
        if let p = r.permissions {
            for l in PermissionWalk.lines(p) { line(l.mark, l.label, l.text) }
        } else if !r.appRunning {
            line("!!", "Permissions", PermissionWalk.notRunningDoctor)
        } else {
            line(r.accessibility ? "ok" : "!!", "Accessibility", r.accessibility ? "granted" : "not granted (run: Lens permissions)")
        }
        line(r.ai.usable ? "ok" : "--", "Apple AI", r.ai.status)
        if let b = r.ai.benchmark {
            line(b.passed ? "ok" : "!!", "AI benchmark", String(format: "%.2fs, %@: %@", b.seconds, b.passed ? "pass" : "FAIL", b.detail))
        }
        if r.haikuReady {
            line("ok", "Haiku", "mdgen \(r.mdgenPath ?? "") + rex \(r.rexPath ?? "")")
        } else {
            var missing: [String] = []
            if r.mdgenPath == nil { missing.append("mdgen") }
            if r.rexPath == nil { missing.append("rex") }
            line("--", "Haiku", "Haiku writing actions need \(missing.joined(separator: " + ")) on PATH (not found)")
        }
        if let rex = r.rexPath {
            let up = r.rexServer
            line(up == false ? "--" : "ok", "Rex", "\(rex)" + (up == true ? ", server answering" : up == false ? ", server not answering (it starts with Rex.app)" : ""))
        } else {
            line("--", "Rex", "not found: SSH to server…, Pane Shot and the terminal's folder need Rex.app (rex on PATH or in the app)")
        }
        let s = r.settings
        if s.exists {   // a config file is optional: no file, no line
            if s.errors.isEmpty {
                line("ok", "Config file", "\(s.actionCount) actions")
            } else {
                line("!!", "Config file", "\(s.actionCount) actions, \(s.errors.count) error(s)")
                for e in s.errors { out.append("     \(e)") }
            }
        }
        line("ok", "Dictionary", "\(r.dictionaryWords) word\(r.dictionaryWords == 1 ? "" : "s")")
        line("ok", "SSH", "\(r.ssh.iniHosts) ssh.ini host(s), \(r.ssh.iniFolders) folder(s), \(r.ssh.sshConfigHosts) in ~/.ssh/config" + (r.ssh.iniExists ? "" : " (no ssh.ini yet)"))
        // SSH to server… (terminals): Rex makes the session; [pam] servers need sshpass; [rc] files must exist
        let x = r.ssh
        let rcText = x.rcRules == 0 ? "no [rc] rules (plain ssh)" : "\(x.rcRules) [rc] rule(s)" + (x.rcMissing.isEmpty ? "" : ", missing in rc/: \(x.rcMissing.joined(separator: ", "))")
        let pamText = x.pamRules == 0 ? "" : ", \(x.pamRules) [pam] line(s)" + (x.sshpassPath == nil ? " but sshpass is not on PATH" : " (sshpass \(x.sshpassPath!))")
        // [run]: typed into each pane after the prompt; [ssh]: extra options, a line with a bare word is refused
        let runText = x.runRules == 0 ? "" : ", \(x.runRules) [run] rule(s)" + (x.runPrompt.map { " (prompt \($0))" } ?? "")
        let sshText = x.sshRules == 0 ? "" : ", \(x.sshRules) [ssh] rule(s)" + (x.sshBad.isEmpty ? "" : ", \(x.sshBad.count) refused")
        let spaceOK = r.rexPath != nil && x.rcMissing.isEmpty && (x.pamRules == 0 || x.sshpassPath != nil) && x.sshBad.isEmpty
        line(spaceOK ? "ok" : "--", "SSH spaces", (r.rexPath == nil ? "needs rex (Rex.app) installed; " : "") + rcText + pamText + runText + sshText)
        for bad in x.sshBad { out.append("     [ssh] \(bad) (this line is not used)") }
        // SCP remote → local / SCP local → remote (terminals, Finder): Remote path completes from this history only
        let scpPam = x.pamRules > 0 && x.sshpassPath == nil
        line(scpPam ? "--" : "ok", "SCP lines", (x.copiedPaths == 0 ? "no copied paths yet (Remote path ⌃Y lists them once you copy)"
            : "\(x.copiedPaths) copied path\(x.copiedPaths == 1 ? "" : "s") on \(x.copiedServers) server\(x.copiedServers == 1 ? "" : "s")")
            + (scpPam ? "; [pam] servers need sshpass on PATH" : ""))
        let g = r.grammarWay
        line(g.mark, "Grammar fast", g.text)
        line("ok", "Grammar thread", "Outlook / Outlook Web: Thread context reads the quoted chain or the reading pane (⌘T; Sonnet · Haiku; never attachments); desktop Outlook untested")
        line("ok", "Grammar prompt", r.grammarPromptFile.map { "\($0) (your copy; delete it to restore the built-in default)" } ?? "built-in default (Edit Grammar Prompt… makes your own copy)")
        line(r.hotkey == "none" ? "--" : "ok", "Hotkeys", r.hotkey)
        for p in r.hotkeyProblems { line("!!", "Hotkey", p) }
        for c in r.hotkeyClashes { line("!!", "Hotkey", c) }
        if r.retiredHotkeyLine { line("--", "Hotkey", "no longer used: Hyper+S opens Lens; delete the line (`hotkey = …` / `here = …`) from your config file") }
        if let ph = r.photoSetting { line(r.photoProblem == nil ? "ok" : "!!", "Photo", r.photoProblem ?? ph) }
        if r.keyCount > 0 { line("ok", "Keys", "\(r.keyCount) keys on the ⌘/ sheet (Hyper+/: all; `Lens keys` or `Lens keys --json` prints them)") }
        if let rc = r.recent { let d = rc.doctorLine; line(d.mark, "Recent Files", d.text) }
        if let sh = r.shotHistory { let d = sh.doctorLine; line(d.mark, "Recent Screenshots", d.text) }
        if let h = r.shotHelper {
            let d = h.doctorLine
            line(d.mark, "Screenshot helper", d.text)
        }
        if let jq = r.toolJQ, let xmllint = r.toolXmllint {
            line(xmllint ? "ok" : "--", "Tools", "Create File, Format Text (Pretty Print · Table · To Grep · To SQL), Find Window are built in; Pretty Print uses \(jq ? "jq" : "Foundation (jq not found)") for JSON and \(xmllint ? "xmllint" : "nothing (xmllint not found)") for XML")
        }
        return out.joined(separator: "\n")
    }
}
