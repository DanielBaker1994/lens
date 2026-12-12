import AppKit
import ApplicationServices
import LensCore

/// Snapshot of the currently monitored compose target (used by the Review Drawer & Hover Micro-Popover).
struct WritingTargetSnapshot {
    let pid: pid_t
    let bundleID: String
    let appName: String
    let isEmail: Bool
    let mine: String
    let fullText: String
    let windowFrame: CGRect?
}

/// Unified floating Liquid Glass Lens widget controller (merges the old AppButton + GrammarBadge into one control).
/// - In email (Outlook, Outlook Web, Gmail) & Webex compose fields: runs local `WritingChecker` (spelling + grammar + clarity),
///   renders smooth category-colored underlines (native `AXBoundsForRange`, Chrome static-text leaves / text markers), shows a click-through-safe hover
///   micro-popover on underlined words, and opens the Anchored Review Drawer when clicking a badge with issues.
/// - In Ghostty / Finder: shows a calm, low-profile neutral glass iris pill on the right edge (never covers left-edge herdr tabs).
/// Event-driven (`AXTracker`): app switches, focus, typing (checks debounced 320 ms), window move/resize; a 2 s fallback
/// tick runs only while a watched app is in front. Scrolling hides underlines + popover at once and redraws 260 ms later.
@MainActor
final class AppButton {
    var onClick: (() -> Void)?
    var onOpenReview: (() -> Void)?
    var onShowKeys: (() -> Void)?
    var onFixGrammar: (() -> Void)?
    var onGrammarFast: (() -> Void)?
    var onStripFormatting: (() -> Void)?
    var onApplySingleIssue: ((WritingIssue, String, WritingTargetSnapshot) -> Void)?
    var onDismissIssue: ((WritingIssue) -> Void)?
    var onAddWordToDictionary: ((WritingIssue) -> Void)?
    var onVisibilityChanged: (() -> Void)?
    var isSuppressed: () -> Bool = { false }
    var configProvider: () -> Config = { Config.load() }
    /// Whether Apple FM can run now (set by the app from `LocalAI.status`); greys out the orb's grammar row.
    var fmUsableProvider: () -> Bool = { false }

    /// Apps the widget can appear in: menu title + bundle id (Chrome only on Outlook Web / Gmail).
    static let apps: [(name: String, id: String)] = [
        ("Outlook", "com.microsoft.Outlook"),
        ("Outlook Web / Gmail (Chrome)", "com.google.Chrome"),
        ("Webex", "Cisco-Systems.Spark"),
        ("Ghostty", "com.mitchellh.ghostty"),
        ("Finder", "com.apple.finder"),
    ]
    /// Grammar fast's outcome on the orb (nil = the usual state); `LensApp` sets it from `GrammarFast.State`.
    var grammarOrb: WidgetVisualState? { didSet { if grammarOrb != oldValue { forceRecheck() } } }
    static func isOn(_ id: String) -> Bool { UserDefaults.standard.object(forKey: "button." + id) as? Bool ?? true }
    static func set(_ id: String, _ on: Bool) { UserDefaults.standard.set(on, forKey: "button." + id) }

    /// The user's drag offset from the default anchor for one app (`orb.offsetX/Y.<bundleID>`), zero when never dragged.
    static func orbOffset(_ id: String) -> CGVector {
        let k = OrbLayout.defaultsKeys(bundleID: id), d = UserDefaults.standard
        return CGVector(dx: d.double(forKey: k.x), dy: d.double(forKey: k.y))
    }
    static func setOrbOffset(_ id: String, _ v: CGVector) {
        let k = OrbLayout.defaultsKeys(bundleID: id), d = UserDefaults.standard
        if OrbLayout.isZero(v) {
            d.removeObject(forKey: k.x)
            d.removeObject(forKey: k.y)
        } else {
            d.set(Double(v.dx), forKey: k.x)
            d.set(Double(v.dy), forKey: k.y)
        }
    }

    private let panel = BadgePanel()
    private let lines = UnderlinePanel()
    private let popover = IssuePopover()

