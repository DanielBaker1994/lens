import AppKit
import LensCore
import SwiftUI

/// Observable state backing the Grammarly-grade anchored Review Drawer.
@MainActor
@Observable
final class ReviewDrawerModel {
    var issues: [WritingIssue] = []
    var selectedIndex: Int = 0
    var appName: String = ""
    var isApplying: Bool = false
    var isEmail: Bool = true
    var appleFMDisabledReason: String?
    var sonnetDisabledReason: String?
    /// Harper chip state (settings `harper`, default on): toggled live from the drawer.
    var harperEnabled: Bool = true

    var selectedIssue: WritingIssue? {
        guard !issues.isEmpty else { return nil }
        return issues[min(max(0, selectedIndex), issues.count - 1)]
    }

    var safeIssues: [WritingIssue] {
        issues.filter { $0.isSafeAutoFix && $0.primarySuggestion != nil }
    }

    var correctnessCount: Int {
        issues.filter { $0.category != .clarity }.count
    }

    var clarityCount: Int {
        issues.filter { $0.category == .clarity }.count
    }

    func move(_ delta: Int) {
        guard !issues.isEmpty else { return }
        selectedIndex = (selectedIndex + delta + issues.count) % issues.count
    }

    /// ↓ ↑ ⌃N ⌃P j k, pages, Home / End, ⌘1–⌘9 (select only: an issue is never fixed by a jump).
    @discardableResult
    func navigate(_ intent: NavigationIntent) -> Bool {
        guard let i = ListCursor.index(for: intent, from: selectedIndex, count: issues.count) else { return false }
        selectedIndex = i
        return true
    }

    func clampSelection() {
        if issues.isEmpty { selectedIndex = 0 }
        else { selectedIndex = min(max(0, selectedIndex), issues.count - 1) }
    }
}

/// Anchored Liquid Glass Review Drawer that opens directly beneath the floating Lens orb.
/// Supports instant 1-click local fixes, batch "Fix all safe issues", Dismiss, Add to Dictionary,
/// a Harper on/off chip, explicit Apple FM / Sonnet / Strip formatting triggers (greyed out when unavailable),
/// switching to the full Actions palette (Tab), and keyboard navigation (↑/↓/⌃N/⌃P/J/K, ⌥↑/⌥↓ pages, ⌘↑/⌘↓ ends,
/// ⌘1–⌘9, ⏎/⇧⏎/⌫/D/A/Tab, ⌘K ⚙ menu, ⌘, settings, Esc).
@MainActor
final class ReviewDrawer {
    var onFixSingle: ((WritingIssue, String) -> Void)?
    var onFixAllSafe: (([WritingIssue]) -> Void)?
    var onDismiss: ((WritingIssue) -> Void)?
    var onAddToDictionary: ((WritingIssue) -> Void)?
    var onRunAppleFM: (() -> Void)?
    var onRunSonnet: (() -> Void)?
    var onStripFormatting: (() -> Void)?
    /// Harper chip: flip the setting, then re-check the field and refresh the drawer + orb.
    var onToggleHarper: (() -> Void)?
    var onSwitchToActions: (() -> Void)?
    var onOpenDictionary: (() -> Void)?
    /// ⚙ menu: nil = at the mouse (a click), a point = under the chip (⌘K).
    var onOpenSettingsMenu: ((NSPoint?) -> Void)?
    /// ⌘,: settings.toml
    var onOpenSettingsFile: (() -> Void)?
    var onClose: (() -> Void)?
    /// True while Lens shows a menu or alert over the drawer: losing key then must not close it, and keys go to the alert.
    var isPresentingMenu = false

    let model = ReviewDrawerModel()
    private var panel: ReviewDrawerPanel?
    private var keyMonitor: Any?
    private var targetPID: pid_t = 0
    private var anchorPill: NSRect?
    private var windowFrame: CGRect?

    var isVisible: Bool { panel?.isVisible ?? false }
    var lastAnchorPill: NSRect? { anchorPill }

