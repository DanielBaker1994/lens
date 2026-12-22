import AppKit
import LensCore

// Lens: app-aware popup. No arguments = the menu bar app.
//   Lens probe [--delay N] [--no-mouse] [--at X,Y] [--app ID] [--json]  what Lens sees in the app in front
//   Lens items [--delay N]                                     the palette rows it would show there
//   Lens run ID [--entity V] [--pick V] [--input V] [--delay N] [--apply]   run one action there; --apply pastes back
//   Lens show                                                  toggle the popup of the running app
//   Lens jobs [--json]                                         background jobs and recent activity (history)
//   Lens activity                                              open the running app's Activity panel
//   Lens keys [--json]                                         every Lens key, as the ⌘/ and Hyper+/ sheets list them
//   Lens doctor [--bench] [--json]                             check permissions, Apple FM, tools, settings & SSH
//   Lens check-ai [--bench]                                    is Apple FM usable (exit 0/1); --bench adds warm latency
//   Lens servers                                               hosts from ~/.ssh/config (MRU first)
//   Lens sets [open NAME | attach NAME | zip NAME [--folders] [--to FILE] | upload NAME --to HOST:/path]  file sets: list, window, palette, zip, upload
//   Lens ssh-space HOST [PANES] [--run "CMD | CMD"] [--password]  SSH to server…: a Rex session, PANES blocks stacked, then run
//   Lens ssh HOST [--handoff ID]                               what each pane runs (rc file, [pam] password via the app)
//   Lens permissions [--wait]                                  the running app asks for every missing permission, one at a time
//   Lens version                                               version and commit (also --version, -v)

let usage = """
Lens: app-aware popup (~/external/lens/settings.toml). No arguments = the menu bar app.
  Lens probe [--delay N] [--no-mouse] [--at X,Y] [--app BUNDLE_ID] [--json]
  Lens items [--delay N]
  Lens run ID [--entity V] [--pick V] [--input V] [--delay N] [--apply] [--live]
  Lens show
  Lens jobs [--json]                                     (background jobs + recent activity)
  Lens activity                                          (open the Activity panel of the running app)
  Lens keys [--json]                                     (every Lens key, as the ⌘/ and Hyper+/ sheets list them)
  Lens doctor [--bench] [--json]                         (diagnostics: permissions, Apple FM, tools, config, SSH)
  Lens servers                                           (hosts from ~/.ssh/config, MRU first)
  Lens sets [open NAME | attach NAME | zip NAME [--folders] [--to FILE] | upload NAME --to HOST:/path]  (file sets: list, window, palette over the front app, zip, upload; a [pam] password from stdin)
  Lens check-ai [--bench]                                (report Apple on-device Foundation Models status)
  Lens ssh-space HOST [PANES] [--run "CMD | CMD"] [--password]  (SSH to server…: Rex session HOST, PANES blocks stacked, 1–8, default 2;
                                                          a [pam] server's password (any server's with --password) is read from stdin, no echo; --run is typed
                                                          into the panes once the prompt shows, ` | ` = per pane, "" = nothing;
                                                          default: the server's [run] line in ssh.ini)
  Lens ssh HOST [--handoff ID]                           (ssh with the server's [ssh] options and [rc] file; --handoff: the [pam] password from Lens)
  Lens logs [--tail N] [--open]                          (the log file path(s); --tail: the last N lines; --open: the View Logs window)
  Lens permissions [--wait]                              (the running app asks for Accessibility, Screen Recording, Chrome Automation, Full Disk Access, one at a time)
  Lens version                                           (also --version, -v: "Lens 1.0.N (sha)")
"""

// ssh runs Lens as its SSH_ASKPASS (passphrase / PIN / touch prompts for scp started from Lens)
if AskPass.isAskPass { AskPass.run(prompt: CommandLine.arguments.dropFirst().joined(separator: " ")) }

var args = Array(CommandLine.arguments.dropFirst())

@MainActor
func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}

@MainActor
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}

