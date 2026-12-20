import AppKit
import LensCore
import SwiftUI

/// The resident agent: hotkey → capture context → popup → run action → (preview → paste back).
@MainActor
final class LensApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let showNotification = Notification.Name("dev.danielbaker.lens.show")
    /// Test hook (only when launched with LENS_DEV=1): `Lens dev-run ID [--accept]` runs a row as if picked.
    static let devRunNotification = Notification.Name("dev.danielbaker.lens.dev-run")
    /// Test hook: `Lens dev-accept` presses Replace on the preview that is showing.
    static let devAcceptNotification = Notification.Name("dev.danielbaker.lens.dev-accept")
    /// Test hook: `Lens dev-choose TEXT` picks the option containing TEXT, or answers the ask step with TEXT.
    static let devChooseNotification = Notification.Name("dev.danielbaker.lens.dev-choose")
    static let permissionsNotification = Notification.Name("dev.danielbaker.lens.permissions")
    /// Test hook: `Lens dev-cancel` cancels every running job.
    static let devCancelNotification = Notification.Name("dev.danielbaker.lens.dev-cancel")
    /// Test hook: `Lens dev-open-ready` opens the newest ready result.
    static let devOpenReadyNotification = Notification.Name("dev.danielbaker.lens.dev-open-ready")
    /// `Lens sets open NAME`: open the File Sets window on a set.
    static let openFileSetNotification = Notification.Name("dev.danielbaker.lens.open-file-set")
    /// `Lens activity`: open the Activity panel.
    static let showActivityNotification = Notification.Name("dev.danielbaker.lens.activity")

    let panel = LensPanel()
    let model = PaletteModel()
    private var status: NSStatusItem?
    private var keyMonitor: Any?
    /// one line per global key that is not registered (bad spec, same key twice, taken by another app)
    private var hotkeyErrors: [(slot: String, message: String)] = []
    private var runTask: Task<Void, Never>?
    private var runID: UInt64 = 0
    /// Previous modes + queries for step-by-step Esc navigation (list → pick → pick2 → ask).
    /// The footer reads it: "Esc Back" while there is a step behind, "Esc Close" only when there isn't.
    var navStack: [(mode: PaletteModel.Mode, query: String)] = [] {
        didSet { model.canGoBack = !navStack.isEmpty; model.backModes = navStack.map(\.mode) }
    }
    /// A preview on screen whose job is still open: left without Replace / Copy (Esc, click away), it becomes a
    /// ready job in Activity, so a paid run is never lost.
    private var previewJob: (id: UUID, ready: ReadyResult)?
    /// The drawer a palette was opened from (Tab): Esc on its list reopens it with these issues.
    private var drawerBehind: (target: WritingTargetSnapshot, issues: [WritingIssue])?
    /// what the palette's "Review N issues" row opens (captured when the palette opens: the orb resets on hide)
    /// background jobs running when the menu bar icon last changed (a new one makes it pulse once)
    private var statusRunning = 0
    private var paletteReview: (target: WritingTargetSnapshot, issues: [WritingIssue])?
    /// Pre-edit text saved before the most recent accepted replace, for Undo recovery.
    private var lastOriginalText: String?
    /// Full context for true one-click in-place Undo (restores words in place while preserving rich formatting).
    private struct UndoSnapshot {
        let pid: pid_t
        let bundleID: String
        let isEmail: Bool
        let originalMine: String
        let appliedMine: String
        let singleEdit: (newRange: NSRange, originalWord: String)?
        let windowFrame: CGRect?
    }
    private var lastUndoSnapshot: UndoSnapshot?
    /// Most recent applied change toast payload so "Show Last Diff Card" in the top menu bar can reopen it anytime.
    private var lastToastInfo: (title: String, subtitle: String?, changes: [ChangeDiff.Pair], windowFrame: CGRect?, pid: pid_t, canUndo: Bool)?
    /// While Lens itself posts ⌘A/⌘C/⌘V or ducks out of the way for Find Window's countdown, don't treat that as "closed".
    var busyHidden = false
    /// Grace window right after opening `LensPanel` so a trailing focus event from Chrome doesn't slam it shut.
    var ignoreResignUntil: Date = .distantPast
    /// The floating picture preview (lens-shot's popup) is up over the palette: the palette stays while it has the keyboard.
    var previewing = false
    /// True while the ⚙ menu or its Add Word… alert is up: the palette and the drawer stay open.
    var isPresentingMenu = false
    /// While a file set shows in the palette: re-checks which of its files still exist.
    private var fileSetTimer: Timer?
    /// Where drag-out steps go (UI audit F1), found once per palette show.
    private var dropTarget: (pid: pid_t, content: NSRect, caretX: CGFloat?)?
    let button = AppButton()
    let changeToast = ChangeToast()
    private var grammar = GrammarFast.State()
    private var grammarUndo: (() -> Void)?
    private var grammarTimer: Timer?
    private let reviewDrawer = ReviewDrawer()
    private let keySheet = KeySheet()
    /// Snapshot of target captured right when opening the Review Drawer.
    private var reviewTarget: WritingTargetSnapshot?
    /// Background jobs: the Activity panel, the orb's activity segment, the job the popup is running now, and the
    /// ready job whose preview the popup is showing.
    private let activity = ActivityPanel()
    private let pip = ActivityPip()
    private var runJobID: UUID?
    private var readyJobID: UUID?

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = hiddenMainMenu()   // Edit keys (⌘C ⌘V ⌘X ⌘A ⌘Z) work in every field of every Lens panel
        Log.info("app", "start \(AppVersion.display) ax=\(Permissions.accessibility)")
        let host = NSHostingView(rootView: PaletteView(
            model: model,
            run: { [weak self] in self?.run($0) },
            choose: { [weak self] in self?.choose($0) },
            submitAsk: { [weak self] in self?.submitAsk($0) },
            accept: { [weak self] in self?.accept() },
            copy: { [weak self] in self?.copyResult() },
            requestPermissions: { [weak self] in self?.requestPermissionsFromUI() },
            openActivity: { [weak self] in self?.showActivity(nil) },
            switchSSHPanel: { [weak self] in self?.switchSSHPanel(to: $0) },
            clearSSHRun: { [weak self] in self?.clearRememberedSSHRun() },
            sshTargetChanged: { [weak self] in self?.refreshSSHSessions() },
            pickUploadFiles: { [weak self] in self?.pickUploadFiles() },
            openSettingsMenu: { [weak self] in
                guard let self else { return }
                self.showActionSettingsMenu(self.paletteSettingsScope())
            },
            toggleQuickMenu: { [weak self] in self?.toggleQuickMenu() },
            runQuick: { [weak self] in self?.runQuick($0) },
            fileSetMenu: { [weak self] name, items in self?.fileSetMenu(name, items) },
            chooseSaveRow: { [weak self] in self?.chooseSaveRow($0) },
            chooseSaved: { [weak self] in self?.chooseSaved($0) },
            selectChrome: { [weak self] in self?.activateChromeItem($0) },
            switchChromeScope: { [weak self] in self?.switchChromeScope($0) },
            searchChromeWeb: { [weak self] in self?.searchChromeWeb($0) }
        ))
        FileSetLibrary.shared.observe { [weak self] in self?.model.fileSetTick += 1 }
        FileSetWindow.shared.onUpload = { [weak self] items, name in self?.startUpload(items, from: "files of \(name)") }
        FileSetWindow.shared.onDownload = { [weak self] items in self?.downloadServerItems(items) }
        panel.contentView = host
        model.onLayout = { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.updateDragOutPlacement()
            self.panel.resize(to: LensPanel.size(for: self.model, window: self.model.ctx.windowFrame))
        }
        panel.onResignKey = { [weak self] in
            guard let self, !self.busyHidden, !self.previewing, !self.isPresentingMenu, !self.keySheet.isVisible, self.panel.isVisible else { return }   // the key sheet sits on top: the palette stays
            if case .running = self.model.mode { return }   // keep a running action visible
            if Date() < self.ignoreResignUntil {
                NSApp.activate(ignoringOtherApps: true)
                self.panel.makeKeyAndOrderFront(nil)
                return
            }
            self.hide()
        }
        keySheet.onHide = { [weak self] in   // back to the palette that was under it
            guard let self, self.panel.isVisible else { return false }
            NSApp.activate(ignoringOtherApps: true)
            self.panel.makeKeyAndOrderFront(nil)
            return true
        }
        reload()   // also starts lens-shot
        setupStatusItem()
        Executor.backgroundTransfers = true
        setupJobs()
        button.isSuppressed = { [weak self] in (self?.panel.isVisible ?? false) || (self?.reviewDrawer.isVisible ?? false) }
        button.configProvider = { [weak self] in self?.model.config ?? Config.load() }
        button.fmUsableProvider = { [weak self] in LocalAI.status(config: self?.model.config ?? Config.load()).isUsable }
        button.onClick = { [weak self] in self?.toggle() }
        button.onShowKeys = { [weak self] in self?.menuKeys() }
        button.onOpenReview = { [weak self] in self?.openReviewDrawer() }
        button.onGrammarFast = { [weak self] in self?.menuGrammarFast() }
        button.onFixGrammar = { [weak self] in self?.runActionDirectly(ids: ["fix-grammar-email", "webex-fix-grammar"], fallbackTitle: "Fix spelling & grammar") }
        button.onStripFormatting = { [weak self] in self?.runActionDirectly(ids: ["strip-formatting"], fallbackTitle: "Strip formatting") }
        button.onApplySingleIssue = { [weak self] issue, rep, snap in
            self?.applySingleIssue(issue, replacement: rep, target: snap, keepDrawerOpen: false)
        }
        button.onDismissIssue = { [weak self] issue in self?.dismissIssue(issue) }
        button.onAddWordToDictionary = { [weak self] issue in self?.addIssueWordToDictionary(issue) }
        button.onVisibilityChanged = { [weak self] in self?.status?.menu = self?.menu() }
        button.start()
        pip.orbFrame = { [weak self] in self?.button.currentFrame }
        pip.suppressed = { [weak self] in (self?.panel.isVisible ?? false) || (self?.reviewDrawer.isVisible ?? false) }
        pip.onClick = { [weak self] in self?.showActivity(nil) }
        pip.start()

        reviewDrawer.onFixSingle = { [weak self] issue, rep in
            guard let self, let target = self.reviewTarget ?? self.button.activeTarget else { return }
            self.applySingleIssue(issue, replacement: rep, target: target, keepDrawerOpen: true)
        }
        reviewDrawer.onFixAllSafe = { [weak self] issues in
            guard let self, let target = self.reviewTarget ?? self.button.activeTarget else { return }
            self.applyBatchIssues(issues, target: target)
        }
        reviewDrawer.onDismiss = { [weak self] issue in self?.dismissIssue(issue) }
        reviewDrawer.onAddToDictionary = { [weak self] issue in self?.addIssueWordToDictionary(issue) }
        reviewDrawer.onSwitchToActions = { [weak self] in self?.openPaletteFromDrawer() }
        reviewDrawer.onOpenDictionary = { PersonalDictionary.shared.openFile() }
        reviewDrawer.onOpenSettingsMenu = { [weak self] at in self?.showActionSettingsMenu(.writing, at: at) }
        reviewDrawer.onOpenSettingsFile = { [weak self] in self?.menuEdit() }
        reviewDrawer.onRunAppleFM = { [weak self] in
            self?.leaveDrawer { anchor in
                self?.runActionDirectly(ids: ["fix-grammar-email", "webex-fix-grammar"], fallbackTitle: "Fix grammar & spelling (Apple FM)", anchor: anchor)
            }
        }
        reviewDrawer.onRunHaiku = { [weak self] in
            self?.leaveDrawer { anchor in
                self?.runActionDirectly(ids: ["rewrite-email", "webex-rewrite"], fallbackTitle: "Fix & polish writing (Haiku)", input: "", anchor: anchor)
            }
        }
        reviewDrawer.onStripFormatting = { [weak self] in
            self?.leaveDrawer { anchor in
                self?.runActionDirectly(ids: ["strip-formatting"], fallbackTitle: "Strip formatting", anchor: anchor)
            }
        }
        reviewDrawer.onClose = { [weak self] in
            self?.reviewTarget = nil
            if self?.panel.isVisible == false { self?.button.forceRecheck() }
        }

        changeToast.onUndo = { [weak self] in
            if let undo = self?.grammarUndo { self?.grammarUndo = nil; undo() } else { self?.performUndo() }
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.showNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.toggle() }
        }
        if ProcessInfo.processInfo.environment["LENS_DEV"] == "1" {
            DistributedNotificationCenter.default().addObserver(forName: Self.devRunNotification, object: nil, queue: .main) { [weak self] n in
                let id = n.userInfo?["id"] as? String ?? "", accept = (n.userInfo?["accept"] as? String) == "1"
                let input = n.userInfo?["input"] as? String
                MainActor.assumeIsolated { self?.devRun(id, accept: accept, input: input) }
            }
            DistributedNotificationCenter.default().addObserver(forName: Self.devAcceptNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if case .result(_, _, _, _, _, _?) = self?.model.mode { self?.accept() } }
            }
            DistributedNotificationCenter.default().addObserver(forName: Self.devChooseNotification, object: nil, queue: .main) { [weak self] n in
                let text = n.userInfo?["text"] as? String ?? ""
                MainActor.assumeIsolated { self?.devChoose(text) }
            }
            DistributedNotificationCenter.default().addObserver(forName: Self.devCancelNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { for j in JobCenter.shared.store.active { JobCenter.shared.cancel(j.id) } }
            }
            DistributedNotificationCenter.default().addObserver(forName: Self.devOpenReadyNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    if let r = JobCenter.shared.store.records.first(where: { $0.state == .ready }) { JobCenter.shared.open(r.id) }
                    else { Log.error("dev", "dev-open-ready: no ready result") }
                }
            }
            Log.info("dev", "dev-run hook on (LENS_DEV=1)")
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.openFileSetNotification, object: nil, queue: .main) { [weak self] n in
            let name = (n.userInfo?["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let inPalette = (n.userInfo?["palette"] as? String) == "1"
            MainActor.assumeIsolated {
                guard let self else { return }
                guard inPalette, let name = name ?? FileSetLibrary.shared.current?.name else { return FileSetWindow.shared.show(set: name) }
                if !self.panel.isVisible { self.toggle() }
                self.openFileSetInPalette(name)
            }
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.showActivityNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showActivity(nil) }
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.permissionsNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { Permissions.request(openPane: true); self?.status?.menu = self?.menu() }
        }
        if !Permissions.accessibility { Permissions.request(openPane: false) }
    }

    // MARK: background jobs

    private func setupJobs() {
        let jobs = JobCenter.shared
        jobs.observe { [weak self] in self?.updateStatusIcon() }
        jobs.transferFailed = { [weak self] upload, message in
            let t = TransferFailure.toast(upload: upload, message: message)
            Log.error("scp", "\(t.title): \(t.detail)")
            self?.changeToast.show(title: t.title, subtitle: t.detail, changes: [], anchorPill: nil, windowFrame: nil,
                                   targetPID: NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0, canUndo: false, warning: true)
        }
        jobs.openReady = { [weak self] id, ready in self?.openReady(id, ready) }
        jobs.undoLatestEdit = { [weak self] in self?.activity.hide(); self?.performUndo() }
        jobs.retrySpec = { [weak self] spec, from in Executor.retry(spec, config: self?.model.config ?? Config.load(), appName: from.appName, bundleID: from.bundleID) }
        jobs.showActivity = { [weak self] id in self?.showActivity(id) }
        jobs.activityVisible = { [weak self] in self?.activity.isVisible ?? false }
        activity.onOpenSettings = { [weak self] in self?.menuEdit() }
        updateStatusIcon()
    }

    /// Activity beside the orb when it is on screen, else under the menu bar.
    private func showActivity(_ id: UUID?) {
        if panel.isVisible { hide(restoreFocus: false) }
        activity.show(selecting: id, near: button.currentFrame)
    }

    /// The menu bar icon mirrors the orb segment: busy while jobs run, tinted by an outcome you haven't seen.
    private func updateStatusIcon() {
        guard let b = status?.button else { return }
        defer { statusRunning = JobCenter.shared.backgroundActive.count }
        switch JobCenter.shared.indicator {
        case .idle:
            b.image = Self.lensMenuBarIcon()
            b.toolTip = "Lens"
        case .running(let count, let fraction):
            let img = NSImage(systemSymbolName: "arrow.triangle.2.circlepath.circle", accessibilityDescription: "Lens: \(count) running")
            img?.isTemplate = true
            b.image = img
            b.toolTip = "Lens: \(count) running\(fraction.map { " · \(Int($0 * 100))%" } ?? "")"
            if count > statusRunning, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {   // a job started: pulse once
                b.alphaValue = 0.25
                NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.6; b.animator().alphaValue = 1 }
            }
        case .finished(let state):
            // the same outcome glyph as the pip (UI audit F15): ↑ / ↓ for transfers, so done never looks like "no change"
            let glyph = JobCenter.shared.store.unseenGlyph
            let (name, color): (String, NSColor) = switch state {
            case .ready: ("eye.circle.fill", .systemOrange)
            case .failed, .interrupted: ("xmark.circle.fill", .systemRed)
            default: (glyph == "↑✓" ? "arrow.up.circle.fill" : glyph == "↓✓" ? "arrow.down.circle.fill" : "checkmark.circle.fill", .systemGreen)
            }
            let cfg = NSImage.SymbolConfiguration(paletteColors: [.white, color])   // white mark on the coloured disc
            b.image = NSImage(systemSymbolName: name, accessibilityDescription: "Lens: \(state.label)")?.withSymbolConfiguration(cfg)
            b.toolTip = "Lens: \(state.label) — click for Activity"
        }
    }

    /// A ready result from a background job: the popup shows its preview as if it had just finished. Replace still
    /// checks that the app, field and text are as they were; otherwise the result goes to the clipboard.
    private func openReady(_ id: UUID, _ ready: ReadyResult) {
        guard case .result(let text, let note, let warn, let original, let html, let replace) = ready.outcome else { return }
        activity.hide(restoreFocus: false)
        if panel.isVisible { hide(restoreFocus: false) }
        changeToast.hide()
        model.ctx = ready.ctx
        model.query = ""
        model.selected = 0
        model.showDiff = true
        navStack.removeAll()
        readyJobID = id
        model.mode = .result(text: text, note: note, safetyWarning: warn, original: original, html: html, replace: replace)
        panel.place(size: LensPanel.size(for: model, window: ready.ctx.windowFrame))
        ignoreResignUntil = Date().addingTimeInterval(0.45)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        Log.info("jobs", "opened ready result of \(ready.item.action.id) for \(ready.ctx.appName)")
    }

    /// The ready result on screen was applied / copied: the job is done.
    private func resolveReady(_ id: UUID?, _ message: String) {
        guard let id else { return }
        if readyJobID == id { readyJobID = nil }
        JobCenter.shared.resolveReady(id, message: message)
    }

    /// Esc (or the hotkey) while an action runs: it goes on as a background job and the popup closes.
    private func sendToBackground() {
        guard let id = runJobID, runTask != nil, JobCenter.shared.isForeground(id) else { stepBack(); return }   // loading choices: back
        JobCenter.shared.detach(id)
        runTask = nil      // keeps running: not cancelled by hide()
        runJobID = nil
        hide()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = JobCenter.shared.backgroundActive
        if !running.isEmpty {
            let alert = NSAlert()
            alert.messageText = running.count == 1 ? "\(running[0].title) is still running" : "\(running.count) jobs are still running"
            alert.informativeText = "Quitting Lens cancels \(running.count == 1 ? "it" : "them"). Activity will list \(running.count == 1 ? "it" : "them") as interrupted, with Retry."
            alert.addButton(withTitle: "Keep Running")
            alert.addButton(withTitle: "Quit Anyway")
            NSApp.activate()
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        ShotHelperService.shared.stop()
        RecentService.shared.stop()   // saves recent.json
        guard JobCenter.shared.cancelAllForQuit() else { return .terminateNow }
        // give the cancelled process groups a moment to receive SIGTERM before Lens exits (state already saved as .interrupted)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    private func reload() {
        model.config = Config.load()
        Log.info("config", "\(model.config.actions.count) actions from defaults + \(Config.url.path)\(model.config.errors.isEmpty ? "" : ", \(model.config.errors.count) errors")")
        Hotkey.unregisterAll()
        hotkeyErrors = []
        let plan = model.config.hotkeys
        for p in plan.problems {
            hotkeyErrors.append((String(p.dropFirst(7).prefix(while: { $0 != ":" })), p))
            Log.error("hotkey", p)
        }
        for e in plan.entries {
            do {
                try Hotkey.register(e.spec) { [weak self] in self?.hotkeyPressed(e.slot) }
                Log.info("hotkey", "registered \(e.slot.rawValue) \(e.spec)")
            } catch {
                hotkeyErrors.append((e.slot.rawValue, "\(error)"))
                Log.error("hotkey", "\(e.slot.rawValue): \(error)")
            }
        }
        ShotHelperService.shared.start(config: model.config)   // writes lens-shot.toml; starts the helper once
        wireRecent()
        RecentService.shared.start(config: model.config)       // the Recent pill's file watcher (recent.json)
        status?.menu = menu()
    }

    // MARK: show / hide

    /// A global key: the pill keys open the palette on their pill (or move / close it while it is open); Hyper+X screenshots.
    /// The tab Hyper+S / the Lens button open on (Hyper+Space is always Tools) (`LastPill`).
    static var lastPill: Pill { LastPill.pill(from: UserDefaults.standard.string(forKey: LastPill.key)) }

    /// A row was run / accepted on the current tab (⏎, double click, number key, ⌘K command, drag-out): the next default open goes back to it.
    func noteRan() {
        guard let p = LastPill.recorded(model.pill, fromDrawer: model.fromDrawer), p != Self.lastPill else { return }
        UserDefaults.standard.set(p.rawValue, forKey: LastPill.key)
        Log.info("pill", "last run from \(p.rawValue): Hyper+S reopens there")
    }

    private func hotkeyPressed(_ slot: HotkeySlot) {
        let t0 = CFAbsoluteTimeGetCurrent()   // K10: press → shown, per key, in the log
        defer { if slot == .screenshot || slot == .keys { logLatency(slot, since: t0) } else { logLatency(slot, since: t0, afterTurn: true) } }
        guard slot != .keys else { return toggleKeySheet() }
        guard slot != .screenshot else { return screenshotKey() }
        if slot == .chrome {
            if panel.isVisible, case .chrome = model.mode {
                hide()
                return
            }
            if !panel.isVisible { toggle(pill: .tools) }
            openChromeView(push: false)
            return
        }
        let open = panel.isVisible
        if open, case .list = model.mode, !model.fromDrawer {} else if open { return hide() }   // a later step: the key closes, as before
        guard let press = PillKeys.press(slot, open: open, current: model.pill, last: Self.lastPill) else { return }
        switch press {
        case .open(let p): toggle(pill: p)
        case .switchTo(let p): model.switchPill(to: p)
        case .close: hide()
        }
    }

    /// `hotkey: palette recv->shown 41 ms`: from the key press to the panel being up (the next run-loop turn: what you see).
    private func logLatency(_ slot: HotkeySlot, since t0: CFAbsoluteTime, afterTurn: Bool = false) {
        func line() {
            let shown = slot == .screenshot ? "sent" : (slot == .keys ? keySheet.isVisible : panel.isVisible) ? "shown" : "closed"
            Log.info("hotkey", "\(slot.rawValue) recv->\(shown) \(Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)) ms")
        }
        if afterTurn { DispatchQueue.main.async { line() } } else { line() }
    }

    /// Hyper+/ : every Lens key; again closes it.
    private func toggleKeySheet() {
        if keySheet.isVisible { keySheet.hide(); return }
        showKeySheet(scope: nil)
    }

    /// ⌘/ shows the keys of the step in front; `nil` shows every key (Hyper+/).
    func showKeySheet(scope: KeyScope?) {
        keySheet.show(scope: scope, plan: model.config.hotkeys)
    }

    /// The key-sheet scope of what is on screen: the palette's step (and pill), else the panel that is key.
    func currentKeyScope() -> KeyScope {
        if activity.isVisible && !panel.isKeyWindow { return .activity }
        if reviewDrawer.isVisible && !panel.isKeyWindow { return .review }
        switch model.mode {
        case .list: return model.fromDrawer ? .here : model.pill.keyScope
        case .mark: return .mark
        case .fileSet: return .fileSet
        case .sshForm, .scpLine: return .form
        case .grammarFast: return .grammarFast
        case .tool(let t): return t.tool.keyScope
        default: return .palette
        }
    }

    /// Hyper+X: lens-shot's screenshot overlay (a second press while recording stops the recording: same verb).
    private func screenshotKey() {
        if panel.isVisible { hide() }
        sendToShotHelper(.screenshot([]), what: "screenshot", after: 0)
    }

    /// Sends `request` to lens-shot off the main thread (1 s limit); no answer → an orange toast. The helper is Lens's own
    /// child, so "no answer" means it is restarting or gave up (`Lens doctor` says which).
    func sendToShotHelper(_ request: ShotHelper.Request, what: String, after delay: Double = 0.15) {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in   // the closed palette hands focus back first
            Task.detached {
                let reply = ShotHelperClient.send(request)
                Log.info("shot", "\(what): \(reply.map { "\($0)" } ?? "no answer")")
                await MainActor.run {
                    var title: String?
                    switch reply {
                    case nil: title = ShotHelperService.shared.gaveUp ? ShotHelper.gaveUpMessage : ShotHelper.notRunningWarning
                    case .failed(let m)?: title = "Screenshot: \(m)"
                    case .ok?: break
                    }
                    guard let title else { return }
                    Log.error("shot", "\(what): \(title)")
                    self?.changeToast.show(title: title, subtitle: "", changes: [], anchorPill: nil, windowFrame: nil,
                                           targetPID: pid, canUndo: false, warning: true)
                }
            }
        }
    }

    /// Opens the palette on `pill` over the app in front (nil = the tab a row was last run from, Tools at first: Hyper+S,
    /// Hyper+Space, the Lens button); closes it when it is up.
    func toggle(pill requested: Pill? = nil) {
        let pill = requested ?? Self.lastPill
        if !grammar.isWorking, grammar.phase != .idle { grammar.used(); syncGrammarOrb(); grammarSeen() }   // you used Lens: the outcome is acknowledged
        changeToast.hide()
        reviewDrawer.hide(restoreFocus: false)
        button.hidePopover()
        if panel.isVisible { hide(); return }
        var ctx = ContextCapture.capture(mouse: false, config: model.config)
        ctx.hasSavedRemoteDirs = History.shared.hasSavedRemoteDirs
        FileSetLibrary.shared.reload()
        if !FileSetLibrary.shared.sets.isEmpty { ctx.capabilities.append(AppContext.fileSetsCapability) }
        paletteReview = reviewable(pid: ctx.pid)
        model.reviewIssueCount = paletteReview?.issues.count ?? 0
        if model.reviewIssueCount > 0 { ctx.capabilities.append(AppContext.writingIssuesCapability) }
        model.sshHostKeywords = History.shared.sshTargets()   // a server's name finds the SSH & SCP row, from any app
        model.uploadFiles = []   // SSH & SCP ↑ starts empty unless Finder has a selection (no files from an earlier upload)
        model.ctx = ctx
        model.pills.open(on: pill)
        PhotoStore.shared.panelOpened()
        Log.info("pill", "opened on \(pill.rawValue)")
        model.rexFound = Executor.findRex() != nil
        model.query = ""
        model.selected = model.firstEnabledIndex()
        model.showDiff = true
        model.mode = .list
        navStack.removeAll()
        model.fromDrawer = false
        dropTarget = nil
        panel.dragOutContent = nil
        model.recent.reset()
        model.listFocus = .filter
        if model.showsRecentList { ShotsService.shared.refresh(config: model.config) }
        if model.showsRecentList { Log.info(model.pill == .screenshots ? "shots" : "recent", "palette: \(model.recentRows.count) rows, first \(model.recentRows.prefix(3).map(\.name).joined(separator: ", ")); ⏎ \(model.recentEnterVerb); app verb \(model.recentEnter.verb)") }
        Log.info("show", "\(model.ctx.summary)\(model.ctx.capabilities.isEmpty ? "" : " [\(model.ctx.capabilities.joined(separator: ","))]") → \(model.items.map(\.action.id).joined(separator: " "))")
        model.focusTick += 1
        panel.place(size: LensPanel.size(for: model, window: model.ctx.windowFrame))
        ignoreResignUntil = Date().addingTimeInterval(0.45)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        let capturedForMouse = model.ctx
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isVisible, self.model.ctx.pid == capturedForMouse.pid else { return }
            var updated = self.model.ctx
            ContextCapture.readUnderMouse(&updated)
            updated.refreshEntities()
            if updated != self.model.ctx { self.model.ctx = updated }
        }
        if DefaultActions.terminalIDs.contains(model.ctx.bundleID) {
            let captured = model.ctx
            let env = model.config.environment
            Task { [weak self] in
                let enriched = await ContextCapture.enrichTerminal(captured, env: env)
                guard let self, self.panel.isVisible, self.model.ctx.pid == captured.pid, enriched != captured else { return }
                self.model.ctx = enriched
            }
        }
    }

    /// Test hook: open the popup over the app in front, run row `id`, and with `accept` press Replace when the result is in.
    private func devRun(_ id: String, accept auto: Bool, input: String? = nil) {
        if !panel.isVisible { toggle() }
        model.query = ""
        // the three server rows keep their ids (from any app); the SSH & SCP panel is Tools row 3
        let direct = SSHRows.actions.first { $0.id == id }.map { PaletteItem(action: $0, entity: nil, score: 0) }
        guard let item = direct ?? model.items.first(where: { $0.action.id == id }) else {
            Log.error("dev", "dev-run \(id): not offered here (\(model.items.map(\.action.id).joined(separator: " ")))")
            return hide()
        }
        Log.info("dev", "dev-run \(id) accept=\(auto)\(input.map { " input=\($0.count) chars" } ?? "")")
        if let input {
            proceed(item, pick: nil, pick2: nil, input: input)
        } else {
            run(item)
        }
        guard auto, item.action.preview else { return }   // no-preview rows paste by themselves
        Task { @MainActor in
            for _ in 0..<240 {   // up to 60 s for the agent
                try? await Task.sleep(for: .milliseconds(250))
                if case .result(_, _, _, _, _, let r) = model.mode {
                    Log.info("dev", "dev-run \(id): result in, replace=\(r != nil)")
                    let pastedItself = r.map { item.action.instantUnlessReply && !$0.isReply && $0.selectionRange == nil } ?? false
                    if r != nil && !pastedItself { accept() }
                    return
                }
                if case .message(let m, _) = model.mode { Log.info("dev", "dev-run \(id): message: \(m)"); return }
            }
            Log.error("dev", "dev-run \(id): no result after 60 s")
        }
    }

    /// Test hook: pick the option whose value or title is `text` (else the first whose title contains it), or submit
    /// `text` to the ask step.
    private func devChoose(_ text: String) {
        switch model.mode {
        case .pick(_, let options, _, _):
            guard let o = options.first(where: { $0.value == text || $0.title == text })
                    ?? options.first(where: { $0.title.localizedCaseInsensitiveContains(text) }) else {
                return Log.error("dev", "dev-choose \(text): no such option")
            }
            Log.info("dev", "dev-choose \(o.title)")
            choose(o)
        case .sshForm:   // "host", "host panes" or "host panes :: then run": fills the boxes (never a password: type it like a person)
            let halves = text.components(separatedBy: " :: ")
            let parts = halves[0].split(separator: " ").map(String.init)
            model.ssh.host = parts.first ?? ""
            if parts.count > 1 { model.ssh.panes = parts[1] }
            model.sshRefreshRun()
            if halves.count > 1 { model.ssh.run = halves[1]; model.ssh.runEdited = true }
            Log.info("dev", "dev-choose ssh: \(model.ssh.host) \(model.ssh.panes) then run: \(model.ssh.run)")
        case .tool(let session):   // the text for the box (Find Window: nothing), then the tool's ⌘⏎
            Log.info("dev", "dev-choose \(session.tool.rawValue): \(text.count) chars")
            devChooseTool(session, text)
        case .grammarFast:   // the text to polish: fills the box and polishes (⌘⏎)
            Log.info("dev", "dev-choose grammar: \(text.count) chars")
            model.grammarText = text
            polishGrammar()
        case .scpLine:   // fills the part the cursor is in, then ⏎ (Server → Remote path; elsewhere: copy)
            Log.info("dev", "dev-choose scp \(model.scp.part.rawValue): \(text)")
            model.scpSetText(model.scp.part, text)
            if model.scp.part == .server {
                model.scp.part = .remotePath
                model.scpRefreshChoices()
                suggestSetSubfolder()
                model.focusTick += 1
            } else {
                runSCPLine()
            }
        case .ask(let item, let p1, let p2, _, _):
            Log.info("dev", "dev-choose ask: \(text.count) chars")
            model.query = text
            proceed(item, pick: p1, pick2: p2, input: text)
        default:
            Log.error("dev", "dev-choose \(text): nothing to choose")
        }
    }

    func hide(restoreFocus: Bool = true) {
        if case .result = model.mode { parkPreview() }
        if case .grammarFast = model.mode { model.saveGrammarDraftIfNeeded() }
        model.fromDrawer = false
        // closing the popup on a running action never throws its work away: it goes on in the background
        if case .running = model.mode, let id = runJobID, runTask != nil, JobCenter.shared.isForeground(id) {
            JobCenter.shared.detach(id)
            runTask = nil
            runJobID = nil
        }
        runID &+= 1
        runTask?.cancel()
        runTask = nil
        readyJobID = nil   // a ready result not applied stays ready in Activity
        navStack.removeAll()
        model.closeQuick()
        model.grammarShowFMInfo = false
        markingForSCPLine = false
        let wasVisible = panel.isVisible
        let targetPID = model.ctx.pid
        panel.orderOut(nil)
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        if restoreFocus, wasVisible, targetPID > 0, targetPID != getpid() {
            if NSApp.isActive {
                NSRunningApplication(processIdentifier: targetPID)?.activate()
            } else {
                // If toggle() just called NSApp.activate() in the same turn, yield focus back once activation lands.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                    guard let self, !self.panel.isVisible, !self.activity.isVisible, !self.reviewDrawer.isVisible, NSApp.isActive else { return }
                    NSRunningApplication(processIdentifier: targetPID)?.activate()
                }
            }
        }
    }

    /// ⌘. while an action runs: stop it (its process group is killed) and go back a step.
    private func cancelRunning() {
        if let id = runJobID { Log.info("run", "cancelled in the popup: \(JobCenter.shared.store.record(id)?.title ?? "?")") }
        stepBack()
    }

    /// The one Esc rule (docs/UI-SURFACES.md §2.3), after the caller cleared a typed filter: back one step, and
    /// close only when there is no step behind. A palette opened from the Review Drawer (Tab) has the drawer behind it.
    /// Tab / ⇧Tab in the palette opened from the Review Drawer (no tabs there): filter ↔ list. Everywhere else Tab is a pill key (`PillKeys.move`).
    func handleDrawerTab() {
        model.listFocus = TabKey.next(focus: model.listFocus)
        if model.listFocus == .filter { model.focusTick += 1 }
        Log.info("keys", "Tab → \(model.listFocus == .list ? "list" : "filter")")
    }

    func escapeBack() {
        if !navStack.isEmpty { stepBack() }
        else if model.fromDrawer, case .list = model.mode { backToDrawer() }
        else { hide() }
    }

    /// Esc on the list of a palette opened from the drawer: the drawer again (or close when nothing is left to fix).
    private func backToDrawer() {
        guard let back = drawerBehind, !back.issues.isEmpty else { return hide() }
        Log.info("nav", "Esc: back to the Review Drawer")
        hide(restoreFocus: false)
        openReviewDrawer(target: back.target, issues: back.issues)
    }

    /// The preview on screen is left without Replace / Copy: its job waits in Activity as ready (Open result).
    private func parkPreview() {
        guard let p = previewJob else { return }
        previewJob = nil
        JobCenter.shared.detach(p.id)
        JobCenter.shared.complete(p.id, outcome: p.ready.outcome, ready: p.ready)
        Log.info("jobs", "preview left with Esc: ready in Activity (\(p.ready.item.action.id))")
    }

    /// Replace / Copy took the preview: the job leaves no history (you saw the outcome).
    private func consumePreview() {
        guard let p = previewJob else { return }
        previewJob = nil
        JobCenter.shared.dropForeground(p.id)
    }

    func stepBack() {
        if case .result = model.mode { parkPreview() }
        if case .grammarFast = model.mode { model.saveGrammarDraftIfNeeded() }
        runID &+= 1
        runTask?.cancel()
        runTask = nil
        model.selected = 0
        if let prev = navStack.popLast() {
            model.mode = prev.mode
            if case .ask = prev.mode {
                model.query = prev.query
            } else {
                model.query = ""
            }
            model.focusTick += 1
        } else {
            model.query = ""
            model.mode = .list
            model.focusTick += 1
        }
    }

    private func requestPermissionsFromUI() {
        hide()
        Permissions.request(openPane: true)
        status?.menu = menu()
    }

    // MARK: keys

    /// K1: a main menu nobody sees (Lens is an accessory app) so the standard Edit key equivalents reach the field
    /// editor of any Lens panel, plus ⌘W (close the panel in front) and ⌘/ (its key sheet). No Quit item: ⌘Q stays unclaimed.
    private func hiddenMainMenu() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags)]) {
            let host = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let sub = NSMenu(title: title)
            for (t, sel, key, mods) in items {
                let i = NSMenuItem(title: t, action: sel, keyEquivalent: key)
                i.keyEquivalentModifierMask = mods
                if sel == #selector(menuCloseFront) || sel == #selector(menuKeysFront) { i.target = self }
                sub.addItem(i)
            }
            host.submenu = sub
            main.addItem(host)
        }
        submenu("Edit", [
            ("Undo", Selector(("undo:")), "z", .command), ("Redo", Selector(("redo:")), "z", [.command, .shift]),
            ("Cut", #selector(NSText.cut(_:)), "x", .command), ("Copy", #selector(NSText.copy(_:)), "c", .command),
            ("Paste", #selector(NSText.paste(_:)), "v", .command), ("Select All", #selector(NSText.selectAll(_:)), "a", .command),
        ])
        submenu("Window", [("Close", #selector(menuCloseFront), "w", .command), ("Keys", #selector(menuKeysFront), "/", .command)])
        return main
    }

    /// ⌘W in a Lens panel that has no key monitor of its own (Activity, Review Drawer, File Sets window, key sheet).
    @objc private func menuCloseFront() {
        if keySheet.isVisible { keySheet.hide() }
        else if panel.isKeyWindow { hide() }
        else if activity.isKey { activity.hide() }   // the key window first: File Sets may be key while Activity is only visible
        else if reviewDrawer.isKey { reviewDrawer.hide(restoreFocus: true) }
        else if let w = NSApp.keyWindow { w.performClose(nil) }
        else if activity.isVisible { activity.hide() }
        else if reviewDrawer.isVisible { reviewDrawer.hide(restoreFocus: true) }
    }

    /// Menu bar, orb menu, ⚙ menu: the sheet of every key (the Hyper+/ one).
    @objc func menuKeys() { DispatchQueue.main.async { [weak self] in self?.showKeySheet(scope: nil) } }

    @objc func menuKeysHere() { DispatchQueue.main.async { [weak self] in self.map { $0.showKeySheet(scope: $0.currentKeyScope()) } } }

    @objc private func menuKeysFront() {
        if keySheet.isVisible { keySheet.hide() } else { showKeySheet(scope: currentKeyScope()) }
    }

    func installKeyMonitor() {
        if keyMonitor != nil { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let key = KeyStroke(e)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.panel.isKeyWindow, !self.keySheet.isVisible, !self.isPresentingMenu else { return false }
                return self.handle(key)
            }
            return consumed ? nil : e
        }
    }

    /// Keys shared by every palette step that has them: ⌘K action menu, ⌘, settings.toml, ⌘L search field.
    func handleCommon(_ intent: NavigationIntent?) -> Bool {
        switch intent {
        case .actionMenu: toggleQuickMenu(); return true
        case .openSettings: menuEdit(); return true
        case .focusSearch: model.focusTick += 1; return true
        default: return false
        }
    }

    /// Palette keys per step (Raycast / Bansho navigation; see docs/SHOWCASE.md "Keyboard Reference").
    private func handle(_ k: KeyStroke) -> Bool {
        let chars = k.characters.lowercased()
        let queryEmpty = model.query.isEmpty
        switch NavigationKey.classify(k) {   // keys of every step: ⌘W closes at once, ⌘/ the key sheet, ⌃W deletes a word (K8, K9, K7)
        case .closeNow: hide(); return true
        case .showKeys: showKeySheet(scope: currentKeyScope()); return true
        case .deleteWordBack: NSApp.sendAction(#selector(NSResponder.deleteWordBackward(_:)), to: nil, from: nil); return true
        default: break
        }
        if model.quickOpen { return handleQuick(k) }   // ⌘K menu: it owns ↑ ↓ ⌃P ⌃N ⏎ Esc ⌘K, typing goes to its search field
        if model.grammarShowFMInfo, NavigationKey.classify(k) == .escape { model.grammarShowFMInfo = false; return true }
        if NavigationKey.classify(k) == .actionMenu, quickMenuAvailable { openQuickMenu(); return true }
        switch model.mode {
        case .list:
            if model.showsRecentList, let r = model.recent.rename { return handleRename(k, r) }   // the inline rename box owns every key but ⏎ / Esc
            if k.cmdOnly && chars == "y" { showActivity(nil); return true }   // ⌘Y: Activity
            // ⌃C (always) or ⌘C (empty search field, so copying typed text still works): copy a path row's full path
            if (chars == "c" || (k.ctrl && k.keyCode == 8)) && (k.ctrl || (k.cmd && queryEmpty)),
               let item = model.selectedItem, item.entity?.kind == .path {
                copyAbsolutePath(item)
                return true
            }
            if !model.fromDrawer,
               let move = PillKeys.move(keyCode: k.keyCode, ctrl: k.ctrl, shift: k.shift, otherModifiers: k.cmd || k.opt,
                                        queryEmpty: queryEmpty, rightOpensRow: false) {   // list rows never open with →
                model.switchPill(to: move == .next ? model.pill.next : model.pill.previous)
                return true
            }
            if k.keyCode == NavigationKey.Code.tab, !k.cmd, !k.ctrl, !k.opt { handleDrawerTab(); return true }   // (only the palette from the drawer gets here: elsewhere Tab is a tab key)
            if model.showsRecentList { return handleRecent(k) }   // the Recent tabs' own keys (LensApp+Recent.swift)
            let intent = NavigationKey.classify(k, isQueryEmpty: queryEmpty, allowBareDigits: true)
            switch intent {
            case .escape:
                if !queryEmpty { model.query = "" } else { escapeBack() }
                return true
            case .accept:
                if let item = model.selectedItem { run(item) }
                return true
            case .quickSelect(let n):
                let items = model.items
                if model.navigate(.quickSelect(n)) { run(items[n]) }
                return true
            case .backOnEmpty: return false
            case let i?:
                return model.navigate(i) || handleCommon(i)
            case nil: return false
            }
        case .result(_, _, let safetyWarning, let original, _, let replace):
            let intent = NavigationKey.classify(k)
            if intent == .escape {
                escapeBack()   // back a step (or close); the result waits in Activity as ready either way
                return true
            }
            if intent == .accept {
                if replace != nil { accept() }
                else if safetyWarning != nil { copyResult() }
                else { hide() }
                return true
            }
            if k.cmdOnly && chars == "c" { copyResult(); return true }
            if k.cmdOnly && chars == "d" && original != nil { model.showDiff.toggle(); return true }
            if intent == .actionMenu || intent == .openSettings { return handleCommon(intent) }
            return false
        case .running:
            if NavigationKey.classify(k) == .escape { sendToBackground(); return true }   // esc: keep going in the background
            if k.cmd && chars == "." { cancelRunning(); return true }                      // ⌘.: cancel
            return true
        case .pick:
            let intent = NavigationKey.classify(k, allowTabCycle: true, isQueryEmpty: queryEmpty, allowBareDigits: true)
            switch intent {
            case .escape:
                if !queryEmpty { model.query = "" } else { escapeBack() }
                return true
            case .backOnEmpty:
                guard !navStack.isEmpty else { return false }
                stepBack()
                return true
            case .accept:
                let o = model.pickOptions
                if o.indices.contains(model.selected), o[model.selected].value != PickSources.errorMarker {
                    choose(o[model.selected])
                }
                return true
            case .quickSelect(let n):
                let o = model.pickOptions
                if model.navigate(.quickSelect(n)) { choose(o[n]) }
                return true
            case let i?:
                return model.navigate(i) || handleCommon(i)
            case nil: return false
            }
        case .ask(let item, let pick, let pick2, _, _):
            let intent = NavigationKey.classify(k, allowTabCycle: !model.askSuggestions.isEmpty, isQueryEmpty: queryEmpty)
            switch intent {
            case .escape:
                if !queryEmpty { model.query = "" }
                else if model.askSelectedSuggestion != nil { model.askSelectedSuggestion = nil }
                else { escapeBack() }
                return true
            case .backOnEmpty:
                guard !navStack.isEmpty else { return false }
                stepBack()
                return true
            case .accept:
                let shown = model.askSuggestions
                if let i = model.askSelectedSuggestion, shown.indices.contains(i) { submitAsk(shown[i]); return true }
                let entered = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
                if entered.isEmpty && item.action.askDefault.isEmpty && !item.action.askOptional { return true }
                navStack.append((model.mode, model.query))
                proceed(item, pick: pick, pick2: pick2, input: entered)
                return true
            case .quickSelect(let n):
                let shown = model.askSuggestions
                if shown.indices.contains(n) { submitAsk(shown[n]) }
                return true
            case let i?:
                return model.navigateAsk(i) || handleCommon(i)
            case nil: return false
            }
        case .message:
            let intent = NavigationKey.classify(k)
            if intent == .accept { hide(); return true }      // ⏎ Done
            if intent == .escape { escapeBack(); return true } // back to the step it came from, else close
            return false
        case .mark:
            return handleMark(k)
        case .fileSet(let name):
            return handleFileSet(k, name: name)
        case .saveTo:
            return handleSaveTo(k)
        case .saved:
            return handleSaved(k)
        case .sshForm:
            return handleSSHForm(k)
        case .scpLine:
            return handleSCPLine(k)
        case .grammarFast:
            return handleGrammarFast(k)
        case .tool(let session):
            return handleTool(k, session)
        case .chrome:
            return handleChrome(k)
        }
    }

    // MARK: Chrome Tabs & Bookmarks

    func openChromeView(scope: ChromeScope? = nil, push: Bool = true) {
        if push { navStack.append((model.mode, model.query)) }
        model.query = ""
        model.selected = 0
        if let scope { model.chrome.scope = scope }
        model.chrome.marks.removeAll()
        model.chrome.listBrowsing = false
        model.chrome.tabsLoading = true
        model.mode = .chrome
        model.focusTick += 1
        model.onLayout?()
        // Load bookmarks off main thread (fast JSON) and open tabs via AppleScript in parallel
        let env = model.config.environment
        Task { [weak self] in
            async let bmTask = Task.detached { ChromeBookmarks.loadAllData() }.value
            async let tabsTask = Runner.run("osascript -e \(Template.quote(ChromeBookmarks.listTabsAppleScript))", env: env, timeout: 4)
            let bmRes = await bmTask
            if let self, case .chrome = self.model.mode {
                self.model.chrome.bookmarks = bmRes.bookmarks
                self.model.chrome.folders = bmRes.folders
                self.model.chrome.bookmarksPermissionDenied = bmRes.permissionDenied
                if bmRes.permissionDenied {
                    Log.info("chrome", "bookmarks blocked by macOS TCC (Full Disk Access required)")
                }
            }
            let tabsOut = await tabsTask
            let tabs = tabsOut.status == 0 ? ChromeBookmarks.parseTabs(tabsOut.stdout) : []
            if tabsOut.status != 0 {
                Log.info("chrome", "osascript tabs exit=\(tabsOut.status): \(tabsOut.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
            if let self, case .chrome = self.model.mode {
                self.model.chrome.tabs = tabs
                self.model.chrome.tabsLoading = false
                let count = self.model.chromeItems.count
                if self.model.selected >= count { self.model.selected = max(0, count - 1) }
                Log.info("chrome", "loaded \(tabs.count) tabs, \(bmRes.folders.count) folders, \(bmRes.bookmarks.count) bookmarks")
            }
        }
    }

    func refreshChromeTabs() {
        model.chrome.tabsLoading = true
        let env = model.config.environment
        Task { [weak self] in
            let tabsOut = await Runner.run("osascript -e \(Template.quote(ChromeBookmarks.listTabsAppleScript))", env: env, timeout: 4)
            let tabs = tabsOut.status == 0 ? ChromeBookmarks.parseTabs(tabsOut.stdout) : []
            guard let self, case .chrome = self.model.mode else { return }
            self.model.chrome.tabs = tabs
            self.model.chrome.tabsLoading = false
            let count = self.model.chromeItems.count
            if self.model.selected >= count { self.model.selected = max(0, count - 1) }
        }
    }

    func switchChromeScope(_ scope: ChromeScope) {
        guard model.chrome.scope != scope else { return }
        model.chrome.scope = scope
        UserDefaults.standard.set(scope.rawValue, forKey: "chromeViewScope")
        model.selected = 0
        model.focusTick += 1
        Log.info("chrome", "scope: \(scope.rawValue)")
    }

    func handleChrome(_ k: KeyStroke) -> Bool {
        if k.keyCode == NavigationKey.Code.tab, !k.cmd, !k.ctrl, !k.opt {
            switchChromeScope(k.shift ? model.chrome.scope.previous : model.chrome.scope.next)
            return true
        }
        let items = model.chromeItems
        // Space: mark-and-advance when filter is empty or browsing the list (consistent with Recent Files / File Sets)
        if k.keyCode == 49, k.noModifiers, (model.query.isEmpty || model.chrome.listBrowsing), items.indices.contains(model.selected) {
            let item = items[model.selected]
            if item.isMarkable {
                if model.chrome.marks.contains(item.id) { model.chrome.marks.remove(item.id) }
                else { model.chrome.marks.insert(item.id) }
                if model.selected + 1 < items.count { model.selected += 1 }
            }
            return true
        }
        // ⌃A: mark / unmark all shown markable rows
        if k.ctrl && !k.cmd && !k.opt && !k.shift && NavigationKey.key(k, "a", 0) {
            model.chrome.marks = ChromeBookmarks.toggleAll(items, marked: model.chrome.marks)
            return true
        }
        // ⌫ on empty search with marked tabs: close all marked tabs in place
        if k.keyCode == NavigationKey.Code.delete, k.noModifiers, model.query.isEmpty, !model.chrome.marks.isEmpty {
            let tabRefs = model.chromeTargets.compactMap(\.tabRef)
            if !tabRefs.isEmpty {
                closeChromeTabs(tabRefs)
                return true
            }
        }
        // ⌃C copies URL(s) of all marked/highlighted items (including all URLs in a bookmark folder)
        if k.ctrl && !k.cmd && !k.opt && !k.shift && NavigationKey.key(k, "c", 8) {
            let urls = ChromeBookmarks.resolvedURLs(for: model.chromeTargets)
            if !urls.isEmpty {
                copyChromeText(urls.joined(separator: "\n"), what: urls.count == 1 ? "URL copied" : "\(urls.count) URLs copied")
            }
            return true
        }
        // 1–9 (empty search) or ⌘1–⌘9 (always) jump directly to row 1–9
        let digitCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        let allowBare = model.query.isEmpty && k.noModifiers
        if k.cmdOnly || allowBare {
            for (i, code) in digitCodes.enumerated() where NavigationKey.key(k, String(i + 1), code) {
                if items.indices.contains(i) {
                    model.selected = i
                    activateChromeItem(items[i])
                }
                return true
            }
        }
        switch NavigationKey.classify(k) {
        case .moveDown?, .wrapDown?:
            if !items.isEmpty {
                model.chrome.listBrowsing = true
                model.selected = ListCursor.index(for: .moveDown, from: model.selected, count: items.count) ?? model.selected
            }
            return true
        case .moveUp?, .wrapUp?:
            if !items.isEmpty {
                model.chrome.listBrowsing = true
                model.selected = ListCursor.index(for: .moveUp, from: model.selected, count: items.count) ?? model.selected
            }
            return true
        case .pageDown?:
            if !items.isEmpty {
                model.chrome.listBrowsing = true
                model.selected = ListCursor.index(for: .pageDown, from: model.selected, count: items.count) ?? model.selected
            }
            return true
        case .pageUp?:
            if !items.isEmpty {
                model.chrome.listBrowsing = true
                model.selected = ListCursor.index(for: .pageUp, from: model.selected, count: items.count) ?? model.selected
            }
            return true
        case .jumpFirst?: model.chrome.listBrowsing = true; model.selected = 0; return true
        case .jumpLast?: if !items.isEmpty { model.chrome.listBrowsing = true; model.selected = items.count - 1 }; return true
        case .accept?:
            let targets = model.chromeTargets
            if targets.count >= 2 {
                let bmURLs = ChromeBookmarks.bookmarkURLs(for: targets)
                if !bmURLs.isEmpty {
                    openChromeURLs(bmURLs)
                } else {
                    openQuickMenu()
                }
            } else if let item = model.selectedChromeItem {
                activateChromeItem(item)
            } else {
                let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !q.isEmpty { searchChromeWeb(q) }
            }
            return true
        case .escape?:
            if !model.query.isEmpty { model.query = ""; model.selected = 0; model.chrome.listBrowsing = false }
            else { escapeBack() }
            return true
        case let i?:
            return handleCommon(i)
        case nil:
            return false
        }
    }

    func activateChromeItem(_ item: ChromeItem) {
        switch item.kind {
        case .tab(let win, let tabIdx, _):
            switchChromeTab(window: win, index: tabIdx)
        case .bookmark:
            openChromeURL(item.url)
        case .bookmarkFolder(_, let bms):
            openChromeURLs(bms.map(\.url))
        case .moreTabs:
            switchChromeScope(.tabs)
        case .allowFullDiskAccess:
            hide(restoreFocus: false)
            if let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                NSWorkspace.shared.open(settingsURL)
            }
            Log.info("chrome", "opened Full Disk Access settings")
        }
    }

    func switchChromeTab(window: Int, index: Int) {
        hide(restoreFocus: false)
        let script = ChromeBookmarks.switchTabAppleScript(windowIndex: window, tabIndex: index)
        let env = model.config.environment
        Task.detached {
            let r = await Runner.run("osascript -e \(Template.quote(script))", env: env, timeout: 4)
            Log.info("chrome", "switch tab w=\(window) t=\(index) exit=\(r.status)")
        }
    }

    func openChromeURL(_ raw: String, newWindow: Bool = false) {
        openChromeURLs([raw], newWindow: newWindow)
    }

    func openChromeURLs(_ rawURLs: [String], newWindow: Bool = false) {
        let urls = rawURLs.compactMap { URL(string: $0) }
        guard !urls.isEmpty else { hide(); return }
        hide(restoreFocus: false)
        if newWindow {
            let script = ChromeBookmarks.openInNewWindowAppleScript(urls: urls.map(\.absoluteString))
            let env = model.config.environment
            let timeout = max(4.0, min(15.0, Double(urls.count)))
            Task.detached {
                let r = await Runner.run("osascript -e \(Template.quote(script))", env: env, timeout: timeout)
                Log.info("chrome", "open \(urls.count) in new window exit=\(r.status)")
            }
            return
        }
        if let chromeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            NSWorkspace.shared.open(urls, withApplicationAt: chromeURL, configuration: NSWorkspace.OpenConfiguration())
        } else {
            for u in urls { NSWorkspace.shared.open(u) }
        }
        Log.info("chrome", "opened \(urls.count) URL(s)")
    }

    func closeChromeTabs(_ refs: [ChromeItem.TabRef]) {
        let script = ChromeBookmarks.closeTabsAppleScript(refs)
        guard !script.isEmpty else { return }
        for r in refs { model.chrome.marks.remove("tab:\(r.window):\(r.index)") }
        let env = model.config.environment
        Task { [weak self] in
            let res = await Runner.run("osascript -e \(Template.quote(script))", env: env, timeout: 4)
            Log.info("chrome", "close \(refs.count) tab(s) exit=\(res.status)")
            self?.refreshChromeTabs()
        }
    }

    func searchChromeWeb(_ query: String) {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return }
        openChromeURL("https://www.google.com/search?q=\(encoded)")
    }

    func copyChromeText(_ text: String, what: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        changeToast.show(title: what, subtitle: AppContext.short(text, 56), changes: [], anchorPill: nil, windowFrame: model.ctx.windowFrame, targetPID: model.ctx.pid, canUndo: false)
    }

    func closeChromeTab(window: Int, index: Int, others: Bool = false) {
        let script = others
            ? ChromeBookmarks.closeOtherTabsAppleScript(windowIndex: window, keepTabIndex: index)
            : ChromeBookmarks.closeTabAppleScript(windowIndex: window, tabIndex: index)
        let env = model.config.environment
        Task { [weak self] in
            let r = await Runner.run("osascript -e \(Template.quote(script))", env: env, timeout: 4)
            Log.info("chrome", "close\(others ? " other" : "") tab w=\(window) t=\(index) exit=\(r.status)")
            self?.refreshChromeTabs()
        }
    }

    // MARK: Grammar fast…

    /// ⏎ is a new line (the box gets it), ⌘⏎ polishes in the window, ⌘1–⌘3 engine, ⌘P prompt, ⌘H history, ⌘N new,
    /// ⌃C / ⌘⇧C copy the result (⌘C too while the result has the keyboard), ⌘E Outlook draft, Esc back / closes.
    func handleGrammarFast(_ k: KeyStroke) -> Bool {
        let chars = k.characters.lowercased()
        if k.cmdOnly && (k.keyCode == 36 || k.keyCode == 76) { polishGrammar(); return true }
        if k.cmdOnly, let n = ["1": 1, "2": 2, "3": 3][chars] ?? [18: 1, 19: 2, 20: 3][k.keyCode], let e = GrammarEngine.forNumber(n) {
            model.setGrammarEngine(e)
            return true
        }
        if k.cmdOnly && NavigationKey.key(k, "p", 35) {
            model.grammarShowPrompt.toggle()
            Log.info("grammar", "prompt: \(model.grammarShowPrompt ? "shown" : "hidden") (\(model.grammarEngine.title))")
            return true
        }
        if k.cmdOnly && NavigationKey.key(k, "h", 4) {
            model.grammarShowHistory.toggle()
            Log.info("grammar", "history: \(model.grammarShowHistory ? "shown" : "hidden") (\(model.grammarHistory.entries.count) entries)")
            return true
        }
        if k.cmdOnly && NavigationKey.key(k, "n", 45) { model.newGrammar(); Log.info("grammar", "new polish"); return true }
        let isC = chars == "c" || chars == "\u{03}" || k.keyCode == 8
        if isC && (k.ctrlOnly || (k.cmd && k.shift && !k.ctrl && !k.opt)) { model.copyGrammarOutput(); return true }   // ⌃C / ⌘⇧C: always the result
        if isC && k.cmdOnly && model.grammarOutputFocused { model.copyGrammarOutput(); return true }                  // ⌘C on the result pane
        if k.cmdOnly && NavigationKey.key(k, "e", 14) { grammarOutlookDraft(); return true }
        if NavigationKey.classify(k) == .escape {
            if model.grammarShowPrompt { model.grammarShowPrompt = false; Log.info("grammar", "prompt: hidden (Esc)"); return true }   // the prompt view: back to the text first
            escapeBack()
            return true
        }
        // Tab / ⇧Tab: next / previous engine (Haiku → Sonnet → Apple FM, Apple FM skipped while it can't run); never types a tab over the text
        if k.keyCode == NavigationKey.Code.tab, !k.cmd, !k.ctrl, !k.opt {
            let next = model.grammarEngine.cycled(forward: !k.shift, appleFMAvailable: model.grammarFMReason == nil)
            Log.info("grammar", "\(k.shift ? "⇧Tab" : "Tab"): \(model.grammarEngine.title) → \(next.title)")
            model.setGrammarEngine(next)
            return true
        }
        return false
    }

    /// The row: the clipboard's text (when it is text) in the box, all selected, so ⌘⏎ polishes it straight away.
    /// A polish still running keeps its text and result pane.
    func openGrammarFast() {
        navStack.append((model.mode, model.query))
        if model.grammarBusy == nil {
            model.grammarText = NSPasteboard.general.string(forType: .string) ?? ""
            model.grammarOutput = nil; model.grammarSummary = nil; model.grammarCurrentEntry = nil
        }
        model.grammarError = nil
        model.grammarShowPrompt = false
        model.grammarEngine = GrammarEngine.stored()
        let fm = LocalAI.status(config: model.config)
        model.grammarFMReason = fm.isUsable ? nil : "Apple FM can't run here: " + fm.summary
        model.grammarHistory = GrammarHistory.load()
        model.query = ""
        model.mode = .grammarFast
        model.focusTick += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
    }

    /// ⌘⏎: stays in the window, shows the engine working, then the result under the text. The clipboard is not touched
    /// (⌃C / Copy does that); every success is kept in the history rail.
    func polishGrammar() {
        let text = model.grammarText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { model.grammarError = GrammarFast.emptyMessage; return }
        guard model.grammarBusy == nil else { return }   // one polish at a time
        let engine = model.grammarEngine
        let draftToReplace = model.grammarHistory.entries.first(where: { $0.id == model.grammarCurrentEntry && $0.isDraft })?.id
        model.grammarOutput = nil; model.grammarSummary = nil; model.grammarError = nil; model.grammarCurrentEntry = nil
        model.grammarShowPrompt = false
        model.grammarBusy = engine
        let ctx = model.ctx
        Log.info("grammar", "started (\(engine.title)): \(text.count) chars")
        Task { @MainActor [weak self] in await self?.runGrammar(text, engine: engine, ctx: ctx, replaceDraftID: draftToReplace) }
    }

    private func runGrammar(_ text: String, engine: GrammarEngine, ctx: AppContext, replaceDraftID: String? = nil) async {
        grammar.start()
        syncGrammarOrb()
        let t0 = Date()
        let config = model.config
        var result = await GrammarAgent.polish(text, engine: engine, config: config)
        // the lines came back in another shape (a dropped or joined line): one retry that names the shape to keep (Claude engines)
        if engine.runsClaude || GrammarAgent.stubMode != nil, case .success(let first) = result,
           GrammarFast.shapeProblem(original: text, result: GrammarFast.stripWrapper(first.text, original: text)) != nil {
            Log.info("grammar", "line shape changed; retrying once with the shape")
            result = await GrammarAgent.polish(text, note: GrammarFast.shapeNote(text), engine: engine, config: config)
        }
        let seconds = Date().timeIntervalSince(t0)
        let secs = String(format: "%.1f", seconds)
        var verdict = GrammarFast.Verdict.refused("")
        var way = ""
        switch result {
        case .failure(.message(let why, _)):
            verdict = .refused(why)
        case .success(let reply):
            if engine.runsClaude || GrammarAgent.stubMode != nil { verdict = GrammarFast.check(original: text, result: reply.text) }
            else {   // Apple FM: its own sanity guard ran; chunks join with blank lines, so the line-shape rules don't apply
                let t = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
                verdict = t.isEmpty ? .refused("Apple FM returned nothing") : .ok(t)
            }
            way = "\(reply.way), \(reply.warm ? "warm" : "cold")"
        }
        grammar.finish(verdict)
        syncGrammarOrb()
        model.grammarBusy = nil
        switch verdict {
        case .ok(let polished):
            if let draftID = replaceDraftID { model.grammarHistory.remove(id: draftID) }
            let entry = GrammarHistory.Entry(engine: engine, original: text, polished: polished, durationSeconds: seconds)
            model.grammarHistory.add(entry)
            model.grammarHistory.save()
            model.grammarOutput = polished
            model.grammarCurrentEntry = entry.id
            model.grammarSummary = GrammarFast.summary(seconds: seconds, engine: engine, changes: GrammarFast.changeCount(original: text, polished: polished))
            grammarUndo = nil
            Log.info("grammar", "polished in \(secs) s (\(way)): \(text.count) → \(polished.count) chars (\(engine.title), clipboard untouched)")
            if !panel.isVisible {   // the window was closed meanwhile: the result waits in the history
                changeToast.show(title: "Grammar fast: polished", subtitle: "\(secs) s · open Grammar fast… (⌘H) to copy it", changes: [], anchorPill: button.currentFrame,
                                 windowFrame: ctx.windowFrame, targetPID: ctx.pid, canUndo: false)
            }
        case .refused(let why):
            model.grammarError = "Not polished: \(why)"
            Log.error("grammar", "refused after \(secs) s (\(engine.title)): \(why)")
            if !panel.isVisible {
                changeToast.show(title: "Grammar fast: not polished", subtitle: why, changes: [], anchorPill: button.currentFrame,
                                 windowFrame: ctx.windowFrame, targetPID: ctx.pid, canUndo: false)
            }
        }
    }

    /// The orb (and the pip, from the job) show working / green ✓ / red ✕ until you next use Lens, or 2 minutes.
    private func syncGrammarOrb() {
        grammarTimer?.invalidate()
        grammar.expire()
        button.grammarOrb = switch grammar.phase {
        case .idle: nil
        case .working: .polishing
        case .polished: .polished
        case .failed: .polishFailed
        }
        if grammar.phase != .idle, !grammar.isWorking {
            grammarTimer = Timer.scheduledTimer(withTimeInterval: GrammarFast.outcomeSeconds + 1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncGrammarOrb(); self?.grammarSeen() }
            }
        }
    }

    /// The finished Grammar fast job counts as seen (the pip stops showing it).
    private func grammarSeen() {
        for r in JobCenter.shared.store.records where r.actionID == GrammarFast.actionID && r.state.isFinished && !r.seen { JobCenter.shared.markSeen(r.id) }
    }

    // MARK: SSH & SCP (Tools row 3): one panel, three modes

    /// SCP local → remote from a row: always opens the centered SSH & SCP panel on the Upload pill (never jumps to .mark in the top-left).
    func openSCPUpload() {
        let files = model.ctx.bundleID == "com.apple.finder" ? model.ctx.selectedFiles : []
        model.uploadFiles = files
        model.uploadSubfolder = nil
        openSCPLine(.upload, send: files, sendLabel: files.isEmpty ? "" : Self.sendLabel(files, set: nil))
    }

    /// SCP remote → local from a row: in an ssh pane that server, Remote path starting at the folder of its prompt.
    func openSCPDownload(server: String = "", replacing: Bool = false) {
        if server.isEmpty, model.ctx.inRemoteShell, let host = model.ctx.terminalSSHHost {
            let dir = model.ctx.terminalRecent.flatMap(TerminalText.lastPromptFolder).map(TransferPaths.cleanRemote)
            return openSCPLine(.download, server: host, path: dir.map { $0 == "/" ? "/" : $0 + "/" } ?? "", replacing: replacing)
        }
        openSCPLine(.download, server: server.isEmpty ? nil : server, replacing: replacing)
    }

    /// The row "SSH & SCP": opens the mode the typed filter asks for (`SSHPanelMode.initial`), a server named in it filled in.
    func openSSHScp(query: String) {
        let ctx = model.ctx
        let hosts = model.sshHostKeywords
        let hasLocal = ctx.bundleID == "com.apple.finder" ? !ctx.selectedFiles.isEmpty : ctx.capabilities.contains(AppContext.localScreenFilesCapability)
        let mode = SSHPanelMode.initial(query: query, sshHosts: hosts, inRemoteShell: ctx.inRemoteShell, hasLocalFiles: hasLocal)
        let host = SSHPanelMode.matchingHost(query: query, sshHosts: hosts) ?? ""
        Log.info("ssh", "SSH & SCP: \(mode.rawValue) (typed \"\(query)\"\(host.isEmpty ? "" : ", server \(host)"))")
        openSSHScp(mode: mode, host: host)
    }

    /// The row's three modes opened directly (⌘K on the row, or the mode the typed filter named).
    func openSSHScp(mode: SSHPanelMode, host: String = "") {
        let ctx = model.ctx
        switch mode {
        case .ssh: openSSHForm(host: host)
        case .download: openSCPDownload(server: host)
        case .upload:
            // Always open the same centered SSH & SCP panel on the Upload pill (never jump to .mark in the top-left).
            let files = ctx.bundleID == "com.apple.finder" ? ctx.selectedFiles : []
            openSCPLine(.upload, server: host.isEmpty ? nil : host,
                        send: files, sendLabel: files.isEmpty ? "" : Self.sendLabel(files, set: nil))
        }
    }

    /// ⌘1 / ⌘2 / ⌘3, ⌃Tab or a chip: the panel's other mode in place (no step added to Esc's way back). The Server carries over;
    /// SCP ↓ ↔ ↑ keeps the line (as ⌃R does), SCP ↑ fills Send from Finder's selection or the files already chosen.
    func switchSSHPanel(to target: SSHPanelMode) {
        guard let current = model.sshPanelMode, target != current else { return }
        Log.info("ssh", "SSH & SCP: \(current.rawValue) → \(target.rawValue)")
        if current == .ssh {
            let server = model.sshTarget
            switch target {
            case .ssh: break
            case .download: openSCPDownload(server: server, replacing: true)
            case .upload: openSCPLine(.upload, server: server, send: uploadSendFiles(), sendLabel: uploadSendLabel(), replacing: true)
            }
        } else if target == .ssh {
            openSSHForm(host: model.scp.server.trimmingCharacters(in: .whitespaces), replacing: true)
        } else {
            if target == .upload, model.scp.send.isEmpty {
                model.scp.send = uploadSendFiles()
                model.scp.sendLabel = uploadSendLabel()
            }
            swapSCPDirection()   // keeps server and path
            if target == .upload, model.scp.send.isEmpty { model.scp.part = .send }
        }
        model.focusTick += 1
        model.onLayout?()
    }

    private func uploadSendFiles() -> [String] {
        model.ctx.bundleID == "com.apple.finder" && !model.ctx.selectedFiles.isEmpty ? model.ctx.selectedFiles : model.uploadFiles
    }
    private func uploadSendLabel() -> String {
        let files = uploadSendFiles()
        return files.isEmpty ? "" : Self.sendLabel(files, set: nil)
    }

    // MARK: SCP remote → local / SCP local → remote

    /// Opens the SCP line (approved design A): `[Server] : [Remote path] → [Save to]` or `[Send] → [Server] : [Remote
    /// path]`. `send`: the files local → remote copies (marks, a set, Finder's selection); the cursor starts in `part`.
    func openSCPLine(_ direction: SCPDirection, server: String? = nil, path: String = "", part: SCPPart? = nil,
                             send: [String] = [], sendLabel: String = "", replacing: Bool = false) {
        if !replacing { navStack.append((model.mode, model.query)) }   // replacing: the panel's other mode takes this step's place
        markingForSCPLine = false
        let rules = SSHSpaces.rules
        var l = PaletteModel.SCPLineState()
        l.direction = direction
        l.rules = rules
        l.serverChoices = History.shared.scpServers(preferred: model.ctx.terminalSSHHost, isPAM: { rules.isPAM($0) })
        l.server = server ?? ""
        l.remotePath = path
        l.send = send
        l.sendLabel = sendLabel
        l.part = part ?? (direction == .upload && send.isEmpty ? .send : (server ?? "").isEmpty ? .server : .remotePath)
        model.scp = l
        model.scpRefreshChoices()
        model.query = ""
        model.mode = .scpLine
        model.focusTick += 1
        Log.info("scp", "\(direction.title): \(l.serverChoices.count) servers\(server.map { ", server \($0)" } ?? "")\(path.isEmpty ? "" : ", path \(path)")\(send.isEmpty ? "" : ", \(send.count) to send")")
    }

    /// What Send says: "a.png", "3 marked files", "set proj · 4 files" (`from` names where they came from).
    static func sendLabel(_ paths: [String], set: String?) -> String {
        if let set { return "set \(set) · \(PaletteModel.count(paths.count, "file"))" }
        if paths.count == 1 { return (paths[0] as NSString).lastPathComponent }
        return "\(paths.count) files · " + paths.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ") + (paths.count > 3 ? ", …" : "")
    }

    /// ⌃Y completes (ghost, else the list; again = next row), Tab / ⇧Tab next / previous part, ↑↓ step the list,
    /// → at the end takes the ghost, ⏎ copies (in Server: on to Remote path), ⌃R swaps, ⌫ on a highlighted history
    /// row forgets it, Esc closes the list, then the one Esc rule. ⌘V / ⌘A come from the Edit menu.
    private func handleSCPLine(_ k: KeyStroke) -> Bool {
        let part = model.scp.part
        if let cur = model.sshPanelMode, let mode = SSHPanelMode.mode(for: k, current: cur) { switchSSHPanel(to: mode); return true }
        if k.ctrlOnly && NavigationKey.key(k, "y", 16, control: "\u{19}") {   // ⌃Y: complete
            if part == .send { return markFilesToSend() }
            let text = model.scpText(part)
            if let fill = model.scp.completion.controlY(text: text, choices: model.scpChoices) { scpFill(fill) }
            Log.info("scp", "⌃Y in \(part.rawValue): \(model.scp.completion.listOpen ? "list, row \(model.scp.completion.highlighted.map(String.init) ?? "-") of \(model.scpShown.count)" : "ghost taken → \(model.scpText(part))")")
            model.onLayout?()
            return true
        }
        if k.ctrlOnly && NavigationKey.key(k, "o", 31, control: "\u{0F}"), model.scp.direction == .upload {   // ⌃O: pick the files to send
            pickUploadFiles()
            return true
        }
        if k.ctrlOnly && NavigationKey.key(k, "r", 15, control: "\u{12}") {   // ⌃R: swap direction, keep server and path
            swapSCPDirection()
            return true
        }
        if k.keyCode == NavigationKey.Code.delete, k.noModifiers, let row = model.scp.completion.forgetHighlighted(model.scpChoices) {
            let host = model.scp.server.trimmingCharacters(in: .whitespaces)
            if part == .remotePath, !host.isEmpty {
                History.shared.forgetTransfer(host: host, path: row.value)
                Log.info("scp", "forgot \(host):\(row.value)")
                model.scpReloadPaths()
            }
            if let fill = model.scp.completion.afterForget(model.scpChoices) { scpFill(fill) }
            model.onLayout?()
            return true
        }
        let ghost = model.scpGhost
        let intent = NavigationKey.classify(k, allowTabCycle: true, isQueryEmpty: false, allowHorizontal: ghost != nil)
        switch intent {
        case .openRow:   // → with a ghost: take it when the caret is at the end, else move the caret
            guard caretAtEnd(), let full = SCPMatch.ghostValue(model.scpChoices, typed: model.scpText(part)) else { return false }
            _ = model.scp.completion.controlY(text: model.scpText(part), choices: model.scpChoices)
            scpFill(full)
            return true
        case .closeRow:
            return false
        case .wrapDown, .wrapUp:   // Tab / ⇧Tab: the highlighted row stays in the part; Tab never completes
            model.scp.completion.leave()
            let next = intent == .wrapDown ? model.scp.direction.part(after: part) : model.scp.direction.part(before: part)
            if let next { model.scp.part = next }
            model.scpRefreshChoices()
            if part == .server { suggestSetSubfolder() }
            model.focusTick += 1
            model.onLayout?()
            return true
        case .moveDown, .moveUp:
            guard part.isText else { return true }
            if let fill = model.scp.completion.step(intent == .moveDown ? 1 : -1, text: model.scpText(part), choices: model.scpChoices) { scpFill(fill) }
            model.onLayout?()
            return true
        case .pageDown, .pageUp, .jumpFirst, .jumpLast:
            return true
        case .accept:
            if part == .server {   // takes the ghost / row, then Remote path
                if model.scp.completion.highlighted == nil, let full = SCPMatch.ghostValue(model.scpChoices, typed: model.scp.server) {
                    model.scp.server = full
                }
                model.scp.completion.leave()
                model.scp.part = .remotePath
                model.scpRefreshChoices()
                suggestSetSubfolder()
                model.focusTick += 1
                model.onLayout?()
                return true
            }
            model.scp.completion.leave()
            runSCPLine()
            return true
        case .escape:
            if model.scp.completion.listOpen {
                if let back = model.scp.completion.close() { scpFill(back) }
                model.onLayout?()
            } else {
                escapeBack()
            }
            return true
        case let i?:
            return handleCommon(i)
        case nil:
            return false   // typing goes into the part
        }
    }

    /// Writes a row / the ghost into the active part and puts the caret at its end.
    private func scpFill(_ text: String) {
        model.scpSetText(model.scp.part, text)
        DispatchQueue.main.async { [weak self] in
            (self?.panel.firstResponder as? NSTextView)?.moveToEndOfDocument(nil)
        }
    }

    /// The caret is at the end of the active part's text (→ takes the ghost only there).
    private func caretAtEnd() -> Bool {
        guard let tv = panel.firstResponder as? NSTextView else { return true }
        let r = tv.selectedRange()
        return r.length == 0 && r.location >= (tv.string as NSString).length
    }

    /// ⌃R: the other direction, same server and Remote path; local → remote with nothing to send asks for files at Send.
    func swapSCPDirection() {
        let from = model.scp.part
        model.scp.completion.leave()
        model.scp.direction = model.scp.direction.swapped
        model.scp.part = model.scp.direction.landing(from: from)
        model.scp.note = nil   // an empty Send says so itself ("⌃Y marks files")
        Log.info("scp", "⌃R: \(model.scp.direction.title)")
        model.scpRefreshChoices()
        model.focusTick += 1
        model.onLayout?()
    }

    /// ⌃O / the `Pick files…` chip in Send: a file dialog (files and folders, several), the choice added to Send; an
    /// empty Send moves on to Server (or Remote path when a server is already there).
    func pickUploadFiles() {
        guard case .scpLine = model.mode, model.scp.direction == .upload else { return }
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = true
        open.allowsMultipleSelection = true
        open.prompt = "Send"
        open.message = "Choose the files and folders to send"
        open.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)   // above the panels
        var response = NSApplication.ModalResponse.cancel
        whilePresenting {
            NSApp.activate(ignoringOtherApps: true)
            response = open.runModal()
        }
        refocusSurfacesAfterModal()
        guard response == .OK, case .scpLine = model.mode else { return }
        let wasEmpty = model.scp.send.isEmpty
        let paths = UploadBasket.merged(model.scp.send, with: open.urls.map(\.path))
        guard !paths.isEmpty else { return }
        model.uploadFiles = paths
        model.uploadSubfolder = nil
        model.scp.send = paths
        model.scp.sendLabel = Self.sendLabel(paths, set: nil)
        model.scp.note = nil
        if wasEmpty { model.scp.part = model.scp.server.isEmpty ? .server : .remotePath }   // Send is filled: on to where
        model.scp.completion.leave()
        model.scpRefreshChoices()
        Log.info("scp", "Pick files…: \(open.urls.count) chosen, \(paths.count) to send")
        model.focusTick += 1
        model.onLayout?()
    }

    /// ⌃Y in Send: back to marking (terminals: Mark files on screen in upload mode; ⏎ there comes back here).
    private func markFilesToSend() -> Bool {
        guard DefaultActions.terminalIDs.contains(model.ctx.bundleID), model.ctx.capabilities.contains(AppContext.localScreenFilesCapability) else {
            model.scp.note = model.ctx.bundleID == "com.apple.finder" ? "Select the files in Finder, then open SCP local → remote again"
                : "Lens marks files in a terminal, or sends a file set (File Sets ▸ a set ▸ SCP Local → Remote…)"
            return true
        }
        markingForSCPLine = true
        openMarking(upload: true)
        return true
    }

    /// Marking opened from the line's Send (⌃Y): ⏎ there puts the marks back into the line instead of a new one.
    private var markingForSCPLine = false
    /// A copy waiting for its `[pam]` server's password.
    private var pendingSCPCopy: SCPLineCheck?

    /// ⏎: checks the line, then the copy (a `[pam]` server without an open connection asks its password first).
    private func runSCPLine() {
        let l = model.scp
        let check = SCPLineCheck.check(direction: l.direction, server: l.server, remotePath: l.remotePath, saveTo: l.saveTo,
                                       send: l.send, home: NSHomeDirectory())
        if case .fix(let part, let why) = check {
            model.scp.note = why
            model.scp.part = part
            model.focusTick += 1
            model.onLayout?()
            return
        }
        let host: String
        switch check {
        case .download(let h, _, _), .upload(let h, _, _): host = h
        case .fix: return
        }
        model.scp.server = host
        guard l.rules.isPAM(host) else { return startSCPCopy(check) }
        let env = model.config.environment
        runTask?.cancel()
        runID &+= 1
        let myRunID = runID
        navStack.append((model.mode, ""))
        model.mode = .running("Checking the connection to \(host)…")
        runTask = Task {
            let open = await Executor.connectionOpen(host: host, env: env)
            guard self.runID == myRunID else { return }
            if open { Log.info("scp", "\(host): connection open, no password asked"); return self.startSCPCopy(check) }
            self.pendingSCPCopy = check
            Log.info("scp", "\(host): a [pam] server, asking its password for the copy")
            var f = PaletteModel.SSHForm()
            f.host = host
            f.transfer = true
            f.field = .password
            f.rules = SSHSpaces.rules
            self.model.ssh = f
            self.model.mode = .sshForm
            self.model.focusTick += 1
        }
    }

    /// Starts the copy as a background job (shared connection, Activity, no overwrite) and closes the palette (F11);
    /// already running → a step that stays.
    private func startSCPCopy(_ check: SCPLineCheck) {
        let ctx = model.ctx, config = model.config
        switch check {
        case .download(let host, let remote, let saveTo):
            Log.info("scp", "copy \(host):\(remote) → \(saveTo)")
            Executor.download(host: host, paths: [remote], to: saveTo, config: config, ctx: ctx)
            Log.info("run", "SCP remote → local: sent to the background, palette closed")
            hide()
        case .upload(let host, let sources, let remote):
            // one whole set into a folder named after it: made on the server first (mkdir -p)
            let mkdir = model.uploadSubfolder.map { TransferPaths.cleanRemote(remote).hasSuffix("/" + $0) } ?? false
            Log.info("scp", "copy \(sources.count) file(s) → \(host):\(remote)\(mkdir ? " (mkdir -p first)" : "")")
            model.keptMarks.clear(folder: model.markLevels.first?.key ?? model.markKey)   // the task is done: nothing kept
            Task {
                let out = await Executor.upload(host: host, sources: sources, dest: remote, mkdir: mkdir, config: config, ctx: ctx)
                if case .done(let msg?, _) = out, !msg.isEmpty { return self.flash(msg) }   // already running: a step that stays
                Log.info("run", "SCP local → remote: sent to the background, palette closed")
                self.hide()
            }
        case .fix:
            break
        }
    }

    // MARK: SSH to server…

    /// ⏎ in a transfer's Password box: the shared connection opens with it (handoff, one fetch), then the folder step.
    private func connectTransfer() {
        guard pendingTransfer != nil || pendingSCPCopy != nil else { return escapeBack() }
        let host = model.ssh.host
        guard !model.ssh.password.isEmpty else { model.ssh.note = "Type the password for \(host) (⌘V pastes)"; return }
        var secret = Array(model.ssh.password.utf8)
        model.ssh.password = ""
        let handoff: String
        do { handoff = try SSHSpaces.appHandoff().store.issue(secret, uses: 1) }
        catch { HandoffStore.zero(&secret); model.mode = .message("Password handoff failed: \(error)", error: true); return }
        HandoffStore.zero(&secret)
        Log.info("scp", "\(host): connecting for the transfer, password: (given)")
        let env = model.config.environment
        runTask?.cancel()
        runID &+= 1
        let myRunID = runID
        model.mode = .running("Connecting to \(host)…")
        runTask = Task {
            let err = await Executor.openPAMConnection(host: host, handoff: handoff, env: env)
            guard self.runID == myRunID else { return }
            let pending = self.pendingTransfer, copy = self.pendingSCPCopy
            self.pendingTransfer = nil
            self.pendingSCPCopy = nil
            if let err { self.model.mode = .message(err, error: true); return }
            if let copy { return self.startSCPCopy(copy) }   // the SCP line's copy
            if let pending { self.continueAfterServer(pending.item, p1: pending.server, p2: nil, push: false) }
        }
    }

    /// SSH to server…: the boxes, Server first (the query typed on the list fills it when a server starts with it).
    func openSSHForm(host: String = "", replacing: Bool = false) {
        let typed = host.isEmpty ? model.query.trimmingCharacters(in: .whitespaces) : host
        if !replacing { navStack.append((model.mode, model.query)) }
        var f = PaletteModel.SSHForm()
        f.choices = History.shared.sshTargets()
        f.rules = SSHSpaces.rules
        f.runMemory = History.shared.freshSSHRunMemory()
        if !host.isEmpty { f.host = host }
        else if !typed.isEmpty, f.choices.contains(where: { $0.lowercased().hasPrefix(typed.lowercased()) }) { f.host = typed }
        model.ssh = f
        model.query = ""
        model.mode = .sshForm
        model.ssh.highlighted = nil
        model.ssh.showSuggestions = false
        model.sshRefreshRun()   // Then run: the last value typed for that server, else its [run] line
        model.focusTick += 1
        refreshSSHSessions()
        // the view's own onChange(host) clears the highlight when the form replaces an earlier one (host "selftest" → ""): put it back
        let opened = model.ssh.host
        DispatchQueue.main.async { [weak self] in
            guard let self, case .sshForm = self.model.mode, self.model.ssh.host == opened, self.model.ssh.highlighted == nil,
                  !self.model.ssh.transfer, !self.model.sshSuggestions.isEmpty, !self.model.ssh.runEdited else { return }
            self.model.ssh.highlighted = 0
            self.model.sshRefreshRun()
        }
        Log.info("ssh", "SSH to server…: \(f.choices.count) servers known\(f.host.isEmpty ? "" : ", typed \(f.host)")")
    }

    /// Tab / ⇧Tab move between the boxes (a highlighted completion fills Server first), ↑↓ pick a completion, ⏎
    /// connects, ⌘V pastes into the box (the password too: the Edit menu), Esc clears Server, then goes back.
    private func handleSSHForm(_ k: KeyStroke) -> Bool {
        if let cur = model.sshPanelMode, let mode = SSHPanelMode.mode(for: k, current: cur) { switchSSHPanel(to: mode); return true }
        let boxes: [PaletteModel.SSHField] = model.ssh.transfer ? [.password]
            : [.host, .panes, .run] + (model.sshToggleShown ? [.usePassword] : []) + (model.sshNeedsPassword ? [.password] : [])
        // Space on the checkbox toggles it (it has no text field to take the key)
        if model.ssh.field == .usePassword, model.sshToggleShown, k.keyCode == 49, !k.cmd, !k.ctrl, !k.opt, !k.shift {
            model.sshSetUsePassword(!model.ssh.usePassword); return true
        }
        if k.cmdOnly, k.keyCode == 36 || k.keyCode == 76 { connectSSH(replace: true); return true }   // ⌘⏎: replace the open session
        let intent = NavigationKey.classify(k, allowTabCycle: true, isQueryEmpty: false)
        switch intent {
        case .wrapDown, .wrapUp:
            if model.ssh.field == .host, model.ssh.highlighted != nil { model.ssh.host = model.sshTarget; model.ssh.highlighted = nil }
            model.sshRefreshRun()
            let i = boxes.firstIndex(of: model.ssh.field) ?? 0
            model.ssh.field = boxes[(i + (intent == .wrapDown ? 1 : boxes.count - 1)) % boxes.count]
            model.focusTick += 1
            return true
        case .moveDown, .moveUp, .pageDown, .pageUp, .jumpFirst, .jumpLast:
            guard model.ssh.field == .host else { return true }
            let n = model.sshSuggestions.count
            guard n > 0 else { return true }
            model.ssh.showSuggestions = true
            if let cur = model.ssh.highlighted { model.ssh.highlighted = ListCursor.index(for: intent!, from: cur, count: n) }
            else { model.ssh.highlighted = (intent == .moveUp || intent == .jumpLast || intent == .pageUp) ? n - 1 : 0 }
            model.sshRefreshRun()   // Then run follows the highlighted server until edited
            model.onLayout?()
            return true
        case .accept:
            connectSSH()
            return true
        case .escape:
            if model.ssh.highlighted != nil || model.ssh.showSuggestions { model.ssh.highlighted = nil; model.ssh.showSuggestions = false; model.onLayout?() }
            else if model.ssh.field == .host, !model.ssh.host.isEmpty { model.ssh.host = "" }
            else { escapeBack() }
            return true
        case let i?:
            return handleCommon(i)
        case nil:
            return false   // typing goes into the box
        }
    }

    /// ⏎ in SSH to server…: checks the boxes, then a fresh Rex session of stacked ssh blocks; a `[pam]` server's
    /// password goes to the handoff (memory, 60 s, one fetch per pane) and leaves the box at once.
    private func connectSSH(replace: Bool = false) {
        if model.ssh.transfer { return connectTransfer() }
        let host = model.sshTarget
        model.ssh.host = host
        model.ssh.highlighted = nil
        guard !host.isEmpty else { model.ssh.note = "Type a server name"; model.ssh.field = .host; model.focusTick += 1; return }
        guard SSHSpace.isValidHost(host) else { model.ssh.note = "“\(host)” is not an ssh name (no spaces, quotes or leading -)"; model.ssh.field = .host; model.focusTick += 1; return }
        // a session of that name is open: ⏎ only shows it (nothing is closed); ⌘⏎ replaces it, as the CLI always does
        if !replace, let open = model.ssh.openSessions[host] { return switchToOpenSession(host: host, session: open) }
        guard let panes = SSHSpace.panes(model.ssh.panes) else {
            model.ssh.note = "Panes: 1–\(SSHSpace.maxPanes) (empty = \(SSHSpace.defaultPanes))"; model.ssh.field = .panes; model.focusTick += 1; return
        }
        let pam = model.ssh.rules.isPAM(host) || model.sshUsePassword
        if pam { model.ssh.password = PasswordPaste.clean(model.ssh.password) }
        if pam && model.ssh.password.isEmpty {
            model.ssh.note = "\(host): type the password (⌘V pastes)"; model.ssh.field = .password; model.focusTick += 1; return
        }
        var handoff: String?
        if pam {
            var secret = Array(model.ssh.password.utf8)
            model.ssh.password = ""
            defer { HandoffStore.zero(&secret) }
            do { handoff = try SSHSpaces.appHandoff().store.issue(secret, uses: panes) }
            catch { model.mode = .message("Password handoff failed: \(error)", error: true); return }
        }
        // Then run: this connection only; an empty box types nothing, even when [run] matches
        let runLine = model.ssh.run.trimmingCharacters(in: .whitespacesAndNewlines)
        let commands = SSHRun.commands(runLine, panes: panes)
        let prompt = model.ssh.rules.promptRegex
        Log.info("ssh", "SSH to server: \(host), \(panes) pane\(panes == 1 ? "" : "s")\(pam ? ", password: (given)" : "")\(runLine.isEmpty ? "" : ", then run: \(runLine)")")
        History.shared.recordSSH(host: host)
        History.shared.recordSSHRun(host: host, typed: runLine, configured: model.ssh.rules.runLine(for: host))
        let ctx = model.ctx
        let env = model.config.environment
        navStack.append((model.mode, ""))
        runTask?.cancel()
        runID &+= 1
        let myRunID = runID
        model.mode = .running("Opening \(host) · \(panes) pane\(panes == 1 ? "" : "s") in Rex…")
        runTask = Task {
            let result = await SSHSpaces.open(host: host, panes: panes, handoff: handoff, env: env)
            guard self.runID == myRunID else { return }
            switch result {
            case .success(let opened):
                self.hide()
                // the session lives in Rex.app: bring that window to the front (a Rex app that is not running: the terminal you were in)
                let rexApp = NSRunningApplication.runningApplications(withBundleIdentifier: Rex.bundleID).first
                await SSHSpaces.bringToFront(pid: rexApp?.processIdentifier ?? ctx.pid, windowTitle: rexApp == nil || rexApp?.processIdentifier == ctx.pid ? ctx.windowTitle : host, env: env)
                self.typeAfterLogin(host: host, session: opened.session, panes: opened.blocks, commands: commands, prompt: prompt, ctx: ctx, env: env)
            case .failure(.message(let m)):
                self.model.mode = .message(m, error: true)
            }
        }
    }

    /// ⏎ with the session open: shows it in Rex.app. The session list is read again first: one closed since the form
    /// opened is made fresh instead (the same as ⌘⏎).
    private func switchToOpenSession(host: String, session: String) {
        let ctx = model.ctx
        let env = model.config.environment
        Task {
            let now = await SSHSpaces.openSessions(env: env)
            guard let id = now[host] else {
                self.model.ssh.openSessions = now
                Log.info("ssh", "session “\(host)” was closed meanwhile: opening it fresh")
                if case .sshForm = self.model.mode { self.connectSSH(replace: true) }
                return
            }
            self.hide()
            await SSHSpaces.switchTo(session: id, host: host, pid: ctx.pid, windowTitle: ctx.windowTitle, env: env)
        }
    }

    /// Asks Rex which sessions are open (form opens, target changes): the banner and ⏎ Switch / ⌘⏎ Replace follow it.
    private func refreshSSHSessions() {
        guard case .sshForm = model.mode, !model.ssh.transfer else { return }
        let env = model.config.environment
        sessionPollID &+= 1
        let mine = sessionPollID
        Task {
            let found = await SSHSpaces.openSessions(env: env)
            guard mine == self.sessionPollID, case .sshForm = self.model.mode else { return }
            if found != self.model.ssh.openSessions { self.model.ssh.openSessions = found }
        }
    }
    private var sessionPollID = 0

    /// The `×` on the `remembered` chip: forgets the carried-over Then run, shows the server's `[run]` line (or nothing).
    private func clearRememberedSSHRun() {
        let host = model.sshTarget
        History.shared.forgetSSHRun(host: host)
        model.ssh.runMemory[SSHRun.key(host)] = nil
        model.ssh.runEdited = false
        model.ssh.run = model.sshRunPrefill(host)
        Log.info("ssh", "forgot the remembered Then run for \(host)")
    }

    /// Then run / `[run]`: each pane's command typed once its prompt shows (off the main thread, panes in parallel,
    /// up to 60 s); a pane that never showed one gets nothing and a toast says so over the terminal.
    private func typeAfterLogin(host: String, session: String, panes: [String], commands: [String?], prompt: String, ctx: AppContext, env: [String: String]) {
        guard commands.contains(where: { $0 != nil }), let rex = Executor.findRex() else { return }
        Task.detached {
            let outcomes = await SSHSpaces.typeRun(host: host, session: session, panes: panes, commands: commands, prompt: prompt, rex: rex, env: env)
            guard let f = SSHSpaces.runFailure(host: host, outcomes, panes: outcomes.count) else { return }
            await MainActor.run {
                Log.error("ssh", "\(f.title) (\(f.detail))")
                self.changeToast.show(title: f.title, subtitle: f.detail, changes: [], anchorPill: nil,
                                      windowFrame: ctx.windowFrame, targetPID: ctx.pid, canUndo: false, warning: true)
            }
        }
    }

    /// Drag-out steps (`.fileSet`, `.mark`) sit beside what you drop into, never over it (UI audit F1,
    /// `WindowFrameMath.dragOutFrame`); every other step goes back to the orb anchor.
    private func updateDragOutPlacement() {
        guard model.isDragOutStep else { panel.dragOutContent = nil; panel.dragOutCaretX = nil; return }
        if dropTarget?.pid != model.ctx.pid { dropTarget = Self.dropTarget(for: model.ctx) }
        panel.dragOutContent = dropTarget?.content
        panel.dragOutCaretX = dropTarget?.caretX
    }

    /// The content of the app in front you drop into (Cocoa coordinates): the focused compose field in email / Webex
    /// (the target app keeps its AX focus while Lens is key), else its window; and the caret's x when the app tells it.
    private static func dropTarget(for ctx: AppContext) -> (pid: pid_t, content: NSRect, caretX: CGFloat?)? {
        guard let win = ctx.windowFrame, ctx.pid > 0 else { return nil }
        let app = AXUIElementCreateApplication(ctx.pid)
        var content = GrammarBadge.cocoa(win)
        var caretX: CGFloat?
        if let field = AX.element(app, kAXFocusedUIElementAttribute as String) {
            if !DefaultActions.terminalIDs.contains(ctx.bundleID), let r = GrammarBadge.visibleFrame(of: field, window: win),
               r.width > 160, r.height > 60, win.contains(CGPoint(x: r.midX, y: r.midY)) {
                content = GrammarBadge.cocoa(r)
            }
            var range: CFTypeRef?
            if AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &range) == .success, let v = range,
               CFGetTypeID(v) == AXValueGetTypeID() {
                var cf = CFRange()
                if AXValueGetValue(v as! AXValue, .cfRange, &cf),
                   let b = GrammarBadge.bounds(of: NSRange(location: cf.location, length: max(cf.length, 1)), in: field) {
                    caretX = b.minX
                }
            }
        }
        Log.info("palette", "drag-out target: \(Int(content.minX)),\(Int(content.minY)) \(Int(content.width))×\(Int(content.height))\(caretX.map { ", caret x \(Int($0))" } ?? "")")
        return (ctx.pid, content, caretX)
    }

    /// A file set in the palette (Attach a file set…): the set's files over the mail, small enough to drag them into it.
    private func openFileSetInPalette(_ name: String) {
        FileSetLibrary.shared.use(name)   // sets are listed by last use
        navStack.append((model.mode, model.query))
        model.setSelection = []
        model.fileSetNote = nil
        model.mode = .fileSet(name)
        model.query = ""
        model.selected = 0
        model.focusTick += 1
        startFileSetPresenceCheck()
        let set = FileSetLibrary.shared.set(named: name)
        Log.info("sets", "palette: \(name), \(set?.items.count ?? 0) files, \(set?.items.filter { !FileSetLibrary.exists($0) }.count ?? 0) missing")
    }

    /// Redraws the file set view every 1.5 s while it is up, so a file that disappears gets its ✕ while you look.
    private func startFileSetPresenceCheck() {
        fileSetTimer?.invalidate()
        var last = model.fileSetItems.map(FileSetLibrary.exists)
        fileSetTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible, case .fileSet = self.model.mode else { self?.fileSetTimer?.invalidate(); return }
                let now = self.model.fileSetItems.map(FileSetLibrary.exists)
                if now != last { last = now; self.model.fileSetTick += 1 }
            }
        }
    }

    /// File set keys: ↑↓ / ⌃N ⌃P move, Space marks the row (and steps down), ⌃A / ⌘A mark all shown, ⏎ copies the
    /// files (⌘V where files can be pasted), ⌘C copies their paths, ⌫ (empty filter) takes the marks or the cursor row
    /// out of the set and ⌘Z puts them back, as in the File Sets window (UI audit F5). Esc clears the filter, then goes
    /// back (never clears the marks); going back is Esc only. Typing filters (words, globs, `!rejects`).
    private func handleFileSet(_ k: KeyStroke, name: String) -> Bool {
        let queryEmpty = model.query.isEmpty
        let items = model.fileSetItems
        if k.keyCode == 49 && queryEmpty && !k.cmd && !k.ctrl && !k.opt, items.indices.contains(model.selected) {
            let id = items[model.selected].id
            if model.setSelection.contains(id) { model.setSelection.remove(id) } else { model.setSelection.insert(id) }
            if model.selected < items.count - 1 { model.selected += 1 }
            model.fileSetNote = nil
            return true
        }
        // ⌫ / ⌦ (empty filter): out of the set, the files stay on disk; ⌘Z: the window's undo store (UI audit F5)
        if queryEmpty && k.noModifiers && (k.keyCode == NavigationKey.Code.delete || k.keyCode == NavigationKey.Code.forwardDelete) {
            removeFromSetInPalette(name, model.fileSetTargets)
            return true
        }
        if k.cmdOnly && NavigationKey.key(k, "z", 6) {
            if let r = FileSetLibrary.shared.undoLast() {
                if r.set != name, FileSetLibrary.shared.set(named: r.set) != nil { model.mode = .fileSet(r.set) }
                model.fileSetNote = r.line
            } else {
                model.fileSetNote = "Nothing to undo"
            }
            return true
        }
        // ⌃A: mark every row shown (again: unmark them), as in marking and the window (UI audit F5); ⌘A as AppKit expects
        if (k.ctrlOnly && NavigationKey.key(k, "a", 0, control: "\u{01}")) || (k.cmdOnly && NavigationKey.key(k, "a", 0) && queryEmpty) {
            let all = Set(items.map(\.id))
            model.setSelection = model.setSelection.isSuperset(of: all) ? model.setSelection.subtracting(all) : model.setSelection.union(all)
            return true
        }
        if k.cmdOnly && NavigationKey.key(k, "c", 8) && queryEmpty {
            let n = FileSetActions.copyPaths(model.fileSetTargets)
            if n > 0 { flash("Copied \(n) path\(n == 1 ? "" : "s")") }
            return true
        }
        switch NavigationKey.classify(k, allowTabCycle: true, isQueryEmpty: queryEmpty) {
        case .escape:
            if !queryEmpty { model.query = "" } else { escapeBack() }   // marks stay until ⌃A or a click clears them
            return true
        case .backOnEmpty:
            return true   // handled above (⌫ removes); going back is Esc only
        case .accept:
            if model.inTerminal { insertPathsAtPrompt(model.fileSetTargets); return true }   // a shell takes paths, not files
            let n = FileSetActions.copyFiles(model.fileSetTargets)
            flash(n > 0 ? "Copied \(n) file\(n == 1 ? "" : "s"): paste with ⌘V where files are accepted, or drag rows instead"
                        : "Nothing to copy: those files are missing or on a server")
            return true
        case let i?:
            if let t = ListCursor.index(for: i, from: model.selected, count: items.count) { model.selected = t; model.fileSetNote = nil; return true }
            return handleCommon(i)
        case nil:
            return false
        }
    }

    /// ⌫ in the set view, or Remove from Set: the items leave the set (never the disk); ⌘Z, here or in the File Sets
    /// window, puts them back where they were.
    private func removeFromSetInPalette(_ name: String, _ items: [FileSetItem]) {
        guard !items.isEmpty else { return }
        let at = model.selected
        let r = FileSetLibrary.shared.remove(Set(items.map(\.id)), from: name)
        guard !r.items.isEmpty else { return }
        model.setSelection.subtract(r.items.map(\.id))
        model.selected = max(0, min(at, model.fileSetItems.count - 1))
        let n = r.items.count
        model.fileSetNote = "Removed \(n) \(FileSetMenu.noun(r.items, plural: n != 1).lowercased()) · files stay on disk · ⌘Z Undo"
        Log.info("sets", "palette ⌫: removed \(n) from \(name)")
    }

    /// ⏎ in a set's view over a terminal: the palette closes and the items' paths, shell-quoted, are typed at the prompt
    /// (`host:path` for server items), with a space after, so the command line can go on. Copy stays in the menu.
    private func insertPathsAtPrompt(_ items: [FileSetItem]) {
        guard !items.isEmpty else { return }
        let line = items.map { Template.quote(($0.host.map { "\($0):" } ?? "") + $0.path) }.joined(separator: " ") + " "
        let pid = model.ctx.pid
        hide()
        Task {
            for _ in 0..<20 where NSWorkspace.shared.frontmostApplication?.processIdentifier != pid { try? await Task.sleep(for: .milliseconds(30)) }
            try? await Task.sleep(for: .milliseconds(80))
            let ok = await TextIO.type(line, expectedPID: pid)
            Log.info("sets", "inserted \(items.count) path(s) at the prompt: \(ok ? "done" : "focus moved, nothing typed")")
        }
    }

    /// Right-click menu for a set, or some of its items (palette): the one menu the File Sets window shows too
    /// (`FileSetMenu`): copy, paths, Finder, upload, zip ▸, rename, remove, trash, delete.
    private func fileSetMenu(_ name: String, _ items: [FileSetItem]) -> NSMenu {
        let all = FileSetLibrary.shared.set(named: name)?.items ?? []
        let target = FileSetMenu.isWholeSet(all: all, chosen: items) ? all : items
        return FileSetActions.menu(set: name, all: all, chosen: items) { [weak self] cmd in
            guard let self else { return }
            switch cmd {
            case .copy:
                let n = FileSetActions.copyFiles(target)
                self.flash("Copied \(n) \(FileSetMenu.noun(target, plural: n != 1).lowercased()): ⌘V where files are accepted")
            case .copyPaths:
                let n = FileSetActions.copyPaths(target); self.flash("Copied \(n) path\(n == 1 ? "" : "s")")
            case .showInFinder: FileSetActions.reveal(target)
            case .upload: self.startUpload(target, from: "items of \(name)")
            case .download: self.downloadServerItems(target)
            case .zipFlat, .zipFolders:
                FileSetActions.zip(target, set: name, layout: cmd == .zipFolders ? .folders : .flat) { line, url in
                    self.flash(line)
                    if let url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            case .rename: self.renameInPalette(name)
            case .remove: self.removeFromSetInPalette(name, target)
            case .trash:
                self.isPresentingMenu = true
                defer { self.isPresentingMenu = false }
                if FileSetActions.confirmTrash(target, from: name) > 0 { self.model.setSelection = [] }
                self.panel.makeKeyAndOrderFront(nil)
            case .deleteSet:
                self.isPresentingMenu = true
                defer { self.isPresentingMenu = false }
                if FileSetActions.confirmDelete(name) {
                    if case .fileSet = self.model.mode { self.stepBack() }
                    else if case .pick(let it, _, let first, let spec) = self.model.mode { self.loadPick(it, spec: spec, first: first) }
                }
                self.panel.makeKeyAndOrderFront(nil)
            }
        }
    }

    /// The row behind Rename… in the palette: the name field, filled with the set's name (like Save to…).
    private static let renameAction: Action = {
        var a = Action(id: "file-set-rename", title: "Rename set", run: "lens:file-set-rename")
        a.ask = "New name"
        a.askPlaceholder = "Name for the set"
        return a
    }()

    /// Rename… on a set row (Attach a file set…) or in the set view: an inline name step; ⏎ renames, Esc keeps it.
    private func renameInPalette(_ name: String) {
        navStack.append((model.mode, model.query))
        var a = Self.renameAction
        a.title = "Rename “\(name)”"
        model.mode = .ask(PaletteItem(action: a, entity: nil, score: 0), PickOption(title: name, value: name), nil,
                          "Type the new name for “\(name)”", suggestions: [])
        model.query = name
        model.focusTick += 1
        selectAllInField()   // typing replaces the old name
    }

    /// Selects everything in the palette's text field (next turn, once focus landed): the Edit menu's Select All
    /// does it for a key press; this is for "select it now".
    func selectAllInField() {
        DispatchQueue.main.async { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
    }

    /// ⏎ on the rename step: rename, then back to where Rename… was chosen (the set list reloads; the set view follows).
    private func commitRename(from old: String, to typed: String) {
        let new = FileSetStore.clean(typed)
        guard new == old || FileSetLibrary.shared.rename(old, to: new) else {
            _ = navStack.popLast()   // stay on the name step, say why
            if case .ask(let item, let p1, let p2, _, _) = model.mode {
                model.mode = .ask(item, p1, p2, "A set named “\(new)” already exists: type another name", suggestions: [])
            }
            return
        }
        Log.info("sets", "renamed \(old) → \(new) (palette)")
        _ = navStack.popLast()   // the name step
        guard let back = navStack.popLast() else { return hide() }
        model.query = ""
        switch back.mode {
        case .pick(let item, _, let first, let spec): loadPick(item, spec: spec, first: first)
        case .fileSet: model.mode = .fileSet(new); model.focusTick += 1
        default: model.mode = back.mode; model.focusTick += 1
        }
    }

    /// Mark files on screen. Marking (the default): Space / Tab mark and step down (⇧ steps up), ⌃A marks every row
    /// shown (again: unmarks them), ⏎ adds the marks to the current set, ⌃G picks the set, ⌃O opens the File Sets
    /// window, ⌘L or typing filters. Typing: Space is a space; ⏎, Esc, Tab or any move go back to marking.
    private func handleMark(_ k: KeyStroke) -> Bool {
        let chars = k.characters.lowercased()
        let queryEmpty = model.query.isEmpty
        if k.keyCode == NavigationKey.Code.tab && !k.cmd && !k.ctrl && !k.opt {
            model.toggleCurrentMark(advance: k.shift ? -1 : 1)
            model.markTyping = false
            return true
        }
        if k.keyCode == 49 && !model.markTyping && !k.cmd && !k.ctrl && !k.opt {   // Space marks unless you are typing
            model.toggleCurrentMark(advance: k.shift ? -1 : 1)
            return true
        }
        if k.ctrlOnly && NavigationKey.key(k, "a", 0, control: "\u{01}") {   // ⌃A: all rows shown (the filter's), never hidden ones
            if model.marksRestored != nil { model.marks.clearMarks(); if model.markUpload { model.basket = UploadBasket() } }   // marks kept from before: ⌃A clears them (F2)
            else { model.toggleAllShownMarks() }
            model.markTyping = false
            Log.info("mark", "⌃A: \(model.marks.marked.count) marked, \(model.marks.shown.count) shown, \(model.marks.hiddenMarkedCount) hidden")
            return true
        }
        if k.ctrlOnly && NavigationKey.key(k, "u", 32, control: "\u{15}") {   // ⌃U: upload the marks (local files only)
            uploadMarks()
            return true
        }   // ⌃U: upload the marks
        let intent = NavigationKey.classify(k, isQueryEmpty: queryEmpty, allowHorizontal: model.markUpload && !model.markTyping)
        switch intent {
        case .openRow:
            openMarkRow()
            return true
        case .closeRow:
            _ = closeMarkLevel()
            return true
        case .escape:
            if model.markTyping { model.markTyping = false; if !queryEmpty { model.query = "" } }
            else if !queryEmpty { model.query = "" }
            else if !closeMarkLevel() { escapeBack() }   // inside a set / folder: back a level first
            return true
        case .accept:
            if model.markTyping { model.markTyping = false }
            else if model.markUpload { uploadMarks() }
            else { openSaveTo() }
            return true
        case .backOnEmpty:
            guard !navStack.isEmpty else { return false }
            stepBack()
            return true
        case .focusSearch:
            model.markTyping = true
            model.focusTick += 1
            return true
        case let i? where model.marks.move(i):
            model.markTyping = false
            return true
        case let i?:
            return handleCommon(i)
        case nil:
            // a printable key goes into the filter (the field has the keyboard): typing mode until a move / ⏎ / Esc
            if !k.cmd && !k.ctrl, let c = chars.unicodeScalars.first, !CharacterSet.controlCharacters.contains(c), k.keyCode != 49 {
                model.markTyping = true
            }
            if k.keyCode == NavigationKey.Code.delete && !queryEmpty { model.markTyping = true }
            return false
        }
    }

    /// The marks (or the row under the cursor) → server pick → folder → one scp.
    private func uploadMarks() {
        var files = model.markUpload ? model.basket.files : model.marks.markedFiles
        if files.isEmpty, let cur = model.marks.current {
            files = cur.fileSet.map { UploadBasket.present(model.setFiles($0)) } ?? (cur.missing ? [] : [cur])
        }
        guard !files.isEmpty else { return }
        model.markTyping = false
        model.keptMarks.clear(folder: model.markLevels.first?.key ?? model.markKey)   // the task is done (like Save, Download): nothing kept for next time
        startUpload(files.map { FileSetItem($0) }, from: "marked files")
    }

    /// Download Server Files… on a set (palette or window): its host:path items to ~/Downloads, one background job each.
    func downloadServerItems(_ items: [FileSetItem]) {
        let remote = items.filter { $0.host != nil }
        for (host, group) in Dictionary(grouping: remote, by: { $0.host! }) {
            Log.info("sets", "download \(group.count) server item(s) from \(host) → ~/Downloads")
            Executor.download(host: host, paths: group.map(\.path), config: model.config, ctx: model.ctx)
        }
        if panel.isVisible { hide() }
    }

    /// Opens Mark files on screen over the terminal: every file and folder its screen shows, resolved to full paths.
    private func openMarking(upload: Bool = false) {
        let ctx = model.ctx
        let files = ctx.screenFiles()
        navStack.append((model.mode, model.query))
        let folder = ctx.inRemoteShell ? (ctx.terminalRecent.flatMap(TerminalText.lastPromptFolder)).map { "\(ctx.terminalSSHHost ?? ""):\($0)" }
            : ctx.terminalCwd ?? ctx.terminalRecent.flatMap(TerminalText.lastPromptFolder).map { TerminalText.expand($0, home: NSHomeDirectory()) }
        // marks kept for this folder earlier in the session come back (UI audit F2); a set saved from them cleared them
        // Upload: the saved sets under the screen's files (FILE SETS), each a row that marks / opens the whole set
        let sets = upload ? FileSetLibrary.shared.sets.filter { !$0.items.isEmpty } : []
        model.uploadSets = sets.map { s in (s.name, s.items.filter { $0.host == nil }.map(Self.pickerRow)) }
        let setRows = sets.map { ScreenFile(display: $0.name, path: "", source: "file sets", fileSet: $0.name) }
        var marks = FileMarks(files + setRows)
        let kept = model.keptMarks.restore(into: &marks, folder: folder)
        marks.unmark(Set(setRows.map(\.id)))
        model.markLevels = []
        model.markLevelName = nil
        model.basket = UploadBasket()
        model.basket.add(marks.markedFiles)
        model.markKey = folder
        model.marks = marks
        model.marksRestored = kept > 0 ? marks.marked : nil
        model.markTyping = false
        model.markUpload = upload
        model.marksFromFinder = false
        model.markFolder = folder.map { ($0, ctx.terminalCwd != nil && !ctx.inRemoteShell ? "from Rex" : "from the prompt") }
        model.mode = .mark
        model.query = ""
        model.focusTick += 1
        Log.info("mark", "\(files.count) files on screen (\(Set(files.map(\.source)).count) commands), folder \(folder ?? "-")\(ctx.inRemoteShell ? " on \(ctx.terminalSSHHost ?? "?")" : "")\(kept > 0 ? ", \(kept) marked · kept from before" : "")")
    }

    /// A set item as a picker row: present files markable, missing ones ✕ (left out of the upload).
    private static func pickerRow(_ it: FileSetItem) -> ScreenFile {
        ScreenFile(display: it.name + (it.isFolder ? "/" : ""), path: it.path, source: it.folder(), isFolder: it.isFolder,
                   missing: !FileSetLibrary.exists(it))
    }

    /// → in Upload › Pick files: a set row opens its files (all marked when none were yet), a folder on screen opens
    /// its entries (one level down); the level behind keeps its marks, cursor and filter for ←.
    private func openMarkRow() {
        guard model.markUpload, let cur = model.marks.current else { return }
        let rows: [ScreenFile], name: String, folder: (path: String, source: String)
        if let set = cur.fileSet {
            rows = model.setFiles(set)
            if model.basket.isPartial(rows) == false && !model.basket.isWhole(rows) { model.basket.add(rows) }   // none yet: all
            name = set
            folder = (set, "file set · \(rows.filter { !$0.missing }.count) of \(rows.count) there")
        } else if cur.isFolder, cur.host == nil, model.markLevels.isEmpty {
            let entries = ((try? FileManager.default.contentsOfDirectory(atPath: cur.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
            rows = entries.map { e -> ScreenFile in
                let p = (cur.path as NSString).appendingPathComponent(e)
                var d: ObjCBool = false
                FileManager.default.fileExists(atPath: p, isDirectory: &d)
                return ScreenFile(display: e + (d.boolValue ? "/" : ""), path: p, source: cur.display, isFolder: d.boolValue)
            }
            name = (cur.path as NSString).lastPathComponent
            folder = (cur.path, "folder")
        } else { return }
        model.markLevels.append(.init(marks: model.marks, query: model.query, folder: model.markFolder, key: model.markKey, name: model.markLevelName))
        model.markKey = nil   // inside a set / folder: the basket holds the marks
        var marks = FileMarks(rows)
        model.basket.restore(into: &marks)
        model.marks = marks
        model.marksRestored = nil
        model.markFolder = folder
        model.markLevelName = name
        model.markTyping = false
        model.query = ""
        model.focusTick += 1
        Log.info("mark", "upload: opened \(cur.fileSet != nil ? "set" : "folder") \(name) (\(rows.count) rows, \(model.basket.count) marked in all)")
    }

    /// ← (or Esc) inside a set / folder: back one level, its marks as the basket has them now.
    private func closeMarkLevel() -> Bool {
        guard let back = model.markLevels.popLast() else { return false }
        model.markKey = back.key
        var marks = back.marks
        model.basket.restore(into: &marks)
        marks.unmark(Set(marks.files.filter { $0.fileSet == nil && !$0.missing && !model.basket.contains($0.id) }.map(\.id)))
        model.markFolder = back.folder
        model.markLevelName = back.name
        model.marks = marks
        model.query = back.query
        model.markTyping = false
        model.focusTick += 1
        return true
    }

    /// Finder's "Add selected files to a set…": the selection becomes the marks and goes straight to Save to… (a new set
    /// named after the folder, every set with `n new · m already in it`), then Saved: the same step as marking.
    private func openFinderSaveTo() {
        let files = model.ctx.selectedFiles.map { p -> ScreenFile in
            var d: ObjCBool = false
            FileManager.default.fileExists(atPath: p, isDirectory: &d)
            return ScreenFile(display: (p as NSString).lastPathComponent, path: p, source: "Finder", isFolder: d.boolValue)
        }
        guard !files.isEmpty else { return flash("Select files in Finder first") }
        model.markKey = nil   // Finder's selection is never kept as marks
        model.marksRestored = nil
        model.marks = FileMarks(files)
        model.marks.toggleAllShown()
        model.markUpload = false
        model.markFolder = nil
        model.marksFromFinder = true
        Log.info("sets", "Finder: \(files.count) selected → Save to…")
        openSaveTo()
    }

    /// ⏎ after marking: Save … to (the search field is the new set's name, the folder's name to start).
    func openSaveTo() {
        guard model.saveCount > 0 else { return }
        navStack.append((model.mode, model.query))
        model.saveNote = nil
        model.mode = .saveTo
        model.query = suggestedSetName()
        model.selected = 0
        model.focusTick += 1
    }

    /// Save to…: ⏎ / click on row `i` (0 = the typed name: new set, or the existing set of that name).
    private func chooseSaveRow(_ i: Int) {
        let rows = model.saveRows
        guard rows.indices.contains(i) else { return }
        let r = rows[i]
        if !r.isNew && r.new == 0 {   // nothing to add: say so, stay
            model.saveNote = "All \(r.already) \(r.already == 1 ? "is" : "are") already in “\(r.name)”. Nothing to add: pick another set or type a new name."
            return
        }
        commitMarks(to: r.name)
    }

    /// Adds the marks (or the row under the cursor) to `name`, each file once, then shows Saved.
    private func commitMarks(to name: String) {
        var files = model.marks.markedFiles
        if files.isEmpty, let cur = model.marks.current { files = [cur] }
        guard !files.isEmpty else { return }
        let lib = FileSetLibrary.shared
        let isNew = lib.set(named: FileSetStore.clean(name)) == nil
        let added = lib.add(files.map { FileSetItem($0) }, to: name)
        model.keptMarks.clear(folder: model.markKey)   // saved: this folder starts with no marks next time (F2)
        let set = lib.current?.name ?? FileSetStore.clean(name)
        let total = lib.current?.items.count ?? added
        let already = files.count - added
        Log.info("mark", "saved \(files.count) to \(set): \(added) new, \(already) already there")
        let title = isNew ? "Saved \(added) file\(added == 1 ? "" : "s") as “\(set)”" : "Added \(added) file\(added == 1 ? "" : "s") to “\(set)”"
        let names = files.prefix(4).map { ($0.display as NSString).lastPathComponent }.joined(separator: ", ") + (files.count > 4 ? "…" : "")
        let detail = isNew ? names : "\(already > 0 ? "\(already) already in it · " : "")\(total) files in the set now"
        navStack.removeAll()   // Saved ends the task: Esc closes (the footer says so), never back into Save to…
        model.saveNote = nil
        model.mode = .saved(set: set, title: title, detail: detail)
        model.query = ""
        model.selected = 0
    }

    /// Saved: 0 Done (⏎) · 1 Open here · 2 Upload · 3 Mark more.
    private func chooseSaved(_ i: Int) {
        guard case .saved(let set, _, _) = model.mode else { return }
        switch i {
        case 1: openFileSetInPalette(set)
        case 2: startUpload(FileSetLibrary.shared.set(named: set)?.items ?? [], from: "files of \(set)")
        case 3 where !model.marksFromFinder:
            model.marks.clearMarks()
            model.mode = .mark
            model.query = ""
            model.focusTick += 1
        default: hide()
        }
    }

    private func handleSaveTo(_ k: KeyStroke) -> Bool {
        let n = model.saveRows.count
        switch NavigationKey.classify(k, isQueryEmpty: model.query.isEmpty) {
        case .escape: stepBack(); return true
        case .accept: chooseSaveRow(model.selected); return true
        case let i?:
            if let t = ListCursor.index(for: i, from: model.selected, count: n) { model.selected = t; model.saveNote = nil; return true }
            return handleCommon(i)
        case nil: model.saveNote = nil; return false   // typing renames the new set
        }
    }

    private func handleSaved(_ k: KeyStroke) -> Bool {
        switch NavigationKey.classify(k) {
        case .escape: hide(); return true
        case .accept: chooseSaved(model.selected); return true
        case let i?:
            if let t = ListCursor.index(for: i, from: model.selected, count: model.marksFromFinder ? 3 : 4) { model.selected = t; return true }
            return false
        case nil: return true
        }
    }

    /// Local files that still exist (uploadable), and how many were left out (missing, or already on a server).
    private static func uploadable(_ items: [FileSetItem]) -> (paths: [String], skipped: Int) {
        let paths = FileSetActions.urls(items).map(\.path)
        return (paths, items.count - paths.count)
    }

    /// Upload some files (marks, a set, some of a set's files): opens the palette if needed and starts at the server pick.
    func startUpload(_ items: [FileSetItem], from what: String) {
        let (paths, skipped) = Self.uploadable(items)
        guard !paths.isEmpty else {
            if !panel.isVisible { toggle() }
            return flash("Nothing to upload: \(what) are missing or on a server (Lens can't send server files from this Mac)")
        }
        if !panel.isVisible { toggle() }
        if case .fileSet = model.mode {} else if case .mark = model.mode {} else { navStack.removeAll() }
        model.uploadFiles = paths
        // exactly one whole set (its files still there, nothing else): Remote path offers a subfolder named after it
        model.uploadSubfolder = Self.wholeSet(paths)
        Log.info("scp", "upload \(paths.count) \(what)\(skipped > 0 ? " (\(skipped) missing or on a server, left out)" : "")\(model.uploadSubfolder.map { ", the whole set \($0)" } ?? "")")
        let label = Self.sendLabel(paths, set: model.uploadSubfolder)
        if markingForSCPLine, case .mark = model.mode, let back = navStack.last, case .scpLine = back.mode {
            // ⌃Y in Send: the marks go back into the line it came from
            markingForSCPLine = false
            _ = navStack.popLast()
            model.scp.send = paths
            model.scp.sendLabel = label
            model.scp.note = nil
            model.scp.part = model.scp.server.isEmpty ? .server : .remotePath
            model.query = ""
            model.mode = .scpLine
            suggestSetSubfolder()
            model.focusTick += 1
            return
        }
        openSCPLine(.upload, send: paths, sendLabel: label)
    }

    /// Entering Remote path with one whole set to send and nothing typed: `<recent folder>/NAME`, made on the
    /// server first (mkdir -p), the folder the set's files land in together.
    private func suggestSetSubfolder() {
        guard model.scp.direction == .upload, model.scp.part == .remotePath, let sub = model.uploadSubfolder,
              model.scp.remotePath.trimmingCharacters(in: .whitespaces).isEmpty, !model.scp.server.isEmpty else { return }
        let folder = model.scp.pathChoices.map(\.value).first { !TerminalText.looksLikeFile($0) && !$0.hasPrefix("/dev/") } ?? "~"
        model.scpSetText(.remotePath, TransferPaths.remoteJoin(folder, sub))
        model.scp.note = "A folder “\(sub)” is made for the set (mkdir -p): edit the path, or ⌃Y for another"
    }

    /// The set whose present local files are exactly `paths` (a whole set), if any.
    private static func wholeSet(_ paths: [String]) -> String? {
        let want = Set(paths)
        return FileSetLibrary.shared.sets.first { s in
            let have = Set(FileSetActions.urls(s.items).map(\.path))
            return !have.isEmpty && have == want
        }?.name
    }

    /// Work that finished inside the palette: a result step that stays (UI audit F11, no timed messages). ⏎ Done
    /// closes; Esc goes back to the step it came from (the set, the list) for the next thing.
    private func flash(_ text: String) {
        runTask?.cancel()
        runID &+= 1
        switch model.mode {
        case .message, .running: break
        default: navStack.append((model.mode, model.query))
        }
        model.query = ""
        model.mode = .message(text, error: false)
        Log.info("palette", "result step (stays): \(text)")
    }

    /// A name to start a new set with: the folder the files came from (`lens`), else `files`.
    private func suggestedSetName() -> String {
        let folder = model.markFolder?.path ?? model.ctx.selectedFiles.first.map { ($0 as NSString).deletingLastPathComponent }
        let base = folder.map { ($0 as NSString).lastPathComponent } ?? "files"
        var name = base.isEmpty || base == "/" ? "files" : base
        var n = 2
        while FileSetLibrary.shared.set(named: name) != nil { name = "\(base) \(n)"; n += 1 }
        return name
    }

    /// The file set row that picks a set: open it to drag from (`lens:file-set-open`). Finder's add goes to Save to….
    private func fileSetRun(_ item: PaletteItem, pick: PickOption?, pick2: PickOption? = nil, input: String?) {
        let name = pick?.value ?? input?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return }
        switch item.action.run {
        case "lens:file-set-rename":
            commitRename(from: name, to: input ?? name)
        case "lens:file-set-open":
            openFileSetInPalette(name)
        default:
            Log.error("sets", "unknown \(item.action.run)")
        }
    }

    // MARK: actions

    private func askSuggestions(for item: PaletteItem, pick: PickOption?, pick2: PickOption? = nil) -> [String] {
        if item.action.askOptional { return History.shared.rewriteSuggestions() }
        if item.action.run.hasPrefix("lens:scp-up"), let host = pick?.value { return History.shared.dirSuggestions(for: host) }
        return []
    }

    private func openAsk(_ item: PaletteItem, pick: PickOption?, pick2: PickOption?, prompt: String) {
        let suggestions = askSuggestions(for: item, pick: pick, pick2: pick2)
        model.mode = .ask(item, pick, pick2, prompt, suggestions: suggestions)
        if item.action.run.hasPrefix("lens:scp-up"), let firstDir = suggestions.first {
            model.query = firstDir
        } else {
            model.query = item.action.askDefault
        }
        model.focusTick += 1
    }

    private func submitAsk(_ value: String) {
        guard case .ask(let item, let pick, let pick2, _, _) = model.mode else { return }
        navStack.append((model.mode, model.query))
        model.query = value
        proceed(item, pick: pick, pick2: pick2, input: value)
    }

    /// First step: pick if set, else ask if set, otherwise straight on. Ignores greyed-out unavailable actions.
    func run(_ item: PaletteItem) {
        if let reason = model.disabledReason(for: item) {
            Log.info("run", "\(item.action.id) disabled: \(reason)")
            return
        }
        noteRan()
        if let request = ShotHelper.request(ofRun: item.action.run) {   // Screenshot / Screenshot Recents / Pane Shot: lens-shot
            if case .paneShot(let words) = request, words.isEmpty, model.ctx.terminalBlock == nil, Executor.findRex() != nil {
                return startPaneShotPicker(item)   // not in Rex: which session? (0 → toast, 1 → straight on, 2+ → pick)
            }
            hide()
            var request = request
            if case .paneShot(let words) = request, words.isEmpty, let block = model.ctx.terminalBlock { request = .paneShot(["--pane", block]) }   // the Rex block that was in front
            sendToShotHelper(request, what: item.title.lowercased())
            return
        }
        if let tool = PasteTool.tool(ofRun: item.action.run) { openTool(tool); return }   // Create File, Pretty Print, Text to Table, Find Window
        if item.action.run == "lens:mark-files" { openMarking(); return }
        if item.action.run == ToolRows.chromeBookmarksRun { openChromeView(); return }   // Tools row 3
        if item.action.run == ToolRows.sshScpRun { openSSHScp(query: model.query); return }   // Tools row 4
        if item.action.run == "lens:mark-upload" { openSCPUpload(); return }
        if item.action.run == "lens:mark-download" { openSCPDownload(); return }
        if item.action.run == GrammarFast.run { openGrammarFast(); return }
        if item.action.run == "lens:file-set-add" { openFinderSaveTo(); return }
        if item.action.run == DefaultActions.sshSpaceRun { openSSHForm(); return }
        if item.action.run == DefaultActions.reviewIssuesRun { openReviewFromPalette(); return }
        if let spec = item.action.pick {
            navStack.append((model.mode, model.query))
            loadPick(item, spec: spec, first: nil)
        } else if let prompt = item.action.ask {
            navStack.append((model.mode, model.query))
            openAsk(item, pick: nil, pick2: nil, prompt: prompt)
        } else {
            proceed(item, pick: nil, pick2: nil, input: nil)
        }
    }

    /// The `.pick` spec of Pane Shot's session picker (`Pane Shot › Pick Rex session`): the value of a row is its block id.
    static let paneShotSpec = "lens:rex-panes"

    /// Pane Shot from an app that is not Rex: asks Rex for each session's focused block. None → a toast; one → captured
    /// at once; several → an inline step to pick the session (⏎ captures it, Esc back to Tools).
    private func startPaneShotPicker(_ item: PaletteItem) {
        let env = model.config.environment
        let pid = model.ctx.pid
        runTask?.cancel()
        runID &+= 1
        let myRunID = runID
        navStack.append((model.mode, model.query))
        model.mode = .running("Looking for Rex sessions…")
        runTask = Task {
            let found = await SSHSpaces.focusedBlocks(env: env)
            guard !Task.isCancelled, self.runID == myRunID else { return }
            switch found.count {
            case 0:
                self.hide()
                Log.error("shot", "Pane Shot: no Rex session is open")
                self.changeToast.show(title: "No Rex session is open", subtitle: "Open Rex.app, then Pane Shot again", changes: [], anchorPill: nil,
                                      windowFrame: nil, targetPID: pid, canUndo: false, warning: true)
            case 1:
                self.hide()
                self.sendToShotHelper(.paneShot(["--pane", found[0].block]), what: "pane shot")
            default:
                let options = found.map { PickOption(title: PaletteModel.paneShotTitle($0), value: $0.block) }
                Log.info("shot", "Pane Shot: \(options.count) Rex sessions, picking")
                self.model.query = ""
                self.model.mode = .pick(item, options, first: nil, spec: Self.paneShotSpec)
                self.model.selected = 0
                self.model.focusTick += 1
            }
        }
    }

    private func loadPick(_ item: PaletteItem, spec: String, first: PickOption?) {
        runTask?.cancel()
        runID &+= 1
        let myRunID = runID
        model.mode = .running("Loading \(first == nil ? "choices" : first!.title)…")
        let ctx = model.ctx
        runTask = Task {
            do {
                let options = try await PickSources.options(spec, config: model.config, ctx: ctx, pick: first)
                guard !Task.isCancelled, self.runID == myRunID else { return }
                Log.info("pick", "\(item.action.id) \(spec.split(separator: " ").first ?? ""): \(options.count) choices")
                model.query = ""
                model.mode = .pick(item, options, first: first, spec: spec)
                model.selected = 0
                model.focusTick += 1
            } catch {
                guard !Task.isCancelled, self.runID == myRunID else { return }
                Log.error("pick", "\(item.action.id): \(error)")
                model.mode = .message("\(error)", error: true)
            }
        }
    }

    /// A chosen row: the next pick, the ask step, or run.
    private func choose(_ option: PickOption) {
        guard case .pick(let item, _, let first, let spec) = model.mode else { return }
        if spec == Self.paneShotSpec {   // Pane Shot's session picker: capture that block
            hide()
            sendToShotHelper(.paneShot(["--pane", option.value]), what: "pane shot")
            return
        }
        if option.value == PickSources.errorMarker { return }
        if option.value == PickSources.editSSHConfig.value {
            hide(restoreFocus: false)
            History.openSSHConfig()
            return
        }
        if option.value == PickSources.typeFilename, let first {
            // a server folder listing's last row: type the name (hidden / nested files, or nothing was listed)
            navStack.append((model.mode, model.query))
            model.mode = .ask(item, first, nil, "File name in \(first.title), or a full path", suggestions: [])
            model.query = ""
            model.focusTick += 1
            return
        }
        if first == nil, let spec2 = item.action.pick2 {
            navStack.append((model.mode, model.query))
            return loadPick(item, spec: spec2, first: option)
        }
        let (p1, p2) = first == nil ? (option, nil) : (first!, option)
        if first == nil, item.action.pick == "lens:ssh-hosts", Self.transferRuns.contains(item.action.run),
           SSHSpaces.rules.isPAM(option.value) {
            navStack.append((model.mode, model.query))
            return askTransferPassword(item, server: option)
        }
        continueAfterServer(item, p1: p1, p2: p2)
    }

    /// Transfers whose server pick asks a `[pam]` server's password first (once per transfer).
    private static let transferRuns: Set<String> = ["lens:scp-up", "lens:scp-up-mkdir", "lens:scp-down"]
    /// The transfer waiting for its `[pam]` password.
    private var pendingTransfer: (item: PaletteItem, server: PickOption)?

    /// A `[pam]` server picked for a transfer: an open shared connection needs nothing; else the Password box.
    private func askTransferPassword(_ item: PaletteItem, server: PickOption) {
        let host = server.value
        let env = model.config.environment
        runTask?.cancel()
        runID &+= 1
        let myRunID = runID
        model.mode = .running("Checking the connection to \(host)…")
        runTask = Task {
            let open = await Executor.connectionOpen(host: host, env: env)
            guard self.runID == myRunID else { return }
            if open { Log.info("scp", "\(host): connection open, no password asked"); return self.continueAfterServer(item, p1: server, p2: nil, push: false) }
            self.pendingTransfer = (item, server)
            Log.info("scp", "\(host): a [pam] server, asking its password for the transfer")
            var f = PaletteModel.SSHForm()
            f.host = host
            f.transfer = true
            f.field = .password
            f.rules = SSHSpaces.rules
            self.model.ssh = f
            self.model.mode = .sshForm
            self.model.focusTick += 1
        }
    }

    /// After the server (and its password): the folder step, or straight on.
    private func continueAfterServer(_ item: PaletteItem, p1: PickOption, p2: PickOption?, push: Bool = true) {
        if let prompt = item.action.ask {
            if push { navStack.append((model.mode, model.query)) }
            openAsk(item, pick: p1, pick2: p2, prompt: prompt)
        } else {
            if push { navStack.append((model.mode, model.query)) }
            proceed(item, pick: p1, pick2: p2, input: nil)
        }
    }

    /// ⌃C / ⌘C on a path row: the full path on the clipboard (local: expanded, absolute; in an ssh pane or for a
    /// remote row: the server path as written), a short confirmation, then the popup closes.
    func copyAbsolutePath(_ item: PaletteItem) {
        guard let e = item.entity, e.kind == .path else { return }
        let remote = model.ctx.inRemoteShell || item.action.pathScope == .remote
        let path = TransferPaths.copyable(e.value, remote: remote)
        guard !path.isEmpty else { return }
        TextIO.setClipboard(path)
        Log.info("copy", "copied absolute path: \(path)")
        flash("Copied \(path)")
    }

    /// Opens SCP remote → local on `host` with Remote path at `directory`/ (menu bar Folders & Paths ▸ a server
    /// folder): type or ⌃Y the file, ⏎ copies it to Save to (~/Downloads/).
    func openRemoteDownload(host: String, directory: String) {
        changeToast.hide()
        reviewDrawer.hide(restoreFocus: false)
        button.hidePopover()
        if panel.isVisible { hide(restoreFocus: false) }
        model.ctx = ContextCapture.capture(mouse: false, config: model.config)
        Log.info("scp", "SCP remote → local from \(host):\(directory) (menu bar)")
        navStack.removeAll()
        model.query = ""
        model.selected = 0
        model.mode = .list
        let dir = TransferPaths.cleanRemote(directory)
        openSCPLine(.download, server: host, path: dir == "/" ? "/" : dir + "/")
        panel.place(size: LensPanel.size(for: model, window: model.ctx.windowFrame))
        ignoreResignUntil = Date().addingTimeInterval(0.45)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }


    /// Menu / context menu shortcut: open popup and run a matching action directly (or show a helpful notice if it doesn't fit here).
    /// `input` answers the action's ask step (skipping it); `anchor` places the popup there instead of at the pill.
    private func runActionDirectly(ids: [String], fallbackTitle: String, input: String? = nil, anchor: NSRect? = nil,
                                   hint: String = "Click into an email or message body first.") {
        changeToast.hide()
        if panel.isVisible { hide(restoreFocus: false) }
        model.ctx = ContextCapture.capture(mouse: false, config: model.config)
        let candidates = ActionMatcher.items(model.config.actions, for: model.ctx) + SSHRows.actions.map { PaletteItem(action: $0, entity: nil, score: 0) }   // SSH rows: from any app
        guard let item = candidates.first(where: { ids.contains($0.action.id) }) else {
            Log.info("widget", "direct run \(ids.joined(separator: "/")): not offered in \(model.ctx.bundleID)")
            navStack.removeAll()
            model.query = ""
            model.selected = 0
            model.mode = .message("\"\(fallbackTitle)\" isn't available in \(model.ctx.appName.isEmpty ? "this app" : model.ctx.appName) right now.\n\(hint)", error: false)
            panel.place(size: LensPanel.size(for: model, window: model.ctx.windowFrame))
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
            installKeyMonitor()
            return
        }
        Log.info("widget", "direct run \(item.action.id) in \(model.ctx.bundleID)\(input.map { " input=\($0.isEmpty ? "(polish)" : "\"\($0)\"")" } ?? "")")
        navStack.removeAll()
        model.query = ""
        model.selected = 0
        panel.place(size: LensPanel.size(for: model, window: model.ctx.windowFrame))
        ignoreResignUntil = Date().addingTimeInterval(0.45)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        if let input {
            proceed(item, pick: nil, pick2: nil, input: input)
        } else {
            run(item)
        }
    }

    /// What a job record says about running `item` here.
    private func jobRecord(_ item: PaletteItem, ctx: AppContext) -> JobRecord {
        var r = JobRecord(actionID: item.action.id, title: item.title, kind: .command, appName: ctx.displayAppName, bundleID: ctx.bundleID)
        r.subject = item.entity?.target
        return r
    }

    private func proceed(_ item: PaletteItem, pick: PickOption?, pick2: PickOption?, input: String?) {
        if item.action.run.hasPrefix("lens:file-set-") { return fileSetRun(item, pick: pick, pick2: pick2, input: input) }
        if item.action.run == "lens:open-chrome-tab" {
            guard let raw = pick?.value else { hide(); return }
            hide(restoreFocus: false)
            if raw == ChromeBookmarks.openFDASettingsValue {
                if let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                    NSWorkspace.shared.open(settingsURL)
                }
                Log.info("run", "chrome-bookmarks: opened Full Disk Access settings")
                return
            }
            if let tab = ChromeBookmarks.parseTabValue(raw) {
                let script = ChromeBookmarks.switchTabAppleScript(windowIndex: tab.windowIndex, tabIndex: tab.tabIndex)
                let env = model.config.environment
                Task.detached {
                    let r = await Runner.run("osascript -e \(Template.quote(script))", env: env, timeout: 4)
                    Log.info("run", "chrome-tabs: switch w=\(tab.windowIndex) t=\(tab.tabIndex) exit=\(r.status)")
                }
                return
            }
            if raw.hasPrefix(ChromeBookmarks.folderValuePrefix) {
                let folderPath = String(raw.dropFirst(ChromeBookmarks.folderValuePrefix.count))
                Task { [weak self] in
                    let data = await Task.detached { ChromeBookmarks.loadAllData() }.value
                    let urls = ChromeBookmarks.folderBookmarks(path: folderPath, folders: data.folders, bookmarks: data.bookmarks).map(\.url)
                    self?.openChromeURLs(urls)
                }
                return
            }
            let urlStr = raw.hasPrefix(ChromeBookmarks.urlValuePrefix) ? String(raw.dropFirst(ChromeBookmarks.urlValuePrefix.count)) : raw
            guard let url = URL(string: urlStr) else { return }
            if let chromeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
                NSWorkspace.shared.open([url], withApplicationAt: chromeURL, configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.open(url)
            }
            Log.info("run", "chrome-bookmarks: opened \(urlStr)")
            return
        }
        runTask?.cancel()
        runID &+= 1
        let myRunID = runID
        let ctx = model.ctx
        let a = item.action
        let config = model.config
        let redact = a.output == .replace
        if a.background {
            // `background = true`: a job from the start (no keystroke copy: it works on what was captured)
            let (id, started) = JobCenter.shared.start(jobRecord(item, ctx: ctx), redactOutput: redact) {
                await Executor.perform(item, ctx: ctx, config: config, pick: pick, pick2: pick2, input: input)
            }
            Log.info("run", "\(a.id) \(started ? "started" : "already running") in the background")
            hide()
            if !started { showActivity(id) }
            return
        }
        model.mode = .running(item.title)
        let jobID = JobCenter.shared.beginForeground(jobRecord(item, ctx: ctx), redactOutput: redact)
        runJobID = jobID
        defer { JobCenter.shared.attach(jobID, task: runTask) }   // Cancel in Activity reaches it once it is in the background
        runTask = Task {
            let out = await JobOutput.$sink.withValue(JobCenter.shared.sink(jobID)) {
                await Executor.perform(
                    item, ctx: ctx, config: config, pick: pick, pick2: pick2, input: input,
                    withTargetFocused: { body in await self.withTargetFocused(body) }
                )
            }
            // sent to the background while it ran (Esc / popup closed): the outcome goes to Activity
            guard JobCenter.shared.isForeground(jobID) else {
                JobCenter.shared.complete(jobID, outcome: out, ready: ReadyResult(ctx: ctx, item: item, outcome: out))
                return
            }
            if self.runJobID == jobID { self.runJobID = nil }
            // a preview you will look at keeps its job open: left without Replace / Copy it waits in Activity (Esc rule)
            if case .result(_, _, _, _, _, let r?) = out, a.preview, !(a.instantUnlessReply && !r.isReply && r.selectionRange == nil),
               !Task.isCancelled, self.runID == myRunID {
                self.previewJob = (jobID, ReadyResult(ctx: ctx, item: item, outcome: out))
            } else {
                JobCenter.shared.dropForeground(jobID)
            }
            guard !Task.isCancelled, self.runID == myRunID else { return }
            switch out {
            case .done(let msg, let persistent):
                // no timed messages (UI audit F11): a message stays as a step (⏎ Done); work that went to the background
                // or happened in another app (Webex attach, open …) closes the palette at once
                let switchesApp = Self.switchesApp(a)
                if let msg, !msg.isEmpty, persistent || (!switchesApp && a.output != .none) {
                    model.mode = .message(msg, error: false)
                    if !panel.isVisible { NSApp.activate(); panel.makeKeyAndOrderFront(nil); installKeyMonitor() }
                    return
                }
                if msg == nil, a.run.hasPrefix("lens:scp") { Log.info("run", "\(a.id): sent to the background, palette closed") }
                hide(restoreFocus: !switchesApp)
            case .result(let text, let note, let safetyWarning, let original, let html, let replace):
                model.showDiff = true
                model.mode = .result(text: text, note: note, safetyWarning: safetyWarning, original: original, html: html, replace: replace)
                if let r = replace, !a.preview || (a.instantUnlessReply && !r.isReply && r.selectionRange == nil) { accept(); return }
                NSApp.activate()
                panel.makeKeyAndOrderFront(nil)
                installKeyMonitor()
            case .failed(let msg):
                model.mode = .message(msg, error: true)
                NSApp.activate()
                panel.makeKeyAndOrderFront(nil)
                installKeyMonitor()
            }
        }
    }

    private static func switchesApp(_ action: Action) -> Bool {
        let r = action.run
        if r == "lens:webex-attach-here" { return true }
        return r.hasPrefix("open ") || r.contains("; open ")
    }

    /// The result with only the kept hunks, plus a Replace/HTML that match it: when some hunks were rejected the full
    /// result's HTML is stale (never paste it over a rejected hunk) and the in-place word edits are recomputed.
    private func effectiveResult(text: String, html: String?, replace r: Executor.Replace?) -> (text: String, html: String?, replace: Executor.Replace?) {
        let effective = model.effectiveResultText(default: text)
        guard effective != text else { return (text, html, r) }
        var r = r
        r?.html = nil
        if let rr = r, rr.edits != nil {
            r?.edits = InPlaceEdits.edits(original: rr.original, revised: effective)
        }
        Log.info("paste", "kept \(model.keptHunkCount) of \(model.changedHunkCount) edits: \(effective.count) chars, plain text\(r?.edits != nil ? ", \(r?.edits?.count ?? 0) word edits" : "")")
        return (effective, nil, r)
    }

    private func accept() {
        guard case .result(let fullText, _, _, _, let resultHTML, let fullReplace?) = model.mode else { return }
        let drafted = previewJob?.ready.item.action.replyContext == true   // Draft reply: "Reply drafted · Undo", not "9 fixes"
        consumePreview()
        let readyID = readyJobID   // hide() below forgets it; the paste resolves it
        let (text, effHTML, rOpt) = effectiveResult(text: fullText, html: resultHTML ?? fullReplace.html, replace: fullReplace)
        guard let r = rOpt else { return }
        // Strip formatting (clearFirst) usually leaves the words as they are: the styling is the change, so it still pastes
        if !r.original.isEmpty && text == r.original && !r.clearFirst {
            Log.info("paste", "every edit rejected: nothing to replace in \(model.ctx.bundleID)")
            hide()
            return
        }
        let html = effHTML
        let pid = model.ctx.pid
        let app = model.ctx.bundleID
        let appName = model.ctx.appName
        let displayName = model.ctx.displayAppName
        let winFrame = model.ctx.windowFrame
        let changes = r.original.isEmpty ? [] : ChangeDiff.pairs(original: r.original, revised: text)
        let target = r.insertAtCursor
            ? "at cursor"
            : (r.range.map { "your message only (first \($0.length) chars), \(r.untouched) quoted chars untouched" } ?? (r.selectAll ? "whole field" : "selection"))
        Log.info("paste", "\(text.count) chars into \(app): \(target)\(html != nil ? ", Outlook HTML" : "")")
        hide()
        Task {
            NSRunningApplication(processIdentifier: pid)?.activate()
            try? await Task.sleep(for: .milliseconds(150))

            // 1. Verify target app, editability, focused role, and field snapshot
            if let reason = Executor.prePasteCheck(pid: pid, replace: r, app: app, appName: appName) {
                abortPasteToClipboard(text: text, html: html, ready: readyID, reason: reason)
                return
            }

            // 1b. Grammar fix: change only the words that changed (select each, type the fix), last first
            if let edits = r.edits, !edits.isEmpty {
                lastOriginalText = r.original
                lastUndoSnapshot = UndoSnapshot(
                    pid: pid, bundleID: app,
                    isEmail: DefaultActions.isEmailContext(bundleID: app, url: model.ctx.url),
                    originalMine: r.original, appliedMine: text,
                    singleEdit: nil, windowFrame: winFrame
                )
                status?.menu = menu()
                var done = 0
                for e in edits {
                    guard TextIO.verifyFrontmost(pid, action: "edit"), ContextCapture.select(e.range, pid: pid, exact: true) else { break }
                    guard await TextIO.type(e.replacement, expectedPID: pid) else { break }
                    done += 1
                }
                if done == edits.count {
                    Log.info("paste", "done in \(app): \(done) word edits in place")
                    resolveReady(readyID, "Applied in \(appName)")
                    button.forceRecheck()
                    if !changes.isEmpty {
                        showAppliedToast(changes: changes, stripped: false, windowFrame: winFrame, pid: pid, canUndo: !r.original.isEmpty)
                    }
                } else {
                    Log.error("paste", "\(done) of \(edits.count) word edits applied in \(app); full fix left on the clipboard")
                    abortPasteToClipboard(text: text, html: nil, ready: readyID,
                                          reason: "Fixed \(done) of \(edits.count) in \(appName); Lens couldn't select the rest, so it stopped. The fully fixed text is on the clipboard (⌘V).")
                }
                return
            }

            // 2. Select only the user's message if this is a reply thread or has a trailing signature
            if let range = r.range {
                guard ContextCapture.select(range, pid: pid) else {
                    Log.error("paste", "could not select only your message in \(app); result left on the clipboard")
                    abortPasteToClipboard(text: text, html: html, ready: readyID,
                                          reason: "\(appName) didn't let Lens select just your message, so nothing was pasted. The fixed text is on the clipboard: select your part and press ⌘V.")
                    return
                }
            }

            // 2b. Pasting over a selection: put that exact selection back first (activating apps can drop it)
            if !r.insertAtCursor, r.range == nil, !r.selectAll {
                guard ContextCapture.restoreSelection(r.selectionRange, expect: r.original, pid: pid) else {
                    Log.error("paste", "selection in \(app) could not be restored (range \(r.selectionRange.map { "\($0)" } ?? "unknown")); result left on the clipboard")
                    abortPasteToClipboard(text: text, html: html, ready: readyID,
                                          reason: "Not replaced: \(appName) lost your selection, so Lens left your text alone. The fixed text is on the clipboard: select the text and press ⌘V.")
                    return
                }
            }

            // 2c. Strip formatting: rebuild the lines from what the editor copies (Chrome's AX text drops blank lines),
            // and pull the selection back out of the next line so Delete doesn't merge it into the pasted text
            var text = text, html = html
            if r.clearFirst, html != nil, let copied = await TextIO.copy(selectAll: r.selectAll, expectedPID: pid) {
                if let lines = PlainTextClean.linesFromCopy(copied, expected: text) {
                    if lines.crossesLineEnd, !r.selectAll { TextIO.shrinkSelectionEnd() }
                    Log.info("paste", "strip: \(lines.text.components(separatedBy: "\n").count) lines from the copy (AX text had \(text.components(separatedBy: "\n").count))\(lines.crossesLineEnd ? ", selection pulled back out of the next line" : "")")
                    text = lines.text
                    html = PlainTextClean.uniformHTML(lines.text)
                } else {
                    Log.info("paste", "strip: the copy doesn't match the text Lens read; lines as read")
                }
            }

            // 3. Save pre-edit text for Undo recovery, then paste
            if !r.original.isEmpty {
                lastOriginalText = r.original
                lastUndoSnapshot = UndoSnapshot(
                    pid: pid, bundleID: app,
                    isEmail: DefaultActions.isEmailContext(bundleID: app, url: model.ctx.url),
                    originalMine: r.original, appliedMine: text,
                    singleEdit: nil, windowFrame: winFrame
                )
                status?.menu = menu()
            }
            let pasted = await TextIO.paste(
                text, selectAll: r.selectAll, html: html,
                matchStyle: r.matchStyle, clearFirst: r.clearFirst, expectedPID: pid
            )
            guard pasted else {
                abortPasteToClipboard(text: text, html: html, ready: readyID,
                                      reason: "\(appName) lost focus right before pasting, so nothing was pasted. The result is on the clipboard (⌘V).")
                return
            }
            Log.info("paste", "done in \(app)")
            resolveReady(readyID, "Applied in \(appName)")
            button.forceRecheck()
            if !changes.isEmpty || r.clearFirst {
                showAppliedToast(changes: changes, stripped: r.clearFirst, drafted: drafted, windowFrame: winFrame, pid: pid,
                                 canUndo: !r.original.isEmpty, appName: displayName)
            }
        }
    }

    private func showAppliedToast(changes: [ChangeDiff.Pair], stripped: Bool, drafted: Bool = false, windowFrame: CGRect?, pid: pid_t,
                                  canUndo: Bool, appName: String? = nil) {
        let title = drafted ? "Reply drafted"
            : stripped && changes.isEmpty ? "Formatting stripped"
            : "\(changes.count) fix\(changes.count == 1 ? "" : "es") applied"
        let subtitle = stripped && changes.isEmpty ? "Aptos 12 pt, no formatting · Undo restores original" : nil
        grammarUndo = nil
        lastToastInfo = (title, subtitle, changes, windowFrame, pid, canUndo)
        var where_ = AppContext()
        let app = NSRunningApplication(processIdentifier: pid)
        where_.appName = appName ?? app?.localizedName ?? ""   // the palette's name ("Outlook Web") when the caller knows it
        where_.bundleID = app?.bundleIdentifier ?? ""
        JobCenter.shared.recordEdit(title: "\(title)\(where_.appName.isEmpty ? "" : " in \(where_.appName)")", ctx: where_, canUndo: canUndo)
        changeToast.show(
            title: title, subtitle: subtitle, changes: changes,
            anchorPill: button.currentFrame, windowFrame: windowFrame, targetPID: pid, canUndo: canUndo
        )
    }

    // MARK: Inline Grammarly Review Drawer, Single/Batch Fixes & Atomic Undo

    private func openReviewDrawer(target given: WritingTargetSnapshot? = nil, issues givenIssues: [WritingIssue]? = nil) {
        changeToast.hide()
        button.hidePopover()
        let issues = givenIssues ?? button.currentIssues
        guard let target = given ?? button.activeTarget, !issues.isEmpty else {
            toggle()
            return
        }
        let anchor = given != nil ? (reviewDrawer.lastAnchorPill ?? button.currentFrame) : button.currentFrame
        reviewTarget = target
        button.hideForOverlay()
        let appleStatus = LocalAI.status(config: model.config)
        let appleDisabled = appleStatus.isUsable ? nil : appleStatus.summary
        let haikuDisabled = Executor.isHaikuAvailable ? nil : "mdgen / rex not installed on PATH"
        reviewDrawer.show(
            issues: issues,
            appName: target.appName,
            isEmail: target.isEmail,
            appleFMDisabledReason: appleDisabled,
            haikuDisabledReason: haikuDisabled,
            anchorPill: anchor,
            windowFrame: target.windowFrame,
            targetPID: target.pid
        )
    }

    /// The field the orb checked in app `pid` and its issues (nil when the orb is over another app or found none).
    private func reviewable(pid: pid_t?) -> (target: WritingTargetSnapshot, issues: [WritingIssue])? {
        guard let pid, let target = button.activeTarget, target.pid == pid, !button.currentIssues.isEmpty else { return nil }
        return (target, button.currentIssues)
    }
    private func reviewableIssueCount(pid: pid_t?) -> Int { reviewable(pid: pid)?.issues.count ?? 0 }

    /// The palette's "Review N issues" row: the drawer over the field the orb checked when the palette opened.
    private func openReviewFromPalette() {
        guard let review = paletteReview else { return }
        Log.info("nav", "palette → Review Drawer (\(review.issues.count) issues)")
        hide()
        openReviewDrawer(target: review.target, issues: review.issues)
    }

    @objc private func menuOpenReview() { openReviewDrawer() }

    private func openPaletteFromDrawer() {
        let behind = (reviewTarget ?? button.activeTarget).map { ($0, reviewDrawer.model.issues) }
        leaveDrawer { [weak self] anchor in
            self?.toggle()
            self?.model.fromDrawer = true   // Esc on the list goes back to the drawer ("Review › Actions")
            self?.drawerBehind = behind
        }
    }

    /// Close the drawer, hand focus back to the app it was over, wait until that app is in front and settled
    /// (so Chrome's delayed activation doesn't bounce `LensPanel` shut), then run `next` with the drawer's anchor.
    private func leaveDrawer(then next: @escaping @MainActor (NSRect?) -> Void) {
        let pid = reviewTarget?.pid ?? button.activeTarget?.pid ?? 0
        let savedAnchor = reviewDrawer.lastAnchorPill ?? button.currentFrame
        reviewDrawer.hide(restoreFocus: true)
        Task {
            if pid > 0 {
                NSRunningApplication(processIdentifier: pid)?.activate()
                for _ in 0..<15 {
                    if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { break }
                    try? await Task.sleep(for: .milliseconds(30))
                }
                try? await Task.sleep(for: .milliseconds(90))
            }
            next(savedAnchor)
        }
    }

    private func applySingleIssue(_ issue: WritingIssue, replacement: String, target: WritingTargetSnapshot, keepDrawerOpen: Bool) {
        reviewDrawer.model.isApplying = true
        button.hidePopover()
        let pid = target.pid
        let originalMine = target.mine
        let chosen = WritingIssue(
            category: issue.category,
            range: issue.range,
            original: issue.original,
            suggestions: [replacement],
            title: issue.title,
            detail: issue.detail,
            isSafeAutoFix: issue.isSafeAutoFix
        )
        let appliedMine = WritingRules.applyFixes([chosen], to: originalMine)
        let newRange = NSRange(location: issue.range.location, length: (replacement as NSString).length)

        Task {
            NSRunningApplication(processIdentifier: pid)?.activate()
            try? await Task.sleep(for: .milliseconds(100))

            guard TextIO.verifyFrontmost(pid, action: "inline-fix"),
                  let liveFull = ContextCapture.focusedValue(pid: pid) else {
                reviewDrawer.model.isApplying = false
                return
            }
            let liveMine = target.isEmail ? EmailSplit.split(liveFull).mine : liveFull
            let liveNS = liveMine as NSString
            guard NSMaxRange(issue.range) <= liveNS.length,
                  liveNS.substring(with: issue.range) == issue.original else {
                Log.info("review", "inline fix aborted: text shifted under range")
                refreshReviewState(pid: pid, template: target, keepDrawerOpen: keepDrawerOpen)
                return
            }

            guard ContextCapture.select(issue.range, pid: pid, exact: true),
                  await TextIO.type(replacement, expectedPID: pid) else {
                Log.error("review", "inline fix failed to select/type '\(issue.original)' -> '\(replacement)'")
                reviewDrawer.model.isApplying = false
                return
            }

            lastOriginalText = originalMine
            lastUndoSnapshot = UndoSnapshot(
                pid: pid,
                bundleID: target.bundleID,
                isEmail: target.isEmail,
                originalMine: originalMine,
                appliedMine: appliedMine,
                singleEdit: (newRange: newRange, originalWord: issue.original),
                windowFrame: target.windowFrame
            )
            status?.menu = menu()
            Log.info("review", "inline fix applied: '\(issue.original)' -> '\(replacement)'")

            try? await Task.sleep(for: .milliseconds(80))
            let remaining = refreshReviewState(pid: pid, template: target, keepDrawerOpen: keepDrawerOpen)
            if !keepDrawerOpen || remaining.isEmpty {
                if keepDrawerOpen { reviewDrawer.hide(restoreFocus: true) }
                let pair = ChangeDiff.Pair(before: issue.original, after: replacement)
                showAppliedToast(changes: [pair], stripped: false, windowFrame: target.windowFrame, pid: pid, canUndo: true)
            } else {
                reviewDrawer.refocus()
            }
        }
    }

    private func applyBatchIssues(_ issues: [WritingIssue], target: WritingTargetSnapshot) {
        let safe = issues
            .filter { $0.primarySuggestion != nil }
            .sorted { $0.range.location > $1.range.location }
        guard !safe.isEmpty else { return }

        reviewDrawer.hide(restoreFocus: false)
        button.hidePopover()
        let pid = target.pid
        let originalMine = target.mine
        let appliedMine = WritingRules.applyFixes(safe, to: originalMine)
        let changes = ChangeDiff.pairs(original: originalMine, revised: appliedMine)

        Task {
            NSRunningApplication(processIdentifier: pid)?.activate()
            try? await Task.sleep(for: .milliseconds(120))

            guard TextIO.verifyFrontmost(pid, action: "batch-fix"),
                  let liveFull = ContextCapture.focusedValue(pid: pid) else { return }
            let liveMine = target.isEmail ? EmailSplit.split(liveFull).mine : liveFull
            guard liveMine == originalMine else {
                Log.info("review", "batch fix aborted: draft changed before apply")
                button.forceRecheck()
                return
            }

            var done = 0
            for issue in safe {
                guard let fix = issue.primarySuggestion else { continue }
                guard TextIO.verifyFrontmost(pid, action: "batch-edit"),
                      ContextCapture.select(issue.range, pid: pid, exact: true),
                      await TextIO.type(fix, expectedPID: pid) else { break }
                done += 1
            }

            lastOriginalText = originalMine
            lastUndoSnapshot = UndoSnapshot(
                pid: pid,
                bundleID: target.bundleID,
                isEmail: target.isEmail,
                originalMine: originalMine,
                appliedMine: appliedMine,
                singleEdit: nil,
                windowFrame: target.windowFrame
            )
            status?.menu = menu()
            Log.info("review", "batch fix applied: \(done)/\(safe.count) safe issues in \(target.bundleID)")
            try? await Task.sleep(for: .milliseconds(80))
            button.forceRecheck()
            if !changes.isEmpty {
                showAppliedToast(changes: changes, stripped: false, windowFrame: target.windowFrame, pid: pid, canUndo: true)
            }
        }
    }

    private func dismissIssue(_ issue: WritingIssue) {
        PersonalDictionary.shared.dismissForSession(issue)
        refreshLiveIssues(closeWhenClear: true)
    }

    private func addIssueWordToDictionary(_ issue: WritingIssue) {
        PersonalDictionary.shared.add(issue.original)
        refreshLiveIssues(closeWhenClear: true)
    }

    /// Re-checks the text under review (drawer + orb) after the dictionary or the dismissed suggestions changed.
    private func refreshLiveIssues(closeWhenClear: Bool) {
        guard let target = reviewTarget ?? button.activeTarget else { button.forceRecheck(); return }
        let remaining = refreshReviewState(pid: target.pid, template: target, keepDrawerOpen: reviewDrawer.isVisible)
        if closeWhenClear && reviewDrawer.isVisible && remaining.isEmpty {
            reviewDrawer.hide(restoreFocus: true)
        }
    }

    @discardableResult
    private func refreshReviewState(pid: pid_t, template: WritingTargetSnapshot, keepDrawerOpen: Bool) -> [WritingIssue] {
        button.forceRecheck()
        guard let liveFull = ContextCapture.focusedValue(pid: pid) else {
            if keepDrawerOpen { reviewDrawer.update(issues: []) }
            return []
        }
        let liveMine = template.isEmail ? EmailSplit.split(liveFull).mine : liveFull
        let tag = NSSpellChecker.uniqueSpellDocumentTag()
        defer { NSSpellChecker.shared.closeSpellDocument(withTag: tag) }
        let updated = WritingChecker.check(liveMine, caretLocation: nil, tag: tag)
        reviewTarget = WritingTargetSnapshot(
            pid: pid,
            bundleID: template.bundleID,
            appName: template.appName,
            isEmail: template.isEmail,
            mine: liveMine,
            fullText: liveFull,
            windowFrame: template.windowFrame
        )
        if keepDrawerOpen {
            reviewDrawer.update(issues: updated)
        }
        return updated
    }

    /// True one-click atomic Undo: restores pre-edit text directly in-place (preserving rich formatting via
    /// word-level edits whenever possible, falling back cleanly to mine-range paste or clipboard copy).
    private func performUndo() {
        guard let snap = lastUndoSnapshot else {
            menuCopyOriginal()
            return
        }
        let pid = snap.pid
        Task {
            NSRunningApplication(processIdentifier: pid)?.activate()
            try? await Task.sleep(for: .milliseconds(120))

            guard TextIO.verifyFrontmost(pid, action: "undo"),
                  let liveFull = ContextCapture.focusedValue(pid: pid) else {
                fallbackUndoToClipboard(snap)
                return
            }

            // Fast Path A: single-word inline edit undo
            if let single = snap.singleEdit {
                let liveMine = snap.isEmail ? EmailSplit.split(liveFull).mine : liveFull
                let ns = liveMine as NSString
                if NSMaxRange(single.newRange) <= ns.length {
                    let expectedWord = (snap.appliedMine as NSString).substring(with: single.newRange)
                    if ns.substring(with: single.newRange) == expectedWord,
                       ContextCapture.select(single.newRange, pid: pid, exact: true),
                       await TextIO.type(single.originalWord, expectedPID: pid) {
                        finishInPlaceUndo(snap, count: 1)
                        return
                    }
                }
            }

            let emailSplit = snap.isEmail ? EmailSplit.split(liveFull) : nil
            let liveMine = emailSplit?.mine ?? liveFull
            let hasTrailingUntouched = emailSplit.map { !$0.signature.isEmpty || !$0.rest.isEmpty } ?? false
            let liveMineLen = emailSplit?.mineLength ?? (liveMine as NSString).length
            let matchesApplied = liveMine.trimmingCharacters(in: .whitespacesAndNewlines)
                == snap.appliedMine.trimmingCharacters(in: .whitespacesAndNewlines)

            // Fast Path B: word-level in-place reverse diff (preserves bold/links/fonts!)
            if matchesApplied, let wordEdits = InPlaceEdits.edits(original: liveMine, revised: snap.originalMine), !wordEdits.isEmpty {
                var done = 0
                for e in wordEdits {
                    guard TextIO.verifyFrontmost(pid, action: "undo-edit"),
                          ContextCapture.select(e.range, pid: pid, exact: true),
                          await TextIO.type(e.replacement, expectedPID: pid) else { break }
                    done += 1
                }
                if done == wordEdits.count {
                    finishInPlaceUndo(snap, count: done)
                    return
                }
            }

            // Fallback Path C: replace only `mine` (leaving signature & quoted thread untouched)
            if matchesApplied {
                let selectAll = !hasTrailingUntouched
                if !selectAll {
                    let range = NSRange(location: 0, length: liveMineLen)
                    guard ContextCapture.select(range, pid: pid) else {
                        fallbackUndoToClipboard(snap)
                        return
                    }
                }
                let ok = await TextIO.paste(snap.originalMine, selectAll: selectAll, html: nil, expectedPID: pid)
                if ok {
                    finishInPlaceUndo(snap, count: 0)
                    return
                }
            }

            // Safety Fallback D: draft already diverged — never clobber new typing, copy original safely
            fallbackUndoToClipboard(snap)
        }
    }

    private func finishInPlaceUndo(_ snap: UndoSnapshot, count: Int) {
        lastUndoSnapshot = nil
        JobCenter.shared.edited(undone: true)
        status?.menu = menu()
        Log.info("undo", "restored pre-edit text in-place in \(snap.bundleID)\(count > 0 ? " (\(count) word edit(s))" : "")")
        button.forceRecheck()
        changeToast.show(
            title: "Reverted changes",
            subtitle: "Previous text restored in place",
            changes: [],
            anchorPill: button.currentFrame,
            windowFrame: snap.windowFrame,
            targetPID: snap.pid,
            canUndo: false
        )
    }

    private func fallbackUndoToClipboard(_ snap: UndoSnapshot) {
        TextIO.setClipboard(snap.originalMine)
        Log.info("undo", "draft diverged or unfocused; copied original text (\(snap.originalMine.count) chars) to clipboard")
        changeToast.show(
            title: "Original copied to clipboard",
            subtitle: "Text changed since edit · Press ⌘V to restore",
            changes: [],
            anchorPill: button.currentFrame,
            windowFrame: snap.windowFrame,
            targetPID: snap.pid,
            canUndo: false
        )
    }

    private func abortPasteToClipboard(text: String, html: String?, ready: UUID? = nil, reason: String) {
        resolveReady(ready, "Not pasted (the app or text changed): result copied to the clipboard")
        let pb = NSPasteboard.general
        pb.clearContents()
        if let html { pb.setString(html, forType: .html) }
        pb.setString(text, forType: .string)
        model.mode = .message(reason, error: true)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    private func copyResult() {
        guard case .result(let fullText, _, _, _, let fullHTML, let r) = model.mode else { return }
        consumePreview()
        let (text, html, _) = effectiveResult(text: fullText, html: fullHTML ?? r?.html, replace: r)
        let pb = NSPasteboard.general
        pb.clearContents()
        if let html { pb.setString(html, forType: .html) }
        pb.setString(text, forType: .string)
        resolveReady(readyJobID, "Copied to the clipboard")
        runID &+= 1
        let myRunID = runID
        model.mode = .message("Copied to the clipboard.", error: false)
        runTask?.cancel()
        runTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, self.runID == myRunID else { return }
            self.hide()
        }
    }

    /// Briefly hides the panel and activates the target app for keystroke copy, then brings Lens + spinner right back.
    private func withTargetFocused(_ body: @MainActor () async -> Void) async {
        busyHidden = true
        panel.orderOut(nil)
        NSRunningApplication(processIdentifier: model.ctx.pid)?.activate()
        do {
            try await Task.sleep(for: .milliseconds(120))
            await body()
        } catch {
            busyHidden = false
            return
        }
        busyHidden = false
        guard !Task.isCancelled else { return }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    // MARK: menu bar

    /// Crisp 18×18 template iris/aperture glyph matching the floating Lens orb (adapts to light/dark macOS menu bar).
    private static func lensMenuBarIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let outer = NSBezierPath(ovalIn: NSRect(x: 2.25, y: 2.25, width: 13.5, height: 13.5))
            outer.lineWidth = 1.6
            outer.stroke()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: 9, y: 9), radius: 4.1, startAngle: 25, endAngle: 145, clockwise: false)
            arc.lineWidth = 1.3
            arc.lineCapStyle = .round
            arc.stroke()
            NSBezierPath(ovalIn: NSRect(x: 7.3, y: 7.3, width: 3.4, height: 3.4)).fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Lens"
        return img
    }

    private func setupStatusItem() {
        let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        s.button?.image = Self.lensMenuBarIcon()
        let m = NSMenu()
        m.delegate = self
        populate(menu: m)
        s.menu = m
        status = s
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        populate(menu: menu)
    }

    private func menu() -> NSMenu {
        let m = NSMenu()
        m.delegate = self
        populate(menu: m)
        return m
    }

    /// Minimal, cohesive top menu bar (Raycast principle): health (only if broken), Open Lens, Screenshot, Activity,
    /// Preferences ▸ (all settings/history submenus tucked cleanly inside), Reload Settings, Quit.
    /// Zero front-app AI / Grammar / SCP action spam at the top level — all actions live in Hyper+S.
    private func populate(menu m: NSMenu) {
        m.removeAllItems()
        let jobs = JobCenter.shared
        let running = jobs.backgroundActive
        let unseen = jobs.store.records.filter { $0.state.isFinished && !$0.seen && $0.kind != .edit && !$0.foreground }
        let shownRunning = min(running.count, 3)
        let shownUnseen = min(unseen.count, 3 - shownRunning)

        func endGroup() { if let last = m.items.last, !last.isSeparatorItem { m.addItem(.separator()) } }
        addHealth(to: m); endGroup()
        addOpenLens(to: m); addScreenshot(to: m); endGroup()
        addActivity(to: m, running: running, unseen: unseen, shownRunning: shownRunning, shownUnseen: shownUnseen); endGroup()
        addSubmenus(to: m)
        addItem("Reload Settings", #selector(menuReload), to: m, key: "r", symbol: "arrow.clockwise")
        endGroup()
        addItem("Quit Lens", #selector(menuQuit), to: m, key: "q")
    }

    /// Which front-app actions group C shows (Lens itself in front counts as `.other`).
    private enum FrontKind {
        case email, webex, terminal, finder, chat, other
        init(bundleID: String?) {
            guard let id = bundleID else { self = .other; return }
            if (DefaultActions.mailAppIDs + DefaultActions.browserIDs).contains(id) { self = .email }
            else if id == "Cisco-Systems.Spark" { self = .webex }
            else if DefaultActions.terminalIDs.contains(id) { self = .terminal }
            else if id == "com.apple.finder" { self = .finder }
            else if GrammarFast.isOffered(bundleID: id) { self = .chat }   // Slack, Teams, Notes, TextEdit, Messages
            else { self = .other }
        }
        /// group C rows: email 6, Webex 3, terminal 3 (the SCP lines + Grammar Fast…), Finder 1 (SCP Local → Remote…), chat apps 1 (Grammar Fast…)
        var actionRows: Int {
            switch self {
            case .email: 6
            case .webex: 3
            case .terminal: 3
            case .finder, .chat: 1
            case .other: 0
            }
        }
    }

    @discardableResult
    private func addItem(_ title: String, _ sel: Selector?, to m: NSMenu, key: String = "", symbol: String? = nil,
                         checked: Bool = false, object: Any? = nil, tip: String? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        i.state = checked ? .on : .off
        i.representedObject = object
        i.toolTip = tip
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        if sel == nil { i.isEnabled = false }
        m.addItem(i)
        return i
    }

    @discardableResult
    private func addSubmenu(_ title: String, to m: NSMenu, symbol: String? = nil, build: (NSMenu) -> Void) -> NSMenuItem {
        let sub = NSMenu()
        build(sub)
        let item = addItem(title, nil, to: m, symbol: symbol)
        item.isEnabled = true
        item.submenu = sub
        return item
    }

    /// `text` cut to `max` characters with a trailing `…` when longer.
    private static func clip(_ text: String, _ max: Int) -> String {
        text.count > max ? String(text.prefix(max - 1)) + "…" : text
    }

    private var healthRowCount: Int {
        (Permissions.accessibility ? 0 : 1) + hotkeyErrors.count + (model.config.errors.isEmpty ? 0 : 1)
            + (model.config.grammarBadge && button.isCheckingPaused ? 1 : 0)
    }

    /// Group A: only what is broken or paused; every row is clickable.
    private func addHealth(to m: NSMenu) {
        let warn = "exclamationmark.triangle"
        if !Permissions.accessibility {
            addItem("Allow Accessibility Access…", #selector(menuPermissions), to: m, symbol: warn)
        }
        for e in hotkeyErrors {   // each failing key on its own line
            addItem("Hotkey Not Registered: \(e.slot)", #selector(menuEdit), to: m, symbol: warn, tip: e.message)
        }
        let errors = model.config.errors
        if errors.count == 1 {
            addItem("Settings Error: \(Self.clip(errors[0], 33))", #selector(menuEdit), to: m, symbol: warn, tip: errors[0])
        } else if errors.count > 1 {
            addSubmenu("\(errors.count) Settings Errors", to: m, symbol: warn) { sub in
                for e in errors.prefix(5) { addItem(Self.clip(e, 60), nil, to: sub, tip: e) }
                sub.addItem(.separator())
                addItem("Open Settings…", #selector(menuEdit), to: sub)
            }
        }
        if model.config.grammarBadge, let until = button.checkingPausedUntil {
            let f = DateFormatter()
            f.timeStyle = .short
            f.dateStyle = .none
            addItem("Live Checking Paused Until \(f.string(from: until)) — Resume", #selector(menuResumeChecking), to: m, symbol: "pause.circle")
        }
    }

    /// Group B: Open Lens with the global hotkey right-aligned.
    private func addOpenLens(to m: NSMenu) {
        guard let hotkey = model.config.hotkeys.spec(.palette) else {   // Hyper+S: opens on the last-run tab
            addItem("Open Lens", #selector(menuShow), to: m, symbol: "sparkle.magnifyingglass")
            return
        }
        guard let ke = HotkeyFormat.keyEquivalent(hotkey) else {
            addItem("Open Lens (\(HotkeyFormat.display(hotkey)))", #selector(menuShow), to: m, symbol: "sparkle.magnifyingglass")
            return
        }
        let i = addItem("Open Lens", #selector(menuShow), to: m, key: ke.key, symbol: "sparkle.magnifyingglass")
        i.keyEquivalentModifierMask = NSEvent.ModifierFlags(rawValue: ke.mods)
    }

    /// Group B: Screenshot with Hyper+X right-aligned (lens-shot).
    private func addScreenshot(to m: NSMenu) {
        guard let spec = model.config.hotkeys.spec(.screenshot), let ke = HotkeyFormat.keyEquivalent(spec) else {
            addItem("Screenshot", #selector(menuScreenshot), to: m, symbol: "camera.viewfinder")
            return
        }
        let i = addItem("Screenshot", #selector(menuScreenshot), to: m, key: ke.key, symbol: "camera.viewfinder")
        i.keyEquivalentModifierMask = NSEvent.ModifierFlags(rawValue: ke.mods)
    }

    /// Group C: actions for the email app / Webex in front, the SCP lines in a terminal / Finder; nothing for other apps.
    private func addFrontApp(to m: NSMenu, kind: FrontKind, name: String, header: Bool, appleFM: Bool = true, review: Int = 0) {
        guard kind != .other else { return }
        if header { m.addItem(.sectionHeader(title: name)) }
        if kind == .terminal || kind == .finder {   // the palette's rows, in the menu's Title Case
            if kind == .terminal { addItem(SCPDirection.download.menuTitle, #selector(menuSCPDownload), to: m, symbol: "arrow.down.doc") }
            addItem(SCPDirection.upload.menuTitle, #selector(menuSCPUpload), to: m, symbol: "arrow.up.doc")
            if kind == .terminal { addItem(GrammarFast.menuTitle, #selector(menuGrammarFast), to: m, symbol: "wand.and.sparkles") }
            return
        }
        if kind == .chat {
            addItem(GrammarFast.menuTitle, #selector(menuGrammarFast), to: m, symbol: "wand.and.sparkles")
            return
        }
        if review > 0 {   // the palette's row 1, in the menu's Title Case
            addItem("Review \(review) Issue\(review == 1 ? "" : "s")…", #selector(menuOpenReview), to: m, symbol: "text.badge.checkmark")
        }
        let fm = LocalAI.status(config: model.config)
        let haiku = Executor.isHaikuAvailable
        let haikuTip = haiku ? nil : "mdgen / rex not installed on PATH"
        if appleFM {
            addItem("Fix Grammar & Spelling · Apple FM" + (fm.isUsable ? "" : " — Unavailable"),
                    fm.isUsable ? #selector(menuQuickFixGrammar) : nil, to: m, symbol: "checkmark.circle", tip: fm.isUsable ? nil : fm.summary)
        }
        addItem("Fix & Polish Writing · Haiku" + (haiku ? "" : " — Not Set Up"),
                haiku ? #selector(menuQuickRewrite) : nil, to: m, symbol: "sparkles", tip: haikuTip)
        addItem(GrammarFast.menuTitle, #selector(menuGrammarFast), to: m, symbol: "wand.and.sparkles")
        guard kind == .email else { return }
        addItem("Draft Reply from Notes · Haiku" + (haiku ? "" : " — Not Set Up"),
                haiku ? #selector(menuQuickDraftReply) : nil, to: m, symbol: "arrowshape.turn.up.left", tip: haikuTip)
        addItem("Paste Markdown as Formatted Email", #selector(menuQuickPasteMarkdown), to: m, symbol: "doc.richtext")
        addItem("Strip Formatting", #selector(menuQuickStripFormatting), to: m, symbol: "eraser")
    }

    /// Group D: undo / diff for the last in-place edit.
    private func addLastEdit(to m: NSMenu) {
        addItem("Undo Last Edit", lastUndoSnapshot != nil ? #selector(menuUndoInPlace) : nil, to: m, key: "z", symbol: "arrow.uturn.backward")
        addItem("Show Last Diff Card", lastToastInfo != nil ? #selector(menuShowLastDiff) : nil, to: m, symbol: "list.bullet.rectangle")
    }

    /// Group E: `Activity…`, or running jobs (click = show, ⌥-click = cancel) and unseen results.
    private func addActivity(to m: NSMenu, running: [JobRecord], unseen: [JobRecord], shownRunning: Int, shownUnseen: Int) {
        if running.isEmpty && unseen.isEmpty {
            addItem("Activity…", #selector(menuActivity), to: m, key: "y")
            return
        }
        if shownRunning + shownUnseen > 0 { m.addItem(.sectionHeader(title: "Activity")) }
        for r in running.prefix(shownRunning) {
            let p = r.progress?.summary ?? ""
            let show = addItem(JobTitles.clip(r.title, p.isEmpty ? 48 : 40) + (p.isEmpty ? "" : " · \(p)"), #selector(menuShowJob(_:)), to: m,
                               symbol: "arrow.triangle.2.circlepath", object: r.id)
            show.keyEquivalentModifierMask = []
            let cancel = addItem("Cancel \(r.title)", #selector(menuCancelJob(_:)), to: m, symbol: "xmark.circle", object: r.id)
            cancel.keyEquivalent = ""
            cancel.keyEquivalentModifierMask = [.option]
            cancel.isAlternate = true
        }
        for r in unseen.prefix(shownUnseen) {
            let symbol = r.state == .done ? "checkmark.circle" : r.state == .ready ? "circle.inset.filled" : "xmark.octagon"
            addItem(JobTitles.clip(r.title, 48), #selector(menuShowJob(_:)), to: m, symbol: symbol, object: r.id, tip: r.message)
        }
        let more = running.count + unseen.count - shownRunning - shownUnseen
        addItem(more > 0 ? "Show All Activity (\(more) More)…" : "Show All Activity…", #selector(menuActivity), to: m, key: "y")
    }

    /// Single top-level `Preferences ▸` submenu keeping all configuration & history neatly tucked away.
    private func addSubmenus(to m: NSMenu) {
        addSubmenu("Preferences", to: m, symbol: "gearshape") { prefs in
            addSubmenu("Settings & Files", to: prefs, build: buildSettingsFiles)
            addSubmenu("Writing & AI", to: prefs, build: buildWritingAI)
            addSubmenu("Floating Orb", to: prefs) { sub in
                sub.addItem(.sectionHeader(title: "Show Floating Orb In"))
                for a in AppButton.apps {
                    addItem(a.name, #selector(menuButtonApp(_:)), to: sub, checked: AppButton.isOn(a.id), object: a.id)
                }
            }
            prefs.addItem(.separator())
            addSubmenu("Folders & Paths", to: prefs, build: buildDirectories)
            addSubmenu("File Sets", to: prefs, build: buildFileSets)
            addSubmenu("Recent History", to: prefs, build: buildRecentHistory)
        }
    }

    private func buildWritingAI(_ sub: NSMenu) {
        sub.addItem(.sectionHeader(title: "Live Checking"))
        addLiveChecking(to: sub)
        sub.addItem(.sectionHeader(title: "Engines"))
        addItem("Use Apple Intelligence (On-Device)", #selector(menuToggleAppleAI), to: sub, checked: model.config.appleAI)
        let fm = LocalAI.status(config: model.config)
        addItem("Apple FM: \(Self.shortStatus(fm))", nil, to: sub, tip: fm.summary)
        let missing = ["mdgen", "rex"].filter { ($0 == "rex" ? Executor.findRex() : Executor.findExecutable($0)) == nil }
        let haiku = Executor.isHaikuAvailable
        addItem("Haiku: \(haiku ? "Ready" : "Not Set Up")", nil, to: sub,
                tip: haiku || missing.isEmpty ? nil : "Missing: \(missing.joined(separator: ", "))")
        sub.addItem(.sectionHeader(title: "Dictionary"))
        let dict = PersonalDictionary.shared
        addItem("Personal Dictionary… (\(dict.words.count) Words)", #selector(menuOpenDictionary), to: sub)
        addItem("Add Word to Dictionary…", #selector(menuAddDictionaryWord), to: sub)
        addResetDismissed(to: sub)
    }

    /// Live Grammar Checking (checkmark), then Pause for 1 Hour / Resume Live Checking.
    private func addLiveChecking(to m: NSMenu) {
        let liveOn = model.config.grammarBadge
        addItem("Live Grammar Checking", #selector(menuToggleLiveChecking), to: m, checked: liveOn)
        if button.isCheckingPaused {
            addItem("Resume Live Checking", #selector(menuResumeChecking), to: m)
        } else {
            addItem("Pause for 1 Hour", liveOn ? #selector(menuPauseChecking) : nil, to: m)
        }
    }

    /// Only when something was dismissed: never a greyed-out row.
    private func addResetDismissed(to m: NSMenu) {
        let dismissed = PersonalDictionary.shared.sessionDismissedCount
        guard dismissed > 0 else { return }
        addItem("Reset Dismissed Suggestions (\(dismissed))", #selector(menuClearDismissals), to: m)
    }

    private static func shortStatus(_ s: LocalAI.Status) -> String {
        switch s {
        case .available: "Ready"
        case .disabledByConfig: "Off"
        case .unavailable: "Unavailable"
        }
    }

    /// Pinned, frequent and ssh.ini folders (click: reveal / list files; ⌥: pin or unpin), recent files (click: copy
    /// path), then the actions that add folders. Empty sections are left out; nothing greyed out.
    private func buildDirectories(_ sub: NSMenu) {
        addDirectorySections(to: sub, folderLimit: 8, fileLimit: 8)
        sub.addItem(.separator())
        addFolderManagement(to: sub)
        addClearDirectories(to: sub)
    }

    /// The non-empty folder/file sections, or one "No saved folders yet" line when all are empty.
    private func addDirectorySections(to sub: NSMenu, folderLimit: Int, fileLimit: Int) {
        let history = History.shared
        let pinned = Array(history.pinnedDirectories.prefix(folderLimit))
        let frequent = history.frequentDirectories(limit: folderLimit)
        let configured = Array(history.savedRemoteDirectories().filter { !$0.pinned && $0.count == 0 }.prefix(folderLimit))
        let files = Array(history.recentFiles.prefix(fileLimit))
        if pinned.isEmpty && frequent.isEmpty && configured.isEmpty && files.isEmpty {
            addItem("No saved folders yet", nil, to: sub, tip: "Pin one below, or upload/download a file and it shows here")
            return
        }
        if !pinned.isEmpty {
            sub.addItem(.sectionHeader(title: "Pinned Folders"))
            for d in pinned { addDirectory(d, to: sub) }
        }
        if !frequent.isEmpty {
            sub.addItem(.sectionHeader(title: "Frequent & Recent Folders"))
            for d in frequent { addDirectory(d, to: sub) }
        }
        if !configured.isEmpty {
            sub.addItem(.sectionHeader(title: "Server Folders (ssh.ini)"))
            for d in configured { addDirectory(d, to: sub) }
        }
        if !files.isEmpty {
            sub.addItem(.sectionHeader(title: "Recent File Paths"))
            for f in files { addRecentFile(f, to: sub) }
        }
    }

    private func addRecentFile(_ f: RecentFileEntry, to sub: NSMenu) {
        let item: NSMenuItem
        switch f.kind {
        case .local:
            let d = PathDisplay(f.path)
            item = addItem(Self.clip(d.name, 48), #selector(menuCopyRecentPath(_:)), to: sub, object: f.path,
                           tip: "\(f.path)\nClick to copy the full path")
            item.subtitle = d.directory.isEmpty ? nil : d.directory
        case .remote(let host):
            let d = PathDisplay(f.path, home: "")
            item = addItem(Self.clip(d.name, 48), #selector(menuCopyRecentPath(_:)), to: sub, object: f.path,
                           tip: "\(host):\(f.path)\nClick to copy the full path")
            item.subtitle = "\(host):\(TransferPaths.remoteParent(f.path))"
        }
    }

    /// Pin Local Folder…, Pin Server Folder…, Edit Servers & Folders… (menu bar Directories & Paths ▸).
    private func addFolderManagement(to m: NSMenu) {
        addItem("Pin Local Folder…", #selector(menuPinLocalFolder), to: m, symbol: "pin", tip: "Choose a folder on this Mac")
        addItem("Pin Server Folder…", #selector(menuPinServerFolder), to: m, symbol: "server.rack",
                tip: "A folder on an ssh host, listed for “Download from saved folder…”")
        addServersINI(to: m)
    }

    /// The one name for ssh.ini everywhere (UI audit F13): menu bar, ⚙, Settings & Files ▸.
    private func addServersINI(to m: NSMenu) {
        addItem("Edit Servers & Folders…", #selector(menuServersINI), to: m, tip: "~/external/lens/ssh.ini")
    }

    /// Clear rows only when there is something to clear (preceded by a separator then).
    private func addClearDirectories(to m: NSMenu) {
        let history = History.shared
        let hasRecent = !history.frequentDirectories(limit: 1).isEmpty || !history.recentFiles.isEmpty || !history.store.remoteTransfers.isEmpty
        let hasPinned = !history.pinnedDirectories.isEmpty
        guard hasRecent || hasPinned else { return }
        m.addItem(.separator())
        if hasRecent {
            addItem("Clear Recent Folders & Paths", #selector(menuClearRecentDirectories), to: m, tip: "Pinned folders are kept")
        }
        if hasPinned { addItem("Clear Pinned Folders", #selector(menuClearPinnedDirectories), to: m) }
    }

    /// One folder row plus its ⌥ alternate (Pin / Unpin). Local: click reveals it in Finder; remote: click lists its files.
    private func addDirectory(_ d: DirectoryEntry, to sub: NSMenu) {
        let label: String, subtitle: String?, full: String, action: Selector?
        var note: String?
        switch d.kind {
        case .local:
            let p = PathDisplay(d.path)
            label = p.name
            subtitle = p.directory.isEmpty ? nil : p.directory
            full = d.path
            let exists = FileManager.default.fileExists(atPath: d.path)
            action = exists ? #selector(menuRevealDirectory(_:)) : nil
            if !exists { note = "Folder no longer exists" }
        case .remote(let host):
            let p = PathDisplay(d.path, home: "")
            label = "\(host) · \(p.name)"
            subtitle = p.full == p.name ? nil : p.full
            full = "\(host):\(d.path)"
            action = #selector(menuDownloadFromDirectory(_:))
        }
        let usage = d.count > 0 ? "Used \(d.count) time\(d.count == 1 ? "" : "s")" : nil
        let fromHistory = d.pinned || d.count > 0   // false: a folder only listed in ssh.ini (nothing to pin)
        let hint = !fromHistory ? "From ssh.ini" : d.pinned ? "Hold ⌥ to unpin" : "Hold ⌥ to pin"
        let tip = [full, note, [usage, hint].compactMap { $0 }.joined(separator: " · ")].compactMap { $0 }.joined(separator: "\n")
        let row = addItem(Self.clip(label, 48), action, to: sub, object: d, tip: tip)
        row.subtitle = subtitle
        row.keyEquivalentModifierMask = []
        guard fromHistory else { return }
        let alt = addItem("\(d.pinned ? "Unpin" : "Pin") \(Self.clip(label, 44))", #selector(menuTogglePin(_:)), to: sub, object: d, tip: full)
        alt.keyEquivalent = ""
        alt.keyEquivalentModifierMask = [.option]
        alt.isAlternate = true
    }

    /// Pre-edit text, rewrite instructions (click: copy), servers (click: list files); only non-empty parts.
    private func buildRecentHistory(_ sub: NSMenu) {
        let history = History.shared
        let rewrites = history.rewriteSuggestions()
        let hosts = history.recentHosts()
        if lastOriginalText != nil { addItem("Copy Last Pre-Edit Text", #selector(menuCopyOriginal), to: sub) }
        if !rewrites.isEmpty {
            sub.addItem(.sectionHeader(title: "Rewrite Instructions"))
            for r in rewrites.prefix(5) {
                addItem(Self.clip(r, 48), #selector(menuCopyRecentText(_:)), to: sub, object: r, tip: "Click to copy")
            }
        }
        if !hosts.isEmpty {
            sub.addItem(.sectionHeader(title: "Servers"))
            for h in hosts.prefix(5) {
                let dirs = history.dirSuggestions(for: h).prefix(2).joined(separator: ", ")
                let line = dirs.isEmpty ? h : "\(h) — \(dirs)"
                addItem(Self.clip(line, 48), #selector(menuListServer(_:)), to: sub, object: h, tip: "Click to list files on \(h)")
            }
        }
        if lastOriginalText == nil && rewrites.isEmpty && hosts.isEmpty {
            addItem("No recent history yet", nil, to: sub)
        }
        guard !rewrites.isEmpty || !hosts.isEmpty else { return }
        sub.addItem(.separator())
        addItem("Clear Recent History", #selector(menuClearHistory), to: sub)
    }


    private func buildSettingsFiles(_ sub: NSMenu) {
        addSettingsFile(to: sub)
        sub.addItem(.separator())
        addServersINI(to: sub)
        addItem("Edit SSH Config…", #selector(menuSSHConfig), to: sub, tip: "~/.ssh/config")
        sub.addItem(.separator())
        if Permissions.accessibility {
            addItem("Accessibility: Allowed", nil, to: sub)
        } else {
            addItem("Allow Accessibility Access…", #selector(menuPermissions), to: sub)
        }
        addItem("Keyboard Shortcuts…", #selector(menuKeys), to: sub, tip: "Every Lens key (\(model.config.hotkeys.spec(.keys).map(HotkeyFormat.display) ?? "Hyper+/ is off"))")
        addItem("Open Log", #selector(menuLog), to: sub, tip: Log.url.path)
        if ProcessInfo.processInfo.environment["LENS_DEV"] == "1" {
            sub.addItem(.sectionHeader(title: "Developer"))
            addItem("Show Over Front App in 3 s", #selector(menuShowDelayed), to: sub)
        }
        sub.addItem(.separator())
        addItem("Version \(AppVersion.display)", #selector(menuCopyRecentText(_:)), to: sub, object: AppVersion.display,
                tip: "Click to copy")
    }

    private func addSettingsFile(to m: NSMenu) {
        addItem("Open Settings…", #selector(menuEdit), to: m, key: ",", tip: "~/external/lens/settings.toml")
        addItem("Reload Settings", #selector(menuReload), to: m, key: "r")
    }

    // MARK: ⚙ action settings (Palette and Review drawer headers)

    /// Active ⚙ scope for the palette header: dedicated panels (Grammar fast…, SSH & SCP) own their own settings.
    private func paletteSettingsScope() -> ActionSettingsScope {
        let isGrammar: Bool = { if case .grammarFast = model.mode { return true }; return false }()
        let isSSHOrSCP: Bool = {
            switch model.mode {
            case .sshForm, .scpLine: return true
            default: return false
            }
        }()
        return ActionSettingsScope.forPaletteMode(isGrammar: isGrammar, isSSHOrSCP: isSSHOrSCP,
                                                  bundleID: model.ctx.bundleID, url: model.ctx.url)
    }

    /// The ⚙ menu for the active panel or frontmost app, at the mouse; the palette and the drawer stay open while it is up.
    private func showActionSettingsMenu(_ scope: ActionSettingsScope, at point: NSPoint? = nil) {
        let m = NSMenu()
        switch scope {
        case .scp: buildFolderSettings(m)
        case .writing: buildWritingSettings(m, email: panel.isVisible ? DefaultActions.isEmailContext(bundleID: model.ctx.bundleID, url: model.ctx.url)
                                                                       : reviewDrawer.isVisible ? (reviewTarget?.isEmail ?? false) : false)
        case .grammar: buildGrammarSettings(m)
        case .general: addSettingsFile(to: m); addServersINI(to: m)   // ssh.ini in every app's ⚙ (owner, 2026-12-11)
        }
        if m.items.last?.isSeparatorItem == false { m.addItem(.separator()) }
        addItem("Keyboard Shortcuts…", #selector(menuKeysHere), to: m, symbol: "keyboard", tip: "The keys of this step (⌘/); Hyper+/ lists every key")
        whilePresenting { _ = m.popUp(positioning: nil, at: point ?? NSEvent.mouseLocation, in: nil) }
        // a pin, a clear or an ssh.ini edit can add or remove "Download from saved folder…"
        syncSavedRemoteDirs()
    }

    /// Terminal / Finder: the settings behind this app's rows only (UI audit F13): servers & folders, ssh config, sets.
    /// No history copies: recent / pinned folders live in the menu bar's Directories & Paths ▸.
    private func buildFolderSettings(_ m: NSMenu) {
        addServersINI(to: m)
        addItem("Edit SSH Config…", #selector(menuSSHConfig), to: m, tip: "~/.ssh/config")
        addFileSetsShortcut(to: m)
    }

    /// File Sets ▸ (menu bar): every set (click opens it in the File Sets window, with its count and missing files),
    /// then the window itself and Undo of a delete in its 30 s. Empty: one line on how to make a set.
    private func buildFileSets(_ sub: NSMenu) {
        let lib = FileSetLibrary.shared
        lib.reload()
        if lib.sets.isEmpty {
            addItem("No file sets yet", nil, to: sub, tip: "In a terminal: ⇪ space › Mark files on screen…  ·  In Finder: Add selected files to a set…")
        }
        for s in lib.sets.prefix(10) {   // most recently used first
            let missing = s.items.filter { !FileSetLibrary.exists($0) }.count
            let noun = FileSetMenu.noun(s.items, plural: s.items.count != 1).lowercased()   // folders are items, not files
            // each set: open it, or upload it (the palette's Server → Folder steps, a subfolder named after the set)
            let item = addSubmenu(s.name, to: sub, symbol: "folder") { m in
                _ = addItem("Open in File Sets Window", #selector(menuOpenFileSet(_:)), to: m, object: s.name, tip: "Drag files out · ⌫ removes from the set · zip")
                _ = addItem("Upload to Server…", #selector(menuUploadFileSet(_:)), to: m, symbol: "arrow.up.doc", object: s.name,
                        tip: "Server, then folder (a subfolder “\(s.name)” is offered); missing files are left out")
            }
            item.subtitle = "\(s.items.count) \(noun)" + (missing > 0 ? " · \(missing) missing" : "")
        }
        sub.addItem(.separator())
        addFileSetsShortcut(to: sub)
        if lib.canUndoDelete, let name = lib.lastDeleted?.set.name {
            addItem("Undo Delete “\(name)”", #selector(menuUndoDeleteFileSet), to: sub)
        }
    }

    /// Opens the File Sets window (menu bar File Sets ▸ and the Terminal / Finder ⚙ menu).
    private func addFileSetsShortcut(to m: NSMenu) {
        addItem("Open File Sets…", #selector(menuOpenFileSet(_:)), to: m, tip: "Drag files out · ⌫ removes from a set · zip")
    }

    @objc private func menuOpenFileSet(_ sender: NSMenuItem) {
        if panel.isVisible { hide(restoreFocus: false) }
        FileSetWindow.shared.show(set: sender.representedObject as? String)
    }

    @objc private func menuUploadFileSet(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let set = FileSetLibrary.shared.set(named: name) else { return }
        startUpload(set.items, from: "files of \(name)")
    }

    @objc private func menuUndoDeleteFileSet() {
        let name = FileSetLibrary.shared.lastDeleted?.set.name
        FileSetLibrary.shared.undoDelete()
        if FileSetWindow.shared.isVisible { FileSetWindow.shared.show(set: name) }
    }

    /// Grammar fast… panel ⚙ menu: strictly grammar/writing controls (never SSH config, ssh.ini, or File Sets).
    private func buildGrammarSettings(_ m: NSMenu) {
        addItem(model.grammarShowPrompt ? "Hide Prompt Markdown" : "Show Prompt Markdown",
                #selector(menuToggleGrammarPrompt), to: m, key: "p", symbol: "doc.text",
                tip: "View the active engine's optimized prompt inside this window")
        addItem("Edit Grammar Prompt…", #selector(menuEditGrammarPrompt), to: m, symbol: "pencil",
                tip: GrammarAgent.folder.appendingPathComponent("CLAUDE.md").path)
        m.addItem(.separator())
        addItem("Use Apple Intelligence (On-Device)", #selector(menuToggleAppleAI), to: m, checked: model.config.appleAI)
        let words = PersonalDictionary.shared.sortedWords
        let dict = addSubmenu("Personal Dictionary", to: m) { sub in
            addItem("Add Word…", #selector(menuAddDictionaryWord), to: sub)
            addItem("Edit dictionary.txt…", #selector(menuOpenDictionary), to: sub, tip: PersonalDictionary.fileURL.path)
            guard !words.isEmpty else { return }
            sub.addItem(.separator())
            sub.addItem(.sectionHeader(title: "Saved Words — Click to Remove"))
            for w in words.prefix(20) { addItem(Self.clip(w, 40), #selector(menuRemoveDictionaryWord(_:)), to: sub, object: w) }
        }
        dict.subtitle = words.isEmpty ? nil : "\(words.count) word\(words.count == 1 ? "" : "s")"
        if !model.grammarHistory.entries.isEmpty {
            m.addItem(.separator())
            addItem("Clear Grammar History", #selector(menuClearGrammarHistory), to: m, symbol: "trash",
                    tip: "Remove all \(model.grammarHistory.entries.count) saved polish\(model.grammarHistory.entries.count == 1 ? "" : "es")")
        }
        m.addItem(.separator())
        addItem("Open Settings…", #selector(menuEdit), to: m, tip: "~/external/lens/settings.toml")
    }

    @objc private func menuToggleGrammarPrompt() {
        model.grammarShowPrompt.toggle()
        Log.info("grammar", "prompt: \(model.grammarShowPrompt ? "shown" : "hidden") (\(model.grammarEngine.title))")
    }

    @objc func menuEditGrammarPrompt() {
        GrammarAgent.install()
        closeSurfaces()
        NSWorkspace.shared.open(GrammarAgent.folder.appendingPathComponent("CLAUDE.md"))
    }

    @objc func menuClearGrammarHistory() {
        model.grammarHistory = GrammarHistory()
        model.grammarHistory.save()
        model.grammarCurrentEntry = nil
        Log.info("grammar", "history cleared")
    }

    /// Review drawer, email and Webex: personal dictionary, dismissed suggestions, live checking, engine; in email also
    /// File Sets (its row 1 is Attach a file set…).
    private func buildWritingSettings(_ m: NSMenu, email: Bool) {
        let words = PersonalDictionary.shared.sortedWords
        if GrammarFast.isOffered(bundleID: model.ctx.bundleID) {
            addItem(GrammarFast.menuTitle, #selector(menuGrammarFast), to: m, symbol: "wand.and.sparkles", tip: "Paste a block; Haiku, Sonnet or Apple FM polishes it in the window; ⌃C copies the result")
            m.addItem(.separator())
        }
        let dict = addSubmenu("Personal Dictionary", to: m) { sub in
            addItem("Add Word…", #selector(menuAddDictionaryWord), to: sub)
            addItem("Edit dictionary.txt…", #selector(menuOpenDictionary), to: sub, tip: PersonalDictionary.fileURL.path)
            guard !words.isEmpty else { return }
            sub.addItem(.separator())
            sub.addItem(.sectionHeader(title: "Saved Words — Click to Remove"))
            for w in words.prefix(20) { addItem(Self.clip(w, 40), #selector(menuRemoveDictionaryWord(_:)), to: sub, object: w) }
        }
        dict.subtitle = words.isEmpty ? nil : "\(words.count) word\(words.count == 1 ? "" : "s")"
        addResetDismissed(to: m)
        m.addItem(.separator())
        addLiveChecking(to: m)
        addItem("Use Apple Intelligence (On-Device)", #selector(menuToggleAppleAI), to: m, checked: model.config.appleAI)
        m.addItem(.separator())
        if email || DefaultActions.browserIDs.contains(model.ctx.bundleID) { addFileSetsShortcut(to: m) }
        addItem("Open Settings…", #selector(menuEdit), to: m, tip: "~/external/lens/settings.toml")
        addServersINI(to: m)   // ssh.ini in every app's ⚙ (owner, 2026-12-11)
    }

    /// Runs a menu or alert of Lens's own over the palette / drawer: losing key doesn't close them, their keys pause.
    func whilePresenting(_ body: () -> Void) {
        let outer = isPresentingMenu
        isPresentingMenu = true
        reviewDrawer.isPresentingMenu = true
        defer {
            isPresentingMenu = outer
            reviewDrawer.isPresentingMenu = outer
        }
        body()
    }

    /// Before a file opens in its editor from the ⚙ menu: close the palette and the drawer, leaving focus to the editor.
    private func closeSurfaces() {
        if panel.isVisible { hide(restoreFocus: false) }
        reviewDrawer.hide(restoreFocus: false)
    }

    /// After a Lens alert / open panel: give the drawer or the palette its focus back.
    private func refocusSurfacesAfterModal() {
        if reviewDrawer.isVisible {
            reviewDrawer.refocus()
        } else if panel.isVisible {
            ignoreResignUntil = Date().addingTimeInterval(0.3)
            panel.makeKeyAndOrderFront(nil)
        }
    }

    /// A pin can add "Download from saved folder…" to the open palette.
    private func syncSavedRemoteDirs() {
        let saved = History.shared.hasSavedRemoteDirs
        if panel.isVisible, model.ctx.hasSavedRemoteDirs != saved { model.ctx.hasSavedRemoteDirs = saved }
    }

    @objc private func menuPinLocalFolder() {
        let open = NSOpenPanel()
        open.canChooseDirectories = true
        open.canChooseFiles = false
        open.allowsMultipleSelection = false
        open.prompt = "Pin"
        open.message = "Choose a folder to pin in Folders & Paths"
        open.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)   // above the panels
        var response = NSApplication.ModalResponse.cancel
        whilePresenting {
            NSApp.activate(ignoringOtherApps: true)
            response = open.runModal()
        }
        refocusSurfacesAfterModal()
        guard response == .OK, let url = open.url else { return }
        History.shared.pinLocalDirectory(url.path)
        Log.info("history", "pinned local folder \(url.path)")
    }

    @objc private func menuPinServerFolder() {
        let alert = NSAlert()
        alert.messageText = "Pin Server Folder"
        alert.informativeText = "Lists it under Folders & Paths and in “Download from saved folder…”."
        alert.addButton(withTitle: "Pin")
        alert.addButton(withTitle: "Cancel")
        let hostBox = NSComboBox(frame: NSRect(x: 0, y: 0, width: 280, height: 26))
        hostBox.placeholderString = "Host (from ~/.ssh/config or ssh.ini)"
        hostBox.completes = true
        hostBox.addItems(withObjectValues: History.shared.sshHosts())
        if hostBox.numberOfItems > 0 { hostBox.selectItem(at: 0) }
        let pathField = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        pathField.placeholderString = "/srv/media or ~/projects"
        let stack = NSStackView(views: [hostBox, pathField])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 280, height: 58)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = hostBox.numberOfItems > 0 ? pathField : hostBox
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)   // above the panels
        var response = NSApplication.ModalResponse.cancel
        whilePresenting {
            NSApp.activate(ignoringOtherApps: true)
            response = alert.runModal()
        }
        refocusSurfacesAfterModal()
        let host = hostBox.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let path = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard response == .alertFirstButtonReturn, !host.isEmpty else { return }
        History.shared.pinRemoteDirectory(host: host, path: path.isEmpty ? "~" : path)
        Log.info("history", "pinned server folder \(host):\(path.isEmpty ? "~" : path)")
        syncSavedRemoteDirs()
    }

    @objc private func menuCopyRecentText(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        TextIO.setClipboard(text)
        Log.info("copy", "copied menu text (\(text.count) chars)")
    }

    @objc private func menuListServer(_ sender: NSMenuItem) {
        guard let host = sender.representedObject as? String else { return }
        openRemoteDownload(host: host, directory: History.shared.dirSuggestions(for: host).first ?? "~")
    }

    @objc private func menuAddDictionaryWord() {
        let alert = NSAlert()
        alert.messageText = "Add to Personal Dictionary"
        alert.informativeText = "Lens and the spell checker stop flagging this word."
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Word"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)   // above the panels
        var response = NSApplication.ModalResponse.cancel
        whilePresenting {
            NSApp.activate(ignoringOtherApps: true)
            response = alert.runModal()
        }
        refocusSurfacesAfterModal()
        let word = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard response == .alertFirstButtonReturn, !word.isEmpty else { return }
        PersonalDictionary.shared.add(word)
        refreshLiveIssues(closeWhenClear: false)
    }
    @objc private func menuRemoveDictionaryWord(_ sender: NSMenuItem) {
        guard let word = sender.representedObject as? String else { return }
        PersonalDictionary.shared.remove(word)
        refreshLiveIssues(closeWhenClear: false)
    }

    @objc private func menuQuickFixGrammar() { runActionDirectly(ids: ["fix-grammar-email", "webex-fix-grammar"], fallbackTitle: "Fix spelling & grammar") }
    @objc private func menuQuickRewrite() { runActionDirectly(ids: ["rewrite-email", "webex-rewrite"], fallbackTitle: "Polish or rewrite…") }
    @objc private func menuGrammarFast() { runActionDirectly(ids: [GrammarFast.actionID], fallbackTitle: GrammarFast.title, hint: "It works in email, chat, notes, browser and terminal windows.") }
    @objc private func menuQuickDraftReply() { runActionDirectly(ids: ["draft-reply"], fallbackTitle: "Draft reply from notes") }
    @objc private func menuQuickStripFormatting() { runActionDirectly(ids: ["strip-formatting"], fallbackTitle: "Strip formatting") }
    @objc private func menuQuickPasteMarkdown() { runActionDirectly(ids: ["paste-md-outlook"], fallbackTitle: "Paste Markdown as formatted email") }
    @objc private func menuSCPDownload() {
        runActionDirectly(ids: ["terminal-scp-down"], fallbackTitle: SCPDirection.download.title,
                          hint: "It needs an ssh pane, or server folders Lens knows (ssh.ini or an earlier copy).")
    }
    @objc private func menuSCPUpload() {
        runActionDirectly(ids: ["terminal-scp-up"], fallbackTitle: SCPDirection.upload.title,
                          hint: "It needs files on screen in a local terminal pane, or files selected in Finder.")
    }

    @objc private func menuToggleLiveChecking() {
        Config.setLiveChecking(!model.config.grammarBadge)
        Log.info("config", "live grammar checking set to \(model.config.grammarBadge)")
    }
    @objc private func menuPauseChecking() { button.pauseChecking(minutes: 60) }
    @objc private func menuResumeChecking() { button.resumeChecking() }
    @objc private func menuToggleAppleAI() {
        Config.setAppleAI(!model.config.appleAI)
        Log.info("config", "apple_ai set to \(model.config.appleAI)")
    }
    @objc private func menuShowLastDiff() {
        guard let info = lastToastInfo else { return }
        changeToast.show(
            title: info.title, subtitle: info.subtitle, changes: info.changes,
            anchorPill: button.currentFrame, windowFrame: info.windowFrame, targetPID: info.pid, canUndo: info.canUndo
        )
    }
    @objc private func menuClearHistory() {
        History.shared.clear()
        Log.info("history", "cleared recent history")
    }

    @objc private func menuRevealDirectory(_ sender: NSMenuItem) {
        guard let d = sender.representedObject as? DirectoryEntry else { return }
        closeSurfaces()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: d.path)])
    }
    @objc private func menuDownloadFromDirectory(_ sender: NSMenuItem) {
        guard let d = sender.representedObject as? DirectoryEntry, let host = d.kind.host else { return }
        openRemoteDownload(host: host, directory: d.path)
    }
    @objc private func menuTogglePin(_ sender: NSMenuItem) {
        guard let d = sender.representedObject as? DirectoryEntry else { return }
        History.shared.togglePin(id: d.id)
        Log.info("history", "\(d.pinned ? "unpinned" : "pinned") \(d.id)")
    }
    @objc private func menuCopyRecentPath(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        TextIO.setClipboard(path)
        Log.info("copy", "copied absolute path: \(path)")
    }
    @objc private func menuClearRecentDirectories() {
        History.shared.clearRecentDirectoriesAndPaths()
        Log.info("history", "cleared recent directories and file paths (pinned kept)")
    }
    @objc private func menuClearPinnedDirectories() {
        History.shared.clearPinnedDirectories()
        Log.info("history", "cleared pinned directories")
    }

    /// Menu: show or hide the Lens button in one app.
    @objc private func menuButtonApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        AppButton.set(id, !AppButton.isOn(id))
    }

    @objc private func menuActivity() { showActivity(nil) }
    @objc private func menuCancelJob(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { JobCenter.shared.cancel(id) }
    }
    @objc private func menuShowJob(_ sender: NSMenuItem) { showActivity(sender.representedObject as? UUID) }
    @objc private func menuScreenshot() { sendToShotHelper(.screenshot([]), what: "screenshot") }
    @objc private func menuShow() { toggle(pill: .tools) }
    @objc private func menuShowDelayed() {
        Task { try? await Task.sleep(for: .seconds(3)); toggle() }
    }
    @objc private func menuOpenDictionary() { closeSurfaces(); PersonalDictionary.shared.openFile() }
    @objc private func menuClearDismissals() {
        PersonalDictionary.shared.clearSessionDismissals()
        refreshLiveIssues(closeWhenClear: false)
    }
    @objc private func menuUndoInPlace() { performUndo() }
    @objc private func menuCopyOriginal() {
        guard let orig = lastOriginalText else { return }
        TextIO.setClipboard(orig)
        Log.info("undo", "copied pre-edit text (\(orig.count) chars) to clipboard")
    }
    @objc func menuEdit() { closeSurfaces(); Config.ensureFile(); NSWorkspace.shared.open(Config.url) }
    @objc private func menuReload() { reload() }
    @objc func menuServersINI() { closeSurfaces(); History.openServersINI() }
    @objc func menuSSHConfig() { closeSurfaces(); History.openSSHConfigFile() }
    @objc private func menuPermissions() { Permissions.request(openPane: true) }
    @objc private func menuLog() { NSWorkspace.shared.open(Log.url) }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
