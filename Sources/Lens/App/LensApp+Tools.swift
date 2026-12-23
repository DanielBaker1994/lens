import AppKit
import LensCore

extension Notification.Name {
    /// A tool saved a file that Recent should show: `userInfo` = `["path": String, "why": "filefast"]`.
    /// Nothing observes it until the Recent engine (Phase 3a) lands; the post is what "adds it to Recent" means until then.
    static let lensRecentAdd = Notification.Name("lens.recent.add")
}

/// Create File, Format Text (Pretty Print · Table · To Grep · To SQL) and Find Window (docs/BANSHO-MERGE-PLAN.md §4.4): the step opens from the
/// Tools tab (`PasteTool`), the keys are here, the look is `PasteToolsView`, the state is `ToolSession`.
extension LensApp {
    /// `[filefast]` / `[prettyprint]` / `[text-table]` from settings.toml, read fresh each time a tool opens.
    static func settingsTables() -> [String: [String: TOMLValue]] {
        guard let text = try? String(contentsOf: Config.url, encoding: .utf8), let doc = try? MiniTOML.parse(text) else { return [:] }
        return doc.tables.compactMapValues { $0.first }
    }

    func openTool(_ tool: PasteTool, mode forced: FormatTextMode? = nil) {
        let clip = tool == .findWindow ? "" : (NSPasteboard.general.string(forType: .string) ?? "")
        let tables = Self.settingsTables()
        // Format Text: what was typed in the Tools filter names the mode (`grep`, `sql`, …), else the clipboard decides
        let mode = tool == .formatText ? (forced ?? FormatTextMode.initial(query: model.query, clipboard: clip)) : .prettyPrint
        let session = ToolSession(tool, text: clip, saveDir: tool.saveDir(tables), mode: mode, settings: tables)
        session.onExpand = { [weak self, weak session] in if let session { self?.expandPreview(session) } }
        if tool == .createFile { session.field = .name }
        navStack.append((model.mode, model.query))
        model.query = ""
        model.selected = 0
        model.mode = .tool(session)
        model.focusTick += 1
        model.onLayout?()
        Log.info("tool", "open \(tool.rawValue)\(tool == .formatText ? " as \(mode.rawValue)" : "")\(clip.isEmpty ? "" : ": \(clip.count) chars from the clipboard")")
        if tool == .findWindow {
            runFindWindowCountdown(session)
        } else if session.field == .box {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
        }
    }

    // MARK: keys

    func handleTool(_ k: KeyStroke, _ s: ToolSession) -> Bool {
        let cmdShift = k.cmd && k.shift && !k.ctrl && !k.opt
        let isReturn = k.keyCode == 36 || k.keyCode == 76
        // Format Text's Find and Save bars own ⌘F ⌃F ⌘S, ⏎ ⇧⏎ ⌘G ⌘⇧G and Esc while they are open (Esc closes the bar, not the palette)
        if s.tool == .formatText, let key = FormatPreviewKey.intent(k, findOpen: s.preview.findOpen, saveOpen: s.preview.saveBar != nil) {
            runFormatKey(key, s)
            return true
        }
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
        let save = k.cmdOnly && NavigationKey.key(k, "s", 1)   // Create File's; Format Text's ⌘S is the Save bar above
        let copyOnly = cmdShift && NavigationKey.key(k, "c", 8)
        switch s.tool {
        case .createFile:
            if (k.cmdOnly && isReturn) || (isReturn && k.noModifiers && s.field == .name) || save { saveFile(s); return true }
        case .formatText:
            if handleFormatText(k, s, copyOnly: copyOnly, cmdShift: cmdShift, isReturn: isReturn) { return true }
        case .findWindow: break
        }
        return false
    }

    /// Format Text: Tab / ⇧Tab (and ⌘1–⌘4, not advertised) switch mode (the text stays), ⌘G / ⌘I / ⌘' are the chips, the rest is per mode.
    private func handleFormatText(_ k: KeyStroke, _ s: ToolSession, copyOnly: Bool, cmdShift: Bool, isReturn: Bool) -> Bool {
        if k.keyCode == NavigationKey.Code.tab, !k.cmd, !k.ctrl, !k.opt {
            setFormatMode(s, k.shift ? s.mode.previous : s.mode.next); return true
        }
        let digitCodes: [UInt16] = [18, 19, 20, 21, 23]
        for (i, code) in digitCodes.enumerated() where i < FormatTextMode.allCases.count && k.cmdOnly && NavigationKey.key(k, String(i + 1), code) {
            setFormatMode(s, FormatTextMode.allCases[i]); return true
        }
        if s.mode == .toGrep, k.cmdOnly, NavigationKey.key(k, "g", 5) { s.grepWrap.toggle(); return true }
        if s.mode == .toSQL, k.cmdOnly, NavigationKey.key(k, "i", 34) { s.sqlIN.toggle(); return true }
        if s.mode == .toSQL, k.cmdOnly, NavigationKey.key(k, "'", 39) { s.sqlQuote = s.sqlQuote.next; return true }
        if s.mode == .timestamp, k.cmdOnly, NavigationKey.key(k, "i", 34) { s.tsStyle = s.tsStyle.next; return true }
        if s.mode == .timestamp, k.cmdOnly, NavigationKey.key(k, "m", 46) {
            if s.timestamp.precision == .dateOnly { s.tsDayInterval = s.tsDayInterval.next }
            else { s.tsInterval = s.tsInterval.next }
            return true
        }
        if s.mode == .table {
            if cmdShift && isReturn { saveTable(s); return true }
            if k.cmdOnly && isReturn { copyTableForOutlook(s); return true }
            if copyOnly { copyMarkdown(s); return true }
            if k.cmdOnly && NavigationKey.key(k, "e", 14) {
                guard !s.table.isEmpty else { say(s, "No table in the box", error: true); return true }
                openOutlookDraft(markdown: TextTable.markdown(s.table)); return true
            }
            return false
        }
        if k.cmdOnly && isReturn { copyFormatted(s, close: true); return true }
        if copyOnly { copyFormatted(s, close: false); return true }
        return false
    }

