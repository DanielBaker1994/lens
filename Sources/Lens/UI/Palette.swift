import AppKit
import LensCore
import SwiftUI

/// The popup: a borderless floating panel. Lens activates while the popup is visible (so apps like Webex
/// don't steal keyboard focus) and hands focus back to the previous app on close.
final class LensPanel: LensMovablePanel {
    var onResignKey: (() -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 600, height: 320),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        becomesKeyOnlyIfNeeded = false
    }

    override var contentView: NSView? {
        didSet {
            guard let v = contentView else { return }
            v.wantsLayer = true
            v.layer?.cornerRadius = LensRadius.panel
            v.layer?.masksToBounds = true
            v.layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    /// Set while a drag-out step (`.fileSet`, `.mark`) is up: the content you drop into (Cocoa coordinates) and the
    /// caret's x when known. `resize` then follows `WindowFrameMath.dragOutFrame` instead of the orb anchor.
    var dragOutContent: NSRect?
    var dragOutCaretX: CGFloat?

    /// The screen the popup is centred on: the one with the mouse when it opened (kept for the later steps).
    private var home: NSRect = .zero

    /// A fresh open: centred on the screen that has the mouse (its visibleFrame), however the palette was opened (hotkey or Lens
    /// button). Drag-out steps (mark, file set) still sit beside the drop target, and a popup the owner dragged stays put.
    func place(size: NSSize) {
        markPlaced()
        contentView?.layer?.cornerRadius = LensRadius.panel   // the theme style may have changed since the panel was built
        let mouse = NSEvent.mouseLocation
        home = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
        resize(to: size)
    }

    /// Resize for the next step: stays centred on `home` (unless a drag-out step places it, or the owner dragged it: then it keeps its top-right corner).
    func resize(to size: NSSize) {
        if !userMoved, let c = dragOutContent {
            // a step you drag files out of: beside the field / window you drop into, never over it (UI audit F1)
            let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: c.midX, y: c.midY)) } ?? NSScreen.main
            let f = screen.map { WindowFrameMath.dragOutFrame(size: size, avoiding: c, in: $0.visibleFrame, caretX: dragOutCaretX) }
                ?? NSRect(origin: frame.origin, size: size)
            setFrameProgrammatically(f)
            invalidateShadow()
            return
        }
        if userMoved {
            setFrameProgrammatically(WindowFrameMath.resize(keepingTopRightOf: frame, to: size, in: currentVisibleFrame))
            invalidateShadow()
            return
        }
        let v = home
        var f = NSRect(x: v.midX - size.width / 2, y: v.midY - size.height / 2, width: size.width, height: size.height)
        f.origin.x = max(v.minX + 8, min(f.origin.x, v.maxX - f.width - 8))
        f.origin.y = max(v.minY + 8, min(f.origin.y, v.maxY - f.height - 8))
        setFrameProgrammatically(f)
        invalidateShadow()
    }

    /// The size each mode wants: list fits its rows; preview takes most of the window so a whole reply fits.
    private static let sectionHeaderStepMark: CGFloat = PaletteView.sectionHeaderStep
    /// The list step's one size, on all three tabs: the largest list, Recent with 10 rows (header and strip 120, rows,
    /// the coverage line 24), whatever the row count, filter or empty state.
    static let listSize = NSSize(width: RecentPillState.width, height: 120 + 10 * RecentPillState.rowHeight + 8 + 24)
    /// The one card size for the list tabs AND every Tools / form step (Create File, Format Text, Find Window, SSH, SCP, Grammar fast):
    /// stepping in and out never resizes or moves the window. Drag-out steps (.mark, .fileSet), and results keep their own.
    static let standardSize = listSize
    /// Chrome Tabs & Bookmarks gets its own wider card (two-line rows), clamped to ~92 % of the main screen's visible frame.
    static let chromeSize = NSSize(width: 1040, height: 640)
    @MainActor static func size(for model: PaletteModel, window axFrame: CGRect?) -> NSSize {
        let w: CGFloat = 600, chrome: CGFloat = 120
        switch model.mode {
        case .list, .pick, .ask, .saveTo, .sshForm, .scpLine, .grammarFast, .tool: return standardSize
        default: break
        }
        let row: CGFloat = model.pill.isNumbered ? 37 : 33   // Tools rows carry a number badge
        switch model.mode {
        case .list:
            return listSize   // one size on every pill: switching pills never moves or resizes the window
        case .pick:
            return NSSize(width: w, height: chrome + 20 + CGFloat(max(1, min(model.pickOptions.count, 10))) * row)
        case .ask(_, _, _, _, let suggestions):
            let extra = suggestions.isEmpty ? 0 : min(suggestions.count, 5) * 30 + 26
            return NSSize(width: w, height: CGFloat(190 + extra))
        case .mark:
            // compact beside the terminal's text, at most 60 % of the screen tall (UI audit F1)
            let shown = Array(model.marks.shown.prefix(PaletteView.markVisibleRows))
            let headers = PaletteView.markSections(shown).filter { $0.header != nil }.count
            let rows = CGFloat(max(1, shown.count)) * PaletteView.markRowHeight + CGFloat(headers) * sectionHeaderStepMark
            let cap = (NSScreen.main?.visibleFrame.height ?? 800) * WindowFrameMath.markHeightShare
            return NSSize(width: WindowFrameMath.markWidth, height: min(cap, chrome + 16 + 92 + rows))
        case .saveTo:
            let n = min(model.saveRows.count, 8)
            return NSSize(width: w, height: chrome + 64 + CGFloat(n) * 42 + (model.saveNote == nil ? 0 : 44))
        case .saved:
            return NSSize(width: w, height: 330)
        case .fileSet:
            // compact, at most 8 rows, beside the app you drag into (UI audit F1)
            let n = max(1, min(model.fileSetItems.count, 8))
            return NSSize(width: WindowFrameMath.dragOutWidth, height: chrome + 16 + 62 + CGFloat(n) * PaletteView.fileRowHeight)
        case .sshForm:
            let rows = CGFloat(model.sshSuggestionsVisible ? min(model.sshSuggestions.count, 6) : 0) * 28
            // Server · Panes · Then run (+ Password for a [pam] server); a transfer shows Server + Password only
            return NSSize(width: w, height: chrome + 40 + (model.sshPanelMode == nil ? 0 : PaletteView.panelStripHeight) + (model.ssh.transfer ? 46 : 3 * 46) + (model.sshToggleShown ? 46 : 0) + (model.sshNeedsPassword ? 46 : 0) + rows + (model.ssh.note == nil ? 0 : 30) + (model.sshOpenSession == nil ? 0 : 30))
        case .scpLine:
            // the one step wider than the palette: the whole scp line in one row (approved design A)
            let rows = CGFloat(min(model.scpShown.count, PaletteView.scpListRows))
            let list = model.scp.completion.listOpen ? max(1, rows) * PaletteView.scpRowHeight + 12 : 0
            return NSSize(width: PaletteView.scpLineWidth, height: chrome + 58 + PaletteView.panelStripHeight + list + (model.scp.note == nil ? 0 : 26))
        case .grammarFast:
            return NSSize(width: CGFloat(GrammarFast.boxWidth) + 40, height: chrome + 40 + CGFloat(GrammarFast.boxLines) * 20 + 30)
        case .chrome:
            let v = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
            return NSSize(width: min(chromeSize.width, (v.width * 0.92).rounded()), height: min(chromeSize.height, (v.height * 0.92).rounded()))
        case .tool(let session):
            let c = PasteToolsView.size(for: session)
            return NSSize(width: c.width, height: chrome + c.height)
        case .running: return NSSize(width: w, height: 170)
        case .message: return NSSize(width: w, height: 220)
        case .result:
            guard let f = axFrame else { return NSSize(width: 780, height: 580) }
            return NSSize(width: min(1100, max(660, f.width * 0.85)), height: min(900, max(440, f.height * 0.85)))
        }
    }
}

@MainActor
@Observable
final class PaletteModel {
    enum Mode {
        case list
        case running(String)
        case result(text: String, note: String, safetyWarning: String?, original: String?, html: String?, replace: Executor.Replace?)
        case message(String, error: Bool)
        /// second step: choose one line ({pick})
        case pick(PaletteItem, [PickOption], first: PickOption?, spec: String)
        /// third step: type a value ({input}) into the search field, with optional MRU suggestions
        case ask(PaletteItem, PickOption?, PickOption?, String, suggestions: [String])
        /// File Sets (and SCP's Pick files): `marks` holds the files, the filter (the search field) and the marks
        case mark
        /// One file set's files, over the app in front: drag rows out (the selection, or the row), right-click for more
        case fileSet(String)
        /// ⏎ after marking: the search field is the new set's name; row 0 = new set (or the existing one of that
        /// name), then every existing set with how many of the marks are new to it
        case saveTo
        /// After saving: what happened, then Done (⏎) · Open here · Upload · Mark more
        case saved(set: String, title: String, detail: String)
        /// SSH to server…: the Server · Panes · Then run · Password boxes (`ssh`), Tab moves between them, ⏎ connects
        case sshForm
        /// SCP remote → local / SCP local → remote: one line in scp's order (`scp`), ⌃Y completes, Tab moves, ⏎ copies
        case scpLine
        /// Grammar fast…: one large multi-line box (`grammarText`), ⌘⏎ polishes it headless and the result lands on the clipboard
        case grammarFast
        /// Create File / Format Text / Find Window (Tools tab; `PasteToolsView`, keys `LensApp.handleTool`)
        case tool(ToolSession)
        /// Dedicated Chrome Tabs & Bookmarks view (`ChromeView`, keys `LensApp.handleChrome`)
        case chrome
    }

    /// State of the Chrome Tabs & Bookmarks view (`.chrome`).
    struct ChromeState {
        var scope: ChromeScope = UserDefaults.standard.string(forKey: "chromeViewScope").flatMap(ChromeScope.init(rawValue:)) ?? .all
        var tabs: [ChromeTab] = []
        var bookmarks: [ChromeBookmark] = []
        var folders: [ChromeBookmarkFolder]? = nil
        var bookmarksPermissionDenied = false
        var tabsLoading = false
        var marks: Set<String> = []
        /// true after ↑/↓/⌃N/⌃P so Space marks even when a filter is typed (reset on typing)
        var listBrowsing = false
        var multiWindow: Bool { Set(tabs.map(\.windowIndex)).count > 1 }
    }
    var chrome = ChromeState()
    var chromeSections: [ChromeSection] {
        ChromeBookmarks.sections(
            query: query,
            scope: chrome.scope,
            tabs: chrome.tabs,
            bookmarks: chrome.bookmarks,
            bookmarksPermissionDenied: chrome.bookmarksPermissionDenied
        )
    }
    var chromeItems: [ChromeItem] { chromeSections.flatMap(\.items) }
    var selectedChromeItem: ChromeItem? {
        let items = chromeItems
        return items.indices.contains(selected) ? items[selected] : nil
    }
    /// Marked items in display order, else the highlighted item.
    var chromeTargets: [ChromeItem] {
        ChromeBookmarks.targets(chromeItems, marked: chrome.marks, cursor: selected)
    }

    /// The boxes of SSH to server… (`.sshForm`).
    enum SSHField: Hashable { case host, panes, run, usePassword, password }
    struct SSHForm {
        var host = ""
        var panes = ""
        /// "Then run": typed into each pane after login (` | ` = per pane); empty = nothing, even with a `[run]` line
        var run = ""
        /// true once the box was edited on this form: then a new Server no longer refills it
        var runEdited = false
        /// the remembered "Then run" per server (`HistoryStore.sshRun`, only the fresh ones), read when the form opens
        var runMemory: [String: String] = [:]
        /// the open Rex sessions: label → session id (`rex ls`, read when the form opens and when the target changes)
        var openSessions: [String: String] = [:]
        /// held only until ⏎: then copied to the handoff (bytes, zeroed after) and cleared here
        var password = ""
        /// the `Log in with a password` checkbox (any server not in `[pam]`); never remembered, off on every open
        var usePassword = false
        var field: SSHField = .host
        /// every server name, recent first (~/.ssh/config + Includes, ssh.ini)
        var choices: [String] = []
        /// the highlighted completion (↑↓ / ⌃N ⌃P); nil = ⏎ takes what is typed
        var highlighted: Int?
        /// false on open so the form stays clean without dumping every hostname; ⌃N / ⌃P / ↓ or typing reveals matches
        var showSuggestions = false
        var rules = SSHRules()
        /// what is missing or wrong, under the boxes
        var note: String?
        /// Upload / Download to a `[pam]` server: only the Password box (Server shown, fixed), ⏎ opens the connection
        var transfer = false
    }
    var ssh = SSHForm()
    /// Server names as palette keywords: typing `utm` in a terminal finds SSH to server… (set when the palette opens).
    var sshHostKeywords: [String] = []
    /// The Server box's completions for what is typed.
    var sshSuggestions: [String] { SSHChoices.complete(ssh.choices, typed: ssh.host) }
    /// Whether the Server completions list is currently shown (hidden on clean open; revealed by ⌃N/⌃P/↓ or typing).
    var sshSuggestionsVisible: Bool {
        ssh.field == .host && !ssh.transfer && (ssh.showSuggestions || !ssh.host.trimmingCharacters(in: .whitespaces).isEmpty) && !sshSuggestions.isEmpty
    }
    /// The server ⏎ would connect to: the highlighted completion, else what is typed.
    var sshTarget: String {
        let s = sshSuggestions
        if let i = ssh.highlighted, s.indices.contains(i) { return s[i] }
        return ssh.host.trimmingCharacters(in: .whitespaces)
    }
    /// The id of the open Rex session labelled like the target server (`SSHSpaces.openSessions`): ⏎ then switches to it.
    var sshOpenSession: String? { ssh.transfer ? nil : ssh.openSessions[sshTarget] }
    /// The Then run box shows a carried-over value (typed earlier for this server, not `[run]`, not edited now).
    var sshRunRemembered: Bool { !ssh.transfer && !ssh.runEdited && ssh.runMemory[SSHRun.key(sshTarget)] != nil }
    /// The Password box shows only for a `[pam]` server.
    var sshNeedsPassword: Bool { ssh.transfer || ssh.rules.isPAM(sshTarget) || sshUsePassword }
    /// The `Log in with a password` checkbox shows for any SSH server that is not `[pam]` (a `[pam]` server always asks).
    var sshToggleShown: Bool { !ssh.transfer && !ssh.rules.isPAM(sshTarget) }
    /// The box counts only while it is shown.
    var sshUsePassword: Bool { ssh.usePassword && sshToggleShown }
    /// A different server: a typed password belonged to the old one (never carried over), a checkbox that no longer shows can't keep the focus.
    func sshTargetReset() {
        guard !ssh.transfer else { return }
        if !ssh.password.isEmpty { ssh.password = "" }
        if !sshToggleShown { ssh.usePassword = false; if ssh.field == .usePassword { ssh.field = .run } }
        if !sshNeedsPassword && ssh.field == .password { ssh.field = .run }
    }
    /// Turns the checkbox on / off: on moves to Password, off forgets what was typed there.
    func sshSetUsePassword(_ on: Bool) {
        guard sshToggleShown || !on else { return }
        ssh.usePassword = on
        if on { ssh.field = .password } else { ssh.password = "" }
        focusTick += 1
        onLayout?()
    }
    /// The Then run box for `host` before any edit: the last value typed for it, else its `[run]` line.
    func sshRunPrefill(_ host: String) -> String {
        SSHRun.prefill(host: host, remembered: ssh.runMemory, configured: ssh.rules.runLine(for: host))
    }
    /// A new Server refills Then run, until the box is edited.
    func sshRefreshRun() {
        guard !ssh.transfer, !ssh.runEdited else { return }
        let v = sshRunPrefill(sshTarget)
        if ssh.run != v { ssh.run = v }
    }

