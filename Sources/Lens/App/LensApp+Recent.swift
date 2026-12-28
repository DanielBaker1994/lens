import AppKit
import LensCore

/// The Recent Files and Recent Screenshots tabs: keys, the row menu, and context ⏎ (BANSHO-MERGE-PLAN §4.1, §4.3).
extension LensApp {
    func wireRecent() {
        model.recent.enter = { [weak self] in self?.recentEnter() }
        model.recent.menu = { [weak self] in self?.recentMenu() }
        model.recent.enterPath = { [weak self] in self?.acceptEnter() }
        RecentService.shared.onChange = { [weak self] in self?.model.recent.tick += 1 }
    }

    // MARK: keys

    /// Space marks (with a filter typed: while the list has the focus), ⌃A marks all shown, ⌘K the row menu,
    /// ⌘⇧C copy file, ⌘O open in Lens's viewer, ⌘⇧R reveal, ⌘R rename, ⌘⌫ forget, ⌘F Spotlight for today, bare 1–9 on an empty filter, ⌘1–⌘9
    /// always, ⏎ the app's verb. Tab / ⇧Tab only move between the controls (`handleTab`). Typing filters (words, globs, `!x`).
    func handleRecent(_ k: KeyStroke) -> Bool {
        if let r = model.recent.rename { return handleRename(k, r) }
        let empty = model.query.isEmpty
        let rows = model.recentRows
        if let a = model.recentAsk {   // "Open 181 files? ⏎ again to open, Esc to cancel": ⏎ does it, Esc drops the question, any other key goes on
            switch NavigationKey.classify(k, isQueryEmpty: empty) {
            case .accept: perform(a.action); return true
            case .escape: model.recent.ask = nil; return true
            default: break
            }
        }
        if let key = RecentKey.classify(k, queryEmpty: empty, shots: model.showsShots, listFocus: model.listFocus == .list) {
            switch key {
            case .mark:
                if rows.indices.contains(model.selected), !rows[model.selected].isSearch {
                    model.recent.marks = RecentList.toggle(rows[model.selected].id, in: model.recent.marks)
                    if model.selected + 1 < rows.count, !rows[model.selected + 1].isSearch { model.selected += 1 }
                    model.recent.note = nil
                }
            case .searchAll: searchAllFiles()
            case .togglePreview: model.recent.showPreview.toggle(); Log.info("recent", "preview pane: \(model.recent.showPreview ? "on" : "off")")
            case .markAll: model.recent.marks = RecentList.toggleAll(rows, marked: model.recent.marks); model.recent.note = nil
            case .menu: toggleQuickMenu()
            case .row(let i):
                guard rows.indices.contains(i), !rows[i].isSearch else { return true }
                model.selected = i
                recentEnter()
            case .copyFile: recentRun(.copyFile)
            case .copyPath: recentRun(.copyPath)
            case .open: recentOpen()
            case .reveal: recentRun(.reveal)
            case .rename: recentRun(.rename)
            case .forget: recentRun(.forget)
            case .edit: recentRun(.editScreenshot)
            case .copyText: recentRun(.copyText)
            case .copyMarkdown: recentRun(.copyMarkdown)
            }
            return true
        }
        if k.ctrlOnly, NavigationKey.key(k, "u", 32, control: "\u{15}") {   // ⌃U: SCP local → remote with the files in Send (any app)
            recentRun(.upload)
            return true
        }
        switch NavigationKey.classify(k, isQueryEmpty: empty) {
        case .escape:
            if !empty { model.query = "" } else { escapeBack() }   // marks stay until ⌃A or the palette closes
            return true
        case .accept: acceptEnter(); return true
        case .backOnEmpty: return false
        case let i?:
            if let t = ListCursor.index(for: i, from: model.selected, count: rows.count) {
                model.selected = t; model.recent.note = nil
                if !empty { model.listFocus = .list }   // ↑ ↓ with a filter typed: the list has the keyboard, so Space marks (typing returns it to the filter)
                return true
            }
            return handleCommon(i)
        case nil: return false
        }
    }

    // MARK: ⏎ (what the app in front needs)

