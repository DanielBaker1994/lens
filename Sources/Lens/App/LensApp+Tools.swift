import AppKit
import LensCore

extension Notification.Name {
    /// A tool saved a file that Recent should show: `userInfo` = `["path": String, "why": "filefast"]`.
    /// Nothing observes it until the Recent engine (Phase 3a) lands; the post is what "adds it to Recent" means until then.
    static let lensRecentAdd = Notification.Name("lens.recent.add")
}

/// Create File, Pretty Print, Text to Table and Find Window (docs/BANSHO-MERGE-PLAN.md §4.4): the step opens from the
/// Tools pill (`PasteTool`), the keys are here, the look is `PasteToolsView`, the state is `ToolSession`.
extension LensApp {
    /// `[filefast]` / `[prettyprint]` / `[text-table]` from settings.toml, read fresh each time a tool opens.
    static func settingsTables() -> [String: [String: TOMLValue]] {
        guard let text = try? String(contentsOf: Config.url, encoding: .utf8), let doc = try? MiniTOML.parse(text) else { return [:] }
        return doc.tables.compactMapValues { $0.first }
    }

    func openTool(_ tool: PasteTool) {
        let clip = tool == .findWindow ? "" : (NSPasteboard.general.string(forType: .string) ?? "")
        let session = ToolSession(tool, text: clip, saveDir: tool.saveDir(Self.settingsTables()))
        if tool == .createFile { session.field = .name }
        navStack.append((model.mode, model.query))
        model.query = ""
        model.selected = 0
        model.mode = .tool(session)
        model.focusTick += 1
        model.onLayout?()
        Log.info("tool", "open \(tool.rawValue)\(clip.isEmpty ? "" : ": \(clip.count) chars from the clipboard")")
        if tool == .findWindow {
            let ctx = model.ctx
            session.startCountdown(front: ctx.pid > 0 ? (ctx.pid, ctx.displayAppName) : nil) { [weak self] in self?.model.onLayout?() }
        } else if session.field == .box {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
        }
    }

    // MARK: keys

    func handleTool(_ k: KeyStroke, _ s: ToolSession) -> Bool {
        let cmdShift = k.cmd && k.shift && !k.ctrl && !k.opt
        let isReturn = k.keyCode == 36 || k.keyCode == 76
        if NavigationKey.classify(k) == .escape {
            if case .confirm = s.phase { s.phase = .list; model.onLayout?(); return true }
            s.stop()
            escapeBack()
            return true
        }
        if s.tool == .findWindow { return handleFindWindow(k, s) }
        if k.keyCode == 48 && k.noModifiers, s.tool == .createFile {   // Tab: Name ↔ Text
            s.field = s.field == .name ? .box : .name
            return true
        }
        let save = k.cmdOnly && NavigationKey.key(k, "s", 1)
        let copyOnly = cmdShift && NavigationKey.key(k, "c", 8)
        switch s.tool {
        case .createFile:
            if (k.cmdOnly && isReturn) || (isReturn && k.noModifiers && s.field == .name) || save { saveFile(s); return true }
        case .prettyPrint:
            if k.cmdOnly && isReturn { copyPretty(s, close: true); return true }
            if copyOnly { copyPretty(s, close: false); return true }
            if save { savePretty(s); return true }
        case .textTable:
            if cmdShift && isReturn || save { saveTable(s); return true }
            if k.cmdOnly && isReturn { copyTableForOutlook(s); return true }
            if copyOnly { copyMarkdown(s); return true }
            if k.cmdOnly && NavigationKey.key(k, "e", 14) {
                guard !s.table.isEmpty else { say(s, "No table in the box", error: true); return true }
                openOutlookDraft(markdown: TextTable.markdown(s.table)); return true
            }
        case .findWindow: break
        }
        return false
    }

    private func handleFindWindow(_ k: KeyStroke, _ s: ToolSession) -> Bool {
        if k.cmdOnly && NavigationKey.key(k, "r", 15), s.phase == .list {
            let ctx = model.ctx
            s.startCountdown(front: ctx.pid > 0 ? (ctx.pid, ctx.displayAppName) : nil) { [weak self] in self?.model.onLayout?() }
            model.onLayout?()
            return true
        }
        switch (s.phase, NavigationKey.classify(k)) {
        case (.list, .moveDown?), (.list, .wrapDown?):
            s.selected = min(s.selected + 1, max(0, min(s.candidates.count, 8) - 1)); return true
        case (.list, .moveUp?), (.list, .wrapUp?):
            s.selected = max(s.selected - 1, 0); return true
        case (.list, .accept?):
            guard s.candidates.indices.contains(s.selected) else { return true }
            s.phase = .confirm(s.candidates[s.selected].pid)
            model.onLayout?()
            return true
        case (.confirm(let pid), .accept?):
            killWindowProcess(pid, s)
            return true
        default:
            return s.phase != .input
        }
    }

    // MARK: actions

    func announce(_ title: String, _ subtitle: String?) {
        let ctx = model.ctx
        changeToast.show(title: title, subtitle: subtitle, changes: [], anchorPill: button.currentFrame, windowFrame: ctx.windowFrame, targetPID: ctx.pid, canUndo: false)
    }

    private func say(_ s: ToolSession, _ text: String, error: Bool = false) {
        s.status = text
        s.statusIsError = error
        if error { Log.error("tool", "\(s.tool.rawValue): \(text)") } else { Log.info("tool", "\(s.tool.rawValue): \(text)") }
    }