    /// The SCP line (`.scpLine`): `[Server] : [Remote path] → [Save to]` or `[Send] → [Server] : [Remote path]`.
    struct SCPLineState {
        var direction: SCPDirection = .download
        var part: SCPPart = .server
        var server = ""
        var remotePath = ""
        var saveTo = LocalFolders.defaultSaveTo
        /// local → remote: the files to send (absolute paths: the marks, a set's files, Finder's selection)
        var send: [String] = []
        /// what the files are, in a few words ("3 marked files", "set proj · 4 files")
        var sendLabel = ""
        var completion = SCPCompletion()
        var serverChoices: [SCPChoice] = []
        /// the Remote path rows of `pathHost` (history, then ssh.ini), refreshed when Server changes
        var pathChoices: [SCPChoice] = []
        var pathHost = ""
        /// the Save to rows for `folderDir`'s subfolders + recent folders, refreshed when the typed folder changes
        var folderChoices: [SCPChoice] = []
        var folderDir: String?
        var rules = SSHRules()
        /// what is missing or wrong, under the line
        var note: String?
    }
    var scp = SCPLineState()
    /// The SSH & SCP panel's mode while its form (SSH, not the password-only step) or line (SCP ↓ / ↑) is up; nil on every other step.
    var sshPanelMode: SSHPanelMode? {
        switch mode {
        case .sshForm: ssh.transfer ? nil : .ssh
        case .scpLine: scp.direction == .download ? .download : .upload
        default: nil
        }
    }
    /// Grammar fast…: the paste box's text (prefilled with the clipboard, or the draft text read from the app in front)
    var grammarText = ""
    /// Grammar fast…: why the last ⌘⏎ did nothing ("Nothing to polish: the box is empty"), or why a polish was refused
    var grammarError: String?
    /// Grammar fast…: the engine (kept across openings), the result shown under the input (never on the clipboard until a copy button),
    /// the runs going on now keyed by their history entry (model, start, attempt; up to three at once, a run outlives the window),
    /// the one-line summary, the button that shows "Copied ✓", the ⌘P prompt view, the ⌘H history rail.
    var grammarEngine = GrammarEngine.stored()
    var grammarOutput: String?
    var grammarStatus: [String: GrammarRunStatus] = [:]
    var grammarSummary: String?
    var grammarCopied: GrammarCopy.Format?
    /// the app the text came from ("Outlook Web", "Webex"); nil = the clipboard, typed or pasted
    var grammarSource: String?
    /// "From your Outlook draft" / "From the clipboard", said under the box while the box still holds exactly that text (`grammarOriginText`)
    var grammarOrigin: String?
    var grammarOriginText = ""
    var grammarOriginShown: String? { grammarOrigin.flatMap { grammarText == grammarOriginText && !grammarText.isEmpty ? $0 : nil } }
    /// a note that stays until the next polish or ⌘N (the draft was not loaded because a result is shown); `grammarError` clears on typing
    var grammarNotice: String?
    /// the result pane shows your original (changed words marked) instead of the polished text; the copy buttons still copy the polished one
    var grammarShowOriginal = false
    /// what changed in the shown result (nil: no result): `GrammarChanges`, from the entry's own original
    var grammarChanges: GrammarChanges.Result? {
        guard let out = grammarOutput, let e = grammarCurrentEntry.flatMap({ grammarHistory.entry($0) }), !e.isDraft else { return nil }
        let key = "\(e.id)|\(e.original.utf16.count)|\(out.utf16.count)"
        if let m = changesMemo, m.key == key { return m.value }
        let r = GrammarChanges.analyse(original: e.original, polished: out)
        changesMemo = (key, r)
        return r
    }
    @ObservationIgnored private var changesMemo: (key: String, value: GrammarChanges.Result)?
    /// ⌘D / the toggle
    func toggleGrammarOriginal() {
        guard grammarOutput != nil else { return }
        grammarShowOriginal.toggle()
        Log.info("grammar", "result pane: \(grammarShowOriginal ? "your original" : "the polished text")")
    }
    var grammarShowPrompt = false
    var grammarShowHistory = false
    var grammarHistory = GrammarHistory.load()
    var grammarCurrentEntry: String?
    /// which pane has the keyboard (⌘C copies the result when it is the output); `grammarFocusRequest` moves it (Tab)
    var grammarOutputFocused = false
    var grammarFocusRequest: GrammarPane?
    enum GrammarPane { case input, output }
    /// the window shows the entry that is running now (the result pane says "Polishing…")
    var grammarViewingRun: Bool { grammarCurrentEntry.flatMap { grammarHistory.entry($0) }?.isRunning == true }
    /// the shown run's status (model, seconds, attempt) while it goes on
    var grammarViewedStatus: GrammarRunStatus? { grammarCurrentEntry.flatMap { grammarStatus[$0] } }
    /// the entry shown failed: its text is in the box and Retry runs it again
    var grammarCanRetry: Bool {
        guard let e = grammarCurrentEntry.flatMap({ grammarHistory.entry($0) }) else { return false }
        return e.isDraft && !e.isRunning && e.error != nil
    }
    /// the copy buttons of the shown result (plain prose → one Copy; Markdown → Email · Webex · Markdown)
    var grammarCopyButtons: [GrammarCopy.Format] { grammarOutput.map(GrammarCopy.buttons(forResult:)) ?? [] }
    /// Outlook only: the email thread captured when Grammar fast opened (nil = none), whether ⌘T has it on (default on), and the read-only
    /// preview of exactly what is sent (shown in the same overlay as the prompt)
    var grammarThread: ThreadContext?
    var grammarUseThread = true
    var grammarShowThread = false
    /// the thread goes with the next polish
    var grammarThreadActive: Bool { grammarThread != nil && grammarUseThread }
    /// ⌘T / the chip
    func toggleGrammarThread() {
        guard grammarThread != nil else { return }
        grammarUseThread.toggle()
        grammarError = nil
        Log.info("grammar", "thread context: \(grammarUseThread ? "on" : "off")")
    }
    /// the status line's click: show / hide what is sent
    func toggleGrammarThreadPreview() {
        guard grammarThread != nil else { return }
        grammarShowThread.toggle()
        if grammarShowThread { grammarShowPrompt = false }
        Log.info("grammar", "thread preview: \(grammarShowThread ? "shown" : "hidden")")
    }

    // MARK: ⌘K action menu (Raycast style; `LensApp+QuickActions.swift` builds and runs the rows)

    /// The rows of the open menu (`QuickCatalog`); nil = closed.
    var quickActions: [QuickAction]?
    /// the Tools row the menu was opened on (its ids `open`, `ssh.*`, `grammar.open.*` act on it)
    var quickRow: PaletteItem?
    var quickQuery = "" { didSet { if oldValue != quickQuery { quickSelected = QuickActionCursor.first(quickShown) ?? 0 } } }
    var quickSelected = 0
    var quickFocusTick = 0
    var quickOpen: Bool { quickActions != nil }
    var quickShown: [QuickAction] { QuickActionFilter.filter(quickActions ?? [], query: quickQuery) }
    /// the list ⌘K › Open With… came from (Esc goes back to it)
    var quickParent: [QuickAction]?
    func closeQuick() { quickActions = nil; quickParent = nil; quickRow = nil; quickQuery = ""; quickSelected = 0 }
    func moveQuick(_ delta: Int) { if let i = QuickActionCursor.move(quickShown, from: quickSelected, delta: delta) { quickSelected = i } }

    /// ⌘1 / ⌘2 / a click: the engine for the next polish, remembered.
    func setGrammarEngine(_ e: GrammarEngine) {
        grammarEngine = e
        e.store()
        grammarError = nil
        Log.info("grammar", "engine: \(e.title)")
    }
    /// Silently saves work as a 48h draft when leaving Grammar fast… (no prompt, never lose a draft). Only text that was typed or edited:
    /// opening with the clipboard and closing unchanged saves nothing (`GrammarFast.savesDraft`). The same source text again updates its entry.
    func saveGrammarDraftIfNeeded() {
        guard GrammarFast.savesDraft(text: grammarText, loaded: grammarOriginText) else { return }
        if grammarHistory.runningEntries.contains(where: { GrammarHistory.sameText($0.original, grammarText) }) { return }   // that text is being polished: the run has its entry
        if grammarOutput != nil, let cur = grammarCurrentEntry,
           let entry = grammarHistory.entries.first(where: { $0.id == cur }),
           !entry.isDraft, entry.original == grammarText {
            return   // already saved as a completed polish, unchanged
        }
        let draftID = grammarHistory.entries.first(where: { $0.id == grammarCurrentEntry && $0.isDraft && !$0.isRunning })?.id
        if let saved = grammarHistory.upsertDraft(id: draftID, text: grammarText, engine: grammarEngine) {
            grammarCurrentEntry = saved
            grammarHistory.save()
        }
    }

    /// Removes any history or draft entry immediately with zero confirmation prompt (a running one is cancelled by Activity, not here).
    func removeGrammarEntry(_ id: String) {
        guard grammarHistory.entry(id)?.isRunning != true else { return }
        grammarHistory.remove(id: id)
        grammarHistory.save()
        if grammarCurrentEntry == id { grammarCurrentEntry = nil }
        Log.info("grammar", "history: removed entry \(id)")
    }

    /// "+ New": saves any in-progress draft silently, then starts an empty box ready to paste.
    func newGrammar() {
        saveGrammarDraftIfNeeded()
        grammarText = ""; grammarOriginText = ""; grammarOutput = nil; grammarSummary = nil; grammarError = nil; grammarCurrentEntry = nil
        grammarNotice = nil; grammarOrigin = nil; grammarShowOriginal = false
        grammarShowPrompt = false; grammarShowThread = false
        grammarFocusRequest = .input
    }
    /// A history entry: shows its original, and its result (done), its running state, or why it failed (the text stays in the box).
    func recallGrammar(_ e: GrammarHistory.Entry) {
        grammarText = e.original; grammarOriginText = e.original; grammarEngine = e.engine; if e.legacyEngine == nil { e.engine.store() }
        grammarCurrentEntry = e.id; grammarShowPrompt = false; grammarShowThread = false
        if e.unseen { grammarHistory.setUnseen(id: e.id, false); grammarHistory.save() }   // looked at now
        grammarOutput = nil; grammarSummary = nil; grammarError = nil
        grammarNotice = nil; grammarOrigin = nil; grammarShowOriginal = false
        if e.isRunning {
            Log.info("grammar", "history: showing the running polish, \(e.original.count) chars")
        } else if e.isDraft {
            grammarError = e.error
            grammarFocusRequest = .input
            Log.info("grammar", "history: recalled draft, \(e.original.count) chars")
        } else {
            grammarOutput = e.polished
            grammarSummary = GrammarFast.summary(seconds: e.durationSeconds, engineTitle: e.engineTitle, changes: GrammarFast.changeCount(original: e.original, polished: e.polished))
                .replacingOccurrences(of: "Polished", with: e.unseen ? (e.usedThread ? "Polished · with thread" : "Polished") : (e.usedThread ? "From history · with thread" : "From history"))
            Log.info("grammar", "history: recalled \(e.engineTitle), \(e.original.count) chars")
        }
    }

    /// The text of a part (Send shows its label).
    func scpText(_ p: SCPPart) -> String {
        switch p {
        case .send: scp.sendLabel
        case .server: scp.server
        case .remotePath: scp.remotePath
        case .saveTo: scp.saveTo
        }
    }

    /// Writes a part's text (a row, the ghost, the typed text put back): the field's echo is not typing.
    func scpSetText(_ p: SCPPart, _ text: String) {
        switch p {
        case .send: return
        case .server: scp.server = text
        case .remotePath: scp.remotePath = text
        case .saveTo: scp.saveTo = text
        }
        scpRefreshChoices()
    }

    /// The rows of the part the cursor is in (unfiltered; the list filters them by what was typed).
    var scpChoices: [SCPChoice] {
        switch scp.part {
        case .send: []
        case .server: scp.serverChoices
        case .remotePath: scp.pathChoices
        case .saveTo: scp.folderChoices
        }
    }

    /// The list under the active part (open after ⌃Y on an empty part, or ↑↓).
    var scpShown: [SCPChoice] { scp.completion.listOpen ? scp.completion.shown(scpChoices) : [] }

    /// The greyed rest after the caret: the first row starting with what is typed (none while a row is highlighted).
    var scpGhost: String? {
        guard scp.part.isText, scp.completion.highlighted == nil else { return nil }
        return SCPMatch.ghost(scpChoices, typed: scpText(scp.part))
    }

    /// The command ⏎ runs, as you would type it (under the line).
    var scpPreview: String {
        let local = scp.direction == .download ? [scp.saveTo.isEmpty ? LocalFolders.defaultSaveTo : scp.saveTo] : scp.send
        return SCPCommand.preview(direction: scp.direction, host: scp.server.trimmingCharacters(in: .whitespaces),
                                  remotePath: scp.remotePath, local: local, home: NSHomeDirectory())
    }

    /// Typing in a part: the list re-filters, the note goes, the rows that depend on it follow.
    func scpTyped(_ p: SCPPart) {
        guard p == scp.part else { return scpRefreshChoices() }
        scp.completion.typed(scpText(p))
        scp.note = nil
        scpRefreshChoices()
        onLayout?()
    }

    /// Remote path rows follow the server; Save to rows follow the folder typed (its subfolders, read from disk).
    func scpRefreshChoices() {
        let host = scp.server.trimmingCharacters(in: .whitespaces)
        if host.lowercased() != scp.pathHost.lowercased() {
            scp.pathHost = host
            scp.pathChoices = host.isEmpty ? [] : History.shared.remotePathChoices(host: host)
        }
        let dir = LocalFolders.split(scp.saveTo).dir
        if dir != scp.folderDir {
            scp.folderDir = dir
            let home = NSHomeDirectory()
            let abs = dir.isEmpty ? nil : TransferPaths.absoluteLocal(dir, home: home)
            let names = abs.map { base in
                ((try? FileManager.default.contentsOfDirectory(atPath: base)) ?? []).filter { n in
                    var d: ObjCBool = false
                    return FileManager.default.fileExists(atPath: (base as NSString).appendingPathComponent(n), isDirectory: &d) && d.boolValue
                }
            } ?? []
            scp.folderChoices = LocalFolders.choices(typed: scp.saveTo, listing: names, recent: History.shared.recentLocalFolders(), home: home)
        }
    }

    /// Re-reads the Remote path rows (after a copy was recorded or a row forgotten).
    func scpReloadPaths() {
        scp.pathHost = ""
        scp.pathChoices = []
        scpRefreshChoices()
    }

    /// One row of the Save to… step.
    struct SaveRow: Equatable {
        var name: String
        var isNew: Bool
        var new: Int
        var already: Int
        var total: Int
    }

    var ctx = AppContext() {
        didSet {
            guard modeIsList else { return }
            // Recent Files / Screenshots are their own lists: a context refresh (the async terminal enrichment) leaves them alone.
            if pills.current.isFileList { onLayout?(); return }
            // The old list is built by the very path `sections` uses (Tools: the own rows first), so index 0 stays
            // "Create File" instead of resolving to the first app row ("IN TERMINAL") and jumping the highlight there.
            let prev = sections(for: oldValue).flatMap(\.items)
            selected = PaletteSections.reselect(selected, previous: prev, next: items)
            onLayout?()
        }
    }
    var config = Config.load()
    var query = "" {
        didSet {
            // Setting the same text again (the field regaining focus after the picture preview) keeps the selection.
            guard oldValue != query else { return }
            selected = 0
            listFocus = .filter   // typing is always the filter's
            askSelectedSuggestion = nil
            if case .mark = mode { marks.query = query }
            lookupRealPath()
            onLayout?()
        }
    }
    /// File Sets: the files of the app in front, then the saved sets; the filter, cursor and marks (by file, so they survive filtering).
    /// Every change is kept for the folder (`markKey`) for the session (UI audit F2).
    var marks = FileMarks([]) {
        didSet {
            keptMarks.keep(marks, folder: markKey)
            if let r = marksRestored, r != marks.marked { marksRestored = nil }
        }
    }
    /// Marks kept per folder for the session: reopening marking in the same folder restores them; saving clears them.
    @ObservationIgnored var keptMarks = KeptMarks()
    /// The folder the marks are kept under (`/path`, or `host:/path` in an ssh pane); nil = not kept (Finder: its selection is the marks).
    var markKey: String?
    /// The marks put back on opening ("2 marked · kept from before · ⌃A clears"); nil once they change.
    var marksRestored: [String]?
    /// The list opened as "SCP local → remote": ⏎ puts the marks in the line's Send instead of a set.
    var markUpload = false
    /// Upload › Pick files: the marks of every source (screen, whole sets, inside a set or folder), one upload.
    var basket = UploadBasket()
    /// Upload › Pick files: the saved sets as files (missing ones flagged), for the FILE SETS rows and → on them.
    var uploadSets: [(name: String, files: [ScreenFile])] = []
    /// Upload › Pick files: the levels behind the one on screen (→ pushed them, ← / Esc pops one), and its name.
    struct MarkLevel { var marks: FileMarks; var query: String; var folder: (path: String, source: String)?; var key: String?; var name: String? }
    var markLevels: [MarkLevel] = []
    var markLevelName: String?
    /// The files of a set as picker rows: present ones markable, missing ones ✕ (left out).
    func setFiles(_ name: String) -> [ScreenFile] { uploadSets.first { $0.name == name }?.files ?? [] }
    /// How many files the marks hold: the basket in Upload, else this level's marks.
    var markedCount: Int { markUpload ? basket.count : marks.marked.count }