    /// ⏎ on Tools or Recent Files. A typed absolute path (`RealPath.enter`): real → open it, wrong → just close.
    func acceptEnter() {
        guard panel.isVisible, case .list = model.mode, !model.fromDrawer else { return }
        let tools = model.pill == .tools
        let typed = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if tools || model.pill == .recent, !(tools && (typed == "/" || typed == "~")) {
            switch RealPath.enter(query: model.query, lookup: model.realLookup, movedInList: model.listFocus == .list) {
            case .wait: model.recent.enterWaiting = model.query; return
            case .close:
                if tools, model.selectedItem != nil { break }   // a Tools row that matches the text still runs
                Log.info("recent", "⏎ on a path with nothing there: closed")
                hide()
                return
            case .open, .normal: break
            }
        }
        if !tools { recentEnter() } else if let item = model.selectedItem { run(item) }
    }

    /// ⌘F (or ⏎ on the last row of a filtered list): Spotlight for files of ANY date whose name matches the filter, newest first, at most 200,
    /// shown in the same rows. Runs off the main thread (typing never waits); an answer for an older filter text is dropped.
    func searchAllFiles() {
        guard let w = RecentService.shared.watch, model.pill == .recent else { return }   // Recent Files only: the screenshot folder is not searched
        let q = model.query
        guard !q.isEmpty, RecentSpotlight.nameQuery(FileFilter.parse(q)) != nil else {
            model.recent.note = "Type part of a file name, then ⌘F searches all files by name"
            return
        }
        guard model.recent.searching != q else { return }   // already on it
        model.recent.note = nil
        model.recent.searching = q
        model.recent.found = nil
        model.recent.foundQuery = ""
        Log.info("recent", "⌘F: Spotlight name search for “\(q)”")
        w.searchAll(query: q) { [weak self] found, total in
            MainActor.assumeIsolated {
                guard let self, self.model.recent.searching == q else { return }   // a newer search or text: this answer is stale
                self.model.recent.searching = nil
                guard self.model.query == q else { return }
                self.model.recent.found = found
                self.model.recent.foundQuery = q
                self.model.recent.foundTotal = total
                Log.info("recent", "⌘F: \(found.count) of \(total) result(s)")
                self.model.recent.tick += 1
                self.model.onLayout?()
            }
        }
    }

    /// More than `RecentConfirm.limit` files: the first call asks (inline, in the list) and returns false; the same action again, with
    /// the same marks, filter and tab, goes ahead.
    func confirmMany(_ action: RecentConfirm.Action, count: Int) -> Bool {
        guard RecentConfirm.needsAsk(count) else { return true }
        if let a = model.recentAsk, a.action == action { model.recent.ask = nil; return true }
        model.recent.note = nil
        model.recent.ask = .init(action: action, count: count, signature: model.recentSignature)
        Log.info("recent", "asked before \(action.rawValue) of \(count) files")
        return false
    }

    /// ⏎ on the question: the action it asked about, once more.
    private func perform(_ a: RecentConfirm.Action) {
        switch a {
        case .open: recentOpen()
        case .attach, .paste: recentUseHere()
        case .forget: recentRun(.forget)
        }
    }

    /// ⏎ and a double click: where the app in front takes a file (mail, Webex, a terminal prompt) → attach / paste the path
    /// (`recentUseHere`); anywhere else → Open in Lens's own viewer (`recentOpen`).
    func recentEnter() {
        if model.pill == .recent, model.recentRows.indices.contains(model.selected), model.recentRows[model.selected].isSearch { searchAllFiles(); return }
        if model.recentTargets.contains(where: { $0.entry.count != nil }) { recentOpen(); return }   // a bulk drop's row: ⏎ opens its folder, never attaches it
        if model.recentEnter == .open { recentOpen() } else { recentUseHere() }
    }