@MainActor
func captureForCLI(mouse: Bool, config: Config? = nil) async -> AppContext {
    if let d = option("--delay").flatMap(Double.init) { try? await Task.sleep(for: .seconds(d)) }
    if let id = option("--app") {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { print("\(id) is not running"); exit(1) }
        ContextCapture.probeApp = app
    }
    if let at = option("--at") {
        let xy = at.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        if xy.count == 2 { ContextCapture.probePoint = CGPoint(x: xy[0], y: xy[1]) }
    }
    let cfg = config ?? Config.load()
    var ctx = ContextCapture.capture(mouse: mouse, config: cfg)
    if mouse { let p = ContextCapture.probePoint ?? ContextCapture.mousePoint(); ctx.notes.append("mouse at \(Int(p.x)),\(Int(p.y))") }
    if DefaultActions.terminalIDs.contains(ctx.bundleID) {
        ctx = await ContextCapture.enrichTerminal(ctx, env: cfg.environment)
    }
    return ctx
}

/// Runs one action from the CLI; `live`: its output streams to stderr as it arrives (what Activity shows, e.g. scp's meter).
@MainActor
func performForCLI(_ item: PaletteItem, ctx: AppContext, config: Config, pick: PickOption?, pick2: PickOption?,
                   input: String?, live: Bool) async -> Executor.Outcome {
    var sink: (@Sendable (String) -> Void)?
    if live { sink = { (chunk: String) in FileHandle.standardError.write(Data(chunk.utf8)) } }
    return await JobOutput.$sink.withValue(sink) {
        await Executor.perform(item, ctx: ctx, config: config, pick: pick, pick2: pick2, input: input)
    }
}

func printJSON<T: Encodable>(_ v: T) {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    if let d = try? enc.encode(v) { print(String(decoding: d, as: UTF8.self)) }
}