    /// Space / Tab / a click on the row under the cursor. In Upload a set row marks (or unmarks) all its present
    /// files, a missing file stays unmarked; the basket follows every change.
    func toggleCurrentMark(advance: Int) {
        guard let cur = marks.current else { return }
        if !markUpload {   // File Sets: a set row is opened, never marked
            if cur.fileSet == nil { marks.toggleCurrent(advance: advance) }
            else if advance != 0 { marks.setCursor(min(max(marks.cursor + advance, 0), marks.shown.count - 1)) }
            return
        }
        if let set = cur.fileSet {
            basket.toggleSet(setFiles(set))
            if advance != 0 { marks.setCursor(min(max(marks.cursor + advance, 0), marks.shown.count - 1)) }
        } else if cur.missing {
            if advance != 0 { marks.setCursor(min(max(marks.cursor + advance, 0), marks.shown.count - 1)) }
        } else {
            marks.toggleCurrent(advance: advance)
            basket.sync(marks)
        }
    }

    /// ⌃A: every file row shown; in Upload never a FILE SETS row or a missing file (a set is taken on purpose,
    /// with Space or →), and the basket follows.
    func toggleAllShownMarks() {
        guard markUpload else { return marks.toggleAllShown { $0.fileSet == nil } }
        marks.toggleAllShown { $0.fileSet == nil && !$0.missing }
        basket.sync(marks)
    }

    /// The marks are Recent Files rows (Add to a Set…), not the File Sets list: Save to… and Saved say so.
    var marksFromRecent = false
    /// True while typing in the filter: Space types a space. Any move, Tab, ⏎ or Esc goes back to marking (Space marks).
    var markTyping = false
    /// Save to…: a note under the rows ("All 3 are already in tax-2026").
    var saveNote: String?
    /// Save to… rows: the typed name first (a new set, or the existing set of that name), then the other sets.
    var saveRows: [SaveRow] {
        let items = (marks.markedFiles.isEmpty ? (marks.current.map { [$0] } ?? []) : marks.markedFiles).map { FileSetItem($0) }
        let store = FileSetLibrary.shared.store
        let typed = FileSetStore.clean(query)
        let p = store.preview(items, into: typed)
        let exists = store.set(named: typed) != nil
        var rows = [SaveRow(name: typed, isNew: !exists, new: p.new, already: p.already, total: store.set(named: typed)?.items.count ?? 0)]
        for s in store.sets where s.name != typed {
            let q = store.preview(items, into: s.name)
            rows.append(SaveRow(name: s.name, isNew: false, new: q.new, already: q.already, total: s.items.count))
        }
        return rows
    }
    /// How many files ⏎ would save (the marks, or the row under the cursor).
    var saveCount: Int { marks.markedFiles.isEmpty ? (marks.current == nil ? 0 : 1) : marks.markedFiles.count }

    /// The files an "Upload to server" run sends (marks or set files), kept apart from `ctx` so a late Rex refresh of
    /// the terminal context can't drop them.
    var uploadFiles: [String] = []
    /// The upload is one whole set: its name, the subfolder the folder box offers (made on the server first).
    var uploadSubfolder: String?
    /// File set view: the chosen rows (by item id); empty = the row under the cursor is what a drag or ⏎ takes.
    var setSelection: Set<String> = []
    /// Bumped by the File Sets library and the presence check, so the file set view redraws (missing files) and
    /// resizes (rows removed with ⌫ or put back with ⌘Z).
    var fileSetTick = 0 { didSet { if case .fileSet = mode { onLayout?() } } }
    /// The set view's last ⌫ / ⌘Z, in its header line ("Removed 2 files · files stay on disk · ⌘Z Undo") until the
    /// next mark or move.
    var fileSetNote: String?
    /// The set's files as shown (the search field filters them with the same words / globs / rejects as marking).
    var fileSetItems: [FileSetItem] {
        _ = fileSetTick
        guard case .fileSet(let name) = mode, let set = FileSetLibrary.shared.set(named: name) else { return [] }
        let f = FileFilter.parse(query)
        let home = NSHomeDirectory()
        return f.isEmpty ? set.items : set.items.filter { f.matches($0.folder(home: home) + "/" + $0.name + ($0.isFolder ? "/" : "")) }
    }
    /// What a drag / ⏎ / the menu acts on: the chosen rows, else the row under the cursor.
    var fileSetTargets: [FileSetItem] {
        let shown = fileSetItems
        if !setSelection.isEmpty { return shown.filter { setSelection.contains($0.id) } }
        return shown.indices.contains(selected) ? [shown[selected]] : []
    }
    /// The folder the marked names are joined to (shown over the list), and where it came from.
    var markFolder: (path: String, source: String)?
    var selected = 0
    var showDiff = true
    /// A step is behind this one (LensApp.navStack is not empty): the footer word is Back, else Close.
    var canGoBack = false
    /// The modes behind this one (LensApp's navStack), oldest first: the header breadcrumb continues from them.
    var backModes: [Mode] = []

    /// The header after the list step: a › breadcrumb of the task ("Upload 2 files › selftest › Folder",
    /// "Attach › proj 2", "Add 9 Finder items › Save to…"). The list step shows the context summary instead.
    var breadcrumb: String? {
        let p = crumbParts(mode, behind: backModes[...])
        let all = p.task + (p.step.map { [$0] } ?? [])
        return all.isEmpty ? nil : all.joined(separator: " › ")
    }

    /// The task so far (what was picked) and the name of the step on screen.
    private func crumbParts(_ m: Mode, behind: ArraySlice<Mode>) -> (task: [String], step: String?) {
        let back: () -> [String] = { behind.last.map { self.crumbParts($0, behind: behind.dropLast()).task } ?? [] }
        switch m {
        case .list: return ([], nil)
        case .pick(let item, _, let first, let spec):
            return ([taskName(item)] + (first.map { [$0.title] } ?? []), Self.stepName(spec))
        case .ask(let item, let p1, let p2, _, _):
            let picked = item.action.run == "lens:file-set-rename" ? [] : [p1?.title, p2?.title].compactMap { $0 }
            return ([taskName(item)] + picked, Self.askName(item))
        case .mark:
            if markUpload, let level = markLevelName { return ([SCPDirection.upload.title, "Pick files"], level) }
            return (markUpload ? [SCPDirection.upload.title] : ["File Sets"], markUpload ? "Pick files" : nil)
        case .saveTo: return marksFromRecent ? (["Add \(Self.count(marks.files.count, "file"))"], "Save to…") : (["File Sets"], "Save \(Self.count(saveCount, "file")) to…")
        case .saved: return (marksFromRecent ? ["Add \(Self.count(marks.files.count, "file"))"] : ["File Sets"], "Saved")
        case .fileSet(let name):
            let t = back()
            return ((t.isEmpty ? ["File set"] : t) + [name], nil)
        case .sshForm:
            if ssh.transfer { return (behind.last.map { self.crumbParts($0, behind: behind.dropLast()).task } ?? [], "Password") }
            return (["SSH & SCP"], nil)
        case .grammarFast:
            return ([GrammarFast.title.replacingOccurrences(of: "…", with: "")], nil)
        case .tool(let session):
            return ([session.tool.title], nil)
        case .chrome:
            return (["Chrome Tabs & Bookmarks"], nil)
        case .scpLine:
            return (["SSH & SCP"], nil)   // the strip shows the mode; the line itself the server and paths
        case .result: return (back(), "Preview")
        case .running, .message: return (back(), nil)
        }
    }

    /// A row of Pane Shot's session picker: `selftest · block:01a…` (session label, then its focused block).
    static func paneShotTitle(_ c: Rex.Candidate) -> String { "\(c.label.isEmpty ? "Session" : c.label) · \(c.block)" }

    static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    /// The task in a few words: "Upload 2 files", "Attach", "Download", "Polish or rewrite".
    func taskName(_ item: PaletteItem) -> String {
        switch item.action.id {
        case SSHRows.upID where ctx.bundleID == "com.apple.finder": return "Upload \(Self.count(ctx.selectedFiles.count, "file"))"
        default:
            var t = item.title
            for cut in ["…", " to server", " from server"] { t = t.replacingOccurrences(of: cut, with: "") }
            return t
        }
    }

    /// The pick step's name in the breadcrumb.
    static func stepName(_ spec: String) -> String? {
        switch spec.split(separator: " ").first.map(String.init) {
        case "lens:ssh-hosts": "Server"
        case "lens:remote-dirs": "Folder"
        case "lens:remote-files", "lens:recent-files": "File"
        case "lens:rex-panes": "Pick Rex session"
        default: nil
        }
    }

    /// The ask step's name in the breadcrumb.
    static func askName(_ item: PaletteItem) -> String? {
        if item.action.run.hasPrefix("lens:scp-up") { return "Folder" }
        if item.action.askOptional { return "Note" }
        return nil
    }

    /// What ⏎ does on this step, as a verb ("Upload here", "Use this server", "Add to set"): never "Run" / "Choose".
    var acceptVerb: String {
        switch mode {
        case .list:
            if showsRecentList { return recentEnterVerb }
            guard let item = selectedItem else { return "Open" }
            if let v = SSHRows.verb(id: item.action.id) { return v }
            if item.action.id == ToolRows.sshScpID { return "Open" }
            return item.title.split(separator: " ").first.map(String.init) ?? "Open"
        case .pick(let item, _, _, let spec):
            if pickOptions.indices.contains(selected), pickOptions[selected].value == PickSources.editSSHConfig.value { return "Edit servers & folders" }
            switch spec.split(separator: " ").first.map(String.init) {
            case "lens:ssh-hosts": return "Use this server"
            case "lens:remote-dirs": return "List this folder"
            case "lens:remote-files": return "Download"
            case "lens:rex-panes": return "Capture this pane"
            case "lens:chrome-bookmarks":
                if pickOptions.indices.contains(selected) {
                    let v = pickOptions[selected].value
                    if v == ChromeBookmarks.openFDASettingsValue { return "Open System Settings" }
                    if ChromeBookmarks.parseTabValue(v) != nil { return "Switch to tab" }
                }
                return "Open in new tab"
            case "lens:recent-files": return item.action.run == "lens:webex-attach-here" ? "Attach" : "Use this file"
            default: return "Use this"
            }
        case .ask(let item, _, _, _, _):
            if item.action.run.hasPrefix("lens:scp-up") { return "Upload here" }
            if item.action.run == "lens:file-set-rename" { return "Rename" }
            if item.action.askOptional { return "Polish (or run instruction)" }
            return item.title.split(separator: " ").first.map { String($0).replacingOccurrences(of: "…", with: "") } ?? "Go"
        case .saveTo:
            let rows = saveRows
            return rows.indices.contains(selected) && rows[selected].isNew ? "Create set" : "Add to set"
        case .grammarFast: return "Polish"
        case .chrome:
            let targets = chromeTargets
            if targets.count >= 2 {
                let bmURLs = ChromeBookmarks.bookmarkURLs(for: targets)
                let tabs = targets.filter(\.isTab).count
                if !bmURLs.isEmpty { return "Open \(bmURLs.count) Bookmark\(bmURLs.count == 1 ? "" : "s")" }
                if tabs > 0 { return "Actions (\(tabs) Tabs)" }
            }
            guard let item = selectedChromeItem else { return query.trimmingCharacters(in: .whitespaces).isEmpty ? "Open" : "Search Web" }
            switch item.kind {
            case .tab: return "Switch to Tab"
            case .bookmark: return "Open Bookmark"
            case .moreTabs: return "Show All Tabs"
            case .allowFullDiskAccess: return "Allow"
            }
        case .tool(let session): return session.tool.taskName
        case .scpLine:
            if scp.part == .server { return "Use this server" }
            return scp.direction == .download ? "Copy to this Mac" : "Copy to \(scp.server.isEmpty ? "server" : scp.server)"
        case .sshForm:
            if ssh.transfer { return "Connect to \(ssh.host)" }
            if sshOpenSession != nil { return "Switch" }
            return ssh.field == .host && ssh.highlighted != nil ? "Connect to \(sshTarget)" : "Connect"
        default: return ""
        }
    }

    /// A step whose job is dragging files out (UI audit F1): compact, beside the app you drop into, never over it.
    var isDragOutStep: Bool {
        switch mode {
        case .fileSet, .mark: true
        default: false
        }
    }

    /// The app in front is a terminal: the set view's ⏎ types the quoted paths at the prompt.
    var inTerminal: Bool { DefaultActions.terminalIDs.contains(ctx.bundleID) }
    /// Where a set's rows go in this app: "into your message" (email, Webex), "into a folder" (Finder), else "into any app".
    var dropTargetPhrase: String {
        if DefaultActions.isEmailContext(bundleID: ctx.bundleID, url: ctx.url) || ctx.bundleID == "Cisco-Systems.Spark" { return "into your message" }
        if ctx.bundleID == "com.apple.finder" { return "into a folder" }
        if DefaultActions.browserIDs.contains(ctx.bundleID) { return "into the page" }
        return "into any app"
    }

    /// What Esc does here, in one word for the footer (the rule in docs/UI-SURFACES.md §2.3).
    var escapeWord: String {
        if canGoBack { return "Back" }
        return "Close"
    }
    var mode: Mode = .list {
        didSet {
            askSelectedSuggestion = nil
            if case .result(let text, _, _, let original?, _, _) = mode, !original.isEmpty {
                hunks = DiffHunks.build(original: original, revised: text)
            } else {
                hunks = []
            }
            onLayout?()
        }
    }
    /// Line/paragraph hunks of the result being previewed; each changed one can be kept or rejected.
    var hunks: [DiffHunk] = []
    /// called when the popup should change size (mode, query, or context changed)
    @ObservationIgnored var onLayout: (() -> Void)?
    /// bumped on every show: puts the cursor back in the search field
    var focusTick = 0
    /// The ask step's highlighted "Recent" suggestion (↓ / ⌃N / Tab); nil = ⏎ submits what is typed.
    var askSelectedSuggestion: Int?

    private var modeIsList: Bool {
        if case .list = mode { return true }
        return false
    }

    /// The tab strip: Tools (rows 1–6, then the app's rows) · Recent Files · Recent Screenshots.
    var pills = PillState()
    /// Which control has the keyboard (Tab / ⇧Tab move it): the filter, or the list (Space marks while a filter is typed).
    var listFocus: ListFocus = .filter
    var pill: Pill { pills.current }
    /// rex found (Pane Shot only shows then); read when the palette opens
    var rexFound = false
    /// The Recent pill's marks, notes and callbacks (`RecentPillView.swift`).
    var recent = RecentPillState()

    /// Leave the current pill for `target`: each keeps its own filter and selection until the palette closes.
    func switchPill(to target: Pill) {
        guard target != pills.current else { return }
        let m = pills.switchTo(target, query: query, selected: selected)
        Log.info("pill", "→ \(target.rawValue)")
        listFocus = .filter
        query = m.query   // resets `selected` and re-lays the panel out
        selected = m == PillState.Memory() ? firstEnabledIndex() : max(0, min(m.selected, listCount - 1))
        onLayout?()
    }

    /// The numbered row's one-line detail (Tools rows): fixed text; the app's own rows say nothing here.
    func toolDetail(_ item: PaletteItem) -> String { ToolRows.detail(id: item.action.id) }

    /// Tools rows 1–5, SSH & SCP's keywords carry the server names.
    var toolItems: [PaletteItem] {
        ToolRows.actions(for: .tools, rex: rexFound).map { a in
            var a = a
            if a.run == ToolRows.sshScpRun { a.keywords += sshHostKeywords }   // a server's name finds the row
            return PaletteItem(action: a, entity: nil, score: 0)
        }
    }
    /// The rows tied to the app in front (the old Here list): under the seven on Tools.
    var appItems: [PaletteItem] { appItems(for: ctx) }
    func appItems(for ctx: AppContext) -> [PaletteItem] {
        var out = ActionMatcher.items(config.actions, for: ctx)
        // Pane Shot: only with a terminal in front and Rex found, under IN <APP> (never a global Tools row)
        if let pane = ToolRows.paneShotAction(bundleID: ctx.bundleID, rex: rexFound) {
            out.append(PaletteItem(action: pane, entity: nil, score: 0))
        }
        return out
    }
    /// The list as shown: filtered; on Tools its seven rows, then the app's rows under "IN <APP>" (numbering carries on). Path rows of one action gather under a header. `items` is the same rows flat
    /// (in display order), so `selected` indexes both.
    var sections: [PaletteSection] { sections(for: ctx) }
    /// `sections` as they were (or will be) for another context: `ctx.didSet` rebuilds the old list through here.
    func sections(for ctx: AppContext) -> [PaletteSection] {
        if pills.current.isFileList { return [] }   // those tabs are their own lists (`recentRows`)
        let app = appItems(for: ctx)
        return PaletteSections.tools(toolItems, appItems: app, appName: ctx.displayAppName, query: query, sshHost: ctx.terminalSSHHost)
    }
    var items: [PaletteItem] { sections.flatMap(\.items) }
    /// The highlighted list row, if any.
    var selectedItem: PaletteItem? {
        let list = items
        return list.indices.contains(selected) ? list[selected] : nil
    }