    func show(
        issues: [WritingIssue],
        appName: String,
        isEmail: Bool,
        appleFMDisabledReason: String?,
        sonnetDisabledReason: String?,
        anchorPill: NSRect?,
        windowFrame: CGRect?,
        targetPID: pid_t
    ) {
        self.targetPID = targetPID
        panel?.markPlaced()
        self.anchorPill = anchorPill
        self.windowFrame = windowFrame
        model.issues = issues
        model.appName = appName
        model.isEmail = isEmail
        model.appleFMDisabledReason = appleFMDisabledReason
        model.sonnetDisabledReason = sonnetDisabledReason
        model.selectedIndex = 0
        model.isApplying = false

        if panel == nil {
            let p = ReviewDrawerPanel()
            p.onResignKey = { [weak self] in
                guard let self, self.isVisible, !self.model.isApplying, !self.isPresentingMenu else { return }
                self.hide(restoreFocus: false)
            }
            let view = ReviewDrawerView(
                model: model,
                onFix: { [weak self] issue, rep in self?.onFixSingle?(issue, rep) },
                onFixAll: { [weak self] in
                    guard let self else { return }
                    let safe = self.model.safeIssues
                    guard !safe.isEmpty else { return }
                    self.onFixAllSafe?(safe)
                },
                onDismiss: { [weak self] issue in self?.onDismiss?(issue) },
                onAddDict: { [weak self] issue in self?.onAddToDictionary?(issue) },
                onAppleFM: { [weak self] in self?.onRunAppleFM?() },
                onSonnet: { [weak self] in self?.onRunSonnet?() },
                onStrip: { [weak self] in self?.onStripFormatting?() },
                onHarper: { [weak self] in self?.onToggleHarper?() },
                onSwitchActions: { [weak self] in self?.onSwitchToActions?() },
                onSettings: { [weak self] in self?.onOpenSettingsMenu?(nil) },
                onClose: { [weak self] in self?.hide(restoreFocus: true) }
            )
            let host = ReviewDrawerHost(rootView: view)
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
            p.contentView = host
            panel = p
        }

        layoutPanel()
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        Log.info("review", "opened drawer with \(issues.count) issue(s) (\(model.safeIssues.count) safe)")
    }

    func update(issues: [WritingIssue]) {
        model.issues = issues
        model.isApplying = false
        model.clampSelection()
        if isVisible {
            layoutPanel()
        }
    }

