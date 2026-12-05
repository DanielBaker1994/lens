import AppKit
import LensCore

/// Runs one palette item against a context: gathers its input, runs the command, shapes the result.
/// Usage: `let out = await Executor.perform(item, ctx: ctx, config: config)`
@MainActor
enum Executor {
    enum Outcome: Sendable {
        /// finished; optional one-line message
        case done(String?)
        /// text to preview; `replace` = Accept pastes it back (over the whole field when `selectAll`)
        case result(text: String, note: String, replace: Bool, selectAll: Bool)
        case failed(String)
    }

    static let cache = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/lens")

    /// `pick` / `input`: what the popup's pick and ask steps returned ({pick}, {input}).
    static func perform(_ item: PaletteItem, ctx: AppContext, config: Config, pick: String? = nil, input: String? = nil) async -> Outcome {
        let a = item.action
        let started = Date()
        Log.info("run", "\(a.id) in \(ctx.bundleID)\(item.entity.map { " on \($0.kind.rawValue) \(AppContext.short($0.value, 60))" } ?? "")\(pick.map { " pick=\($0)" } ?? "")\(input.map { " input=\($0)" } ?? "")")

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
        Log.info("run", "\(a.id) input: \(a.input.rawValue), \(text.count) chars\(selectAll ? " (whole field)" : "")\(files.isEmpty ? "" : ", \(files.count) files")")
        if a.input != .none && text.isEmpty { return .failed("Nothing to work on: no selection or text found in \(ctx.appName).") }
        if a.run.hasPrefix("lens:") { return builtin(String(a.run.dropFirst(5)), item: item, ctx: ctx, text: text) }

        // 2. command
        var values = ["text": text, "url": ctx.url ?? "", "app": ctx.bundleID]
        if let e = item.entity { values["entity"] = e.value; values["target"] = e.target }
        if let pick { values["pick"] = pick }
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
            return .result(text: produced, note: note, replace: true, selectAll: selectAll)
        case .clipboard:
            TextIO.setClipboard(produced)
            return .done("Copied to the clipboard.")
        case .show:
            let all = [r.stdout, r.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            return .result(text: all.isEmpty ? "(no output)" : all, note: "", replace: false, selectAll: false)
        case .none:
            let last = r.stdout.split(separator: "\n").last.map(String.init)
            return .done(last)
        }
    }

    /// The focused field's text: Accessibility value when the app exposes it, else ⌘A ⌘C.
    private static func fieldText(_ ctx: AppContext) async -> String {
        if let v = ContextCapture.focusedValue(pid: ctx.pid), !v.isEmpty { return v }
        return await TextIO.copy(selectAll: true) ?? ""
    }

    private static func builtin(_ name: String, item: PaletteItem, ctx: AppContext, text: String) -> Outcome {
        switch name {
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
        default:
            return .failed("Unknown built-in lens:\(name)")
        }
    }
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
