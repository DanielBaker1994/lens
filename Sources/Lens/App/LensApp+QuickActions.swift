import AppKit
import LensCore

/// ⌘K: the Raycast-style action menu of the highlighted row or the open panel (`QuickCatalog` builds the rows, `QuickMenuView` draws them).
/// Every row runs the same code as its key or chip, so the menu never has a second way to do a thing.
extension LensApp {
    /// ⌘K opens it on every list or panel step (not while a Recent row is being renamed).
    var quickMenuAvailable: Bool {
        if model.showsRecentList, model.recent.rename != nil { return false }
        switch model.mode {
        case .running, .mark, .fileSet, .saveTo, .saved: return false
        default: return true
        }
    }

    func toggleQuickMenu() {
        guard panel.isVisible else { return }
        if model.quickOpen { closeQuickMenu() } else if quickMenuAvailable { openQuickMenu() }
    }

    func closeQuickMenu() {
        model.closeQuick()
        model.focusTick += 1
    }

    func openQuickMenu() {
        var row: PaletteItem?
        let actions: [QuickAction]
        switch model.mode {
        case .list where model.showsRecentList:
            let t = model.recentTargets
            if t.isEmpty { actions = QuickCatalog.generic() } else {
                let images = t.allSatisfy { Self.isImageFile($0.path) }
                let groups = RecentCommand.groups(count: t.count, allImages: images, helper: ShotHelperService.shared.usable, shots: model.showsShots)
                let apps = OpenWith.apps(for: t.map { URL(fileURLWithPath: $0.path) })
                actions = QuickCatalog.recent(groups, verb: model.recentEnterVerb, apps: apps)
            }
        case .list:
            if let item = model.selectedItem {
                row = item
                let path = item.entity?.kind == .path
                let local = path && item.action.pathScope != .remote && !model.ctx.inRemoteShell
                    && FileManager.default.fileExists(atPath: (item.entity?.target ?? "") as String)
                actions = QuickCatalog.toolsRow(kind: .of(run: item.action.run, id: item.action.id), title: item.title,
                                                path: path, localPath: local, lastLine: GrammarAgent.lastLine())
            } else { actions = QuickCatalog.generic() }
        case .grammarFast:
            actions = QuickCatalog.grammar(engine: model.grammarEngine, copyButtons: model.grammarCopyButtons,
                                           hasHistory: !model.grammarHistory.entries.isEmpty, showPrompt: model.grammarShowPrompt,
                                           showHistory: model.grammarShowHistory, busy: model.grammarViewingRun,
                                           showingOriginal: model.grammarOutput != nil ? model.grammarShowOriginal : nil,
                                           canRetry: model.grammarCanRetry, lastLine: GrammarAgent.lastLine())
        case .sshForm, .scpLine:
            actions = QuickCatalog.ssh(mode: model.sshPanelMode ?? .ssh)
        case .tool(let s):
            actions = QuickCatalog.tool(s.tool, mode: s.mode)
        case .chrome:
            let folders = model.chrome.folders ?? ChromeBookmarks.folders(from: model.chrome.bookmarks)
            actions = QuickCatalog.chrome(targets: model.chromeTargets, markedCount: model.chrome.marks.count, scope: model.chrome.scope, folders: folders)
        default:
            actions = QuickCatalog.generic()
        }
        model.quickRow = row
        model.quickQuery = ""
        model.quickActions = actions
        model.quickSelected = QuickActionCursor.first(actions) ?? 0
        model.quickFocusTick += 1
        Log.info("quick", "⌘K: \(actions.count) actions (\(actions.prefix(3).map(\.id).joined(separator: ", "))…)")
    }

    /// The keys while the menu is open. Typing and editing keys return false: they belong to its search field.
    func handleQuick(_ k: KeyStroke) -> Bool {
        let shown = model.quickShown
        switch NavigationKey.classify(k) {
        case .escape where model.quickParent != nil: quickBack(); return true
        case .escape, .actionMenu: closeQuickMenu(); return true
        case .accept:
            if shown.indices.contains(model.quickSelected), shown[model.quickSelected].isEnabled { runQuick(shown[model.quickSelected]) }
            return true
        case .moveDown?, .wrapDown?, .pageDown?: model.moveQuick(1); return true
        case .moveUp?, .wrapUp?, .pageUp?: model.moveQuick(-1); return true
        case .jumpFirst?: model.quickSelected = QuickActionCursor.first(shown) ?? 0; return true
        case .jumpLast?: if let i = shown.lastIndex(where: { $0.isEnabled }) { model.quickSelected = i }; return true
        case .quickSelect?, .focusSearch?, .openRow?, .closeRow?: return true
        default:
            return k.keyCode == NavigationKey.Code.tab   // Tab goes nowhere: it must not switch the tab behind the menu
        }
    }

