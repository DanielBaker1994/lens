import AppKit
import LensCore
import SwiftUI

/// The resident agent: hotkey → capture context → popup → run action → (preview → paste back).
@MainActor
final class LensApp: NSObject, NSApplicationDelegate {
    static let showNotification = Notification.Name("dev.danielbaker.lens.show")
    /// Test hook (only when launched with LENS_DEV=1): `Lens dev-run ID [--accept]` runs a row as if picked.
    static let devRunNotification = Notification.Name("dev.danielbaker.lens.dev-run")
    /// Test hook: `Lens dev-accept` presses Replace on the preview that is showing.
    static let devAcceptNotification = Notification.Name("dev.danielbaker.lens.dev-accept")
    /// Test hook: `Lens dev-choose TEXT` picks the option containing TEXT, or answers the ask step with TEXT.
    static let devChooseNotification = Notification.Name("dev.danielbaker.lens.dev-choose")
    static let permissionsNotification = Notification.Name("dev.danielbaker.lens.permissions")

    private let panel = LensPanel()
    private let model = PaletteModel()
    private var status: NSStatusItem?
    private var keyMonitor: Any?
    private var hotkeyError: String?
    private var runTask: Task<Void, Never>?
    private var runID: UInt64 = 0
    /// Previous modes + queries for step-by-step Esc navigation (list → pick → pick2 → ask).
    private var navStack: [(mode: PaletteModel.Mode, query: String)] = []
    /// Pre-edit text saved before the most recent accepted replace, for one-click Undo recovery.
    private var lastOriginalText: String?
    /// While Lens itself posts ⌘A/⌘C/⌘V the panel is hidden on purpose: don't treat that as "closed".
    private var busyHidden = false
    private let grammar = GrammarBadge()
    private let button = AppButton()

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)
        Log.info("app", "start \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev") ax=\(Permissions.accessibility) screen=\(Permissions.screenRecording)")
        let host = NSHostingView(rootView: PaletteView(
            model: model,
            run: { [weak self] in self?.run($0) },
            choose: { [weak self] in self?.choose($0) },
            accept: { [weak self] in self?.accept() },
            copy: { [weak self] in self?.copyResult() },
            requestPermissions: { [weak self] in self?.requestPermissionsFromUI() }
        ))
        panel.contentView = host
        model.onLayout = { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.panel.resize(to: LensPanel.size(for: self.model, window: self.model.ctx.windowFrame))
        }
        panel.onResignKey = { [weak self] in
            guard let self, !self.busyHidden, self.panel.isVisible else { return }
            if case .running = self.model.mode { return }   // keep a running action visible
            self.hide()
        }
        reload()
        setupStatusItem()
        grammar.isSuppressed = { [weak self] in self?.panel.isVisible ?? false }
        grammar.onFix = { [weak self] in self?.fixGrammarNow() }
        if model.config.grammarBadge { grammar.start() }
        Executor.backgroundTransfers = true
        Transfers.shared.onChange = { [weak self] in
            guard let self else { return }
            self.status?.menu = self.menu()
            let busy = !Transfers.shared.running.isEmpty
            self.status?.button?.image = NSImage(systemSymbolName: busy ? "arrow.up.arrow.down.circle" : "viewfinder", accessibilityDescription: "Lens")
        }
        button.isSuppressed = { [weak self] in self?.panel.isVisible ?? false }
        button.onClick = { [weak self] in self?.toggle() }
        button.start()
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
                MainActor.assumeIsolated { if case .result(_, _, _, _, _?) = self?.model.mode { self?.accept() } }
            }
            DistributedNotificationCenter.default().addObserver(forName: Self.devChooseNotification, object: nil, queue: .main) { [weak self] n in
                let text = n.userInfo?["text"] as? String ?? ""
                MainActor.assumeIsolated { self?.devChoose(text) }
            }
            Log.info("dev", "dev-run hook on (LENS_DEV=1)")
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.permissionsNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { Permissions.request(openPane: true); self?.status?.menu = self?.menu() }
        }
        // missing grant at launch: raise macOS prompts for both missing permissions without yanking System Settings
        if !Permissions.accessibility || !Permissions.screenRecording { Permissions.request(openPane: false) }
    }

    private func reload() {
        model.config = Config.load()
        Log.info("config", "\(model.config.actions.count) actions from defaults + \(Config.url.path)\(model.config.errors.isEmpty ? "" : ", \(model.config.errors.count) errors")")
        Hotkey.unregisterAll()
        do {
            try Hotkey.register(model.config.hotkey) { [weak self] in self?.toggle() }
            hotkeyError = nil
            Log.info("hotkey", "registered \(model.config.hotkey)")
        } catch {
            hotkeyError = "\(error)"
            Log.error("hotkey", "\(error)")
        }
        if model.config.grammarBadge { grammar.start() } else { grammar.stop() }
        status?.menu = menu()
    }

    // MARK: show / hide

    func toggle() {
        if panel.isVisible { hide(); return }
        model.ctx = ContextCapture.capture(config: model.config)
        model.query = ""
        model.selected = 0
        model.mode = .list
        navStack.removeAll()
        Log.info("show", "\(model.ctx.summary)\(model.ctx.capabilities.isEmpty ? "" : " [\(model.ctx.capabilities.joined(separator: ","))]") → \(model.items.map(\.action.id).joined(separator: " "))")
        model.focusTick += 1
        panel.place(window: model.ctx.windowFrame, size: LensPanel.size(for: model, window: model.ctx.windowFrame))
        // Lens becomes the active app while the popup is up (some apps, e.g. Webex, take the keyboard back from a
        // floating panel otherwise); hide() hands focus back to the app you were in
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        if model.config.ocr, model.ctx.axTrusted, model.ctx.entities.isEmpty, Permissions.screenRecording {
            ocrUnderMouse()
        }
    }

    /// Test hook: open the popup over the app in front, run row `id`, and with `accept` press Replace when the result is in.
    private func devRun(_ id: String, accept auto: Bool, input: String? = nil) {
        if !panel.isVisible { toggle() }
        guard let item = model.items.first(where: { $0.action.id == id }) else {
            Log.error("dev", "dev-run \(id): not offered here (\(model.items.map(\.action.id).joined(separator: " ")))")
            return hide()
        }
        Log.info("dev", "dev-run \(id) accept=\(auto)\(input.map { " input=\($0)" } ?? "")")
        if let input {
            proceed(item, pick: nil, pick2: nil, input: input)
        } else {
            run(item)
        }
        guard auto, item.action.preview else { return }   // no-preview rows paste by themselves
        Task { @MainActor in
            for _ in 0..<240 {   // up to 60 s for the agent
                try? await Task.sleep(for: .milliseconds(250))
                if case .result(_, _, _, _, let r) = model.mode {
                    Log.info("dev", "dev-run \(id): result in, replace=\(r != nil)")
                    let pastedItself = r.map { item.action.instantUnlessReply && $0.untouched == 0 && $0.range == nil } ?? false
                    if r != nil && !pastedItself { accept() }
                    return
                }
                if case .message(let m, _) = model.mode { Log.info("dev", "dev-run \(id): message: \(m)"); return }
            }
            Log.error("dev", "dev-run \(id): no result after 60 s")
        }
    }

    /// Test hook: pick the option whose title contains `text`, or submit `text` to the ask step.
    private func devChoose(_ text: String) {
        switch model.mode {
        case .pick(_, let options, _):
            guard let o = options.first(where: { $0.title.localizedCaseInsensitiveContains(text) }) else {
                return Log.error("dev", "dev-choose \(text): no such option")
            }
            Log.info("dev", "dev-choose \(o.title)")
            choose(o)
        case .ask(let item, let p1, let p2, _):
            Log.info("dev", "dev-choose ask: \(text)")
            model.query = text
            proceed(item, pick: p1, pick2: p2, input: text)
        default:
            Log.error("dev", "dev-choose \(text): nothing to choose")
        }
    }

    private func hide(restoreFocus: Bool = true) {
        runID &+= 1
        runTask?.cancel()
        runTask = nil
        navStack.removeAll()
        let wasVisible = panel.isVisible
        panel.orderOut(nil)
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        if restoreFocus, wasVisible, NSApp.isActive, !ServersWindowOpen.any, !Viewer.shared.isVisible {
            NSRunningApplication(processIdentifier: model.ctx.pid)?.activate()
        }
    }

    private func stepBack() {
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

    private func ocrUnderMouse() {
        let point = ContextCapture.mousePoint()
        model.ocrRunning = true
        Task {   // never leave the spinner up: Vision's first run can take a while to load its model
            try? await Task.sleep(for: .seconds(3))
            model.ocrRunning = false
        }
        Task {
            defer { model.ocrRunning = false }
            do {
                guard let text = try await OCR.linesNear(point), panel.isVisible else { return }
                var ctx = model.ctx
                if Entities.detect(text).isEmpty && ctx.underMouse != nil { return }   // AX text beats entity-less OCR
                ctx.underMouse = text
                ctx.underMouseSource = "ocr"
                ctx.refreshEntities()
                model.ctx = ctx
            } catch {
                Log.error("ocr", "\(error)")
            }
        }
    }

    // MARK: keys

    private func installKeyMonitor() {
        if keyMonitor != nil { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let code = e.keyCode, cmd = e.modifierFlags.contains(.command), chars = e.charactersIgnoringModifiers ?? ""
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.panel.isKeyWindow else { return false }
                return self.handle(code: code, cmd: cmd, chars: chars)
            }
            return consumed ? nil : e
        }
    }

    private func handle(code: UInt16, cmd: Bool, chars: String) -> Bool {
        switch model.mode {
        case .list:
            switch code {
            case 53: hide(); return true                                   // esc
            case 125: model.move(1); return true                           // down
            case 126: model.move(-1); return true                          // up
            case 36, 76:                                                   // return
                let items = model.items
                if items.indices.contains(model.selected) { run(items[model.selected]) }
                return true
            default: return false
            }
        case .result(_, _, _, _, let replace):
            if code == 53 { stepBack(); return true }
            if code == 36 || code == 76 { if replace != nil { accept() }; return true }
            if cmd && chars == "c" { copyResult(); return true }
            return false
        case .running:
            if code == 53 {
                stepBack()
                return true
            }
            return true
        case .pick:
            switch code {
            case 53: stepBack(); return true
            case 125: model.move(1); return true
            case 126: model.move(-1); return true
            case 36, 76:
                let o = model.pickOptions
                if o.indices.contains(model.selected), o[model.selected].value != PickSources.errorMarker {
                    choose(o[model.selected])
                }
                return true
            default: return false
            }
        case .ask(let item, let pick, let pick2, _):
            if code == 53 { stepBack(); return true }
            if code == 36 || code == 76 {
                let entered = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
                if entered.isEmpty && item.action.askDefault.isEmpty && !item.action.askOptional { return true }   // Rewrite: ⏎ alone = polish
                navStack.append((model.mode, model.query))
                proceed(item, pick: pick, pick2: pick2, input: entered)
                return true
            }
            return false
        case .message:
            if code == 53 || code == 36 { stepBack(); return true }
            return false
        }
    }

    // MARK: actions

    /// First step: pick if set, else ask if set, otherwise straight on.
    private func run(_ item: PaletteItem) {
        if let spec = item.action.pick {
            navStack.append((model.mode, model.query))
            loadPick(item, spec: spec, first: nil)
        } else if let prompt = item.action.ask {
            navStack.append((model.mode, model.query))
            model.mode = .ask(item, nil, nil, prompt)
            model.query = item.action.askDefault
            model.focusTick += 1
        } else {
            proceed(item, pick: nil, pick2: nil, input: nil)
        }
    }

    private func loadPick(_ item: PaletteItem, spec: String, first: PickOption?) {
        runTask?.cancel()
        runID &+= 1
        let myRunID = runID
        model.mode = .running("Loading \(first == nil ? "choices" : first!.title)…")
        runTask = Task {
            do {
                let options = try await PickSources.options(spec, config: model.config, pick: first)
                guard !Task.isCancelled, self.runID == myRunID else { return }
                Log.info("pick", "\(item.action.id) \(spec.split(separator: " ").first ?? ""): \(options.count) choices")
                model.query = ""
                model.mode = .pick(item, options, first: first)
                model.selected = 0
                model.focusTick += 1
            } catch {
                guard !Task.isCancelled, self.runID == myRunID else { return }
                Log.error("pick", "\(item.action.id): \(error)")
                model.mode = .message("\(error)", error: true)
                _ = handleWebexAuthFailureIfNeeded(error)
            }
        }
    }

    /// A chosen row: the next pick, the ask step, or run.
    private func choose(_ option: PickOption) {
        guard case .pick(let item, _, let first) = model.mode else { return }
        if option.value == PickSources.errorMarker { return }
        if option.value == PickSources.manageServers.value {
            hide(restoreFocus: false)
            ServersWindow.shared.show()
            return
        }
        if first == nil, let spec2 = item.action.pick2 {
            navStack.append((model.mode, model.query))
            return loadPick(item, spec: spec2, first: option)
        }
        let (p1, p2) = first == nil ? (option, nil) : (first!, option)
        if let prompt = item.action.ask {
            navStack.append((model.mode, model.query))
            model.mode = .ask(item, p1, p2, prompt)
            model.query = item.action.askDefault
            model.focusTick += 1
        } else {
            navStack.append((model.mode, model.query))
            proceed(item, pick: p1, pick2: p2, input: nil)
        }
    }

    /// The badge's click: open the popup with progress, then show the diff preview for fix-grammar.
    private func fixGrammarNow() {
        guard !panel.isVisible else { return }
        model.ctx = ContextCapture.capture(mouse: false, config: model.config)
        guard let item = ActionMatcher.items(model.config.actions, for: model.ctx).first(where: { $0.action.id.hasPrefix("fix-grammar") }) else {
            Log.error("grammar", "no fix-grammar action fits \(model.ctx.bundleID)")
            return
        }
        Log.info("grammar", "badge clicked in \(model.ctx.bundleID)")
        navStack.removeAll()
        model.query = ""
        model.selected = 0
        model.mode = .running("Fix spelling and grammar")
        panel.place(window: model.ctx.windowFrame, size: LensPanel.size(for: model, window: model.ctx.windowFrame))
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        proceed(item, pick: nil, pick2: nil, input: nil)
    }

    private func proceed(_ item: PaletteItem, pick: PickOption?, pick2: PickOption?, input: String?) {
        runTask?.cancel()
        runID &+= 1
        let myRunID = runID
        let ctx = model.ctx
        let a = item.action
        model.mode = .running(item.title)
        runTask = Task {
            let out = await Executor.perform(
                item, ctx: ctx, config: model.config, pick: pick, pick2: pick2, input: input,
                withTargetFocused: { body in await self.withTargetFocused(body) }
            )
            guard !Task.isCancelled, self.runID == myRunID else { return }
            switch out {
            case .done(let msg):
                let switchesApp = Self.switchesApp(a)
                if let msg, !msg.isEmpty, a.output != .none || Self.showsDoneMessage(a) {
                    model.mode = .message(msg, error: false)
                    if !panel.isVisible {
                        if switchesApp { panel.orderFrontRegardless() } else { panel.makeKeyAndOrderFront(nil) }
                    }
                    do { try await Task.sleep(for: .milliseconds(1200)) } catch { return }
                    guard !Task.isCancelled, self.runID == myRunID else { return }
                }
                hide(restoreFocus: !switchesApp)
            case .result(let text, let note, let original, let html, let replace):
                model.mode = .result(text: text, note: note, original: original, html: html, replace: replace)
                if let r = replace, !a.preview || (a.instantUnlessReply && r.untouched == 0 && r.range == nil) { accept(); return }
                // Always focus the preview so a single ⏎ replaces immediately.
                NSApp.activate()
                panel.makeKeyAndOrderFront(nil)
                installKeyMonitor()
            case .failed(let msg):
                model.mode = .message(msg, error: true)
                if !Webex.connected {
                    model.ctx.capabilities.removeAll { $0 == "webex" }
                    status?.menu = menu()
                    if msg.contains("401") || msg.lowercased().contains("expired") {
                        hide(restoreFocus: false)
                        WebexConnectWindow.shared.show()
                        return
                    }
                }
                NSApp.activate()
                panel.makeKeyAndOrderFront(nil)
                installKeyMonitor()
            }
        }
    }

    private static func showsDoneMessage(_ action: Action) -> Bool {
        ["lens:webex-attach", "lens:webex-attach-here", "lens:webex-code", "lens:outlook-attach"].contains(action.run)
    }

    private static func switchesApp(_ action: Action) -> Bool {
        let r = action.run
        if ["lens:webex-attach", "lens:webex-attach-here", "lens:webex-code", "lens:outlook-attach", "lens:webex-download", "lens:webex-connect"].contains(r) {
            return true
        }
        return r.hasPrefix("open ") || r.contains("; open ")
    }

    @discardableResult
    private func handleWebexAuthFailureIfNeeded(_ error: Error) -> Bool {
        guard !Webex.connected else { return false }
        model.ctx.capabilities.removeAll { $0 == "webex" }
        status?.menu = menu()
        if "\(error)".contains("401") || "\(error)".lowercased().contains("expired") {
            hide(restoreFocus: false)
            WebexConnectWindow.shared.show()
            return true
        }
        return false
    }

    private func accept() {
        guard case .result(let text, _, _, let resultHTML, let r?) = model.mode else { return }
        let html = resultHTML ?? r.html
        let pid = model.ctx.pid
        let app = model.ctx.bundleID
        let appName = model.ctx.appName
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
                abortPasteToClipboard(text: text, html: html, reason: reason)
                return
            }

            // 1b. Grammar fix: change only the words that changed (select each, type the fix), last first
            if let edits = r.edits, !edits.isEmpty {
                lastOriginalText = r.original
                status?.menu = menu()
                var done = 0
                for e in edits {
                    guard TextIO.verifyFrontmost(pid, action: "edit"), ContextCapture.select(e.range, pid: pid, exact: true) else { break }
                    guard await TextIO.type(e.replacement, expectedPID: pid) else { break }
                    done += 1
                }
                if done == edits.count {
                    Log.info("paste", "done in \(app): \(done) word edits in place")
                } else {
                    Log.error("paste", "\(done) of \(edits.count) word edits applied in \(app); full fix left on the clipboard")
                    abortPasteToClipboard(text: text, html: nil,
                                          reason: "Fixed \(done) of \(edits.count) in \(appName); Lens couldn't select the rest, so it stopped. The fully fixed text is on the clipboard (⌘V).")
                }
                return
            }

            // 2. Select only the user's message if this is a reply thread
            if let range = r.range {
                guard ContextCapture.select(range, pid: pid) else {
                    Log.error("paste", "could not select only your message in \(app); result left on the clipboard")
                    abortPasteToClipboard(text: text, html: html,
                                          reason: "\(appName) didn't let Lens select just your message, so nothing was pasted (the quoted thread is safe). The fixed text is on the clipboard: select your part and press ⌘V.")
                    return
                }
            }

            // 2b. Pasting over a selection: put that exact selection back first (activating apps can drop it)
            if !r.insertAtCursor, r.range == nil, !r.selectAll {
                guard ContextCapture.restoreSelection(r.selectionRange, expect: r.original, pid: pid) else {
                    Log.error("paste", "selection in \(app) could not be restored (range \(r.selectionRange.map { "\($0)" } ?? "unknown")); result left on the clipboard")
                    abortPasteToClipboard(text: text, html: html,
                                          reason: "Not replaced: \(appName) lost your selection, so Lens left your text alone. The fixed text is on the clipboard: select the text and press ⌘V.")
                    return
                }
            }

            // 3. Save pre-edit text for Undo recovery, then paste
            if !r.original.isEmpty {
                lastOriginalText = r.original
                status?.menu = menu()
            }
            let pasted = await TextIO.paste(text, selectAll: r.selectAll, html: html, expectedPID: pid)
            guard pasted else {
                abortPasteToClipboard(text: text, html: html,
                                      reason: "\(appName) lost focus right before pasting, so nothing was pasted. The result is on the clipboard (⌘V).")
                return
            }
            Log.info("paste", "done in \(app)")
        }
    }

    private func abortPasteToClipboard(text: String, html: String?, reason: String) {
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
        guard case .result(let text, _, _, let html, let r) = model.mode else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        if let html = html ?? r?.html { pb.setString(html, forType: .html) }
        pb.setString(text, forType: .string)
        model.mode = .message("Copied to the clipboard.", error: false)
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

    private func setupStatusItem() {
        let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        s.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Lens")
        s.menu = menu()
        status = s
    }

    private func menu() -> NSMenu {
        let m = NSMenu()
        func add(_ title: String, _ sel: Selector?, key: String = "") {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            i.target = self
            if sel == nil { i.isEnabled = false }
            m.addItem(i)
        }
        add("Show Lens (\(model.config.hotkey))", #selector(menuShow))
        if let e = hotkeyError { add("Hotkey: \(e)", nil) }
        for e in model.config.errors.prefix(5) { add("Config: \(e)", nil) }
        if Executor.findExecutable("mdgen") == nil { add("Missing: mdgen (needed for email/Webex polish)", nil) }
        if Executor.findExecutable("herdr") == nil { add("Missing: herdr (needed for mdgen polish)", nil) }
        add("Show over the app in front in 3 s", #selector(menuShowDelayed))
        if lastOriginalText != nil {
            add("Copy last pre-edit text (Undo)", #selector(menuCopyOriginal))
        }
        let sub = NSMenu()
        for a in AppButton.apps {
            let i = NSMenuItem(title: a.name, action: #selector(menuButtonApp(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = a.id
            i.state = AppButton.isOn(a.id) ? .on : .off
            sub.addItem(i)
        }
        let b = NSMenuItem(title: "Lens button in", action: nil, keyEquivalent: "")
        b.submenu = sub
        m.addItem(b)
        let t = Transfers.shared
        if !t.running.isEmpty || !t.finished.isEmpty {
            m.addItem(.separator())
            for r in t.running {
                let i = NSMenuItem(title: "\(r.title)  (\(t.elapsed(r)))  · Cancel", action: #selector(menuCancelTransfer(_:)), keyEquivalent: "")
                i.target = self
                i.representedObject = r.id
                m.addItem(i)
            }
            for f in t.finished {
                let i = NSMenuItem(title: "\(f.ok ? "✓" : "✗") \(f.title)", action: f.reveal != nil ? #selector(menuReveal(_:)) : nil, keyEquivalent: "")
                i.target = self
                i.representedObject = f.reveal
                i.toolTip = f.message
                i.isEnabled = f.reveal != nil
                m.addItem(i)
            }
        }
        m.addItem(.separator())
        add("Servers…", #selector(menuServers))
        add(Webex.connected ? "Webex (connected)…" : "Connect Webex…", #selector(menuWebex))
        add("Edit ~/external/lens/settings.toml", #selector(menuEdit))
        add("Reload settings", #selector(menuReload), key: "r")
        add(permissionsTitle, #selector(menuPermissions))
        add("Open log", #selector(menuLog))
        m.addItem(.separator())
        add("Quit Lens", #selector(menuQuit), key: "q")
        return m
    }

    /// Menu: show or hide the Lens button in one app.
    @objc private func menuButtonApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        AppButton.set(id, !AppButton.isOn(id))
        status?.menu = menu()
    }

    private var permissionsTitle: String {
        "Permissions: Accessibility \(Permissions.accessibility ? "✓" : "✗"), Screen Recording \(Permissions.screenRecording ? "✓" : "✗")"
    }

    @objc private func menuCancelTransfer(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { Transfers.shared.cancel(id) }
    }
    @objc private func menuReveal(_ sender: NSMenuItem) {
        if let p = sender.representedObject as? String { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
    }
    @objc private func menuShow() { toggle() }
    @objc private func menuShowDelayed() {
        Task { try? await Task.sleep(for: .seconds(3)); toggle() }
    }
    @objc private func menuCopyOriginal() {
        guard let orig = lastOriginalText else { return }
        TextIO.setClipboard(orig)
        Log.info("undo", "copied pre-edit text (\(orig.count) chars) to clipboard")
    }
    @objc private func menuEdit() { Config.ensureFile(); NSWorkspace.shared.open(Config.url) }
    @objc private func menuReload() { reload() }
    @objc private func menuServers() { ServersWindow.shared.show() }
    @objc private func menuWebex() { WebexConnectWindow.shared.show() }
    @objc private func menuPermissions() { Permissions.request(openPane: true); status?.menu = menu() }
    @objc private func menuLog() { NSWorkspace.shared.open(Log.url) }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
