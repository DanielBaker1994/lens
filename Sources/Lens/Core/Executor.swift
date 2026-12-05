import AppKit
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
    }

    enum Outcome: Sendable {
        /// finished; optional one-line message
        case done(String?)
        /// text to preview; `replace` non-nil = Accept pastes it back that way
        case result(text: String, note: String, replace: Replace?)
        case failed(String)
    }

    static let cache = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/lens")

    /// `pick` / `input`: what the popup's pick and ask steps returned ({pick}, {input}).
    static func perform(_ item: PaletteItem, ctx: AppContext, config: Config, pick: PickOption? = nil, pick2: PickOption? = nil, input: String? = nil) async -> Outcome {
        let a = item.action
        let started = Date()
        Log.info("run", "\(a.id) in \(ctx.bundleID)\(item.entity.map { " on \($0.kind.rawValue) \(AppContext.short($0.value, 60))" } ?? "")\(pick.map { " pick=\($0.title)" } ?? "")\(pick2.map { " pick2=\($0.title)" } ?? "")\(input.map { " input=\($0)" } ?? "")")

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
            if text.isEmpty { text = await TextIO.copy(selectAll: false) ?? "" }
        case .field:
            (text, selectAll) = (await fieldText(ctx), true)
        case .selectionOrField:
            text = ctx.selection ?? ""
            if text.isEmpty { (text, selectAll) = (await fieldText(ctx), true) }
        case .files:
            files = await TextIO.copyFiles()
            text = files.joined(separator: "\n")
            if files.isEmpty { return .failed("No files selected in \(ctx.appName).") }
        }
        var untouched = 0
        var mineRange: NSRange?
        if a.mineOnly && !text.isEmpty {
            let parts = EmailSplit.split(text)
            untouched = (parts.rest as NSString).length
            if untouched > 0 && selectAll {   // the field holds a reply thread: edit and later select only your part
                text = parts.mine
                mineRange = NSRange(location: 0, length: parts.mineLength)
                selectAll = false
            } else if untouched > 0 {
                text = parts.mine
            }
            Log.info("run", "\(a.id) your message: \(parts.mineLength) chars; quoted thread left untouched: \(untouched) chars")
        }
        Log.info("run", "\(a.id) input: \(a.input.rawValue), \(text.count) chars\(selectAll ? " (whole field)" : "")\(files.isEmpty ? "" : ", \(files.count) files")")
        if a.input != .none && text.isEmpty { return .failed("Nothing to work on: no selection or text found in \(ctx.appName).") }
        if a.run.hasPrefix("lens:") {
            return await builtin(String(a.run.dropFirst(5)), item: item, ctx: ctx, text: text, files: files, pick: pick, pick2: pick2, config: config)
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
        let r = await Runner.run(command, env: config.environment, timeout: 330)
        let secs = String(format: "%.1f", Date().timeIntervalSince(started))
        guard a.okExit.contains(r.status) else {
            let msg = [r.stderr, r.stdout].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
            Log.error("run", "\(a.id) exit \(r.status) after \(secs)s: \(AppContext.short(msg, 600))")
            return .failed("\(a.title) failed (exit \(r.status)).\n\(msg)\n\nCommand: \(command)\nLog: ~/Library/Logs/lens/lens.log")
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
            }
            if untouched > 0 { note = (note.isEmpty ? "" : note + "\n") + "Only your message changes; the quoted thread below it (\(untouched) chars) is left untouched." }
            if html != nil { note = (note.isEmpty ? "" : note + "\n") + "Pasted with Outlook formatting (mdgen email)." }
            return .result(text: produced, note: note, replace: Replace(selectAll: selectAll, range: mineRange, html: html, untouched: untouched))
        case .clipboard:
            TextIO.setClipboard(produced)
            return .done("Copied to the clipboard.")
        case .show:
            let all = [r.stdout, r.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            return .result(text: all.isEmpty ? "(no output)" : all, note: "", replace: nil)
        case .none:
            let last = r.stdout.split(separator: "\n").last.map(String.init)
            return .done(last)
        }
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
        let html = try? String(contentsOfFile: base + ".email.html", encoding: .utf8)
        Log.info("run", "\(id) html exit \(r.status) after \(String(format: "%.1f", Date().timeIntervalSince(started)))s, \(html?.count ?? 0) chars")
        if r.status != 0 { Log.error("run", "\(id) html: \(AppContext.short(r.stderr, 400))") }
        return r.status == 0 ? html : nil
    }

    /// The focused field's text: Accessibility value when the app exposes it, else ⌘A ⌘C.
    private static func fieldText(_ ctx: AppContext) async -> String {
        if let v = ContextCapture.focusedValue(pid: ctx.pid), !v.isEmpty { return v }
        return await TextIO.copy(selectAll: true) ?? ""
    }

    private static func builtin(_ name: String, item: PaletteItem, ctx: AppContext, text: String, files: [String],
                                pick: PickOption?, pick2: PickOption?, config: Config) async -> Outcome {
        switch name {
        case "webex-open":
            guard let room = pick else { return .failed("No chat chosen.") }
            Webex.open(room: room.value)
            return .done(nil)
        case "webex-download":
            guard let room = pick, let file = pick2 else { return .failed("No file chosen.") }
            do {
                let saved = try await Webex(config: config).download(file.value, chat: chatName(room))
                if Viewer.isImage(saved) { Viewer.shared.show(saved, returnTo: ctx.pid) } else { NSWorkspace.shared.open(saved) }
                return .done("Saved to \(saved.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
            } catch { return .failed("\(error)") }
        case "webex-download-all":
            guard let room = pick else { return .failed("No chat chosen.") }
            do {
                let w = try Webex(config: config)
                let refs = try await w.files(room: room.value)
                var saved: [URL] = []
                for r in refs { saved.append(try await w.download(r.url, chat: chatName(room))) }
                if let first = saved.first { NSWorkspace.shared.activateFileViewerSelecting(saved.isEmpty ? [] : [first]) }
                return .result(text: saved.map { $0.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }.joined(separator: "\n").ifEmpty("No files in this chat."),
                               note: "\(saved.count) files saved, no Webex pop-ups.", replace: nil)
            } catch { return .failed("\(error)") }
        case "webex-attach":
            // the file: Finder selection, a path in the app (entity), or a recent file (pick); the chat: the other pick
            let paths = !files.isEmpty ? files : item.entity.map { [$0.target] } ?? [pick?.value].compactMap { $0 }
            let room = (!files.isEmpty || item.entity != nil) ? pick : pick2
            guard let room, !paths.isEmpty else { return .failed("Nothing to attach.") }
            let missing = paths.filter { !FileManager.default.fileExists(atPath: $0) }
            guard missing.isEmpty else { return .failed("Not found: \(missing.joined(separator: ", "))") }
            await TextIO.attach(paths, inChat: room.value)
            Log.info("run", "\(item.action.id) attached \(paths.count) file(s) in \(chatName(room)) (not sent)")
            return .done("Attached to your message in \(chatName(room)): review it and press Enter to send.")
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
        case "view":
            let path = item.entity?.target ?? files.first ?? text
            Viewer.shared.show(URL(fileURLWithPath: path), returnTo: ctx.pid)
            return .done(nil)
        default:
            return .failed("Unknown built-in lens:\(name)")
        }
    }
}

/// "Sam Lee  ·  person" → "Sam Lee" (the folder name under ~/Downloads/Webex).
func chatName(_ p: PickOption) -> String {
    p.title.components(separatedBy: "  ·  ").first ?? p.title
}

extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}

/// `bash -c COMMAND` with Homebrew and ~/.local/bin on PATH; stdout/stderr captured; killed after `timeout`.
enum Runner {
    struct Result: Sendable {
        var status: Int32
        var stdout: String
        var stderr: String
    }

    static func run(_ command: String, env extra: [String: String], timeout: TimeInterval) async -> Result {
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
                do { try p.run() } catch {
                    cont.resume(returning: Result(status: 127, stdout: "", stderr: "\(error)"))
                    return
                }
                let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let group = DispatchGroup()
                nonisolated(unsafe) var o = Data(), e = Data()
                group.enter(); DispatchQueue.global().async { o = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                group.enter(); DispatchQueue.global().async { e = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                group.wait()
                p.waitUntilExit()
                killer.cancel()
                cont.resume(returning: Result(status: p.terminationStatus,
                                              stdout: String(decoding: o, as: UTF8.self),
                                              stderr: String(decoding: e, as: UTF8.self)))
            }
        }
    }
}