    func refocus() {
        guard isVisible, let p = panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func hide(restoreFocus: Bool = false) {
        removeKeyMonitor()
        let wasVisible = panel?.isVisible ?? false
        panel?.orderOut(nil)
        if restoreFocus && wasVisible && targetPID > 0 {
            NSRunningApplication(processIdentifier: targetPID)?.activate()
        }
        if wasVisible { onClose?() }
    }

    private func layoutPanel() {
        guard let p = panel else { return }
        let width: CGFloat = 392 // 364 visual + 14 pt transparent shadow margin per side

        let anchorRect: NSRect = anchorPill ?? {
            if let wf = windowFrame {
                let c = GrammarBadge.cocoa(wf)
                return NSRect(x: c.maxX - 44, y: c.maxY - c.height * 0.38 - 17, width: 40, height: 34)
            }
            let v = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
            return NSRect(x: v.maxX - 48, y: v.midY, width: 40, height: 34)
        }()
        let screen = NSScreen.screens.first { $0.frame.intersects(anchorRect) }?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)

        let windowCocoa = windowFrame.map { GrammarBadge.cocoa($0) }
        let isInComposePill = windowCocoa.map { anchorRect.maxX < $0.maxX - 40 } ?? false

        let hasBatch = !model.safeIssues.isEmpty
        // Header + engine bar + footer + optional batch CTA
        let chromeHeight: CGFloat = 148 + (hasBatch ? 42 : 0)
        let cardHeight: CGFloat = 76
        let maxCardsArea: CGFloat = isInComposePill
            ? max(110, min(268, anchorRect.minY - screen.minY - chromeHeight - 12))
            : 280
        let cardsArea: CGFloat = model.issues.isEmpty
            ? 84
            : min(CGFloat(model.issues.count) * cardHeight + 8, maxCardsArea)
        let height = chromeHeight + cardsArea

        // Dragged by the user: keep its top-left corner, change only the height
        if p.userMoved {
            p.setFrameProgrammatically(WindowFrameMath.resize(keepingTopLeftOf: p.frame, to: NSSize(width: width, height: height),
                                                              in: p.currentVisibleFrame))
            return
        }

        var x: CGFloat
        var y: CGFloat
        if isInComposePill {
            x = anchorRect.maxX - width + 14
            y = anchorRect.minY - height + 6
        } else {
            x = anchorRect.minX - width + 4
            if x < screen.minX + 8 { x = anchorRect.maxX - 4 }
            y = anchorRect.midY - height / 2
        }
        x = max(screen.minX + 8, min(x, screen.maxX - width - 8))
        y = max(screen.minY + 8, min(y, screen.maxY - height - 8))
        p.setFrameProgrammatically(NSRect(x: x, y: y, width: width, height: height))
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let key = KeyStroke(event)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.isVisible, !self.isPresentingMenu else { return false }
                return self.handle(key)
            }
            return consumed ? nil : event
        }
    }

    /// Drawer keys: Tab stays "switch to Actions", bare j / k move (no text field here), Esc closes.
    private func handle(_ k: KeyStroke) -> Bool {
        let chars = k.characters.lowercased()
        let code = k.keyCode, bare = !k.cmd && !k.ctrl && !k.opt
        if code == NavigationKey.Code.tab && k.noModifiers {   // ⌘Tab still switches apps
            Log.info("review", "Tab -> switching to Actions palette")
            onSwitchToActions?()
            return true
        }
        if (code == NavigationKey.Code.returnKey || code == NavigationKey.Code.enter) && k.shift && bare {   // ⇧⏎
            let safe = model.safeIssues
            if !safe.isEmpty { onFixAllSafe?(safe) }
            return true
        }
        if (code == NavigationKey.Code.delete || code == NavigationKey.Code.forwardDelete) && bare {   // ⌫ ⌦
            if let issue = model.selectedIssue { onDismiss?(issue) }
            return true
        }
        if k.noModifiers && chars == "d" {
            if let issue = model.selectedIssue { onDismiss?(issue) }
            return true
        }
        if k.noModifiers && chars == "a" {
            if let issue = model.selectedIssue, issue.category == .spelling { onAddToDictionary?(issue) }
            return true
        }
        switch NavigationKey.classify(k, allowBareVimKeys: true, allowTabCycle: false) {
        case .escape:
            hide(restoreFocus: true)
            return true
        case .accept:
            if let issue = model.selectedIssue, let fix = issue.primarySuggestion { onFixSingle?(issue, fix) }
            return true
        case .actionMenu:
            // under the header ⚙ chip (14 pt shadow margin + 12 pt padding + × chip), next turn so the menu
            // doesn't run inside the key monitor
            let at = panel.map { NSPoint(x: $0.frame.maxX - 74, y: $0.frame.maxY - 47) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isVisible else { return }
                self.onOpenSettingsMenu?(at)
            }
            return true
        case .openSettings:
            onOpenSettingsFile?()
            return true
        case .quickSelect(let n):
            model.navigate(.quickSelect(n))
            return true
        case let i?:
            return model.navigate(i)
        case nil:
            return false
        }
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
    }
}

private final class ReviewDrawerPanel: LensMovablePanel {
    var onResignKey: (() -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 392, height: 300),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isMovableByWindowBackground = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func resignKey() { super.resignKey(); onResignKey?() }
}