    func setFormatMode(_ s: ToolSession, _ mode: FormatTextMode) {
        guard s.mode != mode else { return }
        s.mode = mode
        s.field = .box
        Log.info("tool", "format-text: mode \(mode.rawValue)")
    }

    /// Ducks the palette out of the way during Find Window's 2 s countdown so hidden windows can be uncovered or hovered
    /// freely without focus-loss cancellation, then pops the palette back up with the candidate list.
    private func runFindWindowCountdown(_ session: ToolSession) {
        let ctx = model.ctx
        busyHidden = true
        panel.orderOut(nil)
        session.startCountdown(front: ctx.pid > 0 ? (ctx.pid, ctx.displayAppName) : nil) { [weak self] in
            guard let self else { return }
            self.busyHidden = false
            guard case .tool(let cur) = self.model.mode, cur === session else { return }
            self.panel.place(size: LensPanel.size(for: self.model, window: self.model.ctx.windowFrame))
            self.ignoreResignUntil = Date().addingTimeInterval(0.45)
            NSApp.activate(ignoringOtherApps: true)
            self.panel.makeKeyAndOrderFront(nil)
            self.installKeyMonitor()
            self.model.onLayout?()
        }
    }

    private func handleFindWindow(_ k: KeyStroke, _ s: ToolSession) -> Bool {
        if k.cmdOnly && NavigationKey.key(k, "r", 15), s.phase == .list {
            runFindWindowCountdown(s)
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
            announce("Saved \((path as NSString).lastPathComponent)", "Path copied · \(FormatSaveName.tilde((path as NSString).deletingLastPathComponent))")
        } catch {
            say(s, "Could not save: \(error.localizedDescription)", error: true)
        }
    }

    /// ⌘⏎ / ⌘⇧C in Pretty Print, To Grep and To SQL: the mode's output to the clipboard
    func copyFormatted(_ s: ToolSession, close: Bool) {
        guard !empty(s.text) else { return say(s, "Nothing to copy: the box is empty", error: true) }
        let out = s.output
        guard !out.isEmpty else { return say(s, "Nothing to copy: no items found", error: true) }
        TextIO.setClipboard(out)
        Log.info("tool", "format-text: \(s.mode.rawValue) copied \(out.count) chars")
        if close { hide(); announce(s.mode.copiedTitle, "⌘V to paste") } else { say(s, "Copied") }
    }

    /// The Format Text bars (`FormatPreviewKey`): Find (⌘F / ⌃F), Save name (⌘S). The view takes the keyboard back when the last bar closes.
    func runFormatKey(_ key: FormatPreviewKey, _ s: ToolSession) {
        s.preview.snapshot = s.snapshot
        if key == .openFind, s.preview.snapshot.searchText.isEmpty, s.preview.findQuery.isEmpty { Log.info("tool", "format-text: find opened over an empty preview") }
        s.preview.run(key)
        if key == .confirmSave, let note = s.preview.note { say(s, note, error: s.preview.noteIsError) }
        if key == .openSave, s.preview.saveBar == nil, let note = s.preview.note { say(s, note, error: true) }
    }

    /// Expand: the preview in its own big window (the palette closes; the window keeps a copy and the Find query)
    func expandPreview(_ s: ToolSession) {
        let snap = s.snapshot
        guard !snap.isEmpty else { return say(s, "Nothing to expand: the box is empty", error: true) }
        let find = s.preview
        hide(restoreFocus: false)
        FormatPreviewWindow.shared.show(snapshot: snap, findQuery: find.findQuery, findOpen: find.findOpen)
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
        let path = TextTable.savePath(dir: s.modeSaveDir, stamp: f.string(from: Date()))
        let md = TextTable.markdown(t)
        do {
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Data(md.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
            TextIO.setClipboard(md)
            NotificationCenter.default.post(name: .lensRecentAdd, object: nil, userInfo: ["path": path, "why": "filefast"])
            say(s, "Saved, Markdown copied: \(FormatSaveName.tilde(path))")
        } catch { say(s, "Could not save: \(error.localizedDescription)", error: true) }
    }

    func killWindowProcess(_ pid: Int32, _ s: ToolSession) {
        let name = s.candidates.first { $0.pid == pid }?.app ?? "pid \(pid)"
        s.phase = .killing
        Task { @MainActor in
            let ok = await WindowSnapshot.kill(pid)
            Log.info("tool", "find-window: quit \(name) (\(pid)) \(ok ? "done" : "failed")")
            hide()
            announce(ok ? "Quit \(name)" : "Could not quit \(name)", "pid \(pid)")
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
        case .formatText:
            s.text = text
            if s.mode == .table { copyTableForOutlook(s); return }
            if s.mode == .prettyPrint {
                let r = PrettyFormatter.format(text)
                s.formatted = r.text
                s.formatError = r.error
            }
            copyFormatted(s, close: true)
        case .findWindow:
            Log.error("dev", "dev-choose: Quit a Stuck App has nothing to type; use the keys")
        }
    }
}
