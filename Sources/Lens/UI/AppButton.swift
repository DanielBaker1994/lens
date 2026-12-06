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
///   renders smooth category-colored underlines (native + Chrome `AXBoundsForTextMarkerRange`), shows a click-through-safe hover
///   micro-popover on underlined words, and opens the Anchored Review Drawer when clicking a badge with issues.
/// - In Ghostty / Finder: shows a calm, low-profile neutral glass iris pill on the right edge (never covers left-edge herdr tabs).
@MainActor
final class AppButton {
    var onClick: (() -> Void)?
    var onOpenReview: (() -> Void)?
    var onFixGrammar: (() -> Void)?
    var onStripFormatting: (() -> Void)?
    var onApplySingleIssue: ((WritingIssue, String, WritingTargetSnapshot) -> Void)?
    var onDismissIssue: ((WritingIssue) -> Void)?
    var onAddWordToDictionary: ((WritingIssue) -> Void)?
    var onOpenDictionary: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onVisibilityChanged: (() -> Void)?
    var isSuppressed: () -> Bool = { false }
    var configProvider: () -> Config = { Config.load() }

    /// Apps the widget can appear in: menu title + bundle id (Chrome only on Outlook Web / Gmail).
    static let apps: [(name: String, id: String)] = [
        ("Outlook", "com.microsoft.Outlook"),
        ("Outlook Web / Gmail (Chrome)", "com.google.Chrome"),
        ("Webex", "Cisco-Systems.Spark"),
        ("Ghostty", "com.mitchellh.ghostty"),
        ("Finder", "com.apple.finder"),
    ]
    static func isOn(_ id: String) -> Bool { UserDefaults.standard.object(forKey: "button." + id) as? Bool ?? true }
    static func set(_ id: String, _ on: Bool) { UserDefaults.standard.set(on, forKey: "button." + id) }

    private let panel = BadgePanel()
    private let lines = UnderlinePanel()
    private let popover = IssuePopover()

    /// Current visual screen frame of the floating Lens pill (excluding transparent shadow margin, Cocoa coordinates).
    var currentFrame: NSRect? { panel.isVisible ? panel.frame.insetBy(dx: 10, dy: 10) : nil }
    var isCheckingPaused: Bool { pausedUntil.map { $0 > Date() } ?? false }
    private(set) var currentIssues: [WritingIssue] = []
    private(set) var activeTarget: WritingTargetSnapshot?

    func pauseChecking(minutes: Int = 60) {
        pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
        lines.orderOut(nil)
        popover.hide()
        issueScreenRects = []
        stopHoverMonitor()
        Log.info("button", "live checking paused for \(minutes) min")
    }

    func resumeChecking() {
        pausedUntil = nil
        lastText = ""
        Log.info("button", "live checking resumed")
    }

    /// Forces an immediate recheck on the next cycle (called right after a fix, dismiss, dictionary add, or Undo).
    func forceRecheck() {
        lastText = ""
        lastCaret = nil
        popover.hide()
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

    private var timer: Timer?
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
    private var lastBoundsFieldFrame: CGRect?
    private var cachedBounds: [(issue: WritingIssue, axRect: CGRect)] = []
    private let spellTag = NSSpellChecker.uniqueSpellDocumentTag()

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
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        hideAll()
    }