private final class ReviewDrawerHost: NSHostingView<ReviewDrawerView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct ReviewDrawerView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: ReviewDrawerModel
    let onFix: (WritingIssue, String) -> Void
    let onFixAll: () -> Void
    let onDismiss: (WritingIssue) -> Void
    let onAddDict: (WritingIssue) -> Void
    let onAppleFM: () -> Void
    let onSonnet: () -> Void
    let onStrip: () -> Void
    let onHarper: () -> Void
    let onSwitchActions: () -> Void
    let onSettings: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header: Lens iris + counts + Actions + close
            HStack(spacing: 8) {
                LensIrisIcon(size: 14)
                    .foregroundStyle(.primary.opacity(0.85))
                if model.issues.isEmpty {
                    Text("All clear")
                        .font(.system(size: 13, weight: .semibold))
                } else {
                    Text("\(model.issues.count) issue\(model.issues.count == 1 ? "" : "s")")
                        .font(.system(size: 13, weight: .semibold))
                    if model.correctnessCount > 0 && model.clarityCount > 0 {
                        // Two categories: split counts. One category: the total already says it, so just a dot.
                        countPill(model.correctnessCount, color: DiffInk.correctnessBadge)
                        countPill(model.clarityCount, color: DiffInk.clarityBadge)
                    } else {
                        Circle()
                            .fill(model.clarityCount > 0 ? DiffInk.clarity(colorScheme) : DiffInk.correctness(colorScheme))
                            .frame(width: 7, height: 7)
                    }
                }
                Spacer()
                Button(action: onSwitchActions) {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10, weight: .medium))
                        Text("Actions")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(LensGlass.chipFill, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Open all Lens actions (Tab)")

                Button(action: onSettings) { LensIconChip(symbol: "gearshape", label: "Action settings") }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Dictionary & live checking (⌘K)")

                Button(action: onClose) { LensCloseChip(size: 20) }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Close (Esc)")
            }
            .windowDragArea()

            // Primary local Batch Fix CTA (keeps dy + 69 stable)
            let safeCount = model.safeIssues.count
            if safeCount > 0 {
                Button(action: onFixAll) {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Fix \(safeCount) spelling & grammar issue\(safeCount == 1 ? "" : "s")")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text("⇧⏎")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.20), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 0.5))
                            .opacity(0.95)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                        shape.fill(Color.accentColor)
                            // top specular highlight: lit from above like the glass around it
                            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)],
                                                               startPoint: .top, endPoint: .center)))
                            .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                    }
                    .shadow(color: Color.accentColor.opacity(0.28), radius: 3, y: 1)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .disabled(model.isApplying)
            }

            Divider().opacity(0.35)

            // Issue cards list
            if model.issues.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(DiffInk.confirm(colorScheme))
                    Text("No local spelling or grammar issues")
                        .font(.system(size: 12, weight: .medium))
                }
                .frame(maxWidth: .infinity, minHeight: 74)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 6) {
                            ForEach(Array(model.issues.enumerated()), id: \.element.id) { idx, issue in
                                IssueCardRow(
                                    issue: issue,
                                    selected: idx == model.selectedIndex,
                                    disabled: model.isApplying,
                                    onSelect: { model.selectedIndex = idx },
                                    onFix: { rep in onFix(issue, rep) },
                                    onDismiss: { onDismiss(issue) },
                                    onAddDict: { onAddDict(issue) }
                                )
                                .id(issue.id)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                    .scrollIndicators(.never)
                    .onChange(of: model.selectedIndex) { _, newIdx in
                        if newIdx >= 0 && newIdx < model.issues.count {
                            let id = model.issues[newIdx].id
                            if reduceMotion {
                                proxy.scrollTo(id, anchor: .center)
                            } else {
                                withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id, anchor: .center) }
                            }
                        }
                    }
                }
            }

            Divider().opacity(0.30)

            // Engine bar: Harper toggle, then AI engines & Strip formatting (unavailable engines visibly greyed out).
            // Four chips share the 340 pt row (392 drawer - padding): short titles, tight chip padding.
            HStack(spacing: 6) {
                harperChip
                engineChip(
                    title: "Apple FM",
                    symbol: "cpu",
                    disabledReason: model.appleFMDisabledReason,
                    tooltip: "Fast on-device grammar & spelling fix (before/after diff)",
                    action: onAppleFM
                )
                engineChip(
                    title: "Sonnet",
                    symbol: "sparkles",
                    disabledReason: model.sonnetDisabledReason,
                    tooltip: "Flexible grammar & writing polish via Sonnet (before/after diff)",
                    action: onSonnet
                )
                if model.isEmail {
                    engineChip(
                        title: "Strip",
                        symbol: "eraser",
                        disabledReason: nil,
                        tooltip: "Remove bold, underline, shadows, and foreign fonts (no AI)",
                        action: onStrip
                    )
                }
            }

            HStack(spacing: 8) {
                Text("↑↓ Select  ⏎ Fix  ⌫ Dismiss  A Dict  Tab Actions")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text("Esc")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lensGlass(cornerRadius: LensRadius.panel)
        .shadow(color: .black.opacity(0.16), radius: 5.5, y: 2)
        .padding(14)
        .background(Color.clear)
    }

    /// On: green dot + accent tint. Off: hollow dot, muted. Never disabled (toggling works while nothing is open).
    private var harperChip: some View {
        let on = model.harperEnabled
        return Button(action: onHarper) {
            HStack(spacing: 5) {
                Circle()
                    .fill(on ? Color.green : Color.clear)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(on ? 0 : 0.45), lineWidth: 1))
                    .frame(width: 7, height: 7)
                Text("Harper")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize()   // never truncated: the row gives each chip at least its natural width
            .foregroundStyle(.primary.opacity(on ? 0.92 : (colorScheme == .dark ? 0.55 : 0.5)))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .padding(.horizontal, 5)
            .background(on ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.035), in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.10), lineWidth: 0.6))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(model.isApplying)
        .help("Harper offline grammar (<5 ms, default) — click to toggle (\(on ? "on" : "off"))")
        .accessibilityLabel("Harper offline grammar")
        .accessibilityValue(on ? "On" : "Off")
    }

    private func engineChip(
        title: String,
        symbol: String,
        disabledReason: String?,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        let disabled = disabledReason != nil || model.isApplying
        return Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize()
            // one dimming step only: muted ink on a quieter chip (no stacked .tertiary + opacity)
            .foregroundStyle(.primary.opacity(disabled ? (colorScheme == .dark ? 0.42 : 0.38) : 0.92))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .padding(.horizontal, 5)
            .background(Color.primary.opacity(disabled ? 0.035 : 0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(disabled ? 0.07 : 0.12), lineWidth: 0.6))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(disabled)
        .help(disabledReason.map { "\(title) unavailable: \($0)" } ?? tooltip)
    }

    private func countPill(_ count: Int, color: Color) -> some View {
        Text("\(count)")
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 16, minHeight: 16)
            .background(color, in: Capsule())
    }
}

