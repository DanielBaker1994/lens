import AppKit
import ApplicationServices
import LensCore

/// Unified floating Liquid Glass Lens widget controller (merges the old AppButton + GrammarBadge into one control).
/// - In email (Outlook, Outlook Web, Gmail) & Webex compose fields: shows live spelling/grammar issue count or clean checkmark,
///   draws smooth underlines when bounds are available, and prewarms Apple's on-device FoundationModels session.
/// - In Ghostty / Finder: shows a calm, low-profile neutral glass iris pill on the right edge (never covers left-edge herdr tabs).
/// - Right-click opens a native context menu (Pause checking 1 hr, Hide widget in this app, Open Settings).
@MainActor
final class AppButton {
    var onClick: (() -> Void)?
    var onFixGrammar: (() -> Void)?
    var onStripFormatting: (() -> Void)?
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

    /// Current visual screen frame of the floating Lens pill (excluding transparent shadow margin, Cocoa coordinates).
    var currentFrame: NSRect? { panel.isVisible ? panel.frame.insetBy(dx: 10, dy: 10) : nil }
    var isCheckingPaused: Bool { pausedUntil.map { $0 > Date() } ?? false }

    func pauseChecking(minutes: Int = 60) {
        pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
        lines.orderOut(nil)
        Log.info("button", "live checking paused for \(minutes) min")
    }

    func resumeChecking() {
        pausedUntil = nil
        lastText = ""
        Log.info("button", "live checking resumed")
    }
    private var timer: Timer?
    private var webEnabled: pid_t?
    private var onWebmail = false
    private var currentBundleID = ""
    private var currentAppName = ""
    private var inComposeEmail = false
    private var pausedUntil: Date?
    private var lastText = ""
    private var lastCaret: Int?
    private var lastIssues: [NSRange] = []
    private let spellTag = NSSpellChecker.uniqueSpellDocumentTag()

    func start() {
        panel.onClick = { [weak self] in Log.info("button", "clicked"); self?.onClick?() }
        panel.onContextMenu = { [weak self] in self?.buildContextMenu() ?? NSMenu() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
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
        lastText = ""
        lastIssues = []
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
        inComposeEmail = false

        if isWritingApp, let focused = AX.element(app, kAXFocusedUIElementAttribute) {
            let role = AX.role(focused) ?? ""
            if role == "AXTextArea" {
                inComposeEmail = DefaultActions.isEmailContext(bundleID: id, url: url)
                LocalAI.prewarmIfAvailable(config: cfg)
                let paused = pausedUntil.map { $0 > Date() } ?? false
                if !cfg.grammarBadge || paused {
                    state = paused ? .paused : .dormant
                    lines.orderOut(nil)
                } else if let text = AX.string(focused, kAXValueAttribute), text.count >= 3, text.count < 20000 {
                    let caret = caretLocation(in: focused)
                    if text != lastText || caret != lastCaret {
                        lastText = text
                        lastCaret = caret
                        let mine = id == "Cisco-Systems.Spark" ? text : EmailSplit.split(text).mine
                        lastIssues = GrammarBadge.check(mine, caretLocation: caret, tag: spellTag)
                    }
                    state = lastIssues.isEmpty ? .clean : .issues(lastIssues.count)
                    activeField = focused
                    activeFieldFrame = GrammarBadge.frame(of: focused)
                    showUnderlines = !lastIssues.isEmpty
                } else {
                    lastText = ""
                    lastIssues = []
                    lines.orderOut(nil)
                }
            } else {
                lines.orderOut(nil)
            }
        } else {
            lines.orderOut(nil)
        }

        if showUnderlines, let f = activeField, let ff = activeFieldFrame, ff.width > 80, ff.height > 18 {
            let rects = lastIssues.prefix(150).compactMap { GrammarBadge.bounds(of: $0, in: f) }
            lines.show(rects: rects, fieldFrame: ff)
        } else {
            lines.orderOut(nil)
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
        if !currentBundleID.isEmpty {
            add("Hide Lens button in \(currentAppName)", #selector(ctxHideInApp))
        }
        add("Open Settings…", #selector(ctxSettings))
        return m
    }

    @objc private func ctxOpen() { onClick?() }
    @objc private func ctxFixGrammar() { onFixGrammar?() }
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
    @objc private func ctxSettings() { onOpenSettings?() }
}
