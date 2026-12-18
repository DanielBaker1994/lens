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
        /// true when a quoted reply/forward thread is present (distinct from a trailing signature on a fresh draft)
        var isReply = false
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
        /// paste as plain text using Paste and Match Style (⌥⇧⌘V) and clear enclosing styled spans first (Strip formatting)
        var matchStyle = false
        var clearFirst = false
        /// grammar fixes: change only these words in place (last first), so the app keeps its paragraphs, fonts and links
        var edits: [InPlaceEdits.Edit]?
    }

    enum Outcome: Sendable {
        /// finished; optional message (`persistent: true` waits for the user to dismiss instead of auto-closing in 1.2 s)
        case done(String?, persistent: Bool = false)
        /// text to preview; `safetyWarning` renders in a dedicated non-truncated banner; `replace` non-nil = Accept pastes back
        case result(text: String, note: String, safetyWarning: String?, original: String?, html: String?, replace: Replace?)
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

    /// True when the local `mdgen` + `rex` pipeline backing Haiku writing actions is installed.
    static var isHaikuAvailable: Bool {
        findExecutable("mdgen") != nil && findRex() != nil
    }

    /// Human-readable reason an action should be greyed out in UI, or nil when available.
    static func unavailableReason(for action: Action, config: Config) -> String? {
        if action.run == "lens:apple-fm-grammar" {
            let st = LocalAI.status(config: config)
            return st.isUsable ? nil : st.summary
        }
        if action.run.contains("mdgen polish") {
            return missingDependency(for: action.run, htmlRun: nil)
        }
        if action.run == "lens:paste-md-outlook", findExecutable("mdgen") == nil {
            return "mdgen is not installed on PATH."
        }
        if action.run == DefaultActions.sshSpaceRun, findRex() == nil {
            return "Needs Rex"   // the row's badge says it as is; the row does nothing
        }
        return nil
    }

    private static let rexCacheLock = NSLock()
    private nonisolated(unsafe) static var rexCache: (at: CFAbsoluteTime, path: String?)?

    /// `rex` on Lens's search PATH, else where Rex.app keeps it (`Rex.fallbackPaths`). Cached 60 s so Hyper+S avoids repeated PATH probes.
    static func findRex(fresh: Bool = false) -> String? {
        let now = CFAbsoluteTimeGetCurrent()
        if !fresh {
            rexCacheLock.lock()
            let hit = rexCache
            rexCacheLock.unlock()
            if let hit, now - hit.at < 60 { return hit.path }
        }
        let found: String?
        if let p = findExecutable("rex") { found = p }
        else {
            let fm = FileManager.default
            found = Rex.fallbackPaths.map { ($0 as NSString).expandingTildeInPath }.first { fm.isExecutableFile(atPath: $0) }
        }
        rexCacheLock.lock()
        rexCache = (now, found)
        rexCacheLock.unlock()
        return found
    }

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
        Log.info("run", "\(a.id) in \(ctx.bundleID)\(item.entity.map { " on \($0.kind.rawValue) \(AppContext.short($0.value, 60))" } ?? "")\(pick.map { " pick=\($0.title)" } ?? "")\(pick2.map { " pick2=\($0.title)" } ?? "")\(input.map { " input=\($0.count) chars" } ?? "")")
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
        var isReply = false
        var mineRange: NSRange?
        var allowReplace = true
        var safetyNote = ""
        var threadContext: String?
        if (a.mineOnly || a.replyContext) && !text.isEmpty {
            let parts = EmailSplit.split(text, windowTitle: selectAll ? ctx.windowTitle : nil)
            let restLen = (parts.rest as NSString).length
            let sigLen = (parts.signature as NSString).length
            isReply = restLen > 0
            untouched = restLen
            if a.replyContext {
                guard restLen > 0 else {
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
                if restLen > 0 || sigLen > 0 {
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
            } else if restLen > 0 || parts.uncertain {
                guard !parts.mine.isEmpty else {
                    return .failed("Your selection is inside the quoted thread; select only your own message.")
                }
                if restLen > 0 { text = parts.mine }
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
            Log.info("run", "\(a.id) your message: \(parts.mineLength) chars; signature untouched: \(sigLen) chars; quoted thread untouched: \(restLen) chars; uncertain=\(parts.uncertain)")
        }
        // web editors report each typed line as one "\n": make them paragraphs so the agent and Markdown keep them
        if a.output == .replace && (a.mineOnly || a.replyContext) && !a.keepLines { text = EmailText.paragraphs(text) }
        Log.info("run", "\(a.id) input: \(a.input.rawValue), \(text.count) chars\(threadContext.map { " + \($0.count) chars thread context" } ?? "")\(selectAll ? " (whole field)" : "")\(files.isEmpty ? "" : ", \(files.count) files")")
        if a.input != .none && text.isEmpty { return .failed("Nothing to work on: no selection or text found in \(ctx.appName).") }
        if a.run.hasPrefix("lens:") {
            return await builtin(
                String(a.run.dropFirst(5)), item: item, ctx: ctx, text: text, files: files,
                pick: pick, pick2: pick2, input: input, fieldSnapshot: fieldSnapshot,
                selectAll: selectAll, mineRange: mineRange, untouched: untouched, isReply: isReply,
                allowReplace: allowReplace, safetyNote: safetyNote, config: config
            )
        }

        if let depError = missingDependency(for: a.run, htmlRun: a.htmlRun) {
            Log.error("run", "\(a.id) \(depError)")
            return .failed(depError)
        }

        // 2. command (unique per-run slug so concurrent background jobs of the same action never clobber {file}/{base})
        let runSlug = "\(a.id)-\(UUID().uuidString.prefix(8))"
        var values = ["text": text, "url": ctx.url ?? "", "app": ctx.bundleID]
        if let e = item.entity { values["entity"] = e.value; values["target"] = e.target }
        if let pick { values["pick"] = pick.value; values["pick_title"] = pick.title }
        if let pick2 { values["pick2"] = pick2.value; values["pick2_title"] = pick2.title }
        values["base"] = cache.appendingPathComponent(runSlug).path
        if let input { values["input"] = input }
        values["files"] = files.map(Template.quote).joined(separator: " ")
        var file: URL?
        defer { if let file { try? FileManager.default.removeItem(at: file) } }
        let fileInput = threadContext.map { ReplyPrompt.format(notes: text, thread: $0) } ?? text
        if Template.usesFile(a.run) {
            try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            let f = cache.appendingPathComponent("\(runSlug).md")
            do { try fileInput.write(to: f, atomically: true, encoding: .utf8) } catch { return .failed("Could not write temporary file: \(error.localizedDescription)") }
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
            let why = r.timedOut ? "timed out after 2 min" : "exit \(r.status)"
            Log.error("run", "\(a.id) \(why) after \(secs)s: \(AppContext.short(msg, 600))")
            let detail = msg.isEmpty ? "" : "\n\(AppContext.short(msg, 280))"
            return .failed("\(a.title) failed (\(why)).\(detail)\n\nSee Open Log in the Lens menu bar for details.")
        }
        Log.info("run", "\(a.id) exit \(r.status) after \(secs)s, \(r.stdout.count) chars out")
        if a.askOptional, let input, !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            History.shared.recordRewrite(input)
        }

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
                return .failed("No reply was generated.")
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
            var summaryNotes: [String] = []
            if untouched > 0 && allowReplace {
                summaryNotes.append("Only your message changes; the quoted thread below (\(untouched) chars) stays untouched.")
            }
            if !note.isEmpty { summaryNotes.append(note) }
            var replace: Replace? = allowReplace
                ? Replace(selectAll: selectAll, range: mineRange, html: html, untouched: untouched, isReply: isReply,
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
            return .result(text: produced, note: summaryNotes.joined(separator: "\n"),
                           safetyWarning: safetyNote.isEmpty ? nil : safetyNote,
                           original: text, html: html, replace: replace)
        case .clipboard:
            TextIO.setClipboard(produced)
            return .done("Copied to the clipboard.")
        case .show:
            let all = [r.stdout, r.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            return .result(text: all.isEmpty ? "(no output)" : all, note: "", safetyWarning: nil, original: nil, html: nil, replace: nil)
        case .none:
            let last = r.stdout.split(separator: "\n").last.map(String.init)
            return .done(last)
        }
    }

    private static func missingDependency(for run: String, htmlRun: String?) -> String? {
        let usesMdgen = run.contains("mdgen ") || (htmlRun?.contains("mdgen ") ?? false)
        if usesMdgen && findExecutable("mdgen") == nil {
            return "mdgen is not installed on PATH (~/.local/bin or Homebrew)."
        }
        if run.contains("mdgen polish") && findRex() == nil {
            return "rex is not installed (Rex.app; required for AI writing actions)."
        }
        return nil
    }

    /// Markdown → the Outlook HTML your mdgen email pipeline makes ({file} in, {base}.email.html out); nil on failure.
    private static func outlookHTML(_ markdown: String, run: String, id: String, env: [String: String]) async -> String? {
        let dir = cache.appendingPathComponent("html", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let slug = "\(id)-\(UUID().uuidString.prefix(8))"
        let md = dir.appendingPathComponent("\(slug).md"), base = dir.appendingPathComponent(slug).path
        defer {
            try? FileManager.default.removeItem(at: md)
            try? FileManager.default.removeItem(atPath: base + ".email.html")
        }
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
                                pick: PickOption?, pick2: PickOption?, input: String?, fieldSnapshot: String?,
                                selectAll: Bool, mineRange: NSRange?, untouched: Int, isReply: Bool,
                                allowReplace: Bool, safetyNote: String, config: Config) async -> Outcome {
        switch name {
        case "apple-fm-grammar":
            let isWebex = ctx.bundleID == "Cisco-Systems.Spark"
            switch await LocalAI.fixGrammar(text, webex: isWebex, config: config) {
            case .failure(let err):
                if case .cancelled = err { return .done(nil) }
                return .failed(err.message)
            case .success(let modelRevised):
                if Task.isCancelled { return .done(nil) }
                // names, @mentions, emails, links, code, Markdown and identifiers stay exactly as written
                let localRevised = ProtectedText.restore(original: text, revised: modelRevised, context: fieldSnapshot ?? "")   // the quoted thread knows the names
                if localRevised != modelRevised { Log.info("run", "\(item.action.id): put back changes the model made to protected text (names, mentions, Markdown, identifiers)") }
                if localRevised == text { return .done("No spelling or grammar issues found.") }
                var replace: Replace? = allowReplace
                    ? Replace(selectAll: selectAll, range: mineRange, html: nil, untouched: untouched, isReply: isReply,
                              original: text, fieldSnapshot: fieldSnapshot, focusedRole: ctx.focusedRole,
                              selectionRange: (!selectAll && mineRange == nil) ? ctx.selectionRange : nil)
                    : nil
                if replace != nil, selectAll || mineRange != nil,
                   let fs = fieldSnapshot, fs.hasPrefix(text),
                   let edits = InPlaceEdits.edits(original: text, revised: localRevised), !edits.isEmpty {
                    replace?.edits = edits
                    Log.info("run", "\(item.action.id) \(edits.count) word edits in place (Apple FM)")
                }
                let note = untouched > 0 && allowReplace
                    ? "Apple FM (on-device) · quoted thread below (\(untouched) chars) stays untouched."
                    : "Apple FM (on-device)."
                return .result(text: localRevised, note: note, safetyWarning: safetyNote.isEmpty ? nil : safetyNote,
                               original: text, html: nil, replace: replace)
            }
        case "strip-formatting":
            let clean = PlainTextClean.normalize(text)
            guard !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failed("Nothing to strip: no text found in \(ctx.appName).")
            }
            let replace: Replace? = allowReplace
                // one font, one size, no styling: Outlook's default (Aptos 12 pt) on every line, whatever was there
                ? Replace(selectAll: selectAll, range: mineRange, html: PlainTextClean.uniformHTML(clean), untouched: untouched,
                          isReply: isReply, original: text, fieldSnapshot: fieldSnapshot, focusedRole: ctx.focusedRole,
                          selectionRange: (!selectAll && mineRange == nil) ? ctx.selectionRange : nil,
                          clearFirst: true)
                : nil
            return .result(
                text: clean,
                note: untouched > 0 ? "Aptos 12 pt, no formatting; quoted thread untouched." : "Aptos 12 pt, no formatting.",
                safetyWarning: safetyNote.isEmpty ? nil : safetyNote,
                original: nil, html: nil, replace: replace
            )
        case "paste-md-outlook":
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failed("Clipboard is empty.") }
            guard findExecutable("mdgen") != nil else {
                let err = "mdgen is not installed on PATH (~/.local/bin or Homebrew)."
                Log.error("run", "\(item.action.id) \(err)")
                return .failed(err)
            }
            let htmlRun = item.action.htmlRun ?? DefaultActions.emailHTMLRun
            guard let html = await outlookHTML(text, run: htmlRun, id: item.action.id, env: config.environment) else {
                if Task.isCancelled { return .done(nil) }
                return .failed("Could not format Markdown as HTML. See Open Log in the Lens menu bar for details.")
            }
            guard !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failed("Formatting produced empty HTML.")
            }
            let replace = Replace(selectAll: false, range: nil, html: html, untouched: 0, original: "",
                                  fieldSnapshot: fieldSnapshot, focusedRole: ctx.focusedRole,
                                  selectionRange: nil, insertAtCursor: true)
            return .result(text: text, note: "", safetyWarning: nil, original: nil, html: html, replace: replace)
        case "paste-table-outlook":   // the clipboard's text as an inline-styled HTML table at the cursor (Text to Table's ⌘⏎, without the box)
            let table = TextTable.parse(text)
            guard !table.isEmpty, table.columns >= 2 else { return .failed("The clipboard has no table: tab, | pipe, comma or column-separated text.") }
            let html = TextTable.outlook(table)
            let replace = Replace(selectAll: false, range: nil, html: html, untouched: 0, original: "",
                                  fieldSnapshot: fieldSnapshot, focusedRole: ctx.focusedRole,
                                  selectionRange: nil, insertAtCursor: true)
            return .result(text: TextTable.markdown(table), note: "", safetyWarning: nil, original: nil, html: html, replace: replace)
        case "webex-attach-here":
            // the chat you're in: no token, no chat picker; the file waits in the message box, never sent
            guard let path = pick?.value, FileManager.default.fileExists(atPath: path) else { return .failed("No file chosen.") }
            switch await TextIO.attachHere([path], webexPID: ctx.pid) {
            case .pasted:
                Log.info("run", "\(item.action.id) attached \((path as NSString).lastPathComponent) in the open Webex chat (not sent)")
                return .done("Attached to your message — press Enter in Webex to send.")
            case .clipboardOnly(let reason):
                return .done("File copied to clipboard because \(reason).\nClick the message box in Webex and press ⌘V.", persistent: true)
            }
        case "scp-down":   // a user's per-path row (settings.toml); the built-in download is the marking picker (F14)
            guard let host = pick?.value, !host.isEmpty else { return .failed("No server chosen.") }
            let remote = (item.entity?.value ?? input ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !remote.isEmpty else { return .failed("No remote path given.") }
            return await scpDownload(host: host, remotePath: remote, env: config.environment, ctx: ctx)
        case "scp-up":
            guard let host = pick?.value, !host.isEmpty else { return .failed("No server chosen.") }
            let sources = !files.isEmpty ? files : item.entity.map { [$0.target] } ?? []
            guard !sources.isEmpty else { return .failed("No local files to send.") }
            let dest = (input ?? "~").trimmingCharacters(in: .whitespacesAndNewlines)
            return await scpUpload(host: host, sources: sources, remoteDest: dest.isEmpty ? "~" : dest, env: config.environment, ctx: ctx)
        case "scp-up-mkdir":   // a whole file set: its subfolder is made on the server first (mkdir -p), then the upload
            guard let host = pick?.value, !host.isEmpty else { return .failed("No server chosen.") }
            guard !files.isEmpty else { return .failed("No local files to send.") }
            let dest = (input ?? "~").trimmingCharacters(in: .whitespacesAndNewlines)
            return await scpUpload(host: host, sources: files, remoteDest: dest.isEmpty ? "~" : dest, env: config.environment, ctx: ctx, mkdir: true)
        default:
            return .failed("Unknown built-in lens:\(name)")
        }
    }

    /// Set by the app: transfers run as background jobs (JobCenter). The CLI waits for them.
    static var backgroundTransfers = false

    /// scp options, after making sure a shared ssh connection to `host` is open. scp itself never opens one (it passes
    /// ControlMaster=no), so Lens starts it with `ssh -fN`: one passphrase / PIN / touch, then every transfer for 10 min
    /// reuses it. Uses the host's own ControlPath when your ssh config sets one, else Lens's. nil error = ready.
    private static func prepareConnection(host: String, env: [String: String], handoff: String? = nil) async -> (options: String, error: String?) {
        let q = Template.quote(host)
        // setup chatter (ssh's whole config, "no control socket") is not the job's output: say what happens instead
        let say = JobOutput.sink
        let quiet: @Sendable (String) -> Void = { _ in }
        let path = await controlPathOption(host: host, env: env)
        let base = "-r -o ConnectTimeout=10\(path)"
        if await Runner.run("ssh\(path) -O check \(q)", env: env, timeout: 5, onOutput: quiet).status == 0 {
            Log.info("scp", "reusing the open connection to \(host)")
            say?("Using the open connection to \(host)\n")
            return (base, nil)
        }
        let err = cache.appendingPathComponent("cm-\(UUID().uuidString.prefix(8)).err").path
        defer { try? FileManager.default.removeItem(atPath: err) }
        // the master detaches after login; its output goes to files so Runner isn't left waiting on its pipes.
        // Bounded: the passphrase panel cancels itself after AskPass.timeout, Runner kills ssh soon after.
        var master = "ssh\(path) -o ControlMaster=yes -o ControlPersist=10m -o ConnectTimeout=10 -fN \(q)"
        var env = env
        if let handoff, let lens = Bundle.main.executablePath {
            // no askpass here: LENS_ASKPASS=1 would make `Lens pam-run` itself the askpass panel, and SSH_ASKPASS_REQUIRE
            // would send ssh's password prompt there instead of to sshpass's pty (it then waited until killed)
            for k in AskPass.variables { env[k] = nil }
            // a [pam] server: the typed password, fetched by `Lens pam-run` from the handoff socket into sshpass's
            // environment only (never this command line); password logins only
            master = "\(Template.quote(lens)) pam-run --handoff \(Template.quote(handoff)) -- ssh\(path) "
                + SSHSpace.passwordOptions.map(Template.quote).joined(separator: " ")
                + " -o ControlMaster=yes -o ControlPersist=10m -o ConnectTimeout=10 -fN \(q)"
        }
        say?("Connecting to \(host)…\n")
        let r = await Runner.run("\(master) </dev/null >/dev/null 2>\(Template.quote(err))", env: env, timeout: AskPass.timeout + 30, onOutput: quiet)
        if r.cancelled || Task.isCancelled { return (base, "cancelled") }
        guard r.status == 0 else {
            if handoff != nil && r.status == 5 {
                Log.error("scp", "\(host): wrong password (sshpass exit 5)")
                return (base, "Wrong password for \(host): start the transfer again and retype it.")
            }
            let msg = ((try? String(contentsOfFile: err, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            Log.error("scp", "could not open a connection to \(host) (\(r.timedOut ? "no login in \(Int(AskPass.timeout + 30)) s, killed" : "exit \(r.status)")): \(AppContext.short(msg, 300)); to try it in a terminal: \(handoff == nil ? master : "ssh \(host)")")
            return (base, "Couldn't connect to \(host).\n\(scpErrorHint(msg: msg, timedOut: r.timedOut))\(msg.isEmpty ? "" : "\n\(msg)")")
        }
        Log.info("scp", "opened a shared connection to \(host) (10 min)\(handoff != nil ? ", password: (given)" : "")")
        say?("Connected to \(host)\n")
        return (base, nil)
    }

    /// ` -o ControlPath=…` (Lens's own folder) unless the host's ssh config sets a ControlPath.
    private static func controlPathOption(host: String, env: [String: String]) async -> String {
        let g = await Runner.run("ssh -G \(Template.quote(host))", env: env, timeout: 5, onOutput: { _ in })
        let configured = g.stdout.split(separator: "\n").first { $0.hasPrefix("controlpath ") }.map { String($0.dropFirst(12)) }
        guard configured == nil || configured == "none" else { return "" }
        let dir = cache.appendingPathComponent("cm").path
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return " -o ControlPath=\(Template.quote(dir + "/%C"))"
    }

    /// True when a shared connection to `host` is open (a [pam] server then needs no password for this transfer).
    @MainActor static func connectionOpen(host: String, env: [String: String]) async -> Bool {
        let e = sshEnv(env)
        let path = await controlPathOption(host: host, env: e)
        return await Runner.run("ssh\(path) -O check \(Template.quote(host))", env: e, timeout: 5, onOutput: { _ in }).status == 0
    }

    /// A [pam] server's shared connection, opened with the password behind `handoff` (one fetch). nil = open.
    @MainActor static func openPAMConnection(host: String, handoff: String, env: [String: String]) async -> String? {
        await prepareConnection(host: host, env: sshEnv(env), handoff: handoff).error
    }

    /// Files (not folders) in `directory` on `host`, newest first, at most 60, secrets left out; [] when the folder
    /// can't be listed. Reuses the shared ssh connection (`prepareConnection`), so a passphrase / PIN is asked once.
    /// Usage: `await Executor.listRemoteFiles(host: "mediaserver", directory: "~/builds", env: config.environment)`
    @MainActor static func listRemoteFiles(host: String, directory: String, env: [String: String]) async -> [String] {
        let e = sshEnv(env)
        let c = await prepareConnection(host: host, env: e)
        if let err = c.error {
            Log.error("ssh", "listing \(host):\(directory) skipped: \(AppContext.short(err, 200))")
            return []
        }
        // prepareConnection's options are scp's: drop -r, which ssh doesn't take
        let opts = c.options.split(separator: " ").filter { $0 != "-r" }.joined(separator: " ")
        let remote = TransferPaths.remoteListCommand(directory)
        let cmd = "ssh \(opts) \(Template.quote(host)) \(Template.quote(remote))"
        let r = await Runner.run(cmd, env: e, timeout: 20, onOutput: { _ in })
        let files = TransferPaths.parseListing(r.stdout, dir: directory)
        Log.info("ssh", "listed \(host):\(directory): \(files.count) files (exit \(r.status)\(r.timedOut ? ", timed out" : ""))")
        return files
    }

    /// The names in `dir` on `host` as `ls -1p` prints them (folders end in `/`), over the shared connection; [] when
    /// it can't be listed. For Tab completion in the folder step. Usage: `await Executor.listRemoteEntries(host: "media", dir: "/srv/")`
    @MainActor static func listRemoteEntries(host: String, dir: String, env: [String: String]) async -> [String] {
        let e = sshEnv(env)
        let c = await prepareConnection(host: host, env: e)
        if c.error != nil { return [] }
        let opts = c.options.split(separator: " ").filter { $0 != "-r" }.joined(separator: " ")
        let cmd = "ssh \(opts) \(Template.quote(host)) \(Template.quote(RemoteDirs.lsCommand(dir: dir, hidden: true)))"
        let r = await Runner.run(cmd, env: e, timeout: 10, onOutput: { _ in })
        return r.status == 0 ? r.stdout.split(separator: "\n").map(String.init) : []
    }

    /// The environment for ssh/scp: Lens answers passphrase, PIN and touch prompts in a native dialog (no terminal).
    @MainActor private static func sshEnv(_ env: [String: String]) -> [String: String] {
        env.merging(AskPass.environment()) { _, new in new }
    }

    /// Runs one scp command (no time cap: big files take long; ConnectTimeout catches dead hosts) and words the result.
    private static func runSCP(_ cmd: String, env: [String: String], what: String, ok: String) async -> Outcome {
        Log.info("scp", "\(what) $ \(cmd)")
        let started = Date()
        // a pseudo-terminal, so scp prints its progress meter (Activity shows %, rate, time left)
        let r = await Runner.run(cmd, env: env, timeout: 6 * 3600, pty: true)
        if r.cancelled || Task.isCancelled { return .done(nil) }
        let secs = String(format: "%.1f", Date().timeIntervalSince(started))
        guard r.status == 0 else {
            let msg = scpMessage([r.stderr, r.stdout].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? "")
            let hint = scpErrorHint(msg: msg, timedOut: r.timedOut)
            Log.error("scp", "\(what) failed (\(r.timedOut ? "timeout" : "exit \(r.status)")) after \(secs)s: \(AppContext.short(msg, 400))")
            return .failed("scp \(what) failed.\n\(hint)\(msg.isEmpty ? "" : "\n\(msg)")\n\nLog: ~/Library/Logs/lens/lens.log")
        }
        Log.info("scp", "\(what) done in \(secs)s: \(ok)")
        return .result(text: ok, note: "", safetyWarning: nil, original: nil, html: nil, replace: nil)
    }

    /// scp's output on a terminal holds its progress meter (`\r` updates): keep only the lines that say something.
    private static func scpMessage(_ raw: String) -> String {
        var acc = LineAccumulator()
        var lines = acc.feed(raw)
        if let rest = acc.flush() { lines.append(rest) }
        return lines.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && ProgressLine.parse($0) == nil }
            .joined(separator: "\n")
    }

    /// In the app: a background job (Activity, orb segment, notification) and the popup closes at once, no "Started…"
    /// panel (the pip and menu bar icon pulse); in the CLI: wait for it.
    private static func transfer(_ record: JobRecord, _ work: @escaping @MainActor () async -> Outcome) async -> Outcome {
        guard backgroundTransfers else { return await work() }
        let (_, started) = JobCenter.shared.start(record, work: work)
        return started ? .done(nil) : .done("Already running: \(record.title)\nSee Activity (⌘Y).", persistent: true)
    }

    /// Runs a transfer again from Activity (a job from an earlier session).
    static func retry(_ spec: RetrySpec, config: Config, appName: String, bundleID: String) {
        var ctx = AppContext()
        ctx.appName = appName
        ctx.bundleID = bundleID
        Task { @MainActor in
            switch spec {
            case .scpUp(let host, let sources, let dest): _ = await scpUpload(host: host, sources: sources, remoteDest: dest, env: config.environment, ctx: ctx)
            case .scpDown(let host, let remote, let to): _ = await scpDownload(host: host, remotePath: remote, env: config.environment, ctx: ctx, toFolder: to)
            }
        }
    }

    /// Downloads each server path into `to` (absolute; nil = ~/Downloads) as its own background job (shared
    /// connection, no overwrite). Usage: `Executor.download(host: "media", paths: ["/srv/a.png"], config: c, ctx: ctx)`
    static func download(host: String, paths: [String], to folder: String? = nil, config: Config, ctx: AppContext) {
        Task { @MainActor in
            for p in paths { _ = await scpDownload(host: host, remotePath: p, env: config.environment, ctx: ctx, toFolder: folder) }
        }
    }

    /// Downloads a remote file/folder via scp into `toFolder` (made when missing; nil = ~/Downloads) without ever
    /// overwriting an existing path.
    private static func scpDownload(host: String, remotePath: String, env: [String: String], ctx: AppContext, toFolder: String? = nil) async -> Outcome {
        let downloads = toFolder ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path
        try? FileManager.default.createDirectory(atPath: downloads, withIntermediateDirectories: true)
        let baseName = UniquePath.scpDownloadName(for: remotePath)
        let dest = UniquePath.next(in: downloads, name: baseName, exists: FileManager.default.fileExists(atPath:))
        let e = sshEnv(env)
        let display = dest.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        let spec = SCPCommand.remoteSpec(host: host, path: remotePath)
        let folder = (dest as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        var rec = JobRecord(actionID: "path-scp-down", title: JobTitles.download(remotePath: remotePath, host: host, to: folder),
                            kind: .transfer, appName: ctx.displayAppName,
                            bundleID: ctx.bundleID, key: "scp-down:\(host):\(remotePath)", host: host,
                            retry: .scpDown(host: host, remote: remotePath, to: toFolder), reveal: dest)
        rec.subject = remotePath
        return await transfer(rec) {
            let c = await prepareConnection(host: host, env: e)
            if let err = c.error { return err == "cancelled" ? .done(nil) : .failed(err) }
            let res = await runSCP(SCPCommand.shell(options: c.options, sources: [spec], dest: Template.quote(dest)), env: e, what: "download", ok: "Saved to \(display)")
            if case .result = res {
                History.shared.recordSSH(host: host)
                History.shared.recordRemoteTransfer(host: host, remotePath: remotePath, isDirectory: false)
                History.shared.recordTransfer(host: host, path: remotePath, direction: .download)
            }
            return res
        }
    }

    /// Uploads local file(s) via scp.
    /// Uploads files to `host:dest` from outside the palette (`Lens sets upload NAME --to HOST:/path`): the folder
    /// is made first when `mkdir`; a [pam] server's connection must already be open (`openPAMConnection`).
    static func upload(host: String, sources: [String], dest: String, mkdir: Bool, config: Config, ctx: AppContext) async -> Outcome {
        await scpUpload(host: host, sources: sources, remoteDest: dest, env: config.environment, ctx: ctx, mkdir: mkdir)
    }

    /// `mkdir -p` for a server folder as one remote command (`~/x y` → `mkdir -p -- "$HOME"/'x y'`).
    static func remoteMkdir(_ path: String) -> String { "mkdir -p -- " + TransferPaths.remoteShellQuoted(path) }

    private static func scpUpload(host: String, sources: [String], remoteDest: String, env: [String: String], ctx: AppContext, mkdir: Bool = false) async -> Outcome {
        let quotedSources = sources.map(Template.quote).joined(separator: " ")
        let e = sshEnv(env)
        let names = JobTitles.payload(sources, isFolder: isDirectory)
        let spec = SCPCommand.remoteSpec(host: host, path: remoteDest)
        var rec = JobRecord(actionID: ctx.bundleID == "com.apple.finder" ? "finder-scp" : "terminal-scp-up",
                            title: JobTitles.upload(sources, host: host, dest: remoteDest, isFolder: isDirectory),
                            kind: .transfer, appName: ctx.displayAppName, bundleID: ctx.bundleID,
                            key: "scp-up:\(host):\(remoteDest):\(sources.joined(separator: "|"))", host: host,
                            retry: .scpUp(host: host, sources: sources, dest: remoteDest))
        rec.subject = sources.count == 1 ? sources[0] : nil
        return await transfer(rec) {
            let c = await prepareConnection(host: host, env: e)
            if let err = c.error { return err == "cancelled" ? .done(nil) : .failed(err) }
            if mkdir {
                let sshOpts = c.options.hasPrefix("-r ") ? String(c.options.dropFirst(3)) : c.options   // -r is scp's
                let r = await Runner.run("ssh \(sshOpts) \(Template.quote(host)) \(Template.quote(remoteMkdir(remoteDest)))", env: e, timeout: 30)
                guard r.status == 0 else {
                    Log.error("scp", "mkdir \(host):\(remoteDest) failed (exit \(r.status)): \(AppContext.short(r.stderr, 300))")
                    return .failed("Couldn't make the folder \(remoteDest) on \(host).\n\(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
                }
                Log.info("scp", "made the folder \(host):\(remoteDest)")
            }
            let res = await runSCP(SCPCommand.shell(options: c.options, sources: [quotedSources], dest: spec), env: e, what: "upload", ok: "Sent \(names) to \(host):\(remoteDest)")
            if case .result = res {
                History.shared.recordSSH(host: host, remoteDir: remoteDest)
                for source in sources { History.shared.recordLocalTransfer(filePath: source) }
                History.shared.recordRemoteTransfer(host: host, remotePath: remoteDest, isDirectory: true)
                History.shared.recordTransfer(host: host, path: remoteDest, direction: .upload)
            }
            return res
        }
    }

    private static func isDirectory(_ path: String) -> Bool {
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &d) && d.boolValue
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
        func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
        func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    /// Reads `fd` to the end (EOF, or EIO when a pty's other side is closed), keeping everything in `box` and handing
    /// each chunk to `onOutput` as it arrives (UTF-8 sequences split across reads are carried over).
    private static func pump(_ fd: Int32, into box: OutputBox, onOutput: (@Sendable (String) -> Void)?) {
        var buf = [UInt8](repeating: 0, count: 65536)
        var carry: [UInt8] = []
        while true {
            let n = read(fd, &buf, buf.count)
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { break }
            let chunk = Array(buf[0..<n])
            box.append(Data(chunk))
            guard let onOutput else { continue }
            var bytes = carry + chunk
            carry = []
            // keep an unfinished multi-byte character for the next read
            var cut = bytes.count
            for back in 1...min(3, bytes.count) {
                let b = bytes[bytes.count - back]
                if b & 0xC0 == 0x80 { continue }                       // continuation byte
                let need = b >= 0xF0 ? 4 : b >= 0xE0 ? 3 : b >= 0xC0 ? 2 : 1
                if need > back { cut = bytes.count - back }
                break
            }
            if cut < bytes.count { carry = Array(bytes[cut...]); bytes.removeSubrange(cut...) }
            if !bytes.isEmpty { onOutput(String(decoding: bytes, as: UTF8.self)) }
        }
        if let onOutput, !carry.isEmpty { onOutput(String(decoding: carry, as: UTF8.self)) }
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

    /// `onOutput`: each chunk of stdout/stderr as it arrives (background jobs show it live).
    /// `pty`: the command runs on a pseudo-terminal that is its controlling terminal (via `script`), so tools that only
    /// report progress there do (scp draws its meter only in the terminal's foreground process group); stdout and
    /// stderr arrive merged in `stdout`, `\r` updates as they are. Cancel kills `script`: closing the terminal hangs
    /// the command up.
    /// `script`'s echo of the end of input ("^D" and two backspaces).
    nonisolated static func dropEOT(_ s: String) -> String {
        guard s.contains("^D") else { return s }
        return s.replacingOccurrences(of: "^D\u{8}\u{8}", with: "").replacingOccurrences(of: "^D", with: "")
    }

    static func run(_ command: String, env extra: [String: String], timeout: TimeInterval,
                    pty: Bool = false, onOutput: (@Sendable (String) -> Void)? = nil) async -> Result {
        let handle = Handle()
        let onOutput = onOutput ?? JobOutput.sink   // inside a job: its output streams to Activity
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

                    let args: [String] = pty ? ["/usr/bin/script", "-q", "/dev/null", "/bin/bash", "-c", command] : ["/bin/bash", "-c", command]
                    var argv: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
                    var envp: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
                    defer {
                        for p in argv { free(p) }
                        for p in envp { free(p) }
                    }

                    var pid: pid_t = 0
                    let rc = posix_spawn(&pid, pty ? "/usr/bin/script" : "/bin/bash", &actions, &attr, &argv, &envp)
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
                    // script echoes the end of its (empty) stdin as "^D" + backspaces: not output
                    var sink = onOutput
                    if pty, let f = onOutput { sink = { (chunk: String) in f(Runner.dropEOT(chunk)) } }
                    let streamTo = sink
                    group.enter()
                    DispatchQueue.global().async {
                        pump(out.fileHandleForReading.fileDescriptor, into: outBox, onOutput: streamTo)
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global().async {
                        pump(err.fileHandleForReading.fileDescriptor, into: errBox, onOutput: streamTo)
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
                    } else if pty {
                        // a background process the command left behind can keep the terminal open: don't wait on it
                        if group.wait(timeout: .now() + 2) == .timedOut { Log.info("runner", "terminal output still open 2 s after exit") }
                    } else {
                        group.wait()
                    }
                    let sig = wstatus & 0x7f
                    let exitCode: Int32 = sig == 0 ? ((wstatus >> 8) & 0xff) : (128 + sig)
                    let stdoutText = String(decoding: outBox.get(), as: UTF8.self)
                    cont.resume(returning: Result(status: exitCode,
                                                  stdout: pty ? Runner.dropEOT(stdoutText) : stdoutText,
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