    /// Rows of the pick step, fuzzy-filtered by the search field.
    var pickOptions: [PickOption] {
        guard case .pick(_, let all, _, _) = mode else { return [] }
        return PickOption.filter(all, query: query)
    }

    var changedHunkCount: Int { hunks.reduce(0) { $0 + ($1.isChanged ? 1 : 0) } }
    var keptHunkCount: Int { hunks.reduce(0) { $0 + ($1.isChanged && $1.accepted ? 1 : 0) } }
    /// Checkboxes only show (and only matter) with two or more changed blocks.
    var showsHunkPicker: Bool { changedHunkCount >= 2 }

    /// The text that Replace / Copy use: the result merged with only the kept hunks.
    func effectiveResultText(default text: String) -> String {
        guard !hunks.isEmpty, showsHunkPicker || hunks.contains(where: { $0.isChanged && !$0.accepted }) else { return text }
        return DiffHunks.assemble(hunks)
    }

    func toggleHunk(_ id: Int) {
        guard let i = hunks.firstIndex(where: { $0.id == id }), hunks[i].isChanged else { return }
        hunks[i].accepted.toggle()
    }

    func setAllHunks(_ accepted: Bool) {
        for i in hunks.indices where hunks[i].isChanged { hunks[i].accepted = accepted }
    }

    func disabledReason(for item: PaletteItem) -> String? {
        if ShotHelper.request(ofRun: item.action.run) != nil, !ShotHelperService.shared.usable { return ShotHelper.needsHelper }
        return Executor.unavailableReason(for: item.action, config: config)
    }

    /// Index of the first enabled row in `items` (falling back to 0 if all are disabled).
    func firstEnabledIndex() -> Int {
        items.firstIndex(where: { disabledReason(for: $0) == nil }) ?? 0
    }

    /// The ask step's suggestions as shown (and as ↓ / ⌘1… reach them).
    var askSuggestions: [String] {
        guard case .ask(_, _, _, _, let suggestions) = mode else { return [] }
        return Array(suggestions.prefix(5))
    }

    func move(_ d: Int) { navigate(d > 0 ? .moveDown : .moveUp) }
    func moveToFirst() { navigate(.jumpFirst) }
    func moveToLast() { navigate(.jumpLast) }
    func movePage(_ delta: Int) { navigate(delta > 0 ? .pageDown : .pageUp) }

    /// Moves the list / pick selection (disabled rows and error rows skipped); false when the intent isn't a move.
    @discardableResult
    func navigate(_ intent: NavigationIntent) -> Bool {
        let target: Int?
        if case .pick = mode {
            let o = pickOptions
            target = ListCursor.index(for: intent, from: selected, count: o.count) { o[$0].value != PickSources.errorMarker }
        } else if showsRecentList {
            target = ListCursor.index(for: intent, from: selected, count: recentRows.count)
        } else {
            let list = items
            target = ListCursor.index(for: intent, from: selected, count: list.count) { self.disabledReason(for: list[$0]) == nil }
        }
        guard let target else { return false }
        selected = target
        return true
    }

    /// Moves the ask step's suggestion highlight; false when there are no suggestions or it isn't a move.
    @discardableResult
    func navigateAsk(_ intent: NavigationIntent) -> Bool {
        let n = askSuggestions.count
        guard n > 0 else { return false }
        let target: Int?
        if let cur = askSelectedSuggestion {
            target = ListCursor.index(for: intent, from: cur, count: n)
        } else {
            switch intent {   // nothing highlighted yet: down-ish starts at the top, up-ish at the bottom
            case .moveDown, .wrapDown, .pageDown, .jumpFirst: target = 0
            case .moveUp, .wrapUp, .pageUp, .jumpLast: target = n - 1
            default: target = nil
            }
        }
        guard let target else { return false }
        askSelectedSuggestion = target
        return true
    }
}

struct PaletteView: View {
    @Bindable var model: PaletteModel
    var run: (PaletteItem) -> Void
    var choose: (PickOption) -> Void
    var submitAsk: (String) -> Void
    var accept: () -> Void
    var copy: () -> Void
    var requestPermissions: () -> Void
    var openActivity: () -> Void = {}
    /// SSH & SCP's mode strip: a chip clicked (⌘1–⌘3 / ⌃Tab are the key monitor's).
    var switchSSHPanel: (SSHPanelMode) -> Void = { _ in }
    /// SSH to server…: the `×` of the `remembered` chip next to Then run.
    var clearSSHRun: () -> Void = {}
    /// SSH to server…: the target server changed (the open Rex sessions are asked again).
    var sshTargetChanged: () -> Void = {}
    /// SCP local → remote: the `Pick files…` chip (⌃O).
    var pickUploadFiles: () -> Void = {}
    /// ⚙ in the header: the action settings menu for the app in front.
    var openSettingsMenu: () -> Void = {}
    /// ⌘K Actions (footer cue): open or close the action menu; a row of it chosen.
    var toggleQuickMenu: () -> Void = {}
    var runQuick: (QuickAction) -> Void = { _ in }
    /// Right-click menu of a file set (or some of its files) in the palette.
    var fileSetMenu: (String, [FileSetItem]) -> NSMenu? = { _, _ in nil }
    var openMarkedSet: (String) -> Void = { _ in }
    /// Save to…: row i chosen (click); Saved: option i chosen.
    var chooseSaveRow: (Int) -> Void = { _ in }
    var chooseSaved: (Int) -> Void = { _ in }
    /// Chrome Tabs & Bookmarks view callbacks.
    var selectChrome: (ChromeItem) -> Void = { _ in }
    var switchChromeScope: (ChromeScope) -> Void = { _ in }
    var searchChromeWeb: (String) -> Void = { _ in }
    /// a Grammar fast copy button (the app makes the clipboard content from the result file)
    var copyGrammar: ((GrammarCopy.Format) -> Void)?
    /// Retry (the failed entry shown runs again) and Cancel (the running entry shown stops)
    var retryGrammar: (() -> Void)?
    var cancelGrammar: (() -> Void)?