    func grammarOutlookDraft() {
        let box = model.grammarOutput ?? model.grammarText   // the polished text when there is one
        openOutlookDraft(markdown: box.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (NSPasteboard.general.string(forType: .string) ?? "") : box)
    }

    /// ⌘K › Open With…: the same menu now lists the apps that open the targets (`Open With: <App>`), searchable; Esc goes back.
    func showOpenWithList() {
        let urls = model.recentTargets.map { URL(fileURLWithPath: $0.path) }
        model.quickParent = model.quickActions
        model.quickQuery = ""
        model.quickActions = QuickCatalog.openWith(OpenWith.apps(for: urls))
        model.quickSelected = QuickActionCursor.first(model.quickShown) ?? 0
        model.quickFocusTick += 1
        Log.info("quick", "Open With…: \(model.quickActions?.count ?? 0) rows")
    }

    func quickBack() {
        guard let parent = model.quickParent else { return }
        model.quickActions = parent
        model.quickParent = nil
        model.quickQuery = ""
        model.quickSelected = QuickActionCursor.first(model.quickShown) ?? 0
        model.quickFocusTick += 1
    }

    /// A row chosen (⏎ or a click): the menu closes first, then the row's own code runs.
    func runQuick(_ a: QuickAction) {
        guard a.isEnabled else { return }
        if a.id == "recent.\(RecentCommand.openWith.rawValue)" { return showOpenWithList() }   // stays open, now listing the apps
        let row = model.quickRow
        model.closeQuick()
        Log.info("quick", "run \(a.id)")
        defer { model.focusTick += 1 }
        let id = a.id
        if id.hasPrefix(QuickCatalog.openWithPrefix) { return recentOpenWith(appPath: id == QuickCatalog.openWithOtherID ? nil : String(id.dropFirst(QuickCatalog.openWithPrefix.count))) }
        if id.hasPrefix("recent."), let c = RecentCommand(rawValue: String(id.dropFirst(7))) { return recentRun(c) }
        if id.hasPrefix("grammar.engine."), let e = GrammarEngine(rawValue: String(id.dropFirst(15))) { return model.setGrammarEngine(e) }
        if id.hasPrefix("grammar.open."), let e = GrammarEngine(rawValue: String(id.dropFirst(13))) { e.store(); return openGrammarFast() }
        if id.hasPrefix("format."), let m = FormatTextMode(rawValue: String(id.dropFirst(7))) {
            if case .tool(let s) = model.mode { return setFormatMode(s, m) }
            return openTool(.formatText, mode: m)
        }
        if id.hasPrefix("chrome.scope."), let s = ChromeScope(rawValue: String(id.dropFirst(13))) {
            return switchChromeScope(s)
        }
        if id.hasPrefix("chrome.") {
            if id == "chrome.clear-marks" { model.chrome.marks.removeAll(); return }
            let targets = model.chromeTargets
            guard !targets.isEmpty else { return }
            let urls = ChromeBookmarks.resolvedURLs(for: targets)
            switch id {
            case "chrome.open":
                if targets.count >= 2 {
                    let bmURLs = ChromeBookmarks.bookmarkURLs(for: targets)
                    openChromeURLs(bmURLs.isEmpty ? urls : bmURLs)
                } else if let item = targets.first {
                    activateChromeItem(item)
                }
            case "chrome.switch-open":
                if let item = targets.first, case .bookmark(_, let ref?) = item.kind { switchChromeTab(window: ref.window, index: ref.index) }
            case "chrome.open-window":
                if !urls.isEmpty { openChromeURLs(urls, newWindow: true) }
            case "chrome.open-folder", "chrome.open-folder-window":
                if let folder = targets.first?.folderPath {
                    let folderURLs = ChromeBookmarks.folderBookmarks(path: folder, folders: model.chrome.folders ?? [], bookmarks: model.chrome.bookmarks).map(\.url)
                    if !folderURLs.isEmpty { openChromeURLs(folderURLs, newWindow: id == "chrome.open-folder-window") }
                }
            case "chrome.copy-url":
                if !urls.isEmpty { copyChromeText(urls.joined(separator: "\n"), what: urls.count == 1 ? "URL copied" : "\(urls.count) URLs copied") }
            case "chrome.copy-title":
                let titles = targets.map(\.title)
                copyChromeText(titles.joined(separator: "\n"), what: titles.count == 1 ? "Title copied" : "\(titles.count) titles copied")
            case "chrome.copy-md":
                let mds = ChromeBookmarks.resolvedMarkdownLinks(for: targets)
                if !mds.isEmpty { copyChromeText(mds.joined(separator: "\n"), what: mds.count == 1 ? "Markdown link copied" : "\(mds.count) Markdown links copied") }
            case "chrome.close-tab":
                let refs = targets.compactMap(\.tabRef)
                if !refs.isEmpty { closeChromeTabs(refs) }
            case "chrome.close-others":
                if let item = targets.first, case .tab(let w, let i, _) = item.kind { closeChromeTab(window: w, index: i, others: true) }
            default: break
            }
            return
        }
        switch id {
        case QuickCatalog.keysID: showKeySheet(scope: currentKeyScope())
        case QuickCatalog.logsID: menuLog()
        case "open": if let row { run(row) }
        case "path.copy": if let row { copyAbsolutePath(row) }
        case "path.reveal":
            if let t = row?.entity?.target { hide(restoreFocus: false); NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: t)]) }
        case "ssh.connect", "ssh.download", "ssh.upload":
            let mode: SSHPanelMode = id == "ssh.connect" ? .ssh : id == "ssh.download" ? .download : .upload
            if model.sshPanelMode != nil { switchSSHPanel(to: mode) } else { openSSHScp(mode: mode) }
        case "ssh.servers": menuServersINI()
        case "ssh.config": menuSSHConfig()
        case "scp.pick": pickUploadFiles()
        case "scp.swap": if case .scpLine = model.mode { swapSCPDirection() }
        case "grammar.polish", "grammar.retry": polishGrammar()
        case "grammar.cancel": cancelGrammar()
        case "grammar.test": testClaude()
        case "grammar.files": showGrammarFiles()
        case _ where id.hasPrefix("grammar.copy."): copyGrammar(GrammarCopy.Format(rawValue: String(id.dropFirst(13))))
        case "grammar.prompt": model.grammarShowPrompt.toggle(); Log.info("grammar", "prompt: \(model.grammarShowPrompt ? "shown" : "hidden") (⌘K)")
        case "grammar.history": model.grammarShowHistory.toggle(); Log.info("grammar", "history: \(model.grammarShowHistory ? "shown" : "hidden") (⌘K)")
        case "grammar.original": model.toggleGrammarOriginal()
        case "grammar.new": model.newGrammar(); Log.info("grammar", "new polish (⌘K)")
        case "grammar.outlook": grammarOutlookDraft()
        case "grammar.edit-prompt": menuEditGrammarPrompt()
        case "grammar.clear-history": menuClearGrammarHistory()
        case "tool.find", "tool.expand":
            guard case .tool(let s) = model.mode, s.tool == .formatText else { return }
            if id == "tool.find" { runFormatKey(.openFind, s) } else { expandPreview(s) }
        case "tool.copy-close", "tool.save", "tool.copy":
            guard case .tool(let s) = model.mode else { return }
            switch (s.tool, id) {
            case (.createFile, _): saveFile(s)
            case (_, "tool.copy-close"): s.mode == .table ? copyTableForOutlook(s) : copyFormatted(s, close: true)
            case (.formatText, "tool.save"): runFormatKey(.openSave, s)
            case (_, "tool.save"): saveFile(s)
            default: s.mode == .table ? copyMarkdown(s) : copyFormatted(s, close: false)
            }
        default: Log.error("quick", "no handler for \(id)")
        }
    }
}