    private func hideAll() {
        panel.orderOut(nil)
        lines.orderOut(nil)
        popover.hide()
        stopHoverMonitor()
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
        currentAppName = front.localizedName ?? id
        let cfg = configProvider()
        let isWritingApp = DefaultActions.isEmailContext(bundleID: id, url: url) || id == "Cisco-Systems.Spark"
        var state: WidgetVisualState = .dormant
        var showUnderlines = false
        var activeField: AXUIElement?
        var activeFieldFrame: CGRect?
        var textChanged = false
        inComposeEmail = false

        if isWritingApp, let focused = AX.element(app, kAXFocusedUIElementAttribute) {
            let role = AX.role(focused) ?? ""
            if role == "AXTextArea" {
                inComposeEmail = DefaultActions.isEmailContext(bundleID: id, url: url)
                LocalAI.prewarmIfAvailable(config: cfg)
                let paused = pausedUntil.map { $0 > Date() } ?? false
                if !cfg.grammarBadge || paused {
                    state = paused ? .paused : .dormant
                    currentIssues = []
                    activeTarget = nil
                    lines.orderOut(nil)
                    popover.hide()
                } else if let text = AX.string(focused, kAXValueAttribute), text.count >= 3, text.count < 20000 {
                    let caret = caretLocation(in: focused)
                    let mine = id == "Cisco-Systems.Spark" ? text : EmailSplit.split(text).mine
                    if text != lastText || caret != lastCaret {
                        lastText = text
                        lastCaret = caret
                        textChanged = true
                        currentIssues = WritingChecker.check(mine, caretLocation: caret, tag: spellTag)
                        popover.hide()
                    }
                    activeTarget = WritingTargetSnapshot(
                        pid: front.processIdentifier,
                        bundleID: id,
                        appName: currentAppName,
                        isEmail: inComposeEmail,
                        mine: mine,
                        fullText: text,
                        windowFrame: winFrame
                    )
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
        } else {
            currentIssues = []
            activeTarget = nil
            lines.orderOut(nil)
            popover.hide()
        }

        if showUnderlines, let f = activeField, let ff = activeFieldFrame, ff.width > 80, ff.height > 18 {
            if textChanged || lastBoundsFieldFrame != ff {
                lastBoundsFieldFrame = ff
                cachedBounds = GrammarBadge.boundsForIssues(
                    currentIssues,
                    in: f,
                    fieldTextValue: lastText,
                    isWeb: id == "com.google.Chrome"
                )
            }
            let underlineItems = cachedBounds.map { ($0.axRect, $0.issue.category == .clarity) }
            lines.show(items: underlineItems, fieldFrame: ff)
            let fieldCocoa = GrammarBadge.cocoa(ff)
            issueScreenRects = cachedBounds.compactMap { entry in
                let r = GrammarBadge.cocoa(entry.axRect)
                guard fieldCocoa.intersects(r) else { return nil }
                return (entry.issue, r.insetBy(dx: -2, dy: -3))
            }
            if !issueScreenRects.isEmpty { startHoverMonitor() } else { stopHoverMonitor() }
        } else {
            cachedBounds = []
            lastBoundsFieldFrame = nil
            issueScreenRects = []
            lines.orderOut(nil)
            popover.hide()
            stopHoverMonitor()
        }

        // Placement:
        // - In email compose fields: anchor right under the Subject box (top edge of the compose body), kept visually close
        //   to where you're typing (capped at 520 pt from the text's left edge rather than stranded on the far right of a wide window).
        // - In Ghostty / Finder / Webex / non-compose: right edge ~38% down (never covers Ghostty's left-side herdr tabs).
        let wf = GrammarBadge.cocoa(winFrame)
        let screen = NSScreen.screens.first { $0.frame.intersects(wf) }?.visibleFrame ?? wf
        let compact = !isWritingApp
        let sz = BadgePanel.size(for: state, compact: compact)
        let visualW = sz.width - 20
        let visualH = sz.height - 20
        let cx: CGFloat
        let cy: CGFloat
        if inComposeEmail, let ff = activeFieldFrame, ff.width > 120 {
            let cf = GrammarBadge.cocoa(ff)
            let desiredX = min(cf.maxX - visualW / 2 - 14, cf.minX + 520)
            cx = max(screen.minX + visualW / 2 + 8, min(max(cf.minX + visualW / 2 + 12, desiredX), screen.maxX - visualW / 2 - 8))
            cy = max(screen.minY + visualH / 2 + 8, min(cf.maxY + 2, screen.maxY - visualH / 2 - 8))
        } else {
            cx = wf.maxX + visualW / 2 <= screen.maxX ? wf.maxX : wf.maxX - visualW / 2 - 8
            cy = max(screen.minY + visualH / 2 + 8, min(wf.maxY - wf.height * 0.38, screen.maxY - visualH / 2 - 8))
        }
        panel.showWidget(
            at: NSPoint(x: cx, y: cy),
            state: state,
            compact: compact,
            hotkey: HotkeyFormat.display(cfg.hotkey),
            appName: currentAppName
        )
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
        if let hit = issueScreenRects.first(where: { $0.rect.contains(mouse) }) {
            popover.cancelScheduledHide()
            if popover.currentIssue?.id == hit.issue.id, popover.isVisible { return }
            if pendingHoverIssueID == hit.issue.id { return }
            pendingHoverIssueID = hit.issue.id
            hoverIntentTimer?.invalidate()
            hoverIntentTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.pendingHoverIssueID == hit.issue.id, !self.isSuppressed() else { return }
                    if hit.rect.contains(NSEvent.mouseLocation) {
                        self.popover.show(issue: hit.issue, wordRect: hit.rect)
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
        func add(_ title: String, _ sel: Selector) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self
            m.addItem(i)
        }
        if !currentIssues.isEmpty {
            add("Review \(currentIssues.count) issue\(currentIssues.count == 1 ? "" : "s")…", #selector(ctxOpenReview))
        }
        add("Open Lens (\(HotkeyFormat.display(cfg.hotkey)))", #selector(ctxOpen))
        if inComposeEmail || currentBundleID == "Cisco-Systems.Spark" {
            add("Fix spelling & grammar", #selector(ctxFixGrammar))
        }
        if inComposeEmail {
            add("Strip formatting", #selector(ctxStripFormatting))
        }
        m.addItem(.separator())
        let paused = pausedUntil.map { $0 > Date() } ?? false
        if paused {
            add("Resume live checking", #selector(ctxResumeChecking))
        } else {
            add("Pause live checking for 1 hour", #selector(ctxPauseChecking))
        }
        add("Personal Dictionary…", #selector(ctxOpenDictionary))
        if !currentBundleID.isEmpty {
            add("Hide Lens button in \(currentAppName)", #selector(ctxHideInApp))
        }
        add("Open Settings…", #selector(ctxSettings))
        return m
    }

    @objc private func ctxOpenReview() { onOpenReview?() }
    @objc private func ctxOpen() { onClick?() }
    @objc private func ctxFixGrammar() { onFixGrammar?() }
    @objc private func ctxStripFormatting() { onStripFormatting?() }
    @objc private func ctxPauseChecking() { pauseChecking(minutes: 60) }
    @objc private func ctxResumeChecking() { resumeChecking() }
    @objc private func ctxOpenDictionary() { onOpenDictionary?() }
    @objc private func ctxHideInApp() {
        guard !currentBundleID.isEmpty else { return }
        Self.set(currentBundleID, false)
        hideAll()
        onVisibilityChanged?()
        Log.info("button", "hidden in \(currentBundleID)")
    }
    @objc private func ctxSettings() { onOpenSettings?() }
}