    /// Current visual screen frame of the floating Lens pill (excluding transparent shadow margin, Cocoa coordinates).
    var currentFrame: NSRect? { panel.isVisible ? panel.frame.insetBy(dx: 10, dy: 10) : nil }
    var isCheckingPaused: Bool { pausedUntil.map { $0 > Date() } ?? false }
    var checkingPausedUntil: Date? { isCheckingPaused ? pausedUntil : nil }
    private(set) var currentIssues: [WritingIssue] = []
    private(set) var activeTarget: WritingTargetSnapshot?

    func pauseChecking(minutes: Int = 60) {
        pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
        cancelTypingCheck()
        cancelOverlaySettle()
        lines.orderOut(nil)
        popover.hide()
        issueScreenRects = []
        stopHoverMonitor()
        stopScrollMonitor()
        tracker.setTextNotifications(false)
        Log.info("button", "live checking paused for \(minutes) min")
    }

    func resumeChecking() {
        pausedUntil = nil
        lastText = ""
        Log.info("button", "live checking resumed")
        requestTick()
    }

    /// Forces an immediate recheck on the next cycle (called right after a fix, dismiss, dictionary add, or Undo).
    func forceRecheck() {
        lastText = ""
        lastCaret = nil
        cancelTypingCheck()
        popover.hide()
        tracker.syncToFrontmost()   // picks up a toggled app (menu) or a frontmost change we haven't heard about
        tick()
    }

    func hidePopover() {
        popover.hide()
    }

    /// Temporarily hides the orb pill & hover popover while an anchored overlay (Review Drawer) is open,
    /// without clearing `currentIssues` or `activeTarget`.
    func hideForOverlay() {
        panel.orderOut(nil)
        popover.hide()
        stopHoverMonitor()
    }

    private let tracker = AXTracker()
    /// Typing debounce: `WritingChecker` runs once keys pause this long (reset on every keystroke).
    static let typingDebounce: TimeInterval = 0.32
    /// Redraw delay after the last scroll / resize event.
    static let overlaySettleDelay: TimeInterval = 0.26
    private var typingTimer: Timer?
    private var settleTimer: Timer?
    private var tickScheduled = false
    private var scrollMonitor: Any?
    private var hoverMonitor: Any?
    private var hoverIntentTimer: Timer?
    private var pendingHoverIssueID: String?
    private var issueScreenRects: [(issue: WritingIssue, rect: NSRect)] = []
    private var webEnabled: pid_t?
    private var onWebmail = false
    private var currentBundleID = ""
    private var currentAppName = ""
    private var inComposeEmail = false
    private var pausedUntil: Date?
    private var lastText = ""
    private var lastCaret: Int?
    /// Raw AX field frame + text the cached bounds were measured against (a pure move just translates them).
    private var lastBoundsFieldFrame: CGRect?
    private var lastBoundsText = ""
    private var cachedBounds: [(issue: WritingIssue, axRect: CGRect)] = []
    private let spellTag = NSSpellChecker.uniqueSpellDocumentTag()
    /// Last placement before the user's offset (default anchor, its screen, visible capsule size): a drop is measured against it.
    private var lastOrbAnchor: (center: NSPoint, screen: NSRect, visual: NSSize)?

    func start() {
        panel.onClick = { [weak self] in
            guard let self else { return }
            self.popover.hide()
            if !self.currentIssues.isEmpty, self.activeTarget != nil {
                Log.info("button", "clicked -> open review drawer (\(self.currentIssues.count) issues)")
                self.onOpenReview?()
            } else {
                Log.info("button", "clicked -> open palette")
                self.onClick?()
            }
        }
        panel.onContextMenu = { [weak self] in self?.buildContextMenu() ?? NSMenu() }
        panel.onDragBegan = { [weak self] in
            guard let self else { return }
            self.pendingHoverIssueID = nil
            self.popover.hide()
        }
        panel.onDragEnded = { [weak self] dropped in self?.saveOrbDrop(at: dropped) }
        popover.onFix = { [weak self] issue, replacement in
            guard let self, let snap = self.activeTarget else { return }
            self.onApplySingleIssue?(issue, replacement, snap)
        }
        popover.onDismiss = { [weak self] issue in
            self?.onDismissIssue?(issue)
        }
        popover.onAddDict = { [weak self] issue in
            self?.onAddWordToDictionary?(issue)
        }
        tracker.watchedBundleIDs = { Set(Self.apps.map(\.id).filter { Self.isOn($0) }) }
        tracker.onEvent = { [weak self] event in self?.handle(event) }
        tracker.start()
    }