    @FocusState private var searchFocused: Bool
    @FocusState private var sshFocus: PaletteModel.SSHField?
    @FocusState private var scpFocus: SCPPart?
    @FocusState private var grammarFocused: Bool
    private let colorScheme = ColorScheme.dark   // cards are always dark (lensCard)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {   // Tab moved the keyboard into the list: a thin ring says so
                    if model.listFocus == .list, case .list = model.mode {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(LensInk.accent.opacity(0.6), lineWidth: 1.5)
                            .padding(2).allowsHitTesting(false)
                    }
                }
            Divider().opacity(0.4)
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: LensRadius.panel, style: .continuous))
        .lensCard(cornerRadius: LensRadius.panel)
        .overlay(alignment: .bottomTrailing) { quickLayer }
        .onAppear { focusField() }
        .onChange(of: model.focusTick) { focusField() }
        .onChange(of: model.ssh.field) { _, f in if case .sshForm = model.mode { sshFocus = f } }
        .onChange(of: sshFocus) { _, f in if let f, case .sshForm = model.mode, model.ssh.field != f { model.ssh.field = f } }
        .onChange(of: model.scp.part) { _, p in if case .scpLine = model.mode { scpFocus = p.isText ? p : nil } }
    }

    /// ⌘K: the action card at the bottom right above the footer; a click anywhere else closes it.
    @ViewBuilder private var quickLayer: some View {
        if model.quickOpen {
            ZStack(alignment: .bottomTrailing) {
                Color.black.opacity(0.22).contentShape(Rectangle()).onTapGesture { model.closeQuick(); model.focusTick += 1 }
                QuickMenuCard(model: model, run: runQuick).padding(.trailing, 12).padding(.bottom, 40)
            }
            .transition(.opacity)
        }
    }

    /// The window keeps one size between steps, so the new step's boxes may not exist yet on the first assignment: ask again a few
    /// times, only while nothing has the focus (a later Tab to another box is never undone).
    private func retryFocus(_ fix: @escaping () -> (() -> Void)?) {
        for ms in [40, 120, 300, 600] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(ms)) { fix()?() }
        }
    }

    /// The search field, or in SSH to server… the box the form is on.
    private func focusField() {
        if case .sshForm = model.mode { sshFocus = model.ssh.field; retryFocus { sshFocus == nil ? { sshFocus = model.ssh.field } : nil } }
        else if case .grammarFast = model.mode { grammarFocused = true; retryFocus { grammarFocused ? nil : { grammarFocused = true } } }
        else if case .scpLine = model.mode {
            scpFocus = model.scp.part.isText ? model.scp.part : nil
            retryFocus { scpFocus == nil && model.scp.part.isText ? { scpFocus = model.scp.part } : nil }
        }
        else {
            // after a tool step the old responder (its Name field / paste box) can linger: drop it, then focus the filter afresh
            NSApp.keyWindow?.makeFirstResponder(nil)
            searchFocused = false
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    /// Pills show in the list step only (a later step has its own breadcrumb).
    private var showsPills: Bool {
        if case .list = model.mode { return true }
        return false
    }

    /// The strip: click a tab, or Tab / ⇧Tab / ⌃Tab / ← →.
    private var pillStrip: some View {
        HStack(spacing: 2) {
            ForEach(Pill.allCases, id: \.self) { p in
                let on = p == model.pill
                Button {
                    model.switchPill(to: p)
                    model.focusTick += 1
                } label: {
                    Text(p.title)
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? AnyShapeStyle(.primary) : AnyShapeStyle(LensInk.dim))
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(on ? Color.primary.opacity(0.12) : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("\(p.title) (Tab)")
                .accessibilityLabel("\(p.title) tab")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let icon = appIcon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                if showsPills { pillStrip }
                if !showsPills {
                    Text(headerTitle).font(.system(size: 12, weight: .medium)).foregroundStyle(LensInk.dim).lineLimit(1)
                }
                Spacer()
                if case .mark = model.mode, model.markedCount > 0 {
                    Text("\(model.markedCount) marked").font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
                        .padding(.horizontal, 8).padding(.vertical, 2).background(Color.orange.opacity(0.14), in: Capsule())
                }
                let running = JobCenter.shared.backgroundActive.count
                if running > 0 {
                    Button(action: openActivity) {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini).scaleEffect(0.6).frame(width: 10, height: 10)
                            Text("\(running) running").font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(LensInk.dim)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help("Activity (⌘Y)")
                }
                if !model.ctx.axTrusted {
                    Button(action: requestPermissions) {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10))
                            Text("Accessibility off").font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help("Click: Lens asks for Accessibility, then Screen Recording, Chrome Automation and Full Disk Access, one at a time")
                }
                Button(action: openSettingsMenu) { LensIconChip(symbol: "gearshape", label: "Action settings") }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .frame(height: 18)   // the 20 pt chip may overhang the 18 pt row: the header height stays the same
                    .help("Settings for \(model.ctx.appName.isEmpty ? "this app" : model.ctx.appName)")
            }
            if showsSearch {
                TextField(placeholder, text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18))
                    .focused($searchFocused)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .lensHeaderStrip()
        .windowDragArea()
    }

    @ViewBuilder private var content: some View {
        switch model.mode {
        case .list where model.showsRecentList:
            RecentListView(model: model)
        case .list:
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        let sections = model.sections
                        let starts = Self.sectionStarts(sections)
                        ForEach(sections.indices, id: \.self) { si in
                            let section = sections[si]
                            if let divider = section.divider { sectionHeader(divider).id("h\(starts[si])") }
                            if let header = section.header {
                                sectionHeader(header).id(section.divider == nil ? "h\(starts[si])" : "hh\(starts[si])")
                            }
                            ForEach(section.items.indices, id: \.self) { j in
                                let i = starts[si] + j, item = section.items[j]
                                let reason = model.disabledReason(for: item)
                                row(item, selected: i == model.selected && reason == nil, disabledReason: reason,
                                    grouped: section.header != nil && section.header != PaletteSections.more,
                                    number: model.pill.isNumbered ? i + 1 : nil)
                                    .id(i)
                                    .onTapGesture {
                                        guard reason == nil else { return }
                                        model.selected = i
                                        run(item)
                                    }
                            }
                        }
                        if sections.isEmpty {
                            emptyState
                        }
                    }
                    .padding(8)
                }
                .onChange(of: model.selected) { _, s in
                    // the first row of a group scrolls its header into view too
                    let sections = model.sections
                    let header = zip(Self.sectionStarts(sections), sections).contains { $0 == s && ($1.header != nil || $1.divider != nil) }
                    withAnimation(nil) { if header { proxy.scrollTo("h\(s)") } else { proxy.scrollTo(s) } }
                }
            }
        case .pick(_, let all, _, let spec):
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        let options = model.pickOptions
                        ForEach(options.indices, id: \.self) { i in
                            let o = options[i]
                            pickRow(o, selected: i == model.selected, spec: spec)
                                .onTapGesture {
                                    guard o.value != PickSources.errorMarker else { return }
                                    model.selected = i
                                    choose(o)
                                }
                        }
                        if options.isEmpty {
                            let msg = all.isEmpty
                                ? PickSources.emptyMessage(for: spec)
                                : "No match for \"\(model.query)\""
                            Text(msg).foregroundStyle(LensInk.dim).padding(10)
                        }
                    }
                    .padding(8)
                }
                .onChange(of: model.selected) { _, s in withAnimation(nil) { proxy.scrollTo(s) } }
            }
        case .ask(_, _, _, let prompt, let suggestions):
            VStack(alignment: .leading, spacing: 8) {
                Text(prompt).font(.system(size: 13)).foregroundStyle(.primary)
                if !suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recent").font(.system(size: 11, weight: .medium)).foregroundStyle(LensInk.dim).padding(.top, 4)
                        let shown = Array(suggestions.prefix(5))
                        ForEach(shown.indices, id: \.self) { i in
                            let s = shown[i], on = model.askSelectedSuggestion == i
                            Button { submitAsk(s) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 11))
                                        .foregroundStyle(on ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(LensInk.dim))
                                    Text(s).font(.system(size: 13)).lineLimit(1)
                                    Spacer()
                                }
                                .foregroundStyle(on ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .lensRowBackground(on, radius: 6, other: Color.primary.opacity(0.05))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16)
        case .mark:
            markContent
        case .fileSet(let name):
            fileSetContent(name)
        case .saveTo:
            saveToContent
        case .saved(let set, let title, let detail):
            savedContent(set: set, title: title, detail: detail)
        case .sshForm:
            sshFormContent
        case .scpLine:
            scpLineContent
        case .grammarFast:
            grammarFastContent
        case .tool(let session):
            PasteToolsView(session: session)
        case .chrome:
            ChromeView(model: model, onSelect: selectChrome, onSwitchScope: switchChromeScope, onSearchWeb: searchChromeWeb)
        case .running(let title):
            VStack(spacing: 12) {
                ProgressView()
                Text(title).foregroundStyle(LensInk.dim)
                Text("You can close this: it keeps running in Activity (⌘Y).").font(.system(size: 11)).foregroundStyle(LensInk.dim)
            }
        case .result(let text, let note, let safetyWarning, let original, let html, let replaceInfo):
            let replace = replaceInfo != nil
            VStack(alignment: .leading, spacing: 8) {
                if let safetyWarning, !safetyWarning.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.system(size: 13))
                        Text(safetyWarning).font(.system(size: 12, weight: .medium)).foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                }
                HStack(alignment: .center, spacing: 8) {
                    if !note.isEmpty {
                        Text(note).font(.system(size: 12)).foregroundStyle(LensInk.dim).lineLimit(2)
                    }
                    if html != nil {
                        Text("Formatted")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.blue.opacity(0.12), in: Capsule())
                    }
                    Spacer()
                    if original != nil && model.showsHunkPicker {
                        hunkCounter
                    }
                    if original != nil {
                        HStack(spacing: 0) {
                            hunkBulkButton("Diff", active: model.showDiff) { model.showDiff = true }
                            hunkBulkButton("Final", active: !model.showDiff) { model.showDiff = false }
                        }
                        .padding(1)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                        .help("⌘D Toggle diff")
                    }
                }
                ScrollView {
                    if let original, model.showDiff {
                        if model.showsHunkPicker {
                            hunkList
                        } else {
                            Text(diffAttributed(original: original, revised: text))
                                .font(.system(size: 13))
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        Text(model.effectiveResultText(default: text))
                            .font(.system(size: 13, design: (replace || original != nil) ? .default : .monospaced))
                            .lineSpacing(3)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .scrollIndicators(.automatic)
                Divider().opacity(0.35)
                HStack {
                    Spacer()
                    Button("Copy  ⌘C", action: copy)
                    if replace { Button("Replace in app  ⏎", action: accept).keyboardShortcut(.defaultAction) }
                }
            }
            .padding(14)
        case .message(let text, let error):
            ScrollView {
                Text(text).foregroundStyle(error ? .red : .primary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        VStack(spacing: 10) {
            if !model.ctx.axTrusted {
                Image(systemName: "hand.raised.slash").font(.system(size: 24)).foregroundStyle(.orange)
                Text("Accessibility permission is off").font(.system(size: 14, weight: .medium))
                Text("Lens needs Accessibility to read the active field, selection, and text under the mouse.")
                    .font(.system(size: 12)).foregroundStyle(LensInk.dim).multilineTextAlignment(.center).frame(maxWidth: 420)
                Button("Grant Permissions", action: requestPermissions).buttonStyle(.borderedProminent)
            } else if !model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("No actions match \"\(model.query)\"").foregroundStyle(LensInk.dim)
            } else {
                let (headline, detail) = appEmptyMessage
                Text(headline).font(.system(size: 14, weight: .medium)).foregroundStyle(LensInk.dim)
                Text(detail).font(.system(size: 12)).foregroundStyle(LensInk.dim).multilineTextAlignment(.center).frame(maxWidth: 440)
            }
        }
        .padding(.top, 36)
    }

    private var appEmptyMessage: (String, String) {
        let id = model.ctx.bundleID
        if id == "com.apple.finder" {
            return ("No files selected in Finder", "Select one or more files to upload to a server, or select a Markdown file to open as an Outlook draft.")
        }
        if DefaultActions.isEmailContext(bundleID: id, url: model.ctx.url) {
            return ("Click inside an email body", "Place your cursor in a message box (or highlight text) to fix grammar, polish, draft a reply, or paste formatted Markdown.")
        }
        if id == "Cisco-Systems.Spark" {
            return ("Nothing ready in Webex", "Click inside a message box to fix grammar or rewrite, or choose Attach recent file.")
        }
        if DefaultActions.terminalIDs.contains(id) {
            return ("No file path detected", "Highlight a path or point your mouse at a file path in the terminal to upload or download via SSH.")
        }
        let app = model.ctx.appName.isEmpty ? "this app" : model.ctx.appName
        return ("No actions for \(app) here", "Lens shows actions tailored to Outlook, Gmail, Webex, Finder, and terminals.")
    }

    /// "2 of 3 edits kept" + All / None, shown above a multi-hunk diff.
    private var hunkCounter: some View {
        let kept = model.keptHunkCount, total = model.changedHunkCount
        return HStack(spacing: 6) {
            Text("\(kept) of \(total) edits kept")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(LensInk.dim)
                .monospacedDigit()
            HStack(spacing: 0) {
                hunkBulkButton("All", active: kept == total) { model.setAllHunks(true) }
                hunkBulkButton("None", active: kept == 0) { model.setAllHunks(false) }
            }
            .padding(1)
            .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    private func hunkBulkButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(active ? .primary : LensInk.dim)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(active ? Color.primary.opacity(0.10) : .clear, in: Capsule())
                // ≥ 24 pt hit area (text + 2×2 pt padding is ~17 pt) without moving anything around it
                .padding(.vertical, 5).contentShape(Rectangle()).padding(.vertical, -5)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    /// Unchanged paragraphs as calm text; each changed block in a card with a keep/reject checkbox.
    private var hunkList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(model.hunks) { hunk in
                if hunk.isChanged {
                    hunkCard(hunk)
                } else if !hunk.original.allSatisfy(\.isWhitespace) {
                    Text(Self.trimmedNewlines(hunk.original))
                        .font(.system(size: 13))
                        .foregroundStyle(LensInk.dim)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hunkCard(_ hunk: DiffHunk) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button { model.toggleHunk(hunk.id) } label: {
                Image(systemName: hunk.accepted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(hunk.accepted ? LensInk.accent : Color.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help(hunk.accepted ? "Keep this edit (click to reject)" : "Rejected: your original stays (click to keep)")
            let before = Self.trimmedNewlines(hunk.original), after = Self.trimmedNewlines(hunk.revised)
            let blankOnly = before.allSatisfy(\.isWhitespace) && after.allSatisfy(\.isWhitespace)
            Text(blankOnly ? AttributedString("Line break change") : hunkAttributed(original: before, revised: after, rejected: !hunk.accepted))
                .font(.system(size: 13))
                .lineSpacing(4)
                .italic(blankOnly)
                .textSelection(.enabled)
                .opacity(hunk.accepted ? 1 : 0.55)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(hunk.accepted ? LensInk.accent.opacity(0.06) : Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(hunk.accepted ? LensInk.accent.opacity(0.22) : Color.primary.opacity(0.08), lineWidth: 0.8)
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hunk.accepted)
    }

    private static func trimmedNewlines(_ s: String) -> String {
        var t = Substring(s)
        while let last = t.last, last.isNewline { t = t.dropLast() }
        return String(t)
    }

    /// Word diff; `rejected` shows what stays (removed words as plain text) with the proposed words struck through.
    private func hunkAttributed(original: String, revised: String, rejected: Bool) -> AttributedString {
        guard rejected else { return diffAttributed(original: original, revised: revised) }
        var out = AttributedString()
        for seg in TextDiff.diff(original: original, revised: revised) {
            switch seg {
            case .same(let s), .removed(let s):
                out.append(AttributedString(s))
            case .added(let s):
                var part = AttributedString(s)
                part.foregroundColor = .secondary
                part.strikethroughStyle = .single
                out.append(part)
            }
        }
        return out
    }

    /// Display-only word diff (Replace/Copy use `effectiveResultText`, never this). A thin space separates a
    /// removed run from the added run right after it so the words don't jam ("isare" → "is are").
    private func diffAttributed(original: String, revised: String) -> AttributedString {
        var out = AttributedString()
        var previousWasRemoved = false
        for seg in TextDiff.diff(original: original, revised: revised) {
            switch seg {
            case .same(let s):
                out.append(AttributedString(s))
                previousWasRemoved = false
            case .removed(let s):
                var part = AttributedString(s)
                part.foregroundColor = DiffInk.removed(colorScheme)
                part.strikethroughStyle = .single
                part.backgroundColor = DiffInk.removedFill(colorScheme)
                out.append(part)
                previousWasRemoved = true
            case .added(let s):
                if previousWasRemoved { out.append(AttributedString("\u{2009}")) }
                var part = AttributedString(s)
                part.foregroundColor = DiffInk.added(colorScheme)
                part.backgroundColor = DiffInk.addedFill(colorScheme)
                out.append(part)
                previousWasRemoved = false
            }
        }
        return out
    }

    private func pickRow(_ option: PickOption, selected: Bool, spec: String = "") -> some View {
        let isError = option.value == PickSources.errorMarker
        let icon = isError
            ? "exclamationmark.triangle"
            : spec.hasPrefix("lens:remote-files") ? (option.value == PickSources.typeFilename ? "character.cursor.ibeam" : "doc")
            : (option.value == PickSources.editSSHConfig.value ? "gearshape" : option.value.hasPrefix("/") ? "doc" : "server.rack")
        return HStack(spacing: 10) {
            Image(systemName: icon)
                .frame(width: 18)
                .foregroundStyle(isError ? .orange : (selected ? LensInk.text : LensInk.dim))
            Text(option.title).lineLimit(1).truncationMode(.middle)
            Spacer()
        }
        .font(.system(size: 14))
        .foregroundStyle(isError ? .orange : (selected ? LensInk.text : .primary))
        .padding(.horizontal, 10).padding(.vertical, 7)
        .lensRowBackground(!isError && selected, radius: 7)
        .contentShape(Rectangle())
    }

    /// Height of a section header row, plus the stack spacing after it (LensPanel.size adds this per header).
    static let sectionHeaderStep: CGFloat = 24

    /// Index in `model.items` of each section's first row.
    static func sectionStarts(_ sections: [PaletteSection]) -> [Int] {
        var at = 0
        return sections.map { s in defer { at += s.items.count }; return at }
    }

    /// Quiet small-caps label over a group of path rows: says once what ⏎ does ("UPLOAD TO SERVER").
    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(LensInk.dim)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.bottom, 3)
            .frame(maxWidth: .infinity, minHeight: Self.sectionHeaderStep - 2, maxHeight: Self.sectionHeaderStep - 2, alignment: .bottomLeading)
            .accessibilityAddTraits(.isHeader)
    }

    /// Row label: the action title, or, for a path row under its action's header, name (strong) + folder (muted).
    @ViewBuilder private func rowLabel(_ item: PaletteItem, selected: Bool, disabled: Bool, grouped: Bool) -> some View {
        if grouped, let path = item.path {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(path.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    .layoutPriority(1)
                if !path.directory.isEmpty {
                    Text(path.directory)
                        .font(.system(size: 12.5))
                        .foregroundStyle(disabled ? AnyShapeStyle(.tertiary) : selected ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(LensInk.dim))
                        .lineLimit(1).truncationMode(.head)
                }
            }
        } else if model.pill.isNumbered {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.title).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                Text(model.toolDetail(item))
                    .font(.system(size: 12.5))
                    .foregroundStyle(disabled ? AnyShapeStyle(.tertiary) : selected ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(LensInk.dim))
                    .lineLimit(1).truncationMode(.tail)
            }
        } else {
            Text(item.title).lineLimit(1).truncationMode(.middle)
        }
    }

    /// `number` (Tools): the badge of the row 1–9 that bare `1`–`9` / `⌘1`–`⌘9` run; the title gets its one-line detail beside it.
    private func row(_ item: PaletteItem, selected: Bool, disabledReason: String?, grouped: Bool, number: Int? = nil) -> some View {
        let disabled = disabledReason != nil
        let fullPath = item.path?.full
        return HStack(spacing: 10) {
            if model.pill.isNumbered {
                Text(number.map { $0 <= 9 ? "\($0)" : "" } ?? "")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(selected ? LensInk.text : LensInk.dim)
                    .frame(width: 20, height: 20)
                    .background(number.map { $0 <= 9 } == true ? (selected ? Color.white.opacity(0.18) : Color.primary.opacity(0.08)) : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .accessibilityLabel(number.map { $0 <= 9 ? "Row \($0)" : "" } ?? "")
            }
            Image(systemName: symbol(item)).frame(width: 18)
                .foregroundStyle(disabled ? AnyShapeStyle(.tertiary) : (selected ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(LensInk.dim)))
            rowLabel(item, selected: selected, disabled: disabled, grouped: grouped)
            Spacer(minLength: 8)
            if let reason = disabledReason {
                let short = reason.hasPrefix("Needs ") ? reason : reason.lowercased().contains("not installed") ? "Not set up" : "Unavailable"
                Text(short)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(LensInk.dim)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            } else if let badge = rowBadge(item) {
                Text(badge)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(selected ? LensInk.dim : LensInk.dim)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((selected ? Color.white.opacity(0.18) : Color.primary.opacity(0.06)), in: Capsule())
            }
        }
        .font(.system(size: 14))
        // one dimming step only (secondary ink), so a disabled row reads as disabled without vanishing
        .foregroundStyle(disabled ? AnyShapeStyle(LensInk.dim) : (selected ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary)))
        .padding(.horizontal, 10).padding(.vertical, 7)
        .lensRowBackground(!disabled && selected, radius: 7)
        .contentShape(Rectangle())
        .help([disabledReason, fullPath].compactMap { $0 }.joined(separator: "\n"))
    }

    private func rowBadge(_ item: PaletteItem) -> String? {
        // the same action on the same file already running in the background: say how far it is
        if let subject = item.entity?.target,
           let job = JobCenter.shared.backgroundActive.first(where: { $0.subject == subject && $0.actionID == item.action.id }) {
            if job.state == .queued { return "Waiting…" }
            let verb = job.kind == .transfer ? (job.actionID == "path-scp-down" ? "Downloading" : "Uploading") : "Running"
            return job.progress?.fraction.map { "\(verb) \(Int($0 * 100))%" } ?? "\(verb)…"
        }
        if item.action.background { return "Background" }
        if item.action.instantUnlessReply {
            return model.ctx.hasQuotedThread ? "Preview" : "Instant"
        }
        if item.action.clipboardMarkdown || !item.action.preview { return "Instant" }
        return nil
    }

    private var footer: some View {
        HStack {
            footerShortcuts
            Spacer()
            if showsQuickCue {
                Button(action: toggleQuickMenu) {
                    HStack(spacing: 4) {
                        Keycaps("⌘K")
                        Text("Actions").font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(model.quickOpen ? LensInk.accent : LensInk.dim)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).focusEffectDisabled()
                .help("Search the actions of this row or panel (⌘K)").accessibilityLabel("Actions")
                .padding(.trailing, 8)
            }
            if !model.isDragOutStep {   // compact steps give the keys the whole width (two lines)
                HStack(spacing: 4) {
                    LensIrisIcon(size: 11)
                    Text("Lens").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(LensInk.dim)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .windowDragArea()
    }

    /// "⏎ Upload here   ↑↓ Select" with the key glyphs (⏎, ↑↓, ⌘Y, Esc) set medium so they scan before the words.
    private var footerShortcuts: some View {
        var out = AttributedString()
        for (i, group) in footerText.components(separatedBy: "   ").enumerated() {
            if i > 0 { out.append(AttributedString("   ")) }
            let parts = group.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[0].count <= 3 {
                var key = AttributedString(parts[0])
                key.font = .system(size: 11, weight: .medium)
                out.append(key)
                out.append(AttributedString("\u{00A0}" + parts[1].replacingOccurrences(of: " ", with: "\u{00A0}")))   // a key and its label never split across lines
            } else {
                out.append(AttributedString(group.replacingOccurrences(of: " ", with: "\u{00A0}")))
            }
        }
        return Text(out).font(.system(size: 11)).foregroundStyle(LensInk.dim).lineLimit(model.isDragOutStep ? 2 : 1)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The ⌘K Actions cue shows on every step the menu opens on.
    private var showsQuickCue: Bool {
        switch model.mode {
        case .running, .mark, .fileSet, .saveTo, .saved: false
        default: true
        }
    }

    /// The tab strip's key.
    private var pillHint: String { "Tab Next tab   " }

    private var footerText: String {
        let esc = "Esc \(model.escapeWord)"   // Back while a step is behind, Close only when none is
        switch model.mode {
        case .list where model.showsRecentList:
            return model.recentFooter(esc: esc)
        case .list where model.pill.isNumbered:
            return "⏎ \(model.acceptVerb)   Tab Next tab"
        case .list:
            return model.selectedItem?.entity?.kind == .path
                ? "⏎ \(model.acceptVerb)   ⌃C Copy path   ↑↓ Select   \(pillHint)⌘Y Activity   \(esc)"
                : "⏎ \(model.acceptVerb)   ↑↓ Select   \(pillHint)⌘Y Activity   \(esc)"
        case .pick: return "⏎ \(model.acceptVerb)   Type to filter   \(esc)"
        case .ask(let item, _, _, _, let suggestions):
            return "⏎ \(model.acceptVerb)\(item.action.askOptional || !suggestions.isEmpty ? "   ↑↓ Recent" : "")   \(esc)"
        case .running: return "Esc Background   ⌘. Cancel"
        case .result(_, _, _, let original, _, let replace):
            let keep = replace != nil ? " (stays in Activity)" : ""
            return original != nil ? "⌘D Toggle diff   \(esc)\(keep)" : "\(esc)\(keep)"
        case .message: return "⏎ Done   \(esc)"
        case .fileSet:
            return "Space Mark   ⌃A All shown   ⏎ \(model.inTerminal ? "Insert paths" : "Copy files")   ⌫ Remove   ⌘Z Undo   \(esc)"
        case .saveTo:
            return "⏎ \(model.acceptVerb)   Type a name   ↑↓ Select   Esc Back\(model.marksFromRecent ? "" : " to marks")"
        case .saved:
            return "⏎ Done   ↑↓ Select   Esc Close"
        case .grammarFast:
            return model.grammarShowPrompt || model.grammarShowThread ? GrammarFast.promptFooter : model.grammarThread != nil ? GrammarFast.threadFooter : GrammarFast.footer
        case .tool(let session):
            return session.footer
        case .chrome:
            let markHint = model.query.isEmpty || model.chrome.listBrowsing ? "Space Mark" : "↓ Space Mark"
            return "⏎ \(model.acceptVerb)   \(markHint)   Tab Scope"
        case .scpLine:
            let list = model.scp.completion.listOpen
            let pick = model.scp.direction == .upload ? "   ⌃O Pick files" : ""
            return "⏎ \(model.acceptVerb)   \(model.scp.part.isText ? (list ? "↑↓ Move   ⌃Y Next" : "↓ List   ⌃Y Complete") : "⌃Y Mark")   Tab Next part   ⌘1–⌘3 Mode   ⌃R Swap\(pick)\(list && model.scpShown.contains(where: \.forgettable) ? "   ⌫ Forget" : "")   \(list ? "Esc Close list" : esc)"
        case .sshForm:
            if model.ssh.transfer { return "⏎ \(model.acceptVerb)   ⌘V Paste   \(esc)" }
            if model.ssh.field == .usePassword { return "⏎ \(model.acceptVerb)   Space Use password   Tab Next box   ⌘1–⌘3 Mode   \(esc)" }
            if model.sshOpenSession != nil { return "⏎ Switch   ⌘⏎ Replace   Tab Next box   ⌘1–⌘3 Mode\(model.ssh.field == .host && !model.sshSuggestions.isEmpty ? "   ↑↓ Server" : "")   \(esc)" }
            return "⏎ \(model.acceptVerb)   Tab Next box   ⌘1–⌘3 Mode\(model.ssh.field == .host && !model.sshSuggestions.isEmpty ? "   ↑↓ Server" : "")   ⌘V Paste   \(esc)"
        case .mark:
            return model.markTyping
                ? "Space Types a space   ⏎ Done   ⌃N/⌃P Move   Tab Mark   Esc Clear"
                : model.markUpload
                    ? "Space Mark   → Open   ⏎ Send marked (or this row)   ⌘L Filter   \(esc)"
                    : model.marks.current?.fileSet != nil
                        ? "⏎ Open set   ⌃U Upload   \(esc)"
                        : "Space Mark   ⌃A All shown   ⏎ Save to a set…   ⌃U Upload   \(esc)"
        }
    }

    /// Show the search/input field only where typing does something (list, pick, ask).
    private var showsSearch: Bool {
        switch model.mode {
        case .list, .pick, .ask, .mark, .fileSet, .saveTo: true
        default: false
        }
    }

    private var placeholder: String {
        switch model.mode {
        case .pick: "Filter…"
        case .mark: model.markUpload ? "Filter:  *.png   !draft   docs/**/*.pdf" : "Filter files and sets:  *.png   !draft"
        case .fileSet(let name): "Filter \(name)…"
        case .saveTo: "New set name"
        case .ask(let item, _, _, let prompt, _): item.action.askPlaceholder ?? prompt
        case .list where model.pill == .screenshots: "Filter screenshots:  shot-2026   *.png   !draft"
        case .list where model.showsRecentList: "Filter:  *.png   **.pdf   !draft"
        default: "Filter actions…"
        }
    }

    // MARK: Grammar fast…

    /// Input on top, the polished result under it (never on the clipboard until a copy), an engine strip over both,
    /// a slim history rail on the left (⌘H), the prompt Markdown instead of both (⌘P). ⏎ = new line, ⌘⏎ polishes.
    static let grammarRailWidth: CGFloat = 168

    @ViewBuilder private var grammarFastContent: some View {
        VStack(spacing: 8) {
            grammarToolbar
            if model.grammarThread != nil { grammarThreadLine }
            HStack(alignment: .top, spacing: 10) {
                if model.grammarShowHistory { grammarRail }
                grammarEditor
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(alignment: .center, spacing: 10) {
              Group {
                if let e = model.grammarError {
                    HStack(spacing: 8) {
                        Label(e, systemImage: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(.orange).lineLimit(2)
                        if model.grammarCanRetry {
                            Button { retryGrammar?() } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.clockwise").font(.system(size: 11))
                                    Text("Retry").font(.system(size: 12, weight: .medium))
                                }
                                .foregroundStyle(AnyShapeStyle(LensInk.onPill))
                                .padding(.horizontal, 11).padding(.vertical, 4)
                                .lensPill(true)
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain).focusable(false).focusEffectDisabled()
                            .help("Run this text again (⌘⏎)").accessibilityLabel("Retry")
                        }
                    }
                } else if let n = model.grammarNotice {
                    Label(n, systemImage: "info.circle").font(.system(size: 12)).foregroundStyle(LensInk.warning).lineLimit(2)
                } else {
                    HStack(spacing: 6) {
                        if let o = model.grammarOriginShown { Text(o).fontWeight(.medium); Text("·") }
                        Text(GrammarFast.hint)
                    }
                    .font(.system(size: 12)).foregroundStyle(LensInk.dim).lineLimit(1)
                }
            }
              .frame(maxWidth: .infinity, alignment: .leading)
              if model.grammarOutput != nil, model.grammarChanges != .unchanged, !model.grammarViewingRun {
                  grammarOriginalToggle(on: model.grammarShowOriginal).fixedSize().layoutPriority(2)
              }
            }
            .frame(minHeight: 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(16)
        .overlay {
            if model.grammarShowPrompt || model.grammarShowThread { grammarPromptOverlay }
        }
        .onChange(of: model.grammarText) { model.grammarError = nil }
        .onChange(of: model.grammarFocusRequest) { _, want in
            guard let want else { return }
            model.grammarFocusRequest = nil
            grammarFocused = want == .input
            model.grammarOutputFocused = want == .output
        }
    }

    /// `[clock]  Sonnet ⌘1 · Haiku ⌘2 ………… Prompt ⌘P`
    private var grammarToolbar: some View {
        HStack(spacing: 8) {
            Button { model.grammarShowHistory.toggle() } label: {
                Image(systemName: "sidebar.left").font(.system(size: 13))
                    .foregroundStyle(model.grammarShowHistory ? LensInk.accent : LensInk.dim)
                    .frame(width: 26, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false).focusEffectDisabled()
            .help("History (⌘H)").accessibilityLabel("History")
            HStack(spacing: 2) {
                ForEach(GrammarEngine.allCases, id: \.self) { e in
                    let on = e == model.grammarEngine
                    Button { model.setGrammarEngine(e) } label: {
                        Text(e.title).font(.system(size: 12, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? AnyShapeStyle(LensInk.onPill) : AnyShapeStyle(LensInk.dim))
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .lensPill(on)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain).focusable(false).focusEffectDisabled()
                    .help("\(e.title) (Tab to switch)")
                    .accessibilityLabel("\(e.title) engine")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(3)
            .lensPillTrack()
            if let thread = model.grammarThread { grammarThreadChip(thread) }
            Spacer()
            Button { model.grammarShowPrompt.toggle(); if model.grammarShowPrompt { model.grammarShowThread = false } } label: {
                HStack(spacing: 5) {
                    Image(systemName: "doc.text").font(.system(size: 11))
                    Text("Prompt").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(model.grammarShowPrompt ? AnyShapeStyle(LensInk.onPill) : AnyShapeStyle(LensInk.dim))
                .padding(.horizontal, 11).padding(.vertical, 5)
                .lensPill(model.grammarShowPrompt, off: Color.primary.opacity(0.06))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain).focusable(false).focusEffectDisabled()
            .help("Preview the shared prompt Markdown (read-only)").accessibilityLabel("Prompt")
        }
        .frame(height: 30)
    }

    /// `Thread context ⌘T`: on by default whenever a thread was captured
    private func grammarThreadChip(_ thread: ThreadContext) -> some View {
        let on = model.grammarUseThread
        return Button { model.toggleGrammarThread() } label: {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 11))
                Text("Thread context").font(.system(size: 12, weight: on ? .semibold : .medium))
                Text("⌘T").font(.system(size: 10)).opacity(0.55)
            }
            .foregroundStyle(on ? AnyShapeStyle(LensInk.onPill) : AnyShapeStyle(LensInk.dim))
            .padding(.horizontal, 11).padding(.vertical, 5)
            .lensPill(on, off: Color.primary.opacity(0.06))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).focusEffectDisabled()
        .help("Send the email thread with your text (⌘T)")
        .accessibilityLabel("Thread context").accessibilityValue(on ? "on" : "off")
    }

    /// `Thread: 4 messages · Anna, Raj, you · 1.2k words`: a click shows the captured context (read-only), exactly what is sent
    private var grammarThreadLine: some View {
        HStack(spacing: 6) {
            Button { model.toggleGrammarThreadPreview() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "envelope.open").font(.system(size: 11))
                    Text(model.grammarThread?.statusLine ?? "").font(.system(size: 12)).lineLimit(1)
                    Text("· click to see what is sent").font(.system(size: 11)).foregroundStyle(LensInk.dim)
                    if model.grammarThread != nil && !model.grammarUseThread { Text("· off").font(.system(size: 11)).foregroundStyle(LensInk.dim) }
                }
                .foregroundStyle(model.grammarUseThread ? LensInk.dim : LensInk.dim)
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false).focusEffectDisabled()
            .help("Show the thread that is sent with your text").accessibilityLabel("Thread status")
        }
    }

    /// The left rail: `+ New` and recent polishes & 48h auto-saved drafts, newest first (click recalls; `×` hides/deletes immediately).
    private var grammarRail: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { model.newGrammar() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                    Text("New").font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(LensInk.dim)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false).focusEffectDisabled()
            .help("Start a new polish").accessibilityLabel("New polish")
            if model.grammarHistory.entries.isEmpty {
                Text("Polishes, runs and drafts\nappear here").font(.system(size: 11)).foregroundStyle(LensInk.dim).padding(.top, 8).padding(.horizontal, 4)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(model.grammarHistory.entries) { e in
                            let on = e.id == model.grammarCurrentEntry
                            HStack(spacing: 4) {
                                Button { model.recallGrammar(e) } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(e.title).font(.system(size: 12)).lineLimit(1).foregroundStyle(on ? Color.primary : Color.primary.opacity(0.85))
                                        HStack(spacing: 4) {
                                            if e.unseen { Circle().fill(LensInk.accent).frame(width: 6, height: 6).accessibilityLabel("Not seen yet") }
                                            if e.isDraft && !e.isRunning {
                                                Text(e.error == nil ? "Draft" : "Not polished").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(LensInk.warning)
                                            } else if e.isRunning {
                                                ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 10, height: 10)
                                                Text("Running").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(LensInk.accent)
                                            } else {
                                                Text(e.engineTitle).font(.system(size: 10)).foregroundStyle(LensInk.dim)
                                            }
                                            Text("· \(RecentFiles.age(e.createdAt, now: Date()))").font(.system(size: 10)).foregroundStyle(LensInk.dim)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).focusable(false).focusEffectDisabled()
                                .accessibilityLabel(e.isDraft ? "Draft: \(e.title)" : "History: \(e.title)")
                                if !e.isRunning { Button { model.removeGrammarEntry(e.id) } label: {
                                    Image(systemName: "xmark").font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(LensInk.dim.opacity(0.75))
                                        .frame(width: 18, height: 18)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).focusable(false).focusEffectDisabled()
                                .help("Remove from history").accessibilityLabel("Remove \(e.title)") }
                            }
                            .padding(.leading, 8).padding(.trailing, 4).padding(.vertical, 5)
                            .background(on ? LensInk.accent.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }
        }
        .frame(width: Self.grammarRailWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.trailing, 6)
        .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.07)).frame(width: 1) }
    }

    private var grammarHasResult: Bool { model.grammarOutput != nil || model.grammarViewingRun }

    /// Input; once a polish is running or done, the result sits under it with its summary and the Copy button.
    private var grammarEditor: some View {
        VStack(spacing: 8) {
            TextEditor(text: $model.grammarText)
                .font(.system(size: 14))
                .scrollContentBackground(.hidden)
                .focused($grammarFocused)
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: grammarHasResult ? 150 : .infinity)
                .lensSearchBox()
                .overlay(alignment: .topLeading) {
                    if model.grammarText.isEmpty {
                        // Align with macOS NSTextView's 5 pt horizontal lineFragmentPadding + 0 pt top inset inside `.padding(8)`
                        Text("Paste or type the text to polish").foregroundStyle(LensInk.dim).font(.system(size: 14))
                            .padding(.top, 8).padding(.leading, 13).allowsHitTesting(false)
                    }
                }
            if grammarHasResult { grammarResult }
        }
    }

    private var grammarResult: some View {
        let changes = model.grammarChanges
        let original = model.grammarCurrentEntry.flatMap { model.grammarHistory.entry($0) }?.original ?? ""
        let showingOriginal = model.grammarShowOriginal && model.grammarOutput != nil
        let marks: [NSRange] = {
            guard case .words(let changed, let removed)? = changes else { return [] }
            return showingOriginal ? removed : changed
        }()
        return VStack(alignment: .leading, spacing: 6) {
            // Copy buttons never shrink or truncate (fixed size, higher layout priority). The summary sits beside them when it fits,
            // else on its own line above them (rail open, long summary). ⌘D Show original lives under the result, not here.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    grammarSummaryRow(changes: changes, showingOriginal: showingOriginal)
                    Spacer(minLength: 8)
                    grammarCopyRow
                }
                VStack(alignment: .leading, spacing: 4) {
                    grammarSummaryRow(changes: changes, showingOriginal: showingOriginal)
                    HStack(spacing: 8) { Spacer(minLength: 0); grammarCopyRow }
                }
            }
            .frame(minHeight: 24)
            Group {
                if let out = model.grammarOutput {
                    GrammarResultText(text: showingOriginal ? original : out, marks: marks, focused: model.grammarOutputFocused) { model.grammarOutputFocused = $0 }
                        .padding(.horizontal, 5).padding(.vertical, 0)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LensInk.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(LensInk.accent.opacity(0.25)))
        }
        .frame(maxHeight: .infinity)
    }

    /// `Polished · 4.1s · Sonnet` + the `Rewritten` badge (or the Polishing… line while a run is open).
    private func grammarSummaryRow(changes: GrammarChanges.Result?, showingOriginal: Bool) -> some View {
        HStack(spacing: 8) {
            if model.grammarViewingRun, let status = model.grammarViewedStatus {
                ProgressView().controlSize(.small)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text("Polishing · " + status.text(now: ctx.date)).font(.system(size: 12)).foregroundStyle(LensInk.dim).lineLimit(2)
                }
                .accessibilityIdentifier("grammar-run-status")
                Spacer(minLength: 6)
                Button { cancelGrammar?() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "xmark.circle").font(.system(size: 11))
                        Text("Cancel").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(AnyShapeStyle(LensInk.onPill))
                    .padding(.horizontal, 11).padding(.vertical, 4)
                    .lensPill(false, off: Color.primary.opacity(0.10))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).focusable(false).focusEffectDisabled()
                .help("Stop this polish: your text is kept").accessibilityLabel("Cancel")
            } else if model.grammarViewingRun {
                ProgressView().controlSize(.small)
                Text("Polishing…").font(.system(size: 12)).foregroundStyle(LensInk.dim).lineLimit(1)
            } else {
                Text(showingOriginal ? GrammarChanges.originalNote : (model.grammarSummary ?? "Polished")).font(.system(size: 12)).foregroundStyle(LensInk.dim).lineLimit(1)
                if changes == .rewritten && !showingOriginal {
                    Text(GrammarChanges.rewrittenLabel).font(.system(size: 11, weight: .semibold)).foregroundStyle(LensInk.text)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.white.opacity(0.16), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                        .help(GrammarChanges.rewrittenHelp).accessibilityLabel(GrammarChanges.rewrittenLabel)
                        .fixedSize()
                }
            }
        }
    }

    private var grammarCopyRow: some View {
        HStack(spacing: 8) {
            ForEach(model.grammarCopyButtons, id: \.self) { f in grammarCopyButton(f) }
        }
        .fixedSize().layoutPriority(2)
    }

    /// `Show original` ⌘D: the pane shows your text, its removed words marked; the polished result and the copy buttons are not touched.
    private func grammarOriginalToggle(on: Bool) -> some View {
        Button { model.toggleGrammarOriginal() } label: {
            HStack(spacing: 5) {
                Image(systemName: on ? "arrow.uturn.forward" : "arrow.uturn.backward").font(.system(size: 11))
                Text(on ? GrammarChanges.showPolished : GrammarChanges.showOriginal).font(.system(size: 12, weight: .medium))
                Text("⌘D").font(.system(size: 10)).opacity(0.7)
            }
            .foregroundStyle(on ? AnyShapeStyle(LensInk.onPill) : AnyShapeStyle(LensInk.text))
            .padding(.horizontal, 11).padding(.vertical, 4)
            .lensPill(on, off: Color.primary.opacity(0.10))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).focusEffectDisabled()
        .help(on ? "Back to the polished text" : "Your text again, with the words that were removed marked (⌘D). Changed words in the result are underlined.")
        .accessibilityLabel(on ? GrammarChanges.showPolished : GrammarChanges.showOriginal)
    }

    /// One copy button: `Copy` (plain prose) or `Copy for Email` · `Copy for Webex` · `Copy Markdown`; the one used says `Copied ✓`.
    /// The default one (⌃C / ⌘⇧C) carries the shortcut hint: it follows the app the window was opened over.
    private func grammarCopyButton(_ f: GrammarCopy.Format) -> some View {
        let done = model.grammarCopied == f
        let isDefault = model.grammarOutput.map { out in
            GrammarCopy.defaultFormat(target: model.grammarCurrentEntry.flatMap { model.grammarHistory.entry($0) }?.target, result: out) == f
        } ?? false
        return Button { copyGrammar?(f) } label: {
            HStack(spacing: 5) {
                Image(systemName: done ? "checkmark" : "doc.on.doc").font(.system(size: 11))
                Text(done ? GrammarFast.copiedMessage : f.title).font(.system(size: 12, weight: .medium))
                if isDefault && !done { Text("⌃C").font(.system(size: 10)).opacity(0.55) }
            }
            .foregroundStyle(AnyShapeStyle(LensInk.onPill))
            .padding(.horizontal, 11).padding(.vertical, 4)
            .lensPill(true)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).focusEffectDisabled()
        .help(f == .email ? "Rich text for an email body (HTML), made from the saved result file"
              : f == .webex ? "Markdown the way Webex takes it (tables become a code block)"
              : f == .markdown ? "The result as Markdown, as saved"
              : "Copy the polished text to the clipboard")
        .accessibilityLabel(f.title)
    }

    /// Floating read-only Prompt Preview overlay: never replaces or hijacks the user's text editor underneath.
    private var grammarPromptOverlay: some View {
        ZStack {
            Color.black.opacity(0.5)
                .contentShape(Rectangle())
                .onTapGesture { model.grammarShowPrompt = false; model.grammarShowThread = false }
            grammarPrompt
                .padding(14)
                .frame(width: 640, height: 390)
                .background(LensInk.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
        }
    }

    /// Read-only preview of the shared prompt Markdown (`grammar-agent/CLAUDE.md`).
    private var grammarPrompt: some View {
        let isThread = model.grammarShowThread && model.grammarThread != nil
        let text = isThread ? (model.grammarThread?.previewText ?? "") : GrammarAgent.prompt(for: model.grammarEngine)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: isThread ? "envelope.open" : "doc.text").font(.system(size: 12)).foregroundStyle(LensInk.accent)
                Text(isThread ? ThreadContext.previewTitle : "Prompt Preview · \(GrammarPrompt.sourceLabel)")
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(LensInk.text)
                if !isThread {
                    Text("Edit Grammar Prompt… (⌘K) changes it")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(LensInk.dim)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.07), in: Capsule())
                }
                Spacer()
                Button { model.grammarShowPrompt = false; model.grammarShowThread = false } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(LensInk.dim)
                }
                .buttonStyle(.plain).focusable(false).focusEffectDisabled()
                .help("Close preview (Esc)").accessibilityLabel("Close prompt preview")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                        let heading = line.hasPrefix("#")
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 12, weight: heading ? .semibold : .regular, design: .monospaced))
                            .foregroundStyle(heading ? LensInk.accent : Color.primary.opacity(0.88))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .textSelection(.enabled)
                .padding(10)
            }
            .lensSearchBox()
            Text(isThread ? "Read-only · sent to Sonnet or Haiku with your text · Esc or click outside to close" : "Used by Sonnet and Haiku · Esc or click outside to close")
                .font(.system(size: 11)).foregroundStyle(LensInk.dim)
        }
    }

    // MARK: SSH to server…

    /// Server (completions under it, recent first) · Panes · Then run (typed after login, prefilled per server) ·
    /// Password (only for a `[pam]` server, hidden, ⌘V pastes).
    @ViewBuilder private var sshFormContent: some View {
        let suggestions = model.sshSuggestions
        VStack(alignment: .leading, spacing: 8) {
          if !model.ssh.transfer { sshPanelStrip }
          if model.ssh.transfer {
            sshBox("Server", hint: "logs in with a password ([pam] in ssh.ini)") {
                Text(model.ssh.host).foregroundStyle(LensInk.dim).frame(maxWidth: .infinity, alignment: .leading)
            }
          } else {
            sshBox("Server", hint: "type to filter · ⌃N / ↓ list") {
                TextField("utm, prod-web1, me@host…", text: $model.ssh.host)
                    .focused($sshFocus, equals: .host)
                    .onChange(of: model.ssh.host) { model.ssh.highlighted = nil; model.ssh.note = nil; model.sshRefreshRun(); model.onLayout?() }
            }
            if model.sshSuggestionsVisible {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(suggestions.indices, id: \.self) { i in
                        let on = model.ssh.highlighted == i
                        HStack(spacing: 8) {
                            Image(systemName: "server.rack").font(.system(size: 11))
                            Text(suggestions[i]).font(.system(size: 13)).lineLimit(1)
                            if model.ssh.rules.isPAM(suggestions[i]) { Text("password").font(.system(size: 10, weight: .medium)).opacity(0.7) }
                            Spacer()
                        }
                        .foregroundStyle(on ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(LensInk.dim))
                        .padding(.horizontal, 8).frame(height: 26)
                        .lensRowBackground(on, radius: 6)
                        .contentShape(Rectangle())
                        .onTapGesture { model.ssh.host = suggestions[i]; model.ssh.highlighted = nil; model.ssh.field = .panes }
                    }
                }
                .padding(.leading, 88)
            }
            sshBox("Panes", hint: "stacked top to bottom · 1–\(SSHSpace.maxPanes), empty = \(SSHSpace.defaultPanes)") {
                TextField("\(SSHSpace.defaultPanes)", text: $model.ssh.panes)
                    .focused($sshFocus, equals: .panes)
                    .frame(width: 60)
                    .onChange(of: model.ssh.panes) { model.ssh.note = nil }
            }
            if let open = model.sshOpenSession {
                Label("Session “\(model.sshTarget)” is open · ⏎ Switch · ⌘⏎ Replace", systemImage: "rectangle.on.rectangle")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(LensInk.accent)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(LensInk.accent.opacity(0.14), in: Capsule())
                    .help("Rex session \(open)")
                    .accessibilityIdentifier("ssh-session-open")
            }
            sshBox("Then run", hint: "typed after login · | = per pane", chip: model.sshRunRemembered ? AnyView(rememberedChip) : nil) {
                // only a person's edit (the binding's setter) stops a new Server from refilling it
                TextField("nothing", text: Binding(get: { model.ssh.run }, set: { v in
                    guard v != model.ssh.run else { return }
                    model.ssh.run = v
                    model.ssh.runEdited = true
                }))
                    .focused($sshFocus, equals: .run)
                    .frame(width: 260)
            }
          }
            if model.sshToggleShown { sshPasswordToggle }
            if model.sshNeedsPassword {
                sshBox("Password", hint: "typed every time, never stored") {
                    SecureField("for \(model.sshTarget)", text: $model.ssh.password)
                        .focused($sshFocus, equals: .password)
                        .onChange(of: model.ssh.password) { model.ssh.note = nil }
                }
            }
            if let note = model.ssh.note {
                Label(note, systemImage: "info.circle").font(.system(size: 12)).foregroundStyle(.orange)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: model.sshTarget) { model.sshTargetReset(); model.sshRefreshRun(); sshTargetChanged() }
    }

    /// `remembered ×` beside Then run: this value is a carry-over from an earlier login; × forgets it.
    private var rememberedChip: some View {
        HStack(spacing: 4) {
            Text("remembered").font(.system(size: 10, weight: .medium))
            Button { clearSSHRun() } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                .buttonStyle(.plain).focusable(false)
                .help("Forget this Then run (the server's [run] line shows instead)")
                .accessibilityLabel("Clear remembered Then run")
        }
        .foregroundStyle(LensInk.accent)
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(LensInk.accent.opacity(0.14), in: Capsule())
        .accessibilityIdentifier("ssh-run-remembered")
    }

    /// 8 pt gap + the strip's own height: what the panel's two steps add to their size.
    static let panelStripHeight: CGFloat = 42

    /// `SSH ⌘1 · SCP ↓ Download ⌘2 · SCP ↑ Upload ⌘3`: Format Text's mode strip (accent pill on the active mode), clickable.
    private var sshPanelStrip: some View {
        HStack(spacing: 2) {
            ForEach(SSHPanelMode.allCases, id: \.self) { m in
                let on = m == model.sshPanelMode
                Button { switchSSHPanel(m) } label: {
                    HStack(spacing: 5) {
                        Text(m.title).font(.system(size: 12, weight: on ? .semibold : .medium))
                        Text("⌘\(m.number)").font(.system(size: 10)).opacity(0.55)
                    }
                    .foregroundStyle(on ? AnyShapeStyle(LensInk.onPill) : AnyShapeStyle(LensInk.dim))
                    .padding(.horizontal, 11).padding(.vertical, 4)
                    .lensPill(on)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .focusEffectDisabled()
                .help("\(m.title) (⌘\(m.number), ⌃Tab)")
                .accessibilityLabel("\(m.title) mode")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer()
        }
        .padding(3)
        .lensPillTrack()
        .frame(height: Self.panelStripHeight - 8)
    }

    /// `Log in with a password`: a 24 pt checkbox under Then run (no text field: the focus ring is drawn from `ssh.field`).
    private var sshPasswordToggle: some View {
        let on = model.ssh.usePassword, focused = model.ssh.field == .usePassword
        return HStack(spacing: 10) {
            Text("Login").font(.system(size: 13, weight: .medium)).foregroundStyle(LensInk.dim).frame(width: 78, alignment: .trailing)
            Button { model.sshSetUsePassword(!model.ssh.usePassword) } label: {
                HStack(spacing: 8) {
                    Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 17))
                        .foregroundStyle(on ? AnyShapeStyle(LensInk.accent) : AnyShapeStyle(LensInk.dim))
                    Text("Log in with a password").font(.system(size: 15))
                }
                .padding(.horizontal, 8).frame(minHeight: 28)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(focused ? LensInk.accent : .clear, lineWidth: 2))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false)
            .accessibilityLabel("Log in with a password").accessibilityValue(on ? "on" : "off")
            .accessibilityIdentifier("ssh-use-password")
            Text("no key · typed every time, never stored").font(.system(size: 11)).foregroundStyle(LensInk.dim).lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 38)
    }

    private func sshBox<Field: View>(_ label: String, hint: String, chip: AnyView? = nil, @ViewBuilder field: () -> Field) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(LensInk.dim).frame(width: 78, alignment: .trailing)
            field()
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
            if let chip { chip }
            Text(hint).font(.system(size: 11)).foregroundStyle(LensInk.dim).lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 38)
    }

    // MARK: SCP remote → local / SCP local → remote (one line, scp's order)

    static let scpLineWidth: CGFloat = RecentPillState.width
    static let scpRowHeight: CGFloat = 28
    static let scpListRows = 8
    /// fixed part widths (Remote path takes the rest), so the list can sit under its part
    static let scpPartWidth: [SCPPart: CGFloat] = [.send: 210, .server: 160, .saveTo: 200]
    static let scpJoinWidth: CGFloat = 22

    @ViewBuilder private var scpLineContent: some View {
        let dir = model.scp.direction
        let parts = dir.parts
        VStack(alignment: .leading, spacing: 8) {
            sshPanelStrip
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(parts.indices, id: \.self) { i in
                    if i > 0 {
                        // scp's own punctuation: host:path, source → destination
                        let colon = parts[i] == .remotePath
                        Text(colon ? ":" : "→").font(.system(size: colon ? 18 : 15, weight: .semibold)).foregroundStyle(LensInk.dim)
                            .frame(width: Self.scpJoinWidth, height: 34)
                    }
                    scpPartBox(parts[i])
                }
            }
            if model.scp.completion.listOpen { scpList }
            HStack(spacing: 6) {
                Image(systemName: "terminal").font(.system(size: 10))
                Text(model.scpPreview).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .foregroundStyle(LensInk.dim)
            if let note = model.scp.note {
                Label(note, systemImage: "info.circle").font(.system(size: 12)).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// One part: its small uppercase label, the box (accent border when active), the ghost greyed after the text.
    @ViewBuilder private func scpPartBox(_ p: SCPPart) -> some View {
        let dir = model.scp.direction
        let active = model.scp.part == p
        let width = Self.scpPartWidth[p]
        VStack(alignment: .leading, spacing: 4) {
            Text(p.label).font(.system(size: 9.5, weight: .semibold)).tracking(0.6)
                .foregroundStyle(active ? AnyShapeStyle(LensInk.accent) : AnyShapeStyle(.tertiary))
            ZStack(alignment: .leading) {
                if p == .send {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.on.doc").font(.system(size: 11))
                        Text(model.scp.sendLabel.isEmpty ? "⌃O picks files" : model.scp.sendLabel)
                            .lineLimit(1).truncationMode(.tail)
                        if active, dir == .upload {
                            Spacer(minLength: 0)
                            Button { pickUploadFiles() } label: {
                                Text("Pick files…").font(.system(size: 10.5, weight: .medium)).foregroundStyle(LensInk.accent)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(LensInk.accent.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain).focusable(false)
                            .help("Pick files… (⌃O)")
                            .accessibilityIdentifier("scp-pick-files")
                        }
                    }
                    .foregroundStyle(model.scp.send.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { model.scp.part = .send }
                } else {
                    if active, let ghost = model.scpGhost {
                        // the typed text, invisible, pushes the ghost to just after the caret
                        Text("\(Text(model.scpText(p)).foregroundColor(.clear))\(Text(ghost).foregroundColor(.secondary.opacity(0.55)))")
                            .lineLimit(1).allowsHitTesting(false)
                    }
                    TextField(Self.scpPlaceholder(p), text: scpBinding(p))
                        .focused($scpFocus, equals: p)
                        .onChange(of: model.scpText(p)) { model.scpTyped(p) }
                }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 14, design: p == .server ? .default : .monospaced))
            .padding(.horizontal, 9).frame(height: 34)
            .background(Color.primary.opacity(active ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(active ? LensInk.accent : Color.primary.opacity(0.10), lineWidth: active ? 2 : 1))
        }
        .frame(width: width)
        .frame(maxWidth: width == nil ? .infinity : width)
    }

    private static func scpPlaceholder(_ p: SCPPart) -> String {
        switch p {
        case .send: ""
        case .server: "utm, prod-web1…"
        case .remotePath: "/srv/file.png or ~/folder/"
        case .saveTo: LocalFolders.defaultSaveTo
        }
    }

    private func scpBinding(_ p: SCPPart) -> Binding<String> {
        Binding(get: { model.scpText(p) }, set: { v in
            switch p {
            case .send: break
            case .server: model.scp.server = v
            case .remotePath: model.scp.remotePath = v
            case .saveTo: model.scp.saveTo = v
            }
        })
    }

    /// The ⌃Y list under the active part: value, a tag ([pam] "password"), where it comes from / when it was copied.
    @ViewBuilder private var scpList: some View {
        let rows = model.scpShown
        let h = model.scp.completion.highlighted
        let width = Self.scpPartWidth[model.scp.part] ?? 0
        VStack(alignment: .leading, spacing: 1) {
            if rows.isEmpty {
                Text(model.scp.part == .remotePath ? "Nothing copied with \(model.scp.server.isEmpty ? "this server" : model.scp.server) yet · type a path" : "No matches")
                    .font(.system(size: 12)).foregroundStyle(LensInk.dim).padding(.horizontal, 8).frame(height: Self.scpRowHeight)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(rows.indices, id: \.self) { i in
                            let on = h == i, r = rows[i]
                            HStack(spacing: 8) {
                                Image(systemName: Self.scpRowSymbol(model.scp.part, r)).font(.system(size: 11)).frame(width: 14)
                                Text(r.value).font(.system(size: 13, design: model.scp.part == .server ? .default : .monospaced)).lineLimit(1).truncationMode(.middle)
                                if let b = r.badge { Text(b).font(.system(size: 10, weight: .medium)).opacity(0.75) }
                                Spacer(minLength: 12)
                                Text(r.meta).font(.system(size: 11)).lineLimit(1)
                                    .foregroundStyle(AnyShapeStyle(LensInk.dim))
                            }
                            .foregroundStyle(on ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary))
                            .padding(.horizontal, 8).frame(height: Self.scpRowHeight)
                            .lensRowBackground(on, radius: 6)
                            .contentShape(Rectangle())
                            .id(i)
                        }
                    }
                }
                .frame(height: CGFloat(min(max(rows.count, 0), Self.scpListRows)) * (Self.scpRowHeight + 1))
                .onChange(of: h) { _, n in if let n { proxy.scrollTo(n) } }
            }
        }
        .padding(4)
        .frame(width: max(width, 440))
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .padding(.leading, scpListOffset)
    }

    /// The x of the active part, so its list opens under it (Remote path / Save to: from the right when needed).
    private var scpListOffset: CGFloat {
        let parts = model.scp.direction.parts
        let inner = Self.scpLineWidth - 32
        var widths = parts.map { Self.scpPartWidth[$0] ?? 0 }
        let fixed = widths.reduce(0, +) + Self.scpJoinWidth * CGFloat(parts.count - 1)
        if let flex = parts.firstIndex(of: .remotePath) { widths[flex] = inner - fixed }
        guard let i = parts.firstIndex(of: model.scp.part) else { return 0 }
        let x = widths.prefix(i).reduce(0, +) + Self.scpJoinWidth * CGFloat(i)
        return max(0, min(x, inner - max(widths[i], 440)))
    }

    private static func scpRowSymbol(_ p: SCPPart, _ r: SCPChoice) -> String {
        switch p {
        case .server: "server.rack"
        case .saveTo: "folder"
        default: r.meta.hasPrefix("ssh.ini") || r.value.hasSuffix("/") ? "folder" : r.meta.hasPrefix("↑ ") ? "arrow.up.doc" : "doc"
        }
    }

    // MARK: mark files on screen

    static let markRowHeight: CGFloat = 30
    static let markVisibleRows = 12

    /// Consecutive rows from the same command under one header ("ls", "git status --short").
    static func markSections(_ files: [ScreenFile]) -> [(header: String?, start: Int, files: [ScreenFile])] {
        var out: [(header: String?, start: Int, files: [ScreenFile])] = []
        for (i, f) in files.enumerated() {
            if let last = out.last, last.header == f.source { out[out.count - 1].files.append(f); continue }
            out.append((f.source, i, [f]))
        }
        if out.count == 1, out[0].header == "screen" { out[0].header = nil }
        return out
    }

    static let fileRowHeight: CGFloat = 36

    @ViewBuilder private func fileSetContent(_ name: String) -> some View {
        let items = model.fileSetItems
        let total = FileSetLibrary.shared.set(named: name)?.items.count ?? 0
        let home = NSHomeDirectory()
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {   // compact (UI audit F1): the set, then what to do / what happened
                HStack(spacing: 6) {
                    Image(systemName: "folder").foregroundStyle(.orange)
                    Text(name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                    let all = FileSetLibrary.shared.set(named: name)?.items ?? []
                    Text("· \(total) \(FileSetMenu.noun(all, plural: total != 1).lowercased())").foregroundStyle(LensInk.dim)
                    Spacer()
                }
                let n = model.setSelection.count
                Text(model.fileSetNote ?? (n > 0 ? "\(n) marked · drag one of them to take all \(n)" : "Drag a row \(model.dropTargetPhrase)"))
                    .foregroundStyle(LensInk.dim).lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 4)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                            let present = FileSetLibrary.exists(item)
                            fileRow(item, present: present, cursor: i == model.selected, picked: model.setSelection.contains(item.id), home: home)
                                .id(item.id)
                                .overlay(FileDragArea(
                                    urls: {
                                        // dragging a picked row takes every picked file; any other row goes alone
                                        let take = model.setSelection.contains(item.id) ? model.fileSetTargets : [item]
                                        return FileSetActions.urls(take)
                                    },
                                    onClick: { flags in
                                        model.selected = i
                                        if flags.contains(.command) || flags.contains(.shift) {
                                            if model.setSelection.contains(item.id) { model.setSelection.remove(item.id) } else { model.setSelection.insert(item.id) }
                                        } else {
                                            model.setSelection = []
                                        }
                                    },
                                    onDoubleClick: { if present, item.host == nil { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) } },
                                    menu: {
                                        if !model.setSelection.contains(item.id) { model.setSelection = []; model.selected = i }
                                        return fileSetMenu(name, model.fileSetTargets)
                                    },
                                    onDragStart: { n in Log.info("sets", "drag out: \(n) file(s) from \(name) (palette)") }))
                        }
                        if items.isEmpty {
                            Text(total == 0 ? "This set is empty: mark files in a terminal or add them from Finder."
                                            : "Nothing matches “\(model.query)”.")
                                .foregroundStyle(LensInk.dim).padding(12)
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 6)
                }
                .onChange(of: model.selected) { _, s in
                    if items.indices.contains(s) { withAnimation(nil) { proxy.scrollTo(items[s].id) } }
                }
            }
        }
    }

    private func fileRow(_ item: FileSetItem, present: Bool, cursor: Bool, picked: Bool, home: String) -> some View {
        let ink: AnyShapeStyle = cursor ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary)
        let dim: AnyShapeStyle = cursor ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(LensInk.dim)
        return HStack(spacing: 10) {
            Image(systemName: picked ? "checkmark.square.fill" : "square")   // one grammar: the marking list's square checkbox
                .font(.system(size: 14))
                .foregroundStyle(picked ? AnyShapeStyle(Color.orange) : cursor ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(.quaternary))
                .frame(width: 16)
            ZStack {
                if item.host != nil {
                    Image(systemName: "server.rack").foregroundStyle(dim)
                } else {
                    Image(nsImage: present ? NSWorkspace.shared.icon(forFile: item.path) : NSWorkspace.shared.icon(for: .data))
                        .resizable().frame(width: 22, height: 22).opacity(present ? 1 : 0.35)
                }
                if !present {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.red)
                }
            }
            .frame(width: 24)
            Text(item.name + (item.isFolder ? "/" : ""))
                .strikethrough(!present)
                .foregroundStyle(present ? ink : dim)
                .lineLimit(1).truncationMode(.middle)
                .layoutPriority(1)
            Text(item.folder(home: home)).font(.system(size: 12)).foregroundStyle(dim).lineLimit(1).truncationMode(.head)
            Spacer(minLength: 4)
            if !present {
                Text("missing").font(.system(size: 10, weight: .medium)).foregroundStyle(dim)
            }
        }
        .font(.system(size: 14))
        .padding(.horizontal, 10)
        .frame(height: Self.fileRowHeight)
        .lensRowBackground(cursor, radius: 7, other: picked ? Color.orange.opacity(0.12) : .clear)
        .contentShape(Rectangle())
        .opacity(present ? 1 : 0.75)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: present)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name)\(present ? "" : ", missing")\(picked ? ", marked" : "")")
        .help(present ? item.path : "\(item.path) · no longer there; kept in the set in case it comes back")
    }

    /// The context summary on the list step only; from then on a › breadcrumb of the task (the app icon stays left).
    private var headerTitle: String {
        if case .list = model.mode { return model.ctx.headerSummary }
        return model.breadcrumb ?? model.ctx.headerSummary
    }

    /// ⏎ after marking: the typed name's row first (new set, or the existing one of that name), then every set with
    /// how many of the marks are new to it. A set that already has them all is dimmed (⏎ there says so, saves nothing).
    @ViewBuilder private var saveToContent: some View {
        let rows = model.saveRows
        let n = model.saveCount
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                            if i == 1 { sectionHeader("Or add to an existing set") }
                            saveRow(r, first: i == 0, count: n, selected: i == model.selected)
                                .id(i)
                                .onTapGesture { model.selected = i; chooseSaveRow(i) }
                        }
                        if let note = model.saveNote {
                            Label(note, systemImage: "info.circle").font(.system(size: 12.5)).foregroundStyle(.primary)
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
                                .padding(.top, 6)
                        }
                    }
                    .padding(8)
                }
                .onChange(of: model.selected) { _, s in withAnimation(nil) { proxy.scrollTo(s) } }
            }
        }
    }

    private func saveRow(_ r: PaletteModel.SaveRow, first: Bool, count: Int, selected: Bool) -> some View {
        let label = first ? (r.isNew ? "New set “\(r.name)”" : "Add to existing “\(r.name)”") : r.name
        let pill: String = r.new == 0 ? (r.isNew ? "\(count) files" : "all \(r.already) already in it")
            : r.isNew ? "\(r.new) file\(r.new == 1 ? "" : "s")" : "\(r.new) new" + (r.already > 0 ? " · \(r.already) already in it" : "")
        let full = !r.isNew && r.new == 0
        return HStack(spacing: 10) {
            Image(systemName: first ? (r.isNew ? "plus.circle.fill" : "arrow.turn.down.right") : "folder")
                .foregroundStyle(selected ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(first ? LensInk.accent : LensInk.dim))
                .frame(width: 18)
            Text(label).fontWeight(first ? .semibold : .regular).lineLimit(1).truncationMode(.middle)
            if !first { Text("\(r.total) files").font(.system(size: 12)).foregroundStyle(selected ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(LensInk.dim)) }
            Spacer(minLength: 8)
            Text(pill).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selected ? AnyShapeStyle(LensInk.text) : r.new > 0 && !r.isNew ? AnyShapeStyle(LensInk.success) : AnyShapeStyle(LensInk.dim))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(selected ? Color.white.opacity(0.2) : Color.primary.opacity(0.06), in: Capsule())
        }
        .font(.system(size: 14))
        .foregroundStyle(selected ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary))
        .padding(.horizontal, 10)
        .frame(height: first ? 46 : 38)
        .lensRowBackground(selected, radius: 7)
        .opacity(full && !selected ? 0.55 : 1)
        .contentShape(Rectangle())
    }

    /// After saving: what happened, then Done (⏎) · Open here · Upload · Mark more.
    @ViewBuilder private func savedContent(set: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(LensInk.dim).lineLimit(2)
                }
            }
            .padding(16)
            Divider().opacity(0.4)
            VStack(spacing: 2) {
                ForEach(Array(PaletteView.savedOptions(set, markMore: !model.marksFromRecent).enumerated()), id: \.offset) { i, o in
                    HStack(spacing: 10) {
                        Image(systemName: o.symbol).frame(width: 18)
                        Text(o.title)
                        Spacer()
                        if i == 0 { Text("⏎").font(.system(size: 11, weight: .medium)).opacity(0.7) }
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(i == model.selected ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary))
                    .padding(.horizontal, 10).frame(height: 38)
                    .lensRowBackground(i == model.selected, radius: 7)
                    .contentShape(Rectangle())
                    .onTapGesture { model.selected = i; chooseSaved(i) }
                }
            }
            .padding(8)
        }
    }

    /// Saved: Done · Open here · Upload · Mark more (not from Recent Files, which has no marking list behind it).
    static func savedOptions(_ set: String, markMore: Bool = true) -> [(title: String, symbol: String)] {
        let base = [("Done", "checkmark"), ("Open “\(set)” here", "folder"), ("Upload “\(set)” to server…", "arrow.up.doc")]
        return markMore ? base + [("Mark more files", "checklist")] : base
    }

    @ViewBuilder private var markContent: some View {
        let m = model.marks
        let inSet: [String: String] = Dictionary(FileSetLibrary.shared.sets.reversed().flatMap { set in set.items.map { ($0.id, set.name) } },
                                                 uniquingKeysWith: { _, newer in newer })
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {   // compact (UI audit F1): the folder, then the counts
              HStack(spacing: 6) {
                if let f = model.markFolder {
                    Text("Folder").foregroundStyle(LensInk.dim)
                    Text(PathDisplay(f.path, home: NSHomeDirectory()).full).font(.system(size: 11.5, design: .monospaced)).lineLimit(1).truncationMode(.head)
                    Text("· \(f.source)").foregroundStyle(LensInk.dim).lineLimit(1)
                }
                Spacer()
              }
                let hidden = m.hiddenMarkedCount
                let fileCount = m.files.filter { $0.fileSet == nil }.count
                Text(!model.markUpload && fileCount == 0 ? FileDoor.emptyNote(bundleID: model.ctx.bundleID, appName: model.ctx.appName, files: 0, sets: m.files.count) :
                    "\(model.markedCount) marked" + (model.markLevels.isEmpty ? "" : " in all") + (model.marksRestored != nil ? " · kept from before · ⌃A clears" : "") + (hidden > 0 ? " · \(hidden) hidden by the filter" : "") + " · \(model.markUpload ? m.shown.count : m.shown.filter { $0.fileSet == nil }.count) of \(model.markUpload ? m.files.count : fileCount) shown")
                    .foregroundStyle(LensInk.dim).lineLimit(1).truncationMode(.tail)
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 4)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(Self.markSections(m.shown).enumerated()), id: \.offset) { _, section in
                            if let h = section.header { sectionHeader(h) }
                            ForEach(Array(section.files.enumerated()), id: \.element.id) { j, f in
                                let i = section.start + j
                                markRow(f, selected: i == m.cursor, marked: markState(f, m), inSet: inSet[f.id])
                                    .onTapGesture {
                                        model.marks.setCursor(i)
                                        model.toggleCurrentMark(advance: 0)
                                        model.markTyping = false
                                    }
                                    .overlay { if !model.markUpload, let set = f.fileSet { setRowDrag(set, at: i) } }
                                    .id(f.id)
                            }
                        }
                        if m.shown.isEmpty, model.markUpload || !m.files.isEmpty {   // File Sets says it in the line above
                            Text(m.files.isEmpty ? "No files on this screen. Run ls (or anything that prints names) and try again."
                                                 : "Nothing matches “\(model.query)”. Marks you made stay.")
                                .foregroundStyle(LensInk.dim).padding(12)
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 6)
                }
                .onChange(of: m.cursor) { _, _ in
                    if let id = model.marks.current?.id { withAnimation(nil) { proxy.scrollTo(id) } }
                }
            }
            Divider().opacity(0.4)
            HStack(spacing: 6) {
                Text("Full path:").foregroundStyle(LensInk.dim)
                Text(m.current?.fileSet != nil ? "—" : m.current.map { $0.host.map { h in "\(h):" } ?? "" }.map { $0 + (m.current?.path ?? "") } ?? "—")
                    .font(.system(size: 11.5, design: .monospaced)).lineLimit(1).truncationMode(.head)
                    .textSelection(.enabled)
                Spacer()
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 18).padding(.vertical, 7)
        }
    }

    /// The checkbox of a mark row: a set row is full when all its present files are marked, a dash when some are;
    /// a missing file (in a set) is ✕, never marked.
    enum MarkState { case off, on, partial, missing }
    private func markState(_ f: ScreenFile, _ m: FileMarks) -> MarkState {
        if f.missing { return .missing }
        guard let set = f.fileSet else { return m.isMarked(f) ? .on : .off }
        let files = model.setFiles(set)
        return model.basket.isWhole(files) ? .on : model.basket.isPartial(files) ? .partial : .off
    }

    /// File Sets: a set row drags out as all its files; click opens it, right-click is the one set menu.
    private func setRowDrag(_ set: String, at i: Int) -> some View {
        let items = { FileSetLibrary.shared.set(named: set)?.items ?? [] }
        return FileDragArea(urls: { FileSetActions.urls(items()) },
                            onClick: { _ in model.marks.setCursor(i); openMarkedSet(set) },
                            menu: { fileSetMenu(set, items()) },
                            onDragStart: { n in Log.info("sets", "drag out: \(n) file(s) of set \(set) from the palette") })
            .help("Drag to attach all its files · click to open it · right-click for more")
    }

    private func markRow(_ f: ScreenFile, selected: Bool, marked state: MarkState, inSet: String?) -> some View {
        let marked = state == .on || state == .partial
        return HStack(spacing: 10) {
            Image(systemName: state == .on ? "checkmark.square.fill" : state == .partial ? "minus.square.fill" : state == .missing ? "xmark.square" : "square")
                .font(.system(size: 15))
                .foregroundStyle(marked ? AnyShapeStyle(Color.orange) : selected ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(.tertiary))
                .frame(width: 18)
                .opacity(f.fileSet != nil && !model.markUpload ? 0 : 1)   // File Sets: a set is opened, not marked
                .accessibilityHidden(true)
            Image(systemName: f.fileSet != nil ? "tray.full" : f.isFolder ? "folder" : "doc")
                .foregroundStyle(selected ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(LensInk.dim)).frame(width: 16)
            Text(f.display).font(.system(size: 13, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                .strikethrough(state == .missing).opacity(state == .missing ? 0.55 : 1)
            Spacer(minLength: 8)
            if let set = f.fileSet {
                let files = model.setFiles(set)
                let gone = files.filter(\.missing).count
                Text("\(files.count) file\(files.count == 1 ? "" : "s")" + (gone > 0 ? " · \(gone) missing" : "") + "  →")
                    .font(.system(size: 10.5)).foregroundStyle(selected ? LensInk.dim : LensInk.dim)
            } else if state == .missing {
                Text("missing · left out").font(.system(size: 10.5)).foregroundStyle(selected ? LensInk.dim : LensInk.dim)
            } else if f.isFolder && model.markUpload && model.markLevels.isEmpty && f.host == nil {
                Text("→").font(.system(size: 10.5)).foregroundStyle(selected ? LensInk.dim : LensInk.dim)
            }
            if let inSet {
                Text("in \(inSet)").font(.system(size: 10, weight: .medium))
                    .foregroundStyle(selected ? LensInk.dim : LensInk.dim)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((selected ? Color.white.opacity(0.18) : Color.primary.opacity(0.06)), in: Capsule())
            }
        }
        .foregroundStyle(selected ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary))
        .padding(.horizontal, 10)
        .frame(height: Self.markRowHeight)
        .lensRowBackground(selected, radius: 7)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(f.display)\(state == .on ? ", marked" : state == .partial ? ", partly marked" : state == .missing ? ", missing" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(f.fileSet.map { "File set \($0): \(model.markUpload ? "Space marks all its files, → opens it" : "⏎ or → opens it")" } ?? f.host.map { "\($0):\(f.path)" } ?? f.path)
    }

    private var appIcon: NSImage? {
        NSRunningApplication(processIdentifier: model.ctx.pid)?.icon
    }

    private func symbol(_ item: PaletteItem) -> String {
        item.action.symbol(for: item.entity)   // the action's own icon (DefaultActions), else its kind; never "terminal"
    }
}
