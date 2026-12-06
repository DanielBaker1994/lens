import AppKit
import Darwin
import LensCore

/// Runs one palette item against a context: gathers its input, runs the command, shapes the result.
/// Usage: `let out = await Executor.perform(item, ctx: ctx, config: config)`
@MainActor
enum Executor {
    /// How a result goes back into the app.
    struct Replace: Sendable {
        /// ⌘A first (the whole field)
        var selectAll = false
        /// select this UTF-16 range first (your message only; the quoted thread after it is never touched)
        var range: NSRange?
        /// rich version for Outlook (mdgen email HTML); plain text goes along with it
        var html: String?
        /// characters of quoted thread left alone (shown in the preview)
        var untouched = 0
        /// original text before rewrite (used for diff preview and Undo recovery)
        var original: String = ""
        /// full focused field snapshot before running (to abort if the user edited or switched fields)
        var fieldSnapshot: String?
        /// focused AX role at capture time
        var focusedRole: String?
    }

    enum Outcome: Sendable {
        /// finished; optional one-line message
        case done(String?)
        /// text to preview; `original` enables diff view; `replace` non-nil = Accept pastes it back that way
        case result(text: String, note: String, original: String?, replace: Replace?)
        case failed(String)
    }

    static let cache = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/lens")

    /// Finds an executable on Lens's search PATH (~/.local/bin, Homebrew, /usr/local/bin, $PATH).
    static func findExecutable(_ name: String) -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let envPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let dirs = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"] + envPath.split(separator: ":").map(String.init)
        for dir in dirs where !dir.isEmpty {
            let full = (dir as NSString).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: full) { return full }
        }
        return nil
    }

    /// `pick` / `input`: what the popup's pick and ask steps returned ({pick}, {input}).
    static func perform(_ item: PaletteItem, ctx: AppContext, config: Config, pick: PickOption? = nil, pick2: PickOption? = nil, input: String? = nil) async -> Outcome {
        let a = item.action
        let started = Date()
        Log.info("run", "\(a.id) in \(ctx.bundleID)\(item.entity.map { " on \($0.kind.rawValue) \(AppContext.short($0.value, 60))" } ?? "")\(pick.map { " pick=\($0.title)" } ?? "")\(pick2.map { " pick2=\($0.title)" } ?? "")\(input.map { " input=\($0)" } ?? "")")

        let fieldSnapshot = ContextCapture.focusedValue(pid: ctx.pid)

        // 1. input
        var text = ""
        var selectAll = false
        var files: [String] = []
        switch a.input {
        case .none: break
        case .entity: text = item.entity?.value ?? ""
        case .clipboard: text = NSPasteboard.general.string(forType: .string) ?? ""
        case .underMouse: text = ctx.underMouse ?? ""
        case .selection:
            text = ctx.selection ?? ""
            if text.isEmpty { text = await TextIO.copy(selectAll: false, expectedPID: ctx.pid) ?? "" }
        case .field:
            (text, selectAll) = (await fieldText(ctx), true)
        case .selectionOrField:
            text = ctx.selection ?? ""
            if text.isEmpty { (text, selectAll) = (await fieldText(ctx), true) }
        case .files:
            files = !ctx.selectedFiles.isEmpty ? ctx.selectedFiles : await TextIO.copyFiles(expectedPID: ctx.pid)
            text = files.joined(separator: "\n")
            if files.isEmpty { return .failed("No files selected in \(ctx.appName).") }
        }
        var untouched = 0
        var mineRange: NSRange?
        var allowReplace = true
        var safetyNote = ""
        if a.mineOnly && !text.isEmpty {
            let parts = EmailSplit.split(text, windowTitle: ctx.windowTitle)
            untouched = (parts.rest as NSString).length
            if selectAll {
                if untouched > 0 {
                    guard !parts.mine.isEmpty else {
                        return .failed("Nothing found above the quoted reply thread.")
                    }
                    text = parts.mine
                    mineRange = NSRange(location: 0, length: parts.mineLength)
                    selectAll = false
                } else if parts.uncertain {
                    allowReplace = false
                    safetyNote = "This looks like a reply or forward, but Lens couldn't locate the quoted thread boundary cleanly. Whole-field replace is disabled to keep the thread safe — press ⌘C to copy."
                    Log.info("run", "\(a.id) unsure reply split: whole-field replace disabled")
                }
            } else if untouched > 0 || parts.uncertain {
                guard !parts.mine.isEmpty else {
                    return .failed("Your selection is inside the quoted thread; select only your own message.")
                }
                if untouched > 0 { text = parts.mine }
                allowReplace = false
                safetyNote = "Your selection included quoted reply lines, so automatic replace is disabled to protect the quoted thread. Press ⌘C to copy the rewrite of your part."
                Log.info("run", "\(a.id) partial selection crossed reply boundary: replace disabled")
            }
            Log.info("run", "\(a.id) your message: \(parts.mineLength) chars; quoted thread left untouched: \(untouched) chars; uncertain=\(parts.uncertain)")
        }
        Log.info("run", "\(a.id) input: \(a.input.rawValue), \(text.count) chars\(selectAll ? " (whole field)" : "")\(files.isEmpty ? "" : ", \(files.count) files")")
        if a.input != .none && text.isEmpty { return .failed("Nothing to work on: no selection or text found in \(ctx.appName).") }
        if a.run.hasPrefix("lens:") {
            return await builtin(String(a.run.dropFirst(5)), item: item, ctx: ctx, text: text, files: files, pick: pick, pick2: pick2, input: input, config: config)
        }

        if let depError = missingDependency(for: a.run, htmlRun: a.htmlRun) {
            Log.error("run", "\(a.id) \(depError)")
            return .failed(depError)
        }

        // 2. command
        var values = ["text": text, "url": ctx.url ?? "", "app": ctx.bundleID]
        if let e = item.entity { values["entity"] = e.value; values["target"] = e.target }
        if let pick { values["pick"] = pick.value; values["pick_title"] = pick.title }
        if let pick2 { values["pick2"] = pick2.value; values["pick2_title"] = pick2.title }
        values["base"] = cache.appendingPathComponent(a.id).path
        if let input { values["input"] = input }
        values["files"] = files.map(Template.quote).joined(separator: " ")
        var file: URL?
        if Template.usesFile(a.run) {
            try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            let f = cache.appendingPathComponent("\(a.id).md")
            do { try text.write(to: f, atomically: true, encoding: .utf8) } catch { return .failed("Could not write \(f.path): \(error)") }
            values["file"] = f.path
            file = f
        }
        // {input} for a remote path: keep ~ unquoted so the server expands it
        var command = Template.expand(a.run, values, raw: ["files"])
        if let input, input.hasPrefix("~") { command = command.replacingOccurrences(of: Template.quote(input), with: "~" + Template.quote(String(input.dropFirst()))) }
        Log.info("run", "\(a.id) $ \(AppContext.short(command, 400))")
        let r = await Runner.run(command, env: config.environment, timeout: 120)
        if r.cancelled || Task.isCancelled { return .done(nil) }
        let secs = String(format: "%.1f", Date().timeIntervalSince(started))
        guard a.okExit.contains(r.status) else {
            let msg = [r.stderr, r.stdout].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
            let why = r.timedOut ? "timed out after 120s" : "exit \(r.status)"
            Log.error("run", "\(a.id) \(why) after \(secs)s: \(AppContext.short(msg, 600))")
            return .failed("\(a.title) failed (\(why)).\n\(msg)\n\nCommand: \(command)\nLog: ~/Library/Logs/lens/lens.log")
        }
        Log.info("run", "\(a.id) exit \(r.status) after \(secs)s, \(r.stdout.count) chars out")

        // 3. output
        var produced = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? r.stdout
        var note = file != nil ? r.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        // front matter the input did not have (mdgen's subject line) never goes into the app
        if a.output == .replace, Frontmatter.split(text).meta == nil, case let (meta?, body) = Frontmatter.split(produced) {
            produced = body
            note = [note, meta.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        switch a.output {
        case .replace:
            if produced == text { return .done(note.isEmpty ? "No changes." : "No changes. \(note)") }
            var html: String?
            if let htmlRun = a.htmlRun {
                html = await outlookHTML(produced, run: htmlRun, id: a.id, env: config.environment)
                if Task.isCancelled { return .done(nil) }
            }
            if !safetyNote.isEmpty { note = (note.isEmpty ? "" : note + "\n") + safetyNote }
            if untouched > 0 && allowReplace {
                note = (note.isEmpty ? "" : note + "\n") + "Only your message changes; the quoted thread below it (\(untouched) chars) is left untouched."
            }
            if html != nil { note = (note.isEmpty ? "" : note + "\n") + "Outlook HTML ready (mdgen email)." }
            let replace: Replace? = allowReplace
                ? Replace(selectAll: selectAll, range: mineRange, html: html, untouched: untouched,
                          original: text, fieldSnapshot: fieldSnapshot, focusedRole: ctx.focusedRole)
                : nil
            return .result(text: produced, note: note, original: text, replace: replace)
        case .clipboard:
            TextIO.setClipboard(produced)
            return .done("Copied to the clipboard.")
        case .show:
            let all = [r.stdout, r.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            return .result(text: all.isEmpty ? "(no output)" : all, note: "", original: nil, replace: nil)
        case .none:
            let last = r.stdout.split(separator: "\n").last.map(String.init)
            return .done(last)
        }
    }

    private static func missingDependency(for run: String, htmlRun: String?) -> String? {
        let usesMdgen = run.contains("mdgen ") || (htmlRun?.contains("mdgen ") ?? false)
        if usesMdgen && findExecutable("mdgen") == nil {
            return "mdgen is not installed (expected in ~/.local/bin or PATH). Install it via ~/.dotfiles or run setup.sh check."
        }
        if run.contains("mdgen polish") && findExecutable("herdr") == nil {
            return "herdr is not installed (mdgen polish requires herdr in ~/.local/bin or PATH). Run setup.sh check to verify."
        }
        return nil
    }

    /// Markdown → the Outlook HTML your mdgen email pipeline makes ({file} in, {base}.email.html out); nil on failure.
    private static func outlookHTML(_ markdown: String, run: String, id: String, env: [String: String]) async -> String? {
        let dir = cache.appendingPathComponent("html", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let md = dir.appendingPathComponent("\(id).md"), base = dir.appendingPathComponent(id).path
        guard (try? markdown.write(to: md, atomically: true, encoding: .utf8)) != nil else { return nil }
        let cmd = Template.expand(run, ["file": md.path, "base": base])
        let started = Date()
        Log.info("run", "\(id) html $ \(cmd)")
        let r = await Runner.run(cmd, env: env, timeout: 60)
        if r.cancelled || Task.isCancelled { return nil }
        let html = try? String(contentsOfFile: base + ".email.html", encoding: .utf8)
        Log.info("run", "\(id) html exit \(r.status) after \(String(format: "%.1f", Date().timeIntervalSince(started)))s, \(html?.count ?? 0) chars")
        if r.status != 0 { Log.error("run", "\(id) html: \(AppContext.short(r.stderr, 400))") }
        return r.status == 0 ? html : nil
    }

    /// The focused field's text: Accessibility value when the app exposes it, else ⌘A ⌘C.
    private static func fieldText(_ ctx: AppContext) async -> String {
        if let v = ContextCapture.focusedValue(pid: ctx.pid), !v.isEmpty { return v }
        return await TextIO.copy(selectAll: true, expectedPID: ctx.pid) ?? ""
    }

    private static func builtin(_ name: String, item: PaletteItem, ctx: AppContext, text: String, files: [String],
                                pick: PickOption?, pick2: PickOption?, input: String?, config: Config) async -> Outcome {
        switch name {
        case "webex-download":
            guard let room = pick, let file = pick2 else { return .failed("No file chosen.") }
            do {
                let saved = try await Webex(config: config).download(file.value, chat: chatName(room))
                if Viewer.isImage(saved) { Viewer.shared.show(saved, returnTo: ctx.pid) } else { NSWorkspace.shared.open(saved) }
                return .done("Saved to \(saved.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
            } catch { return .failed("\(error)") }
        case "webex-attach":
            // the file: Finder selection, a path in the app (entity), or a recent file (pick); the chat: the other pick
            let paths = !files.isEmpty ? files : item.entity.map { [$0.target] } ?? [pick?.value].compactMap { $0 }
            let room = (!files.isEmpty || item.entity != nil) ? pick : pick2
            guard let room, !paths.isEmpty else { return .failed("Nothing to attach.") }
            let missing = paths.filter { !FileManager.default.fileExists(atPath: $0) }
            guard missing.isEmpty else { return .failed("Not found: \(missing.joined(separator: ", "))") }
            let res = await TextIO.attach(paths, inChat: room.value)
            switch res {
            case .pasted:
                Log.info("run", "\(item.action.id) attached \(paths.count) file(s) in \(chatName(room)) (not sent)")
                return .done("Attached to your message in \(chatName(room)): review it and press Enter to send.")
            case .clipboardOnly(let reason):
                Log.info("run", "\(item.action.id) left \(paths.count) file(s) on clipboard (\(reason))")
                return .done("Files are on the clipboard (\(reason)). Click the message box in \(chatName(room)) and press ⌘V.")
            }
        case "chrome-open":
            guard let p = pick else { return .failed("Nothing chosen.") }
            return await Chrome.open(p.value) ? .done(nil) : .failed("Chrome didn't switch (see ~/Library/Logs/lens/lens.log).")
        case "webex-connect":
            WebexConnectWindow.shared.show()
            return .done(nil)
        case "copy":
            let v = text.isEmpty ? (ctx.selection ?? "") : text
            TextIO.setClipboard(v)
            Log.info("run", "\(item.action.id) copied \(v.count) chars")
            return .done("Copied \(AppContext.short(v.replacingOccurrences(of: "\n", with: " ")))")
        case "press":
            guard let re = item.action.press else { return .failed("press needs a press = regex") }
            if let title = ContextCapture.pressNearby(re) {
                Log.info("run", "\(item.action.id) pressed '\(title)' in \(ctx.bundleID)")
                return .done("Pressed \(title)")
            }
            Log.error("run", "\(item.action.id): no button matching /\(re)/ near the mouse any more")
            return .failed("The \(re) button near the mouse is gone (the app redrew). Hover the file and try again.")
        case "ssh":
            guard let host = pick?.value, !host.isEmpty else { return .failed("No server chosen.") }
            return await openSSH(host: host, terminalBundleID: ctx.bundleID)
        case "scp-down":
            guard let host = pick?.value, !host.isEmpty else { return .failed("No server chosen.") }
            let remote = (item.entity?.value ?? input ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !remote.isEmpty else { return .failed("No remote path given.") }
            return await scpDownload(host: host, remotePath: remote, env: config.environment)
        case "scp-up":
            guard let host = pick?.value, !host.isEmpty else { return .failed("No server chosen.") }
            let sources = !files.isEmpty ? files : item.entity.map { [$0.target] } ?? []
            guard !sources.isEmpty else { return .failed("No local files to send.") }
            let dest = (input ?? "~").trimmingCharacters(in: .whitespacesAndNewlines)
            return await scpUpload(host: host, sources: sources, remoteDest: dest.isEmpty ? "~" : dest, env: config.environment)
        default:
            return .failed("Unknown built-in lens:\(name)")
        }
    }

    /// Opens an interactive ssh session in the current terminal app without spawning a duplicate Ghostty instance.
    private static func openSSH(host: String, terminalBundleID: String) async -> Outcome {
        let sshCmd = "ssh \(Template.quote(host))"
        let escaped = sshCmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script: String
        switch terminalBundleID {
        case "com.apple.Terminal":
            script = """
            tell application "Terminal"
                activate
                do script "\(escaped)"
            end tell
            """
        case "com.googlecode.iterm2":
            script = """
            tell application "iTerm"
                activate
                create window with default profile command "\(escaped)"
            end tell
            """
        default:
            script = """
            tell application "Ghostty"
                activate
                set cfg to new surface configuration
                set command of cfg to "\(escaped)"
                if (count of windows) > 0 then
                    new tab in front window with configuration cfg
                else
                    new window with configuration cfg
                end if
            end tell
            """
        }
        Log.info("ssh", "opening \(sshCmd) in \(terminalBundleID)")
        let r = await Runner.run("osascript -e \(Template.quote(script))", env: [:], timeout: 10)
        if r.status == 0 { return .done(nil) }
        let err = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        Log.error("ssh", "osascript failed in \(terminalBundleID): \(err)")
        TextIO.setClipboard(sshCmd)
        return .failed("Couldn't open a new tab in \(terminalBundleID): \(err)\n\nCopied `\(sshCmd)` to the clipboard.")
    }

    /// Downloads a remote file/folder via scp into ~/Downloads without ever overwriting an existing path.
    /// Does NOT pass BatchMode=yes so YubiKey FIDO2 PIN/touch prompts still work.
    private static func scpDownload(host: String, remotePath: String, env: [String: String]) async -> Outcome {
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path
        let trimmed = remotePath.hasSuffix("/") ? String(remotePath.dropLast()) : remotePath
        let baseName = (trimmed as NSString).lastPathComponent
        let dest = UniquePath.next(in: downloads, name: baseName.isEmpty ? "download" : baseName,
                                   exists: FileManager.default.fileExists(atPath:))
        let remoteSpec = scpRemoteSpec(host: host, path: remotePath)
        let cmd = "scp -r -o ConnectTimeout=10 -- \(remoteSpec) \(Template.quote(dest))"
        Log.info("scp", "download $ \(cmd)")
        let started = Date()
        let r = await Runner.run(cmd, env: env, timeout: 90)
        if r.cancelled || Task.isCancelled { return .done(nil) }
        let secs = String(format: "%.1f", Date().timeIntervalSince(started))
        guard r.status == 0 else {
            let msg = [r.stderr, r.stdout].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
            let hint = scpErrorHint(msg: msg, timedOut: r.timedOut)
            Log.error("scp", "download failed (\(r.timedOut ? "timeout" : "exit \(r.status)")) after \(secs)s: \(AppContext.short(msg, 400))")
            return .failed("scp download failed.\n\(hint)\(msg.isEmpty ? "" : "\n\(msg)")\n\nLog: ~/Library/Logs/lens/lens.log")
        }
        Log.info("scp", "downloaded to \(dest) in \(secs)s")
        let display = dest.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        return .result(text: "Saved to \(display)", note: "", original: nil, replace: nil)
    }

    /// Uploads local file(s) via scp with fast connect timeout (no BatchMode=yes so YubiKey works).
    private static func scpUpload(host: String, sources: [String], remoteDest: String, env: [String: String]) async -> Outcome {
        let quotedSources = sources.map(Template.quote).joined(separator: " ")
        let remoteSpec = scpRemoteSpec(host: host, path: remoteDest)
        let cmd = "scp -r -o ConnectTimeout=10 -- \(quotedSources) \(remoteSpec)"
        Log.info("scp", "upload $ \(cmd)")
        let started = Date()
        let r = await Runner.run(cmd, env: env, timeout: 90)
        if r.cancelled || Task.isCancelled { return .done(nil) }
        let secs = String(format: "%.1f", Date().timeIntervalSince(started))
        guard r.status == 0 else {
            let msg = [r.stderr, r.stdout].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
            let hint = scpErrorHint(msg: msg, timedOut: r.timedOut)
            Log.error("scp", "upload failed (\(r.timedOut ? "timeout" : "exit \(r.status)")) after \(secs)s: \(AppContext.short(msg, 400))")
            return .failed("scp upload failed.\n\(hint)\(msg.isEmpty ? "" : "\n\(msg)")\n\nLog: ~/Library/Logs/lens/lens.log")
        }
        Log.info("scp", "uploaded \(sources.count) item(s) to \(host):\(remoteDest) in \(secs)s")
        return .result(text: "Sent \(sources.count) item\(sources.count == 1 ? "" : "s") to \(host):\(remoteDest)", note: "", original: nil, replace: nil)
    }

    private static func scpRemoteSpec(host: String, path: String) -> String {
        if path == "~" { return "\(Template.quote(host)):~" }
        if path.hasPrefix("~/") { return "\(Template.quote(host)):~\(Template.quote(String(path.dropFirst())))" }
        return Template.quote("\(host):\(path)")
    }

    private static func scpErrorHint(msg: String, timedOut: Bool) -> String {
        if timedOut { return "Timed out after 90 s (host unreachable or waiting for an interactive prompt — try running ssh/scp in a terminal)." }
        let lower = msg.lowercased()
        if lower.contains("host key verification") { return "SSH host key not trusted yet: connect once via ssh in a terminal to accept the host key." }
        if lower.contains("permission denied") || lower.contains("authentication") { return "SSH authentication failed (check your key / YubiKey / ~/.ssh/config)." }
        if lower.contains("timed out") || lower.contains("could not resolve") || lower.contains("connection refused") { return "Could not connect to server (ConnectTimeout=10 s)." }
        return "Transfer failed."
    }
}

/// "Sam Lee  ·  person" → "Sam Lee" (the folder name under ~/Downloads/Webex).
func chatName(_ p: PickOption) -> String {
    p.title.components(separatedBy: "  ·  ").first ?? p.title
}

/// `bash -c COMMAND` with Homebrew and ~/.local/bin on PATH; stdout/stderr captured; terminates immediately on
/// Swift Task cancellation or after `timeout`.
enum Runner {
    struct Result: Sendable {
        var status: Int32
        var stdout: String
        var stderr: String
        var timedOut: Bool = false
        var cancelled: Bool = false
    }

    private final class Handle: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private var finished = false
        private(set) var cancelled = false
        private(set) var timedOut = false

        func attach(_ p: Process) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if cancelled { return false }
            process = p
            return true
        }

        func markFinished() {
            lock.lock()
            finished = true
            process = nil
            lock.unlock()
        }

        func stop(reason: String, isTimeout: Bool) {
            lock.lock()
            if finished { lock.unlock(); return }
            if isTimeout { timedOut = true } else { cancelled = true }
            let p = process
            lock.unlock()
            guard let p, p.isRunning else { return }
            let pid = p.processIdentifier
            Log.info("runner", "\(reason): terminating pid \(pid) and children")
            Self.signalChildren(of: pid, signal: "-TERM")
            p.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
                Self.signalChildren(of: pid, signal: "-KILL")
                if p.isRunning { kill(pid, SIGKILL) }
            }
        }

        private static func signalChildren(of pid: pid_t, signal: String) {
            let k = Process()
            k.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            k.arguments = [signal, "-P", "\(pid)"]
            k.standardOutput = FileHandle.nullDevice
            k.standardError = FileHandle.nullDevice
            try? k.run()
            k.waitUntilExit()
        }
    }

    static func run(_ command: String, env extra: [String: String], timeout: TimeInterval) async -> Result {
        let handle = Handle()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                DispatchQueue.global().async {
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/bin/bash")
                    p.arguments = ["-c", command]
                    var env = ProcessInfo.processInfo.environment
                    let home = FileManager.default.homeDirectoryForCurrentUser.path
                    env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
                    for (k, v) in extra { env[k] = v }
                    p.environment = env
                    p.currentDirectoryURL = URL(fileURLWithPath: home)
                    let out = Pipe(), err = Pipe()
                    p.standardOutput = out
                    p.standardError = err
                    p.standardInput = FileHandle.nullDevice
                    guard handle.attach(p) else {
                        cont.resume(returning: Result(status: -1, stdout: "", stderr: "", cancelled: true))
                        return
                    }
                    do { try p.run() } catch {
                        handle.markFinished()
                        cont.resume(returning: Result(status: 127, stdout: "", stderr: "\(error)"))
                        return
                    }
                    let killer = DispatchWorkItem {
                        Log.error("runner", "timed out after \(Int(timeout))s: \(AppContext.short(command, 200))")
                        handle.stop(reason: "timeout", isTimeout: true)
                    }
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                    let group = DispatchGroup()
                    nonisolated(unsafe) var o = Data(), e = Data()
                    group.enter(); DispatchQueue.global().async { o = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                    group.enter(); DispatchQueue.global().async { e = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                    group.wait()
                    p.waitUntilExit()
                    killer.cancel()
                    handle.markFinished()
                    cont.resume(returning: Result(status: p.terminationStatus,
                                                  stdout: String(decoding: o, as: UTF8.self),
                                                  stderr: String(decoding: e, as: UTF8.self),
                                                  timedOut: handle.timedOut,
                                                  cancelled: handle.cancelled))
                }
            }
        } onCancel: {
            handle.stop(reason: "cancelled", isTimeout: false)
        }
    }
}
