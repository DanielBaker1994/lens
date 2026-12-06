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
        /// the selection replaced (selection mode): re-selected before ⌘V, since focus moves can drop it
        var selectionRange: NSRange?
        /// paste at the current cursor without select-all or selection restoration (e.g. Paste Markdown as Outlook formatting)
        var insertAtCursor = false
        /// grammar fixes: change only these words in place (last first), so the app keeps its paragraphs, fonts and links
        var edits: [InPlaceEdits.Edit]?
    }

    enum Outcome: Sendable {
        /// finished; optional one-line message
        case done(String?)
        /// text to preview; `original` enables diff view; `html` is Outlook HTML for both ⌘C and paste; `replace` non-nil = Accept pastes back
        case result(text: String, note: String, original: String?, html: String?, replace: Replace?)
        case failed(String)
    }

    /// Verifies frontmost PID, editability, focused role, and field snapshot before pasting; returns nil if safe.
    static func prePasteCheck(pid: pid_t, replace: Replace, app: String, appName: String) -> String? {
        guard TextIO.verifyFrontmost(pid, action: "accept-precheck") else {
            return "Couldn't return focus to \(appName), so nothing was pasted. The result is on the clipboard (⌘V)."
        }
        let state = ContextCapture.focusedState(pid: pid)
        guard state.editable else {
            Log.error("paste", "aborted in \(app): focused control is not editable (role=\(state.role ?? "nil"))")
            return "The focused control in \(appName) is no longer editable, so nothing was pasted. The result is on the clipboard (⌘V)."
        }
        if let expectedRole = replace.focusedRole, state.role != expectedRole {
            Log.error("paste", "aborted in \(app): focused role changed (\(expectedRole) → \(state.role ?? "nil"))")
            return "Focus moved to another control in \(appName) while Lens was running, so nothing was pasted. The result is on the clipboard (⌘V)."
        }
        if let snapshot = replace.fieldSnapshot, state.value != snapshot {
            Log.error("paste", "aborted in \(app): field text changed while agent ran (\(snapshot.count) → \(state.value.map { "\($0.count)" } ?? "nil") chars)")
            return "The message changed while Lens was running, so nothing was pasted. The result is on the clipboard (⌘V)."
        }
        return nil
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
    /// `withTargetFocused`: temporarily hides the panel and focuses the target app only when keystroke copy is needed.
    static func perform(_ item: PaletteItem, ctx: AppContext, config: Config, pick: PickOption? = nil, pick2: PickOption? = nil,
                        input: String? = nil, withTargetFocused: ((@MainActor () async -> Void) async -> Void)? = nil) async -> Outcome {
        let a = item.action
        let started = Date()
        Log.info("run", "\(a.id) in \(ctx.bundleID)\(item.entity.map { " on \($0.kind.rawValue) \(AppContext.short($0.value, 60))" } ?? "")\(pick.map { " pick=\($0.title)" } ?? "")\(pick2.map { " pick2=\($0.title)" } ?? "")\(input.map { " input=\($0)" } ?? "")")
        if a.ask != nil && !a.askOptional && a.askDefault.isEmpty && (input ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failed("\(a.ask ?? "Input") cannot be empty.")
        }

        var fieldSnapshot = ContextCapture.focusedValue(pid: ctx.pid)
            ?? (ContextCapture.lastFieldSnapshot?.pid == ctx.pid ? ContextCapture.lastFieldSnapshot?.value : nil)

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
            if text.isEmpty {
                let copySel: @MainActor () async -> Void = {
                    text = await TextIO.copy(selectAll: false, expectedPID: ctx.pid) ?? ""
                }
                if let withTargetFocused { await withTargetFocused(copySel) } else { await copySel() }
            }
        case .field:
            let got = await fieldText(ctx, cachedSnapshot: fieldSnapshot, withTargetFocused: withTargetFocused)
            (text, selectAll) = (got.text, true)
            if let snap = got.snapshot { fieldSnapshot = snap }
        case .selectionOrField:
            text = ctx.selection ?? ""
            if text.isEmpty {
                let got = await fieldText(ctx, cachedSnapshot: fieldSnapshot, withTargetFocused: withTargetFocused)
                (text, selectAll) = (got.text, true)
                if let snap = got.snapshot { fieldSnapshot = snap }
            }
        case .files:
            if !ctx.selectedFiles.isEmpty {
                files = ctx.selectedFiles
            } else {
                let copyF: @MainActor () async -> Void = {
                    files = await TextIO.copyFiles(expectedPID: ctx.pid)
                }
                if let withTargetFocused { await withTargetFocused(copyF) } else { await copyF() }
            }
            text = files.joined(separator: "\n")
            if Task.isCancelled { return .done(nil) }
            if files.isEmpty { return .failed("No files selected in \(ctx.appName).") }
        }
        if Task.isCancelled { return .done(nil) }
        var untouched = 0
        var mineRange: NSRange?
        var allowReplace = true
        var safetyNote = ""
        var threadContext: String?
        if (a.mineOnly || a.replyContext) && !text.isEmpty {
            let parts = EmailSplit.split(text, windowTitle: selectAll ? ctx.windowTitle : nil)
            untouched = (parts.rest as NSString).length
            if a.replyContext {
                guard untouched > 0 else {
                    return .failed("No quoted reply thread found in this message.")
                }
                guard !parts.mine.isEmpty else {
                    return .failed("Nothing found above the quoted reply thread — type rough notes at the top first.")
                }
                text = parts.mine
                threadContext = parts.rest
                mineRange = NSRange(location: 0, length: parts.mineLength)
                selectAll = false
            } else if selectAll {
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
            } else if let full = fieldSnapshot {
                // the selection alone looks clean: it must still lie inside your part of the whole field
                let fp = EmailSplit.split(full)
                let squash = { (t: String) in t.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
                if !fp.rest.isEmpty && !squash(fp.mine).contains(squash(text)) {
                    allowReplace = false
                    safetyNote = "Your selection reaches into the quoted thread, so automatic replace is disabled to protect it. Press ⌘C to copy."
                    Log.info("run", "\(a.id) selection not inside your part of the field: replace disabled")
                }
            }
            Log.info("run", "\(a.id) your message: \(parts.mineLength) chars; quoted thread left untouched: \(untouched) chars; uncertain=\(parts.uncertain)")
        }
        // web editors report each typed line as one "\n": make them paragraphs so the agent and Markdown keep them
        if a.output == .replace && (a.mineOnly || a.replyContext) && !a.keepLines { text = EmailText.paragraphs(text) }
        Log.info("run", "\(a.id) input: \(a.input.rawValue), \(text.count) chars\(threadContext.map { " + \($0.count) chars thread context" } ?? "")\(selectAll ? " (whole field)" : "")\(files.isEmpty ? "" : ", \(files.count) files")")
        if a.input != .none && text.isEmpty { return .failed("Nothing to work on: no selection or text found in \(ctx.appName).") }
        if a.run.hasPrefix("lens:") {
            return await builtin(String(a.run.dropFirst(5)), item: item, ctx: ctx, text: text, files: files,
                                 pick: pick, pick2: pick2, input: input, fieldSnapshot: fieldSnapshot, config: config)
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
        let fileInput = threadContext.map { ReplyPrompt.format(notes: text, thread: $0) } ?? text
        if Template.usesFile(a.run) {
            try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            let f = cache.appendingPathComponent("\(a.id).md")
            do { try fileInput.write(to: f, atomically: true, encoding: .utf8) } catch { return .failed("Could not write \(f.path): \(error)") }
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
        if threadContext != nil && produced == fileInput {
            return .done(note.isEmpty ? "No changes." : "No changes. \(note)")
        }
        // front matter the input did not have (mdgen's subject line) never goes into the app
        if a.output == .replace, Frontmatter.split(text).meta == nil, case let (meta?, body) = Frontmatter.split(produced) {
            produced = body
            note = [note, meta.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        if threadContext != nil {
            produced = ReplyPrompt.cleanOutput(produced)
            if produced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .failed("Agent returned an empty reply.")
            }
        }
        switch a.output {
        case .replace:
            if produced == text { return .done(note.isEmpty ? "No changes." : "No changes. \(note)") }
            var html: String?
            // Outlook HTML only for Markdown: plain text goes back as plain text, so the app keeps its own font,
            // width and line breaks (mdgen email's styling would restyle a grammar fix)
            if let htmlRun = a.htmlRun, EmailText.wantsHTML(original: text, produced: produced) {
                html = await outlookHTML(produced, run: htmlRun, id: a.id, env: config.environment)
                if Task.isCancelled { return .done(nil) }
            } else if a.htmlRun != nil {
                Log.info("run", "\(a.id) plain text in and out: pasting plain text (no Outlook HTML)")
            }
            if !safetyNote.isEmpty { note = (note.isEmpty ? "" : note + "\n") + safetyNote }
            if untouched > 0 && allowReplace {
                note = (note.isEmpty ? "" : note + "\n") + "Only your message changes; the quoted thread below it (\(untouched) chars) is left untouched."
            }
            if html != nil { note = (note.isEmpty ? "" : note + "\n") + "Outlook HTML ready (mdgen email)." }
            var replace: Replace? = allowReplace
                ? Replace(selectAll: selectAll, range: mineRange, html: html, untouched: untouched,
                          original: text, fieldSnapshot: fieldSnapshot, focusedRole: ctx.focusedRole,
                          selectionRange: (!selectAll && mineRange == nil) ? ctx.selectionRange : nil)
                : nil
            // a grammar fix on your part / the whole field: word edits in place instead of replacing the block
            if a.keepLines, html == nil, replace != nil, selectAll || mineRange != nil,
               let fs = fieldSnapshot, fs.hasPrefix(text),
               let edits = InPlaceEdits.edits(original: text, revised: produced), !edits.isEmpty {
                replace?.edits = edits
                Log.info("run", "\(a.id) \(edits.count) word edits in place")
            }
            return .result(text: produced, note: note, original: text, html: html, replace: replace)
        case .clipboard:
            TextIO.setClipboard(produced)
            return .done("Copied to the clipboard.")
        case .show:
            let all = [r.stdout, r.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            return .result(text: all.isEmpty ? "(no output)" : all, note: "", original: nil, html: nil, replace: nil)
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
        try? FileManager.default.removeItem(atPath: base + ".email.html")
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

    /// The focused field's text: live Accessibility value or capture-time snapshot when available, else brief ⌘A ⌘C.
    private static func fieldText(_ ctx: AppContext, cachedSnapshot: String?,
                                  withTargetFocused: ((@MainActor () async -> Void) async -> Void)?) async -> (text: String, snapshot: String?) {
        if let v = ContextCapture.focusedValue(pid: ctx.pid), !v.isEmpty { return (v, v) }
        if let v = cachedSnapshot, !v.isEmpty { return (v, v) }
        var text = ""
        var snap: String?
        let read: @MainActor () async -> Void = {
            if let v = ContextCapture.focusedValue(pid: ctx.pid), !v.isEmpty {
                text = v
                snap = v
                return
            }
            text = await TextIO.copy(selectAll: true, expectedPID: ctx.pid) ?? ""
            snap = ContextCapture.focusedValue(pid: ctx.pid)
        }
        if let withTargetFocused { await withTargetFocused(read) } else { await read() }
        return (text, snap)
    }

    private static func builtin(_ name: String, item: PaletteItem, ctx: AppContext, text: String, files: [String],
                                pick: PickOption?, pick2: PickOption?, input: String?, fieldSnapshot: String?, config: Config) async -> Outcome {
        switch name {
        case "paste-md-outlook":
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failed("Clipboard is empty.") }
            guard findExecutable("mdgen") != nil else {
                let err = "mdgen is not installed (expected in ~/.local/bin or PATH). Install it via ~/.dotfiles or run setup.sh check."
                Log.error("run", "\(item.action.id) \(err)")
                return .failed(err)
            }
            let htmlRun = item.action.htmlRun ?? DefaultActions.emailHTMLRun
            guard let html = await outlookHTML(text, run: htmlRun, id: item.action.id, env: config.environment) else {
                if Task.isCancelled { return .done(nil) }
                return .failed("mdgen email failed to convert Markdown to Outlook HTML (see ~/Library/Logs/lens/lens.log).")
            }
            guard !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failed("mdgen email produced empty HTML.")
            }
            let replace = Replace(selectAll: false, range: nil, html: html, untouched: 0, original: "",
                                  fieldSnapshot: fieldSnapshot, focusedRole: ctx.focusedRole,
                                  selectionRange: nil, insertAtCursor: true)
            return .result(text: text, note: "Outlook HTML ready (mdgen email).", original: nil, html: html, replace: replace)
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
        case "webex-attach-here":
            // the chat you're in: no token, no chat picker; the file waits in the message box, never sent
            guard let path = pick?.value, FileManager.default.fileExists(atPath: path) else { return .failed("No file chosen.") }
            switch await TextIO.attachHere([path], webexPID: ctx.pid) {
            case .pasted:
                Log.info("run", "\(item.action.id) attached \((path as NSString).lastPathComponent) in the open Webex chat (not sent)")
                return .done("Attached to your message: review it and press Enter to send.")
            case .clipboardOnly(let reason):
                return .done("The file is on the clipboard (\(reason)). Click the message box and press ⌘V.")
            }
        case "webex-code":
            guard let room = pick else { return .failed("No Webex chat chosen.") }
            let wrapped = CodeBlock.wrap(text)
            guard !wrapped.isEmpty else { return .failed("Nothing to share: selection is empty.") }
            let res = await TextIO.pasteText(wrapped, inChat: room.value)
            if Task.isCancelled { return .done(nil) }
            switch res {
            case .pasted:
                Log.info("run", "\(item.action.id) pasted \(wrapped.count) chars as code in \(chatName(room)) (not sent)")
                return .done("Code block ready in \(chatName(room)): review it and press Enter to send.")
            case .clipboardOnly(let reason):
                Log.info("run", "\(item.action.id) left \(wrapped.count) chars on clipboard (\(reason))")
                return .done("Code block is on the clipboard (\(reason)). Click the message box in \(chatName(room)) and press ⌘V.")
            }
        case "outlook-attach":
            let paths = !files.isEmpty ? files : item.entity.map { [$0.target] } ?? []
            return await Outlook.attach(paths, config: config)
        case "webex-connect":
            WebexConnectWindow.shared.show()
            return .done(nil)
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

    /// Set by the app: transfers run in the background (menu bar + notification). The CLI waits for them.
    static var backgroundTransfers = false

    /// scp options, after making sure a shared ssh connection to `host` is open. scp itself never opens one (it passes
    /// ControlMaster=no), so Lens starts it with `ssh -fN`: one passphrase / PIN / touch, then every transfer for 10 min
    /// reuses it. Uses the host's own ControlPath when your ssh config sets one, else Lens's. nil error = ready.
    private static func prepareConnection(host: String, env: [String: String]) async -> (options: String, error: String?) {
        let q = Template.quote(host)
        let g = await Runner.run("ssh -G \(q)", env: env, timeout: 5)
        let configured = g.stdout.split(separator: "\n").first { $0.hasPrefix("controlpath ") }.map { String($0.dropFirst(12)) }
        var path = ""
        if configured == nil || configured == "none" {
            let dir = cache.appendingPathComponent("cm").path
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            path = " -o ControlPath=\(Template.quote(dir + "/%C"))"
        }
        let base = "-r -o ConnectTimeout=10\(path)"
        if await Runner.run("ssh\(path) -O check \(q)", env: env, timeout: 5).status == 0 {
            Log.info("scp", "reusing the open connection to \(host)")
            return (base, nil)
        }
        let err = cache.appendingPathComponent("cm-\(UUID().uuidString.prefix(8)).err").path
        defer { try? FileManager.default.removeItem(atPath: err) }
        // the master detaches after login; its output goes to files so Runner isn't left waiting on its pipes.
        // Bounded: the passphrase panel cancels itself after AskPass.timeout, Runner kills ssh soon after.
        let master = "ssh\(path) -o ControlMaster=yes -o ControlPersist=10m -o ConnectTimeout=10 -fN \(q)"
        let r = await Runner.run("\(master) </dev/null >/dev/null 2>\(Template.quote(err))", env: env, timeout: AskPass.timeout + 30)
        if r.cancelled || Task.isCancelled { return (base, "cancelled") }
        guard r.status == 0 else {
            let msg = ((try? String(contentsOfFile: err, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            Log.error("scp", "could not open a connection to \(host) (\(r.timedOut ? "no login in \(Int(AskPass.timeout + 30)) s, killed" : "exit \(r.status)")): \(AppContext.short(msg, 300)); to try it in a terminal: \(master)")
            return (base, "Couldn't connect to \(host).\n\(scpErrorHint(msg: msg, timedOut: r.timedOut))\(msg.isEmpty ? "" : "\n\(msg)")")
        }
        Log.info("scp", "opened a shared connection to \(host) (10 min)")
        return (base, nil)
    }

    /// The environment for ssh/scp: Lens answers passphrase, PIN and touch prompts in a native dialog (no terminal).
    @MainActor private static func sshEnv(_ env: [String: String]) -> [String: String] {
        env.merging(AskPass.environment()) { _, new in new }
    }

    /// Runs one scp command (no time cap: big files take long; ConnectTimeout catches dead hosts) and words the result.
    private static func runSCP(_ cmd: String, env: [String: String], what: String, ok: String) async -> Outcome {
        Log.info("scp", "\(what) $ \(cmd)")
        let started = Date()
        let r = await Runner.run(cmd, env: env, timeout: 6 * 3600)
        if r.cancelled || Task.isCancelled { return .done(nil) }
        let secs = String(format: "%.1f", Date().timeIntervalSince(started))
        guard r.status == 0 else {
            let msg = [r.stderr, r.stdout].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
            let hint = scpErrorHint(msg: msg, timedOut: r.timedOut)
            Log.error("scp", "\(what) failed (\(r.timedOut ? "timeout" : "exit \(r.status)")) after \(secs)s: \(AppContext.short(msg, 400))")
            return .failed("scp \(what) failed.\n\(hint)\(msg.isEmpty ? "" : "\n\(msg)")\n\nLog: ~/Library/Logs/lens/lens.log")
        }
        Log.info("scp", "\(what) done in \(secs)s: \(ok)")
        return .result(text: ok, note: "", original: nil, html: nil, replace: nil)
    }

    /// In the app: hand the transfer to Transfers and close the popup; in the CLI: wait for it.
    private static func transfer(title: String, reveal: String?, _ work: @escaping @MainActor () async -> Outcome) async -> Outcome {
        guard backgroundTransfers else { return await work() }
        Transfers.shared.start(title: title, reveal: reveal, work: work)
        return .done("\(title): running in the background. The menu bar shows it; you'll get a notification when it's done.")
    }

    /// Downloads a remote file/folder via scp into ~/Downloads without ever overwriting an existing path.
    private static func scpDownload(host: String, remotePath: String, env: [String: String]) async -> Outcome {
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path
        let baseName = UniquePath.scpDownloadName(for: remotePath)
        let dest = UniquePath.next(in: downloads, name: baseName, exists: FileManager.default.fileExists(atPath:))
        let e = sshEnv(env)
        let display = dest.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        let spec = scpRemoteSpec(host: host, path: remotePath)
        return await transfer(title: "↓ \(host):\(remotePath)", reveal: dest) {
            let c = await prepareConnection(host: host, env: e)
            if let err = c.error { return err == "cancelled" ? .done(nil) : .failed(err) }
            return await runSCP("scp \(c.options) -- \(spec) \(Template.quote(dest))", env: e, what: "download", ok: "Saved to \(display)")
        }
    }

    /// Uploads local file(s) via scp.
    private static func scpUpload(host: String, sources: [String], remoteDest: String, env: [String: String]) async -> Outcome {
        let quotedSources = sources.map(Template.quote).joined(separator: " ")
        let e = sshEnv(env)
        let names = sources.count == 1 ? URL(fileURLWithPath: sources[0]).lastPathComponent : "\(sources.count) items"
        let spec = scpRemoteSpec(host: host, path: remoteDest)
        return await transfer(title: "↑ \(names) → \(host):\(remoteDest)", reveal: nil) {
            let c = await prepareConnection(host: host, env: e)
            if let err = c.error { return err == "cancelled" ? .done(nil) : .failed(err) }
            return await runSCP("scp \(c.options) -- \(quotedSources) \(spec)", env: e, what: "upload", ok: "Sent \(names) to \(host):\(remoteDest)")
        }
    }

    private static func scpRemoteSpec(host: String, path: String) -> String {
        if path == "~" { return "\(Template.quote(host)):~" }
        if path.hasPrefix("~/") { return "\(Template.quote(host)):~\(Template.quote(String(path.dropFirst())))" }
        return Template.quote("\(host):\(path)")
    }

    private static func scpErrorHint(msg: String, timedOut: Bool) -> String {
        if timedOut { return "Timed out." }
        let lower = msg.lowercased()
        if lower.contains("incorrect passphrase") || lower.contains("agent refused") { return "The key's passphrase / PIN was wrong or the dialog was cancelled." }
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

/// `bash -c COMMAND` in its own process group with Homebrew and ~/.local/bin on PATH; terminates the entire process
/// group immediately on Swift Task cancellation or after `timeout`.
enum Runner {
    struct Result: Sendable {
        var status: Int32
        var stdout: String
        var stderr: String
        var timedOut: Bool = false
        var cancelled: Bool = false
    }

    private final class OutputBox: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func set(_ d: Data) { lock.lock(); data = d; lock.unlock() }
        func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    private final class Handle: @unchecked Sendable {
        private let lock = NSLock()
        private var pgid: pid_t = 0
        private var finished = false
        private var cancelled = false
        private var timedOut = false
        private var killScheduled = false

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func state() -> (timedOut: Bool, cancelled: Bool) {
            lock.lock()
            defer { lock.unlock() }
            return (timedOut, cancelled)
        }

        /// Registers the spawned process group; if cancel/timeout already arrived, signals the group right away.
        func attach(pid: pid_t) {
            lock.lock()
            pgid = pid
            let shouldKill = (cancelled || timedOut) && !killScheduled
            if shouldKill { killScheduled = true }
            let reason = timedOut ? "timeout" : "cancelled"
            lock.unlock()
            if shouldKill { signalGroup(pid, reason: reason) }
        }

        /// Marks the child exited before reaping so no delayed SIGKILL can ever hit a recycled PID.
        func markFinished() -> (timedOut: Bool, cancelled: Bool) {
            lock.lock()
            defer { lock.unlock() }
            finished = true
            pgid = 0
            return (timedOut, cancelled)
        }

        func stop(reason: String, isTimeout: Bool) {
            lock.lock()
            if finished { lock.unlock(); return }
            if isTimeout { timedOut = true } else { cancelled = true }
            let p = pgid
            let shouldSignal = p > 0 && !killScheduled
            if shouldSignal { killScheduled = true }
            lock.unlock()
            if shouldSignal { signalGroup(p, reason: reason) }
        }

        private func signalGroup(_ pid: pid_t, reason: String) {
            DispatchQueue.global().async {
                Log.info("runner", "\(reason): terminating process group -\(pid)")
                kill(-pid, SIGTERM)
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
                    self.lock.lock()
                    let stillActive = !self.finished && self.pgid == pid
                    self.lock.unlock()
                    if stillActive { kill(-pid, SIGKILL) }
                }
            }
        }
    }

    static func run(_ command: String, env extra: [String: String], timeout: TimeInterval) async -> Result {
        let handle = Handle()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                DispatchQueue.global().async {
                    if handle.isCancelled {
                        cont.resume(returning: Result(status: -1, stdout: "", stderr: "", cancelled: true))
                        return
                    }
                    let home = FileManager.default.homeDirectoryForCurrentUser.path
                    var env = ProcessInfo.processInfo.environment
                    env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
                    for (k, v) in extra { env[k] = v }

                    let out = Pipe(), err = Pipe()
                    let devNull = open("/dev/null", O_RDONLY)
                    guard devNull >= 0 else {
                        cont.resume(returning: Result(status: 127, stdout: "", stderr: "Failed to open /dev/null"))
                        return
                    }
                    defer { close(devNull) }

                    var actions: posix_spawn_file_actions_t?
                    posix_spawn_file_actions_init(&actions)
                    defer { posix_spawn_file_actions_destroy(&actions) }
                    posix_spawn_file_actions_adddup2(&actions, devNull, STDIN_FILENO)
                    posix_spawn_file_actions_adddup2(&actions, out.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
                    posix_spawn_file_actions_adddup2(&actions, err.fileHandleForWriting.fileDescriptor, STDERR_FILENO)
                    posix_spawn_file_actions_addchdir(&actions, home)

                    var attr: posix_spawnattr_t?
                    posix_spawnattr_init(&attr)
                    defer { posix_spawnattr_destroy(&attr) }
                    // AppKit ignores SIGTERM and children inherit that: reset every signal so Cancel / kill reach them
                    var all = sigset_t(), none = sigset_t()
                    sigfillset(&all)
                    sigemptyset(&none)
                    posix_spawnattr_setsigdefault(&attr, &all)
                    posix_spawnattr_setsigmask(&attr, &none)
                    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
                    posix_spawnattr_setpgroup(&attr, 0)

                    let args: [String] = ["/bin/bash", "-c", command]
                    var argv: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
                    var envp: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
                    defer {
                        for p in argv { free(p) }
                        for p in envp { free(p) }
                    }

                    var pid: pid_t = 0
                    let rc = posix_spawn(&pid, "/bin/bash", &actions, &attr, &argv, &envp)
                    out.fileHandleForWriting.closeFile()
                    err.fileHandleForWriting.closeFile()
                    guard rc == 0 else {
                        _ = handle.markFinished()
                        out.fileHandleForReading.closeFile()
                        err.fileHandleForReading.closeFile()
                        cont.resume(returning: Result(status: 127, stdout: "", stderr: String(cString: strerror(rc))))
                        return
                    }

                    handle.attach(pid: pid)
                    let killer = DispatchWorkItem {
                        Log.error("runner", "timed out after \(Int(timeout))s: \(AppContext.short(command, 200))")
                        handle.stop(reason: "timeout", isTimeout: true)
                    }
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

                    let outBox = OutputBox(), errBox = OutputBox()
                    let group = DispatchGroup()
                    group.enter()
                    DispatchQueue.global().async {
                        outBox.set(out.fileHandleForReading.readDataToEndOfFile())
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global().async {
                        errBox.set(err.fileHandleForReading.readDataToEndOfFile())
                        group.leave()
                    }

                    // Wait for bash to exit without reaping yet so its pgid stays pinned for any final group kill.
                    var si = siginfo_t()
                    while waitid(P_PID, id_t(pid), &si, WEXITED | WNOWAIT) == -1 && errno == EINTR {}
                    let st = handle.state()
                    if st.cancelled || st.timedOut { kill(-pid, SIGKILL) }
                    let finalState = handle.markFinished()

                    var wstatus: Int32 = 0
                    while waitpid(pid, &wstatus, 0) == -1 && errno == EINTR {}
                    killer.cancel()

                    if finalState.cancelled || finalState.timedOut {
                        _ = group.wait(timeout: .now() + 0.5)
                    } else {
                        group.wait()
                    }
                    let sig = wstatus & 0x7f
                    let exitCode: Int32 = sig == 0 ? ((wstatus >> 8) & 0xff) : (128 + sig)
                    cont.resume(returning: Result(status: exitCode,
                                                  stdout: String(decoding: outBox.get(), as: UTF8.self),
                                                  stderr: String(decoding: errBox.get(), as: UTF8.self),
                                                  timedOut: finalState.timedOut,
                                                  cancelled: finalState.cancelled))
                }
            }
        } onCancel: {
            handle.stop(reason: "cancelled", isTimeout: false)
        }
    }
}