    /// Open (⌘O, and ⏎ outside mail / chat / terminals): one picture → the floating preview of lens-shot; 2+ marked, or a picture next to other
    /// files → the pictures in the Screenshot Editor (⌘E: stacked and numbered); one text file → `TextPreviewWindow`; everything else (folders, PDFs,
    /// binaries) → its default app. A picture never opens in the Preview app: with lens-shot down it is started (≤ 2 s), else the list says so.
    func recentOpen() {
        let rows = model.recentTargets
        if let p = rows.compactMap(\.problem).first { model.recent.note = p; return }
        // Rows the typed-path lookup just found were checked off the main thread: no blocking stat here (a hung mount would freeze Lens).
        let paths = rows.filter { $0.fromDisk || FileManager.default.fileExists(atPath: $0.path) }.map(\.path)
        guard !paths.isEmpty else { model.recent.note = "Those files are gone"; return }
        guard confirmMany(.open, count: paths.count) else { return }
        let kinds = rows.filter { $0.fromDisk || FileManager.default.fileExists(atPath: $0.path) }
        if kinds.contains(where: { $0.fromDisk && !$0.isDirectory }) {
            // reading a file's first bytes can hang on a dead mount: do it on the lookup queue, give up after RealPath.slowAfter
            let gate = OpenGate()
            DispatchQueue(label: "lens.realpath.kind", qos: .userInitiated).async {
                let k = kinds.map { $0.isDirectory ? FilePreview.Kind.folder : Self.fileKind($0.path) }
                gate.finish(k)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + RealPath.slowAfter) { gate.finish(nil) }
            gate.onDone = { [weak self] k in
                guard let self else { return }
                guard let k else { self.model.recent.note = RealPath.stillLookingNote; return }
                self.finishOpen(paths: paths, kinds: k)
            }
            return
        }
        finishOpen(paths: paths, kinds: kinds.map { $0.isDirectory && $0.fromDisk ? .folder : Self.fileKind($0.path) })
    }

