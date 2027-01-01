import AppKit
import ApplicationServices
import LensCore

/// The floating Lens orb (one glass capsule on the edge of Outlook, Outlook Web / Gmail, Webex, Ghostty, Finder).
/// - Click opens Lens (or, while Grammar fast is polishing / has just finished or failed, that entry); drag moves it (the offset is
///   remembered per app); right-click: Open Lens, Strip Formatting, Grammar fast…, Reset Orb Position, Hide Orb in <app>.
/// - It shows `polishing`, a green ✓ or a red ✕ for Grammar fast (`grammarOrb`), nothing else. It never reads or watches text typed in
///   another app: only focus, app switches and window moves / resizes move it (`AXTracker`, plus a 2 s placement tick while a watched
///   app is in front).
@MainActor
final class AppButton {
    var onClick: (() -> Void)?
    var onShowKeys: (() -> Void)?
    /// the orb shows a Grammar fast outcome (working / ✓ / ✕): a click opens that entry in the window
    var onOpenGrammar: (() -> Void)?
    var onGrammarFast: (() -> Void)?
    var onStripFormatting: (() -> Void)?
    var onVisibilityChanged: (() -> Void)?
    var isSuppressed: () -> Bool = { false }
    var configProvider: () -> Config = { Config.load() }

    /// Apps the orb can appear in: menu title + bundle id (Chrome only on Outlook Web / Gmail).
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

    /// Current visual screen frame of the floating Lens pill (excluding transparent shadow margin, Cocoa coordinates).
    var currentFrame: NSRect? { panel.isVisible ? panel.frame.insetBy(dx: 10, dy: 10) : nil }

    /// Re-places the orb now (after a Grammar fast state change, a toggled app, a hidden panel).
    func forceRecheck() {
        tracker.syncToFrontmost()   // picks up a toggled app (menu) or a frontmost change we haven't heard about
        tick()
    }

    private let tracker = AXTracker()
    private var tickScheduled = false
    private var webEnabled: pid_t?
    private var onWebmail = false
    private var currentBundleID = ""
    private var currentAppName = ""
    private var inComposeEmail = false
    /// Last placement before the user's offset (default anchor, its screen, visible capsule size): a drop is measured against it.
    private var lastOrbAnchor: (center: NSPoint, screen: NSRect, visual: NSSize)?

    func start() {
        panel.onClick = { [weak self] in
            guard let self else { return }
            if self.grammarOrb != nil {
                Log.info("button", "clicked -> open the Grammar fast entry")
                self.onOpenGrammar?()
            } else {
                Log.info("button", "clicked -> open palette")
                self.onClick?()
            }
        }
        panel.onContextMenu = { [weak self] in self?.buildContextMenu() ?? NSMenu() }
        panel.onDragEnded = { [weak self] dropped in self?.saveOrbDrop(at: dropped) }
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
        case .windowMoved, .windowResized, .appActivated, .appDeactivated, .focusChanged, .focusedWindowChanged:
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

    private func hideAll() {
        panel.orderOut(nil)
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
        var state: WidgetVisualState = .dormant
        var activeFieldFrame: CGRect?
        var visibleField: CGRect?
        inComposeEmail = false

        // Only WHERE the compose body is (for the placement): its frame, never its text.
        let rawFocused = AX.element(app, kAXFocusedUIElementAttribute)
        let isEmailCtx = DefaultActions.isEmailContext(bundleID: id, url: url)
        if isWritingApp, let focused = ContextCapture.resolveComposeTextArea(from: rawFocused, window: win, isEmail: isEmailCtx) {
            inComposeEmail = isEmailCtx
            activeFieldFrame = GrammarBadge.frame(of: focused)
            visibleField = GrammarBadge.visibleFrame(of: focused, window: winFrame)
        }

        // Placement:
        // - In email compose fields: anchor right under the Subject box (top edge of the compose body), kept visually close
        //   to where you're typing (capped at 520 pt from the text's left edge rather than stranded on the far right of a wide window).
        // - In Ghostty / Finder / Webex / non-compose: right edge ~38% down (never covers Ghostty's left-side tabs).
        let wf = GrammarBadge.cocoa(winFrame)
        let screen = NSScreen.screens.first { $0.frame.intersects(wf) }?.visibleFrame ?? wf
        let compact = !isWritingApp
        if let g = grammarOrb { state = g }   // Grammar fast: working / green ✓ / red ✕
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
        if cfg.hotkey.isEmpty {
            add("Open Lens", #selector(ctxOpen))
        } else if let ke = HotkeyFormat.keyEquivalent(cfg.hotkey) {
            let open = add("Open Lens", #selector(ctxOpen))
            open.keyEquivalent = ke.key
            open.keyEquivalentModifierMask = NSEvent.ModifierFlags(rawValue: ke.mods)
        } else {
            add("Open Lens (\(HotkeyFormat.display(cfg.hotkey)))", #selector(ctxOpen))
        }
        if inComposeEmail {
            add("Strip Formatting", #selector(ctxStripFormatting))
        }
        if GrammarFast.isOffered(bundleID: currentBundleID) {
            add(GrammarFast.title, #selector(ctxGrammarFast))
        }
        m.addItem(.separator())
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

    @objc private func ctxOpen() { onClick?() }
    @objc private func ctxShowKeys() { onShowKeys?() }
    @objc private func ctxGrammarFast() { onGrammarFast?() }
    @objc private func ctxStripFormatting() { onStripFormatting?() }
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