private struct IssueCardRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let issue: WritingIssue
    let selected: Bool
    let disabled: Bool
    let onSelect: () -> Void
    let onFix: (String) -> Void
    let onDismiss: () -> Void
    let onAddDict: () -> Void

    private var dotColor: Color {
        issue.category == .clarity ? DiffInk.clarity(colorScheme) : DiffInk.correctness(colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                Text(issue.title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if issue.category == .spelling {
                    Button(action: onAddDict) {
                        Text("+ Dict")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                            .padding(.vertical, 5).contentShape(Rectangle()).padding(.vertical, -5)   // ≥ 24 pt hit area, same layout
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help("Add \"\(issue.original)\" to personal dictionary (A)")
                }
                Button(action: onDismiss) {
                    Text("Dismiss")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .padding(.vertical, 5).contentShape(Rectangle()).padding(.vertical, -5)   // ≥ 24 pt hit area, same layout
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Dismiss for this session (⌫)")
            }

            HStack(spacing: 6) {
                Text(issue.original)
                    .font(.system(size: 12.5, weight: .medium))
                    .strikethrough()
                    .foregroundStyle(dotColor)
                    .lineLimit(1)

                if !issue.suggestions.isEmpty {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ForEach(Array(issue.suggestions.prefix(3).enumerated()), id: \.offset) { idx, suggestion in
                        Button(action: { onFix(suggestion) }) {
                            Text(suggestion)
                                .font(.system(size: 12, weight: idx == 0 ? .semibold : .medium))
                                .foregroundStyle(idx == 0 ? .white : .primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    idx == 0
                                        ? AnyShapeStyle(DiffInk.fixGreen)
                                        : AnyShapeStyle(Color.primary.opacity(0.10)),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .disabled(disabled)
                        .lineLimit(1)
                    }
                } else {
                    Text(issue.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: LensRadius.row, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: LensRadius.row, style: .continuous)
                .strokeBorder(selected ? Color.accentColor.opacity(0.50) : Color.primary.opacity(0.08), lineWidth: 0.8)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}