switch args.first {
case "probe":
    args.removeFirst()
    let json = flag("--json"), noMouse = flag("--no-mouse")
    let ctx = await captureForCLI(mouse: !noMouse)
    if json { printJSON(ctx) } else {
        print(ctx.summary)
        print("  header    \(ctx.headerSummary)")
        print("  app       \(ctx.bundleID) pid \(ctx.pid)  ax=\(ctx.axTrusted) web=\(ctx.webAX ?? "-")")
        print("  window    \(ctx.windowTitle ?? "-")")
        print("  url       \(ctx.url ?? "-")")
        print("  focused   \(ctx.focusedRole ?? "-") editable=\(ctx.focusedEditable) chars=\(ctx.fieldLength.map(String.init) ?? "-")\(ctx.hasQuotedThread ? " reply" : "")\(ctx.clipboardHasMarkdown ? " clipboard=markdown" : "")")
        print("  selection \(ctx.selection.map { AppContext.short($0.replacingOccurrences(of: "\n", with: "⏎"), 70) } ?? "-") (reliable=\(ctx.selectionReliable))")
        print("  mouse     [\(ctx.underMouseSource ?? "-")] \(ctx.underMouse.map { AppContext.short($0.replacingOccurrences(of: "\n", with: "⏎"), 70) } ?? "-")")
        if ctx.terminalCwd != nil || ctx.terminalSSHHost != nil {
            print("  terminal  cwd=\(ctx.terminalCwd ?? "-") ssh=\(ctx.terminalSSHHost ?? "-")")
        }
        if ctx.bundleID == "com.apple.finder" {
            print("  files     \(ctx.selectedFiles.isEmpty ? "-" : ctx.selectedFiles.joined(separator: "  ")) (reliable=\(ctx.selectedFilesReliable))")
        }
        print("  entities  \(ctx.entities.map { "\($0.kind.rawValue):\($0.value)" }.joined(separator: "  "))")
        for n in ctx.notes { print("  note      \(n)") }
    }
case "jobs":
    args.removeFirst()
    let store = JobCenter.savedStore()
    if flag("--json") {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        if let d = try? enc.encode(store.records) { print(String(decoding: d, as: UTF8.self)) }
    } else if store.records.isEmpty {
        print("no activity yet (\(JobCenter.file.path))")
    } else {
        for r in store.records {
            let p = r.progress.map { "  \($0.summary)" } ?? ""
            let when = r.started.formatted(date: .abbreviated, time: .shortened)
            print("\(r.state.rawValue.padding(toLength: 11, withPad: " ", startingAt: 0)) \(when)  \(JobRecord.elapsed(r.duration()).padding(toLength: 10, withPad: " ", startingAt: 0)) \(r.title)\(p)")
            if let m = r.message, !m.isEmpty, r.state != .running { print("            \(m.replacingOccurrences(of: "\n", with: " · "))") }
        }
    }
case "activity":
    DistributedNotificationCenter.default().postNotificationName(LensApp.showActivityNotification, object: nil, userInfo: nil, deliverImmediately: true)
case "items":
    args.removeFirst()
    let ctx = await captureForCLI(mouse: true)
    print(ctx.headerSummary)
    for item in ActionMatcher.items(Config.load().actions, for: ctx) {
        print("  \(String(format: "%2d", item.score))  \(item.action.id.padding(toLength: 22, withPad: " ", startingAt: 0)) \(item.title)")
    }
case "run":
    args.removeFirst()
    let apply = flag("--apply")
    let live = flag("--live")
    let entity = option("--entity")
    let pickArg = option("--pick"), pick2Arg = option("--pick2"), inputArg = option("--input")
    guard let id = args.first else { print(usage); exit(2) }
    let config = Config.load()
    var ctx = await captureForCLI(mouse: true, config: config)
    if let entity, !ctx.entities.contains(where: { $0.value == entity }) {
        let detected = Entities.detect(entity)
        ctx.entities = (detected.isEmpty ? [Entity(.path, entity)] : detected) + ctx.entities
    }
    let items = ActionMatcher.items(config.actions, for: ctx).filter { $0.action.id == id }
    guard let item = items.first(where: { entity == nil || $0.entity?.value == entity }) ?? items.first else {
        print("no action '\(id)' fits here: \(ctx.summary)")
        exit(1)
    }
    // pick steps: --pick / --pick2 take a value or a title; without one, print the choices
    func resolve(_ spec: String?, _ arg: String?, first: PickOption?) async -> PickOption? {
        guard let spec else { return nil }
        let opts = (try? await PickSources.options(spec, config: config, ctx: ctx, pick: first)) ?? []
        if let arg, let hit = opts.first(where: { $0.value == arg || $0.title == arg || $0.title.hasPrefix(arg) }) { return hit }
        if let arg { return PickOption(title: arg) }
        print("\(id) needs a choice for \(spec):"); for o in opts { print("  \(o.title)\t\(o.value)") }
        exit(2)
    }
    let p1 = await resolve(item.action.pick, pickArg, first: nil)
    let p2 = await resolve(item.action.pick2, pick2Arg, first: p1)
    // upload destination: without --input, print the folders the popup offers for that host
    if item.action.run == "lens:scp-up", inputArg == nil, let host = p1?.value {
        print("\(id) needs a destination folder on \(host) (--input PATH); the popup offers:")
        for d in History.shared.dirSuggestions(for: host) { print("  \(d)") }
        exit(2)
    }
    let out = await performForCLI(item, ctx: ctx, config: config, pick: p1, pick2: p2,
                                  input: inputArg ?? (item.action.ask != nil ? item.action.askDefault : nil), live: live)
    switch out {
    case .done(let msg, _): print(msg ?? "done")
    case .failed(let msg): print(msg); exit(1)
    case .result(let text, let note, let safetyWarning, _, let html, let r):
        if let safetyWarning { print("warning: \(safetyWarning)") }
        if !note.isEmpty { print("note: \(note)") }
        print(text)
        if let r, apply {
            NSRunningApplication(processIdentifier: ctx.pid)?.activate()
            try? await Task.sleep(for: .milliseconds(150))
            if let reason = Executor.prePasteCheck(pid: ctx.pid, replace: r, app: ctx.bundleID, appName: ctx.appName) {
                print("(\(reason))"); exit(1)
            }
            if let range = r.range, !ContextCapture.select(range, pid: ctx.pid) {
                print("(could not select only your message: nothing pasted)"); exit(1)
            }
            let pasted = await TextIO.paste(text, selectAll: r.selectAll, html: html ?? r.html, expectedPID: ctx.pid)
            guard pasted else { print("(target app was not in front: nothing pasted)"); exit(1) }
            print("(pasted back into \(ctx.appName)\(r.range != nil ? ", your message only" : "")\((html ?? r.html) != nil ? ", Outlook HTML" : ""))")
        }
    }
case "permissions":
    args.removeFirst()
    // the running app asks macOS (so the prompts and the Settings lists show Lens itself, not the terminal), one permission at a time
    guard PermissionsCLI.appRunning() else { print(PermissionWalk.text(nil)); exit(1) }
    guard var snap = await PermissionsCLI.ask(LensApp.permissionsNotification) else {
        print("Lens is running but did not answer: see \(Log.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))"); exit(1)
    }
    print(PermissionWalk.text(snap))
    if flag("--wait") {   // follow the walk until it ends
        var shown = PermissionWalk.text(snap)
        while snap.walking {
            try? await Task.sleep(for: .seconds(1))
            guard let s = PermissionsCLI.read() else { continue }
            snap = s
            let t = PermissionWalk.text(snap)
            if t != shown { print("---\n" + t); shown = t }
        }
    }
    exit(0)
case "doctor":
    args.removeFirst()
    let bench = flag("--bench")
    let json = flag("--json")
    // Accessibility, Screen Recording, Automation and Full Disk Access are the running app's, not this terminal's
    let running = PermissionsCLI.appRunning()
    let perms = running ? await PermissionsCLI.ask(LensApp.permissionsStateNotification, seconds: 5) : nil
    var report = await Doctor.run(config: Config.load(), benchmarkAI: bench)
    report.permissions = perms
    report.appRunning = running
    report.accessibility = perms?.status(.accessibility) == .granted
    if json { printJSON(report) } else { print(Doctor.formatText(report)) }
    exit(report.accessibility ? 0 : 1)
case "logs":
    args.removeFirst()
    let tail = option("--tail").flatMap { Int($0) }
    if flag("--open") {
        DistributedNotificationCenter.default().postNotificationName(LensApp.logsNotification, object: nil, userInfo: nil, deliverImmediately: true)
    }
    print(Log.paths().map(\.path).joined(separator: "\n"))
    if let n = tail { print(Log.tail(lines: n)) }
case "keys":   // every Lens key, from the one table the ⌘/ sheet uses (--json for scripts)
    let rows = LensKeys.everything(plan: Config.load().hotkeys)
    print(flag("--json") ? LensKeys.json(rows) : LensKeys.text(rows))
case "servers":
    for h in History.shared.sshHosts() { print(h) }
case "ssh-space":
    exit(await SSHSpaces.cliSpace(Array(args.dropFirst())))
case "ssh":
    exit(SSHSpaces.cliSSH(Array(args.dropFirst())))
case "pam-run":   // internal: a transfer's ssh connection to a [pam] server, the password from the handoff socket
    exit(SSHSpaces.cliPamRun(Array(args.dropFirst())))
case "sets":
    args.removeFirst()
    let lib = FileSetLibrary.shared
    switch args.first {
    case "open", "attach":
        // open: the File Sets window; attach: the set's files in the palette over the app in front (drag them into it)
        DistributedNotificationCenter.default().postNotificationName(LensApp.openFileSetNotification, object: nil,
            userInfo: ["name": args.dropFirst().joined(separator: " "), "palette": args.first == "attach" ? "1" : "0"], deliverImmediately: true)
    case "zip":
        args.removeFirst()
        let folders = flag("--folders")
        let to = option("--to")
        guard let name = args.first, let set = lib.set(named: args.joined(separator: " ")) ?? lib.set(named: name) else {
            print("Lens sets zip NAME [--folders] [--to FILE]: no such set"); exit(2)
        }
        let dest = to.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? FileSetLibrary.zipDestination(for: set.name)
        do {
            let skipped = try await FileSetLibrary.zip(set.items, layout: folders ? .folders : .flat, to: dest)
            print(dest.path)
            for s in skipped { print("left out: \(s.host.map { "\($0):" } ?? "")\(s.path)") }
        } catch {
            print("zip failed: \(error.localizedDescription)"); exit(1)
        }
    case "upload":
        // the set's files (missing / server ones left out) into HOST:/path; the folder is made first (mkdir -p).
        // A [pam] server's password is read from stdin (no echo), handed to sshpass through Lens's socket.
        args.removeFirst()
        let to = option("--to")
        let words = args.prefix { !$0.hasPrefix("--") }
        guard let set = lib.set(named: words.joined(separator: " ")), let to, let colon = to.firstIndex(of: ":"),
              SSHSpace.isValidHost(String(to[..<colon])) else {
            print("Lens sets upload NAME --to HOST:/path   (no such set, or no HOST:/path)"); exit(2)
        }
        let host = String(to[..<colon])
        let dest = String(to[to.index(after: colon)...]).isEmpty ? "~" : String(to[to.index(after: colon)...])
        let paths = FileSetActions.urls(set.items).map(\.path)
        let left = set.items.count - paths.count
        guard !paths.isEmpty else { print("Nothing to upload: the files of \(set.name) are missing or on a server"); exit(1) }
        let config = Config.load()
        if SSHSpaces.rules.isPAM(host), await !Executor.connectionOpen(host: host, env: config.environment) {
            guard var secret = SSHSpaces.readSecret(prompt: "Password for \(host): ") else { print("no password given"); exit(1) }
            let server: HandoffServer
            do { server = try HandoffServer(store: HandoffStore(), folder: SSHSpaces.handoffFolder); server.start() }
            catch { HandoffStore.zero(&secret); print("password handoff: \(error)"); exit(1) }
            let id = server.store.issue(secret, uses: 1)
            HandoffStore.zero(&secret)
            let err = await Executor.openPAMConnection(host: host, handoff: id, env: config.environment)
            server.stop()
            if let err { print(err); exit(1) }
        }
        let ctx = await captureForCLI(mouse: false, config: config)
        let out = await Executor.upload(host: host, sources: paths, dest: dest, mkdir: true, config: config, ctx: ctx)
        if left > 0 { print("left out: \(left) missing or on a server") }
        switch out {
        case .failed(let m): print(m); exit(1)
        case .result(let text, _, _, _, _, _): print(text)
        case .done(let m, _): print(m ?? "done")
        default: print("done")
        }
    default:
        if lib.sets.isEmpty { print("No file sets (\(FileSetLibrary.url.path))") }
        for s in lib.sets {
            print(s.name)
            for it in s.items {
                print("  \(FileSetLibrary.exists(it) ? " " : "✕") \(it.host.map { "\($0):" } ?? "")\(it.path)")
            }
        }
    }
case "check-ai":
    args.removeFirst()
    let bench = flag("--bench")
    let config = Config.load()
    let st = LocalAI.status(config: config)
    print(st.summary)
    if bench {
        if st.isUsable {
            let b = await Doctor.benchmarkWarm(config: config)
            print("Apple FM warm benchmark: \(String(format: "%.1f", b.seconds))s · \(b.passed ? "pass" : "FAIL") · \(b.detail)")
        } else {
            print("Apple FM warm benchmark: skipped (unavailable)")
        }
    }
    exit(st.isUsable ? 0 : 1)
case "dev-choose":   // test hook: pick an option / answer the ask step in the running app (LENS_DEV=1)
    DistributedNotificationCenter.default().postNotificationName(LensApp.devChooseNotification, object: nil,
        userInfo: ["text": args.dropFirst().joined(separator: " ")], deliverImmediately: true)
case "dev-cancel":   // test hook: cancel every running job in the running app, as Activity's Cancel does (LENS_DEV=1)
    DistributedNotificationCenter.default().postNotificationName(LensApp.devCancelNotification, object: nil, userInfo: nil, deliverImmediately: true)
case "dev-open-ready":   // test hook: open the newest ready result, as Activity's Open result does (LENS_DEV=1)
    DistributedNotificationCenter.default().postNotificationName(LensApp.devOpenReadyNotification, object: nil, userInfo: nil, deliverImmediately: true)
case "dev-accept":   // test hook: press Replace on the preview showing in the running app (LENS_DEV=1)
    DistributedNotificationCenter.default().postNotificationName(LensApp.devAcceptNotification, object: nil, userInfo: nil, deliverImmediately: true)
case "dev-run":   // test hook: the running app (launched with LENS_DEV=1) runs a row itself, so its keystrokes land
    args.removeFirst()
    let accept = flag("--accept")
    let input = option("--input")
    guard let id = args.first else { print("Lens dev-run ID [--input V] [--accept]"); exit(2) }
    var info: [String: String] = ["id": id, "accept": accept ? "1" : "0"]
    if let input { info["input"] = input }
    DistributedNotificationCenter.default().postNotificationName(LensApp.devRunNotification, object: nil,
        userInfo: info, deliverImmediately: true)
case "show":
    DistributedNotificationCenter.default().postNotificationName(LensApp.showNotification, object: nil, userInfo: nil, deliverImmediately: true)
case "help", "-h", "--help":
    print(usage)
case "version", "--version", "-v":
    print("Lens \(AppVersion.display)")
default:
    let app = NSApplication.shared
    let delegate = LensApp()
    app.delegate = delegate
    app.run()
}