    private func empty(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func saveFile(_ s: ToolSession) {
        guard !empty(s.text) else { return say(s, "Nothing to save: the box is empty", error: true) }
        do {
            let path = try FileFast.save(name: s.name, contents: s.text, root: s.saveDir)
            TextIO.setClipboard(path)
            NotificationCenter.default.post(name: .lensRecentAdd, object: nil, userInfo: ["path": path, "why": "filefast"])
            Log.info("tool", "create-file saved \(path)")
            hide()
            announce("Saved \((path as NSString).lastPathComponent)", "Path copied · \((path as NSString).deletingLastPathComponent)")
        } catch {
            say(s, "Could not save: \(error.localizedDescription)", error: true)
        }
    }

    func copyPretty(_ s: ToolSession, close: Bool) {
        guard !empty(s.text) else { return say(s, "Nothing to copy: the box is empty", error: true) }
        TextIO.setClipboard(s.prettyOutput)
        if close { hide(); announce("Formatted text copied", "⌘V to paste") } else { say(s, "Copied") }
    }

    func savePretty(_ s: ToolSession) {
        guard !empty(s.text) else { return say(s, "Nothing to save: the box is empty", error: true) }
        do {
            let path = try PrettyPrint.save(s.prettyOutput, dir: s.saveDir)
            TextIO.setClipboard(path)
            NotificationCenter.default.post(name: .lensRecentAdd, object: nil, userInfo: ["path": path, "why": "filefast"])
            say(s, "Saved, path copied: \(path)")
        } catch { say(s, "Could not save: \(error.localizedDescription)", error: true) }
    }

    /// HTML (Outlook's inline-styled table) + Markdown as the plain twin.
    func copyTableForOutlook(_ s: ToolSession) {
        let t = s.table
        guard !t.isEmpty else { return say(s, "No table in the box", error: true) }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(TextTable.outlook(t), forType: .html)
        pb.setString(TextTable.markdown(t), forType: .string)
        Log.info("tool", "text-table: \(t.columns) × \(t.rows.count) copied for Outlook (split on \(t.delimiterLabel))")
        hide()
        announce("Table copied", "⌘V in Outlook · \(t.columns) columns × \(t.rows.count) rows")
    }

    /// ⌘E: the Markdown becomes an Outlook draft (`mdgen email --open`); the palette closes, a toast says how it went.
    func openOutlookDraft(markdown: String) {
        guard !empty(markdown) else { announce("Nothing to open", "The box and the clipboard are empty"); return }
        guard Executor.findExecutable("mdgen") != nil else { announce("mdgen not found", "Run `Lens doctor`"); return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let file = OutlookDraft.file(tmpdir: NSTemporaryDirectory(), stamp: f.string(from: Date()))
        do {
            try FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Data(markdown.utf8).write(to: URL(fileURLWithPath: file), options: .atomic)
        } catch { return announce("Could not write the draft", error.localizedDescription) }
        hide()
        let env = model.config.environment
        Task { @MainActor [weak self] in
            let r = await Runner.run(OutlookDraft.command(file: file), env: env, timeout: 120)
            Log.info("tool", "outlook-draft: status \(r.status) \(r.stderr.prefix(200))")
            self?.announce(r.status == 0 ? "Outlook draft opened" : "Could not make the draft", r.status == 0 ? nil : String(r.stderr.prefix(120)))
        }
    }

    func copyMarkdown(_ s: ToolSession) {
        let t = s.table
        guard !t.isEmpty else { return say(s, "No table in the box", error: true) }
        TextIO.setClipboard(TextTable.markdown(t))
        say(s, "Markdown copied")
    }

    func saveTable(_ s: ToolSession) {
        let t = s.table
        guard !t.isEmpty else { return say(s, "No table in the box", error: true) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let path = TextTable.savePath(dir: s.saveDir, stamp: f.string(from: Date()))
        let md = TextTable.markdown(t)
        do {
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Data(md.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
            TextIO.setClipboard(md)
            NotificationCenter.default.post(name: .lensRecentAdd, object: nil, userInfo: ["path": path, "why": "filefast"])
            say(s, "Saved, Markdown copied: \(path)")
        } catch { say(s, "Could not save: \(error.localizedDescription)", error: true) }
    }

    func killWindowProcess(_ pid: Int32, _ s: ToolSession) {
        let name = s.candidates.first { $0.pid == pid }?.app ?? "pid \(pid)"
        s.phase = .killing
        Task { @MainActor in
            let ok = await WindowSnapshot.kill(pid)
            Log.info("tool", "find-window: kill \(name) (\(pid)) \(ok ? "done" : "failed")")
            hide()
            announce(ok ? "Killed \(name)" : "Could not kill \(name)", "pid \(pid)")
        }
    }

    /// `Lens dev-choose TEXT` on a tool step: fills the box and does the step's main ⌘⏎ (Create File: `name :: contents`).
    func devChooseTool(_ s: ToolSession, _ text: String) {
        switch s.tool {
        case .createFile:
            let parts = text.components(separatedBy: " :: ")
            s.name = parts.count > 1 ? parts[0] : ""
            s.text = parts.count > 1 ? parts.dropFirst().joined(separator: " :: ") : text
            saveFile(s)
        case .prettyPrint:
            s.text = text
            let r = PrettyFormatter.format(text)
            s.formatted = r.text
            s.formatError = r.error
            copyPretty(s, close: true)
        case .textTable:
            s.text = text
            copyTableForOutlook(s)
        case .findWindow:
            Log.error("dev", "dev-choose: Find Window has nothing to type; use the keys")
        }
    }
}