    func stop() {
        tracker.stop()
        hideAll()
    }

    // MARK: Events

    private func handle(_ event: AXTracker.Event) {
        switch event {
        case .valueChanged, .selectionChanged:
            // Typing: never check per keystroke. The popover's issue may no longer exist, so drop it now.
            pendingHoverIssueID = nil
            popover.hide()
            scheduleTypingCheck()
        case .windowMoved:
            requestTick()   // pure move: tick translates cached underline rects, no re-measuring
        case .windowResized:
            beginOverlaySettle()   // text reflows: hide underlines now, re-measure once resizing stops
            requestTick()
        case .appActivated, .appDeactivated, .focusChanged, .focusedWindowChanged:
            cancelTypingCheck()
            requestTick()
        case .fallbackTick:
            tick()
        }
    }

    /// Coalesces bursts of AX notifications (window drags send dozens) into one tick per run-loop pass.
    private func requestTick() {
        guard !tickScheduled else { return }
        tickScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.tickScheduled = false
            self.tick()
        }
    }

    private func scheduleTypingCheck() {
        typingTimer?.invalidate()
        let t = Timer(timeInterval: Self.typingDebounce, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.typingTimer = nil
                self.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        typingTimer = t
    }

    private func cancelTypingCheck() {
        typingTimer?.invalidate()
        typingTimer = nil
    }

    /// Hides underlines + popover immediately (scroll / resize) and redraws, re-measured, after things settle.
    private func beginOverlaySettle() {
        lines.orderOut(nil)
        popover.hide()
        issueScreenRects = []
        stopHoverMonitor()
        settleTimer?.invalidate()
        let t = Timer(timeInterval: Self.overlaySettleDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.settleTimer = nil
                self.lastBoundsFieldFrame = nil   // force a fresh measurement
                self.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        settleTimer = t
    }

    private func cancelOverlaySettle() {
        settleTimer?.invalidate()
        settleTimer = nil
    }

    // MARK: Scroll monitor (installed only while underlines are visible or settling)

    private func startScrollMonitor() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let moved = event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0
            MainActor.assumeIsolated { if moved { self?.handleScroll() } }
        }
    }

    private func stopScrollMonitor() {
        if let m = scrollMonitor {
            NSEvent.removeMonitor(m)
            scrollMonitor = nil
        }
    }

    private func handleScroll() {
        guard lines.isVisible || settleTimer != nil else { return }
        // Only scrolling over the target window can move its text.
        if let wf = activeTarget?.windowFrame, !GrammarBadge.cocoa(wf).contains(NSEvent.mouseLocation) { return }
        beginOverlaySettle()
    }

    private func hideAll() {
        cancelTypingCheck()
        cancelOverlaySettle()
        tracker.setTextNotifications(false)
        panel.orderOut(nil)
        lines.orderOut(nil)
        popover.hide()
        stopHoverMonitor()
        stopScrollMonitor()
        issueScreenRects = []
        cachedBounds = []
        lastBoundsFieldFrame = nil
        lastText = ""
        currentIssues = []
        activeTarget = nil
        inComposeEmail = false
    }

    private func tick() {
        guard AXIsProcessTrusted(), !isSuppressed(), let front = NSWorkspace.shared.frontmostApplication,
              let id = front.bundleIdentifier else { return hideAll() }
        guard Self.apps.contains(where: { $0.id == id }), Self.isOn(id) else { return hideAll() }
        let app = AX.app(front.processIdentifier)
        guard let win = AX.element(app, kAXFocusedWindowAttribute), let winFrame = GrammarBadge.frame(of: win), winFrame.width > 300 else {
            return hideAll()
        }

        var url: String?
        if id == "com.google.Chrome" {
            // Only enable Chrome's AXEnhancedUserInterface when the window title already looks like Outlook Web or Gmail.
            let title = (AX.string(win, kAXTitleAttribute) ?? "").lowercased()
            let looksLikeMail = title.contains("outlook") || title.contains("gmail") || title.contains("mail -")
            guard looksLikeMail else {
                onWebmail = false
                return hideAll()
            }
            if webEnabled != front.processIdentifier { _ = AX.enableWeb(app, bundleID: id); webEnabled = front.processIdentifier }
            let found = AX.element(app, kAXFocusedUIElementAttribute).flatMap { ContextCapture.webURL(from: $0) }
                ?? ContextCapture.findWebArea(in: win).flatMap { AX.string($0, "AXURL") } ?? ""
            if !found.isEmpty {
                url = found
                onWebmail = found.range(of: DefaultActions.webmailURLPattern, options: .regularExpression) != nil
            }
            guard onWebmail else { return hideAll() }
        }

        currentBundleID = id
        var named = AppContext()   // the palette's name for it ("Outlook Web", not "Google Chrome")
        named.bundleID = id
        named.appName = front.localizedName ?? id
        named.url = url
        currentAppName = named.displayAppName
        let cfg = configProvider()
        let isWritingApp = DefaultActions.isEmailContext(bundleID: id, url: url) || id == "Cisco-Systems.Spark"
        let paused = pausedUntil.map { $0 > Date() } ?? false
        tracker.setTextNotifications(isWritingApp && cfg.grammarBadge && !paused)
        var state: WidgetVisualState = .dormant
        var showUnderlines = false
        var activeField: AXUIElement?
        var activeFieldFrame: CGRect?
        var textChanged = false
        inComposeEmail = false

        let rawFocused = AX.element(app, kAXFocusedUIElementAttribute)
        let isEmailCtx = DefaultActions.isEmailContext(bundleID: id, url: url)
        if isWritingApp, let focused = ContextCapture.resolveComposeTextArea(from: rawFocused, window: win, isEmail: isEmailCtx) {
            inComposeEmail = isEmailCtx
            LocalAI.prewarmIfAvailable(config: cfg, webex: id == "Cisco-Systems.Spark")
            if !cfg.grammarBadge || paused {
                state = paused ? .paused : .dormant
                currentIssues = []
                activeTarget = nil
                lines.orderOut(nil)
                popover.hide()
            } else if let text = AX.string(focused, kAXValueAttribute), text.count >= 3, text.count < 20000 {
                let caret = caretLocation(in: focused)
                let mine = id == "Cisco-Systems.Spark" ? text : EmailSplit.split(text).mine
                let changed = text != lastText || caret != lastCaret
                // Mid-typing (debounce pending): keep the last checked text, issues and snapshot together so a
                // fix from the drawer/popover never applies old ranges to new text.
                let typing = changed && typingTimer != nil && activeTarget != nil
                if changed && !typing {
                    lastText = text
                    lastCaret = caret
                    textChanged = true
                    let before = currentIssues.map(\.original)
                    currentIssues = WritingChecker.check(mine, caretLocation: caret, tag: spellTag)
                    let now = currentIssues.map(\.original)
                    if now != before {   // what is flagged, when it changes: answers "why did it flag X?"
                        Log.info("writing", "\(now.count) issue(s)\(now.isEmpty ? "" : ": " + now.prefix(12).map { "“\($0)”" }.joined(separator: " "))")
                    }
                    popover.hide()
                }
                if !typing {
                    activeTarget = WritingTargetSnapshot(
                        pid: front.processIdentifier,
                        bundleID: id,
                        appName: currentAppName,
                        isEmail: inComposeEmail,
                        mine: mine,
                        fullText: text,
                        windowFrame: winFrame
                    )
                }
                let correctness = currentIssues.filter { $0.category != .clarity }.count
                let clarity = currentIssues.filter { $0.category == .clarity }.count
                state = currentIssues.isEmpty ? .clean : .issues(correctness: correctness, clarity: clarity)
                activeField = focused
                activeFieldFrame = GrammarBadge.frame(of: focused)
                showUnderlines = !currentIssues.isEmpty
            } else {
                lastText = ""
                currentIssues = []
                activeTarget = nil
                lines.orderOut(nil)
                popover.hide()
            }
        } else {
            currentIssues = []
            activeTarget = nil
            lines.orderOut(nil)
            popover.hide()
        }

        let visibleField = activeField.flatMap { GrammarBadge.visibleFrame(of: $0, window: winFrame) }
        if showUnderlines, settleTimer == nil, let f = activeField, let ff = activeFieldFrame,
           let vf = visibleField, vf.width > 80, vf.height > 18 {
            if textChanged || lastBoundsText != lastText || lastBoundsFieldFrame == nil {
                measureBounds(f, fieldFrame: ff, isWeb: id == "com.google.Chrome")
            } else if let old = lastBoundsFieldFrame, old != ff {
                if let d = UnderlineLayout.translation(from: old, to: ff) {
                    // Window moved / view scrolled without reflow: shift the cached rects instead of re-measuring.
                    cachedBounds = cachedBounds.map { ($0.issue, $0.axRect.offsetBy(dx: d.dx, dy: d.dy)) }
                    lastBoundsFieldFrame = ff
                } else {
                    measureBounds(f, fieldFrame: ff, isWeb: id == "com.google.Chrome")
                }
            }
            let underlineItems = cachedBounds.map { ($0.axRect, $0.issue.category == .clarity) }
            lines.show(items: underlineItems, fieldFrame: vf)
            issueScreenRects = cachedBounds.compactMap { entry in
                guard UnderlineLayout.localRect(entry.axRect, inAXField: vf) != nil else { return nil }
                return (entry.issue, GrammarBadge.cocoa(entry.axRect).insetBy(dx: -1, dy: -1))
            }
            if !issueScreenRects.isEmpty { startHoverMonitor() } else { stopHoverMonitor() }
            if lines.isVisible { startScrollMonitor() } else { stopScrollMonitor() }
        } else if showUnderlines, settleTimer != nil {
            // Scrolling / resizing: stay hidden (scroll monitor stays on to extend the settle delay).
            lines.orderOut(nil)
            issueScreenRects = []
            stopHoverMonitor()
        } else {
            cachedBounds = []
            lastBoundsFieldFrame = nil
            issueScreenRects = []
            lines.orderOut(nil)
            popover.hide()
            stopHoverMonitor()
            stopScrollMonitor()
            cancelOverlaySettle()
        }

        // Placement:
        // - In email compose fields: anchor right under the Subject box (top edge of the compose body), kept visually close
        //   to where you're typing (capped at 520 pt from the text's left edge rather than stranded on the far right of a wide window).
        // - In Ghostty / Finder / Webex / non-compose: right edge ~38% down (never covers Ghostty's left-side herdr tabs).
        let wf = GrammarBadge.cocoa(winFrame)
        let screen = NSScreen.screens.first { $0.frame.intersects(wf) }?.visibleFrame ?? wf
        let compact = !isWritingApp
        if let g = grammarOrb { state = g }   // Grammar fast: working / green ✓ / red ✕ over whatever the field says
        let sz = BadgePanel.size(for: state, compact: compact)
        let visualW = sz.width - 20
        let visualH = sz.height - 20
        let cx: CGFloat
        let cy: CGFloat
        if inComposeEmail, let ff = visibleField ?? activeFieldFrame, ff.width > 120 {
            let cf = GrammarBadge.cocoa(ff)
            let desiredX = min(cf.maxX - visualW / 2 - 14, cf.minX + 520)
            cx = max(screen.minX + visualW / 2 + 8, min(max(cf.minX + visualW / 2 + 12, desiredX), screen.maxX - visualW / 2 - 8))
            cy = max(screen.minY + visualH / 2 + 8, min(cf.maxY + 2, screen.maxY - visualH / 2 - 8))
        } else {
            cx = wf.maxX + visualW / 2 <= screen.maxX ? wf.maxX : wf.maxX - visualW / 2 - 8
            cy = max(screen.minY + visualH / 2 + 8, min(wf.maxY - wf.height * 0.38, screen.maxY - visualH / 2 - 8))
        }
        // The user's dragged offset for this app, clamped so the orb is always fully on the window's screen.
        let visual = NSSize(width: visualW, height: visualH)
        let anchor = NSPoint(x: cx, y: cy)
        lastOrbAnchor = (anchor, screen, visual)
        let center = OrbLayout.place(anchor: anchor, offset: Self.orbOffset(id), visualSize: visual, in: screen)
        panel.showWidget(
            at: center,
            state: state,
            compact: compact,
            hotkey: HotkeyFormat.display(cfg.hotkey),
            appName: currentAppName
        )
    }

    /// Saves a drop as this app's offset from the default anchor (clamped on screen) and re-places the orb.
    private func saveOrbDrop(at dropped: NSPoint) {
        guard !currentBundleID.isEmpty, let a = lastOrbAnchor else { return }
        let off = OrbLayout.offset(dropped: dropped, anchor: a.center, visualSize: a.visual, in: a.screen)
        Self.setOrbOffset(currentBundleID, off)
        Log.info("button", "orb dragged: offset \(Int(off.dx)),\(Int(off.dy)) saved for \(currentBundleID)")
        requestTick()
    }

    private func measureBounds(_ field: AXUIElement, fieldFrame: CGRect, isWeb: Bool) {
        lastBoundsFieldFrame = fieldFrame
        lastBoundsText = lastText
        cachedBounds = GrammarBadge.boundsForIssues(currentIssues, in: field, fieldTextValue: lastText, isWeb: isWeb, fieldFrame: fieldFrame)
    }

    // MARK: Hover Micro-Popover Monitor (click-through safe)

    private func startHoverMonitor() {
        guard hoverMonitor == nil else { return }
        hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleMouseMoved() }
        }
    }

    private func stopHoverMonitor() {
        hoverIntentTimer?.invalidate()
        hoverIntentTimer = nil
        pendingHoverIssueID = nil
        if let m = hoverMonitor {
            NSEvent.removeMonitor(m)
            hoverMonitor = nil
        }
    }

    /// Word rect of the visible popover's issue; nil once it hides (by timer, button or `popover.hide()`).
    private var currentHoverWordRect: NSRect? { popover.isVisible ? popover.anchorRect : nil }

    private func handleMouseMoved() {
        guard !isSuppressed(), !issueScreenRects.isEmpty else {
            popover.hide()
            return
        }
        let mouse = NSEvent.mouseLocation
        if popover.isPointerInside {
            popover.cancelScheduledHide()
            return
        }
        // On the word, in the popover or crossing the gap between them: keep it, restart nothing.
        if popover.isVisible, let word = currentHoverWordRect, let frame = popover.currentFrame,
           PopoverLayout.isInHoverZone(point: mouse, wordRect: word, popoverFrame: frame) {
            popover.cancelScheduledHide()
            return
        }
        if let hit = issueScreenRects.first(where: { $0.rect.contains(mouse) }) {
            popover.cancelScheduledHide()
            if popover.currentIssue?.id == hit.issue.id, popover.isVisible { return }
            if pendingHoverIssueID == hit.issue.id { return }
            pendingHoverIssueID = hit.issue.id
            hoverIntentTimer?.invalidate()
            hoverIntentTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.pendingHoverIssueID == hit.issue.id, !self.isSuppressed() else { return }
                    let mouse = NSEvent.mouseLocation
                    if hit.rect.contains(mouse) {
                        self.popover.show(issue: hit.issue, wordRect: hit.rect, pointer: mouse)
                    }
                }
            }
        } else {
            pendingHoverIssueID = nil
            hoverIntentTimer?.invalidate()
            hoverIntentTimer = nil
            if popover.isVisible && !popover.isPointerInside {
                popover.scheduleHide(after: 0.24)
            }
        }
    }

    private func caretLocation(in el: AXUIElement) -> Int? {
        var rv: CFTypeRef?
        var cr = CFRange()
        guard AXUIElementCopyAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, &rv) == .success,
              let rv, CFGetTypeID(rv) == AXValueGetTypeID(),
              AXValueGetValue(rv as! AXValue, .cfRange, &cr), cr.length == 0 else { return nil }
        return cr.location
    }

    private func buildContextMenu() -> NSMenu {
        let m = NSMenu()
        let cfg = configProvider()
        @discardableResult
        func add(_ title: String, _ sel: Selector, enabled: Bool = true) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: enabled ? sel : nil, keyEquivalent: "")
            i.target = self
            i.isEnabled = enabled
            m.addItem(i)
            return i
        }
        if !currentIssues.isEmpty {
            add("Review \(currentIssues.count) Issue\(currentIssues.count == 1 ? "" : "s")…", #selector(ctxOpenReview))
        }
        if cfg.hotkey.isEmpty {
            add("Open Lens", #selector(ctxOpen))
        } else if let ke = HotkeyFormat.keyEquivalent(cfg.hotkey) {
            let open = add("Open Lens", #selector(ctxOpen))
            open.keyEquivalent = ke.key
            open.keyEquivalentModifierMask = NSEvent.ModifierFlags(rawValue: ke.mods)
        } else {
            add("Open Lens (\(HotkeyFormat.display(cfg.hotkey)))", #selector(ctxOpen))
        }
        if inComposeEmail || currentBundleID == "Cisco-Systems.Spark" {
            let fm = fmUsableProvider()
            add(fm ? "Fix Grammar & Spelling · Apple FM" : "Fix Grammar & Spelling · Apple FM — Unavailable",
                #selector(ctxFixGrammar), enabled: fm)
        }
        if inComposeEmail {
            add("Strip Formatting", #selector(ctxStripFormatting))
        }
        if GrammarFast.isOffered(bundleID: currentBundleID) {
            add(GrammarFast.menuTitle, #selector(ctxGrammarFast))
        }
        m.addItem(.separator())
        if isCheckingPaused {
            add("Resume Live Checking", #selector(ctxResumeChecking))
        } else {
            add("Pause for 1 Hour", #selector(ctxPauseChecking))
        }
        if !currentBundleID.isEmpty, !OrbLayout.isZero(Self.orbOffset(currentBundleID)) {
            add("Reset Orb Position", #selector(ctxResetOrbPosition))
        }
        if !currentBundleID.isEmpty {
            add("Hide Orb in \(currentAppName)", #selector(ctxHideInApp))
        }
        m.addItem(.separator())
        add("Keyboard Shortcuts…", #selector(ctxShowKeys))
        return m
    }

    @objc private func ctxOpenReview() { onOpenReview?() }
    @objc private func ctxOpen() { onClick?() }
    @objc private func ctxShowKeys() { onShowKeys?() }
    @objc private func ctxFixGrammar() { onFixGrammar?() }
    @objc private func ctxGrammarFast() { onGrammarFast?() }
    @objc private func ctxStripFormatting() { onStripFormatting?() }
    @objc private func ctxPauseChecking() { pauseChecking(minutes: 60) }
    @objc private func ctxResumeChecking() { resumeChecking() }
    @objc private func ctxHideInApp() {
        guard !currentBundleID.isEmpty else { return }
        Self.set(currentBundleID, false)
        hideAll()
        onVisibilityChanged?()
        Log.info("button", "hidden in \(currentBundleID)")
    }
    @objc private func ctxResetOrbPosition() {
        guard !currentBundleID.isEmpty else { return }
        Self.setOrbOffset(currentBundleID, .zero)
        Log.info("button", "orb position reset for \(currentBundleID)")
        requestTick()
    }
}