    /// First answer wins (the kinds, or nil on timeout); `onDone` runs once on the main thread.
    private final class OpenGate: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        var onDone: (@MainActor ([FilePreview.Kind]?) -> Void)?
        func finish(_ k: [FilePreview.Kind]?) {
            lock.lock(); defer { lock.unlock() }
            guard !done else { return }
            done = true
            DispatchQueue.main.async { MainActor.assumeIsolated { self.onDone?(k) } }
        }
    }

    private func finishOpen(paths: [String], kinds: [FilePreview.Kind]) {
        let plan = RecentList.openPlan(kinds: kinds)
        let pictures = plan.pictures.map { paths[$0] }
        Log.info("recent", "open: \(paths.count) file(s) → \(pictures.isEmpty ? "" : "\(pictures.count) in \(plan.picturesIn), ")text \(plan.text.map { _ in 1 } ?? 0), system \(plan.system.count)")
        if plan.text != nil || !plan.system.isEmpty { hide(restoreFocus: false) }   // the picture part waits for lens-shot, palette up
        if let t = plan.text, !TextPreviewWindow.shared.show(path: paths[t]) { NSWorkspace.shared.open(URL(fileURLWithPath: paths[t])) }
        for i in plan.system { NSWorkspace.shared.open(URL(fileURLWithPath: paths[i])) }
        guard !pictures.isEmpty else { return }
        if plan.picturesIn == .picture { recentPreview(pictures[0]); return }
        Task { [weak self] in
            guard let self else { return }
            guard await ShotHelperService.shared.ensureRunning() else { self.model.recent.note = ShotHelper.notRunning; return }
            guard let r = RecentCommand.editScreenshot.shotRequest(paths: pictures) else { return }
            self.hide()
            self.sendToShotHelper(r, what: pictures.count >= 2 ? "merge" : "edit")
        }
    }

    /// ⌘K › Open With… › an app (or Other…): every target in that app.
    func recentOpenWith(appPath: String?) {
        let urls = model.recentTargets.filter { $0.fromDisk || FileManager.default.fileExists(atPath: $0.path) }.map { URL(fileURLWithPath: $0.path) }
        guard !urls.isEmpty else { model.recent.note = "Those files are gone"; return }
        guard confirmMany(.open, count: urls.count) else { return }
        hide(restoreFocus: false)
        if let appPath { OpenWith.open(urls, with: appPath) } else { OpenWith.chooseOther(for: urls) }
    }

    /// What a file is, by its first bytes (`FilePreview.classify`).
    static func fileKind(_ path: String) -> FilePreview.Kind {
        var dir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &dir)
        var head = Data()
        if exists, !dir.boolValue, let h = FileHandle(forReadingAtPath: path) {
            head = (try? h.read(upToCount: FilePreview.headerSize)) ?? Data()
            try? h.close()
        }
        return FilePreview.classify(path: path, isDirectory: dir.boolValue, exists: exists, headerBytes: head)
    }

    /// The floating preview of lens-shot (`file_popup`, never the Preview app). The palette stays up, with this tab, filter and
    /// selection; lens-shot answers when the preview closes (Esc, or a click elsewhere) and the palette takes the keyboard back.
    func recentPreview(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else { model.recent.note = "That file is gone"; return }
        guard !previewing else { return }
        previewing = true
        Log.info("recent", "preview: \((path as NSString).lastPathComponent)")
        Task { [weak self] in
            guard await ShotHelperService.shared.ensureRunning() else {
                self?.previewing = false
                self?.model.recent.note = ShotHelper.notRunning
                return
            }
            let reply = await Task.detached { ShotHelperClient.send(.preview(path), seconds: 86_400) }.value   // held open until the preview closes
            self?.previewClosed(reply)
        }
    }

    private func previewClosed(_ reply: ShotHelper.Reply?) {
        previewing = false
        Log.info("recent", "preview closed: \(reply.map { "\($0)" } ?? "no answer")")
        guard panel.isVisible else { return }
        switch reply {
        case nil: model.recent.note = ShotHelperService.shared.gaveUp ? ShotHelper.gaveUpMessage : ShotHelper.notRunningWarning
        case .failed(let m)?: model.recent.note = "Preview: \(m)"
        case .ok?: break
        }
        ignoreResignUntil = Date().addingTimeInterval(0.45)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        model.focusTick += 1
        keepFilterAfterRefocus()
    }

    /// Refocusing the filter selects its text, so the next letter would replace the whole filter: put the caret at the end.
    func keepFilterAfterRefocus() {
        for ms in [60, 160, 320] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(ms)) { [weak self] in
                guard let self, self.panel.isVisible, let tv = self.panel.firstResponder as? NSTextView, tv.isFieldEditor,
                      tv.selectedRange().length == tv.string.utf16.count, tv.string.utf16.count > 0 else { return }
                tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
            }
        }
    }

    /// ⏎ where the app in front takes a file: attach it to the mail / chat, or type the quoted paths at the prompt (`RecentEnter`).
    func recentUseHere() {
        if let p = model.recentTargets.compactMap(\.problem).first { model.recent.note = p; return }
        let t = model.recentTargets.filter { $0.fromDisk || FileManager.default.fileExists(atPath: $0.path) }.map(\.path)
        guard !t.isEmpty else { model.recent.note = "Those files are gone"; return }
        let ctx = model.ctx
        let how = model.recentEnter
        if how != .open, !confirmMany(how == .pastePath ? .paste : .attach, count: t.count) { return }
        Log.info("recent", "⏎ \(how.verb): \(t.count) file(s) in \(ctx.bundleID)")
        switch how {
        case .attach, .attachWebex:
            let webex = how == .attachWebex
            let label = webex ? "Webex" : (ctx.displayAppName.isEmpty ? ctx.appName : ctx.displayAppName)
            hide(restoreFocus: false)
            Task {
                let r = webex ? await TextIO.attachHere(t, webexPID: ctx.pid)
                              : await TextIO.attachToMail(t, pid: ctx.pid, bundleID: ctx.bundleID, label: label)
                switch r {
                case .pasted:
                    recentToast(webex ? "Attached to this chat" : "Attached \(Self.noun(t))", subtitle: webex ? "Press Enter in Webex to send" : "Not sent", pid: ctx.pid)
                case .clipboardOnly(let reason):
                    recentToast("\(Self.noun(t)) copied: \(reason)", subtitle: "Click the message box, then ⌘V", warning: true, pid: ctx.pid)
                }
            }
        case .pastePath:
            let line = RecentEnter.promptLine(t)
            hide()
            Task {
                NSRunningApplication(processIdentifier: ctx.pid)?.activate()
                for _ in 0..<66 where NSWorkspace.shared.frontmostApplication?.processIdentifier != ctx.pid { try? await Task.sleep(for: .milliseconds(30)) }
                try? await Task.sleep(for: .milliseconds(80))
                let ok = await TextIO.type(line, expectedPID: ctx.pid)
                Log.info("recent", "pasted \(t.count) path(s) at the prompt: \(ok ? "done" : "focus moved, nothing typed")")
            }
        case .open:
            recentOpen()
        }
    }

    static func noun(_ paths: [String]) -> String { "\(paths.count) file\(paths.count == 1 ? "" : "s")" }

    private func copyFiles(_ paths: [String]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })   // file URLs only: a text path would paste as text
    }

    func recentToast(_ title: String, subtitle: String = "", warning: Bool = false, pid: pid_t? = nil) {
        changeToast.show(title: title, subtitle: subtitle, changes: [], anchorPill: nil, windowFrame: nil,
                         targetPID: pid ?? model.ctx.pid, canUndo: false, warning: warning)
    }

    // MARK: the row menu (⌘K and right-click)

    private func recentMenuFromKeyboard() {
        let f = panel.frame
        let y = f.maxY - 130 - CGFloat(max(0, min(model.selected, 9))) * RecentPillState.rowHeight
        let at = NSPoint(x: f.minX + 140, y: max(f.minY + 40, y))
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isVisible, let m = self.recentMenu() else { return }
            self.whilePresenting { _ = m.popUp(positioning: nil, at: at, in: nil) }
        }
    }

    func recentMenu() -> NSMenu? {
        let t = model.recentTargets
        guard !t.isEmpty else { return nil }
        let images = t.allSatisfy { Self.isImageFile($0.path) }
        let groups = RecentCommand.groups(count: t.count, allImages: images, helper: ShotHelperService.shared.usable, shots: model.showsShots)
        Log.info("recent", "row menu: \(groups.flatMap(\.commands).count) commands for \(t.count) file(s)\(images ? ", pictures" : "")")
        let verb = model.recentEnterVerb
        let urls = t.map { URL(fileURLWithPath: $0.path) }
        let m = NSMenu()
        for (gi, g) in groups.enumerated() {
            if gi > 0 { m.addItem(.separator()) }
            for c in g.commands {
                if c == .openWith {   // the real macOS submenu: each registered app with its icon, the default first, Other…
                    let item = NSMenuItem(title: c.title, action: nil, keyEquivalent: "")
                    item.image = NSImage(systemSymbolName: c.symbol, accessibilityDescription: nil)
                    item.submenu = OpenWith.menu(for: urls) { [weak self] in
                        self?.hide(restoreFocus: false)
                        OpenWith.chooseOther(for: urls)
                    }
                    m.addItem(item)
                    continue
                }
                let title = c.title(verb: verb)
                let item = ClosureMenuItem(title, symbol: c.symbol) { [weak self] in self?.recentRun(c) }
                if let h = c.hint(verb: verb) {
                    let s = NSMutableAttributedString(string: title + "    ")
                    s.append(NSAttributedString(string: h, attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
                    item.attributedTitle = s
                }
                m.addItem(item)
            }
        }
        return m
    }

    /// A picture by its first bytes, not its name (`RecentList.isImage`).
    static func isImageFile(_ path: String) -> Bool {
        guard let h = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? h.close() }
        return RecentList.isImage(header: [UInt8](h.readData(ofLength: 16)))
    }

    func recentRun(_ c: RecentCommand) {
        let rows = model.recentTargets
        let paths = rows.map(\.path)
        guard !paths.isEmpty else { return }
        let urls = paths.map { URL(fileURLWithPath: $0) }
        let pid = model.ctx.pid
        switch c {
        case .open:
            recentEnter()   // the row: what ⏎ does here (Open, or Attach / Paste path)
        case .openWith:
            hide(restoreFocus: false)
            OpenWith.chooseOther(for: urls)   // ⌘K and right-click list the apps themselves; this is the app picker
        case .reveal:
            hide(restoreFocus: false)
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        case .copyPath:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
            hide()
            recentToast(paths.count == 1 ? "Path copied" : "\(paths.count) paths copied", subtitle: paths.count == 1 ? paths[0] : "", pid: pid)
        case .copyFile:
            copyFiles(paths)
            hide()
            recentToast("Copied \(paths.count == 1 ? (paths[0] as NSString).lastPathComponent : Self.noun(paths))", subtitle: "⌘V to paste", pid: pid)
        case .copyMarkdown:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(RecentList.markdown(paths), forType: .string)
            hide()
            recentToast("Markdown copied", subtitle: paths.count == 1 ? RecentList.markdown(paths) : "\(paths.count) image links", pid: pid)
        case .addToSet:
            let files = paths.map { p -> ScreenFile in
                var d: ObjCBool = false
                FileManager.default.fileExists(atPath: p, isDirectory: &d)
                return ScreenFile(display: (p as NSString).lastPathComponent, path: p, source: "Recent", isFolder: d.boolValue)
            }
            model.markKey = nil
            model.marksRestored = nil
            model.marks = FileMarks(files)
            model.marks.toggleAllShown()
            model.markUpload = false
            model.markFolder = nil
            model.marksFromFinder = true   // the marks are not a folder's: nothing is kept for later
            Log.info("recent", "\(files.count) file(s) → Save to…")
            openSaveTo()
        case .upload:
            model.uploadFiles = paths
            model.uploadSubfolder = nil
            openSCPLine(.upload, send: paths, sendLabel: Self.sendLabel(paths, set: nil))
        case .editScreenshot, .copyText:
            guard paths.allSatisfy({ Self.isImageFile($0) }) else { model.recent.note = "Not a picture: \(c.title) needs images"; return }
            guard let r = c.shotRequest(paths: paths) else { return }
            Task { [weak self] in
                guard let self else { return }
                guard await ShotHelperService.shared.ensureRunning() else { self.model.recent.note = ShotHelper.notRunning; return }
                self.hide()
                self.sendToShotHelper(r, what: c == .copyText ? "copy text from picture" : paths.count >= 2 ? "merge" : "edit")
            }
        case .rename:
            guard let row = rows.first else { return }
            renameRecent(row.path)
        case .forget:
            guard confirmMany(.forget, count: paths.count) else { return }
            for p in paths { RecentService.shared.watch?.forget(p) }
            RecentService.shared.watch?.flush()
            model.recent.marks.subtract(paths)
            model.recent.tick += 1
            model.selected = max(0, min(model.selected, model.recentRows.count - 1))
            model.recent.note = "Forgot \(Self.noun(paths)) · the files stay on disk"
        }
    }

    /// ⌘R / Rename…: the inline box over the list (no dialog): the name with its stem selected. The filter, selection and marks stay as they are.
    private func renameRecent(_ path: String) {
        model.recent.note = nil
        model.recent.rename = .init(path: path, text: (path as NSString).lastPathComponent, error: nil)
    }

    /// Keys while the rename box is up: ⏎ renames (an error keeps the box and the text), Esc closes it; everything else is typing.
    func handleRename(_ k: KeyStroke, _ r: RecentPillState.Rename) -> Bool {
        switch NavigationKey.classify(k, isQueryEmpty: false) {
        case .escape: endRename(); return true
        case .accept: commitRename(r); return true
        default: return false
        }
    }

    private func endRename() {
        model.recent.rename = nil
        panel.makeKeyAndOrderFront(nil)
        model.focusTick += 1   // the filter again, caret kept at its end
        keepFilterAfterRefocus()
    }

    private func commitRename(_ r: RecentPillState.Rename) {
        let old = r.path as NSString
        let dir = old.deletingLastPathComponent
        switch RecentRename.validate(typed: r.text, old: old.lastPathComponent, exists: { FileManager.default.fileExists(atPath: dir + "/" + $0) }) {
        case .unchanged: endRename()
        case .invalid(let why): model.recent.rename?.error = why
        case .ok(let name):
            let new = dir + "/" + name
            do {
                try FileManager.default.moveItem(atPath: r.path, toPath: new)
                RecentService.shared.watch?.ownChange(old: r.path, new: new)
                RecentService.shared.watch?.flush()
                if model.recent.marks.remove(r.path) != nil { model.recent.marks.insert(new) }
                model.recent.tick += 1
                endRename()
                model.recent.note = "Renamed to \(name)"
                Log.info("recent", "renamed \(old.lastPathComponent) → \(name)")
            } catch {
                model.recent.rename?.error = "Couldn't rename: \(error.localizedDescription)"
            }
        }
    }
}
