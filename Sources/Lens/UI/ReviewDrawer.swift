import AppKit
import LensCore
import SwiftUI

/// Observable state backing the Grammarly-grade anchored Review Drawer.
@MainActor
@Observable
final class ReviewDrawerModel {
    enum DrawerTab { case check, rewrite }

    /// Always `.check` when the drawer opens from a pill with issues.
    var tab: DrawerTab = .check
    /// Up to 3 recent custom rewrite instructions (Rewrite tab).
    var recentRewrites: [String] = []
    var issues: [WritingIssue] = []
    var selectedIndex: Int = 0
    var appName: String = ""
    var isApplying: Bool = false
    var statusMessage: String?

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

    func clampSelection() {
        if issues.isEmpty { selectedIndex = 0 }
        else { selectedIndex = min(max(0, selectedIndex), issues.count - 1) }
    }
}

/// Anchored Liquid Glass Review Drawer that opens directly beneath the floating Lens orb.
/// Supports 1-click single fixes, batch "Fix all safe issues", Dismiss, Add to Dictionary,
/// switching to the full Actions palette (Tab), and full keyboard navigation (↑/↓/J/K/⏎/⇧⏎/⌫/D/A/Tab/Esc).
@MainActor
final class ReviewDrawer {
    var onFixSingle: ((WritingIssue, String) -> Void)?
    var onFixAllSafe: (([WritingIssue]) -> Void)?
    var onDismiss: ((WritingIssue) -> Void)?
    var onAddToDictionary: ((WritingIssue) -> Void)?
    var onSwitchToActions: (() -> Void)?
    var onOpenDictionary: (() -> Void)?
    var onClose: (() -> Void)?
    /// Rewrite tab: run the email/Webex rewrite with this instruction ("" = polish).
    var onRunRewritePreset: ((String) -> Void)?
    /// Rewrite tab: strip formatting (instant, no AI).
    var onStripFormatting: (() -> Void)?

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
        anchorPill: NSRect?,
        windowFrame: CGRect?,
        targetPID: pid_t
    ) {
        self.targetPID = targetPID
        self.anchorPill = anchorPill
        self.windowFrame = windowFrame
        model.issues = issues
        model.appName = appName
        model.selectedIndex = 0
        model.isApplying = false
        model.statusMessage = nil
        model.tab = .check
        model.recentRewrites = Array(History.shared.rewriteSuggestions().prefix(3))

        if panel == nil {
            let p = ReviewDrawerPanel()
            p.onResignKey = { [weak self] in
                guard let self, self.isVisible, !self.model.isApplying else { return }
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
                onSwitchActions: { [weak self] in
                    self?.onSwitchToActions?()
                },
                onClose: { [weak self] in self?.hide(restoreFocus: true) },
                onSelectTab: { [weak self] tab in self?.select(tab: tab) },
                onRewrite: { [weak self] instruction in self?.onRunRewritePreset?(instruction) },
                onStrip: { [weak self] in self?.onStripFormatting?() }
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

    func select(tab: ReviewDrawerModel.DrawerTab) {
        guard model.tab != tab else { return }
        model.tab = tab
        Log.info("review", "drawer tab -> \(tab == .check ? "Check" : "Rewrite")")
        if isVisible { layoutPanel() }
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

        let height: CGFloat
        if model.tab == .rewrite {
            // 3 rows of preset chips + optional recent instructions
            let recents = CGFloat(model.recentRewrites.count)
            height = 112 + 3 * 32 + 2 * 6 + 4 + (recents > 0 ? 22 + recents * 30 : 0)
        } else {
            let hasBatch = !model.safeIssues.isEmpty
            let headerAndFooter: CGFloat = 112 + (hasBatch ? 42 : 0)
            let cardHeight: CGFloat = 76
            // Fit cleanly below the orb in email compose so the drawer never climbs over the Subject/To header
            let maxCardsArea: CGFloat = isInComposePill
                ? max(140, min(280, anchorRect.minY - screen.minY - headerAndFooter - 12))
                : 296
            let cardsArea: CGFloat = model.issues.isEmpty
                ? 84
                : min(CGFloat(model.issues.count) * cardHeight + 8, maxCardsArea)
            height = headerAndFooter + cardsArea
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
        p.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // issue keys (↑ ↓ ⏎ ⌫) do nothing out of sight on the Rewrite tab
            if self.model.tab == .rewrite, [125, 126, 36, 76, 51, 117].contains(event.keyCode) { return nil }
            switch event.keyCode {
            case 53: // Esc
                self.hide(restoreFocus: true)
                return nil
            case 48: // Tab -> switch to Actions palette
                Log.info("review", "Tab -> switching to Actions palette")
                self.onSwitchToActions?()
                return nil
            case 125: // Down
                self.model.move(1)
                return nil
            case 126: // Up
                self.model.move(-1)
                return nil
            case 36, 76: // Return / Enter
                if mods.contains(.shift) {
                    let safe = self.model.safeIssues
                    if !safe.isEmpty { self.onFixAllSafe?(safe) }
                } else if let issue = self.model.selectedIssue, let fix = issue.primarySuggestion {
                    self.onFixSingle?(issue, fix)
                }
                return nil
            case 51, 117: // Delete / Forward Delete -> Dismiss
                if let issue = self.model.selectedIssue { self.onDismiss?(issue) }
                return nil
            default:
                if mods.isEmpty, self.model.tab == .check, let ch = event.charactersIgnoringModifiers?.lowercased() {
                    switch ch {
                    case "j": self.model.move(1); return nil
                    case "k": self.model.move(-1); return nil
                    case "d":
                        if let issue = self.model.selectedIssue { self.onDismiss?(issue) }
                        return nil
                    case "a":
                        if let issue = self.model.selectedIssue, issue.category == .spelling {
                            self.onAddToDictionary?(issue)
                        }
                        return nil
                    default: break
                    }
                }
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
    }
}

private final class ReviewDrawerPanel: NSPanel {
    var onResignKey: (() -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 392, height: 280),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func resignKey() { super.resignKey(); onResignKey?() }
}

private final class ReviewDrawerHost: NSHostingView<ReviewDrawerView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct ReviewDrawerView: View {
    let model: ReviewDrawerModel
    let onFix: (WritingIssue, String) -> Void
    let onFixAll: () -> Void
    let onDismiss: (WritingIssue) -> Void
    let onAddDict: (WritingIssue) -> Void
    let onSwitchActions: () -> Void
    let onClose: () -> Void
    let onSelectTab: (ReviewDrawerModel.DrawerTab) -> Void
    let onRewrite: (String) -> Void
    let onStrip: () -> Void

    /// Rewrite tab presets: title, SF Symbol, instruction (nil = Strip formatting, no AI).
    private static let presets: [(title: String, symbol: String, instruction: String?)] = [
        ("Polish", "sparkles", ""),
        ("Shorter", "arrow.down.right.and.arrow.up.left", "make it shorter and more concise"),
        ("More direct", "bolt", "make it clearer and more direct"),
        ("Warmer", "sun.max", "make the tone warmer and friendlier"),
        ("Bullet points", "list.bullet", "turn into concise bullet points"),
        ("Strip formatting", "eraser", nil),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header (20 pt tall: the batch button below sits at dy + 69): iris + Check|Rewrite + Actions + close
            HStack(spacing: 8) {
                LensIrisIcon(size: 14)
                    .foregroundStyle(.primary.opacity(0.85))
                tabPill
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
                    .background(Color.primary.opacity(0.07), in: Capsule())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Switch to all Lens actions (Tab)")

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(Color.primary.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Close (Esc)")
            }

            if model.tab == .rewrite {
                rewriteTab
            } else {
                checkTab
            }

            Divider().opacity(0.30)

            HStack(spacing: 8) {
                Text(model.tab == .check
                     ? "↑↓ Select  ⏎ Fix  ⌫ Dismiss  A Dict  Tab Actions"
                     : "Click a preset  ·  Tab Actions")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text("Esc")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.black.opacity(0.20), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 7, y: 3)
        .padding(14)
        .background(Color.clear)
    }

    // MARK: header tabs

    private var tabPill: some View {
        HStack(spacing: 0) {
            tabButton(.check) {
                HStack(spacing: 4) {
                    Text("Check")
                    if model.issues.isEmpty {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color(red: 0.12, green: 0.70, blue: 0.44))
                    } else {
                        if model.correctnessCount > 0 {
                            countPill(model.correctnessCount, color: Color(red: 0.90, green: 0.26, blue: 0.24))
                        }
                        if model.clarityCount > 0 {
                            countPill(model.clarityCount, color: Color(red: 0.16, green: 0.48, blue: 0.92))
                        }
                    }
                }
            }
            tabButton(.rewrite) {
                HStack(spacing: 3) {
                    Image(systemName: "wand.and.sparkles")
                        .font(.system(size: 9.5, weight: .medium))
                    Text("Rewrite")
                }
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.07), in: Capsule())
        .help(model.issues.isEmpty ? "No issues" : "\(model.issues.count) issue\(model.issues.count == 1 ? "" : "s")")
    }

    private func tabButton<Label: View>(_ tab: ReviewDrawerModel.DrawerTab, @ViewBuilder label: () -> Label) -> some View {
        let active = model.tab == tab
        return Button { withAnimation(.easeOut(duration: 0.14)) { onSelectTab(tab) } } label: {
            label()
                .font(.system(size: 11, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? .primary : .secondary)
                .padding(.horizontal, 8)
                .frame(height: 16)
                .background(active ? AnyShapeStyle(Color.primary.opacity(0.12)) : AnyShapeStyle(Color.clear), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    // MARK: Rewrite tab

    @ViewBuilder private var rewriteTab: some View {
        Divider().opacity(0.35)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(Self.presets, id: \.title) { preset in
                Button {
                    if let instruction = preset.instruction { onRewrite(instruction) } else { onStrip() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: preset.symbol)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(preset.instruction == nil ? Color.secondary : Color.accentColor)
                            .frame(width: 16)
                        Text(preset.title)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if preset.instruction == nil {
                            Text("Instant")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Color.primary.opacity(0.05), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help(preset.instruction.map { $0.isEmpty ? "Polish the whole message" : "Rewrite: \($0)" } ?? "Strip formatting (no AI)")
            }
        }
        .padding(.top, 2)
        if !model.recentRewrites.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Recent")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .frame(height: 14)
                ForEach(model.recentRewrites, id: \.self) { instruction in
                    Button { onRewrite(instruction) } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Text(instruction)
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }
        }
        Spacer(minLength: 0)
    }

    // MARK: Check tab

    @ViewBuilder private var checkTab: some View {
        // Primary Batch Fix CTA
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
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .opacity(0.85)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(model.isApplying)
        }

        Divider().opacity(0.35)

        // Issue cards list or clean empty state
        if model.issues.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color(red: 0.12, green: 0.70, blue: 0.44))
                Text("No spelling or grammar issues")
                    .font(.system(size: 12, weight: .medium))
                Text("Open Rewrite to polish, shorten, or strip formatting.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 74)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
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
                .onChange(of: model.selectedIndex) { _, newIdx in
                    if newIdx >= 0 && newIdx < model.issues.count {
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(model.issues[newIdx].id, anchor: .center)
                        }
                    }
                }
            }
        }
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
    let issue: WritingIssue
    let selected: Bool
    let disabled: Bool
    let onSelect: () -> Void
    let onFix: (String) -> Void
    let onDismiss: () -> Void
    let onAddDict: () -> Void

    private var dotColor: Color {
        issue.category == .clarity
            ? Color(red: 0.16, green: 0.48, blue: 0.92)
            : Color(red: 0.90, green: 0.26, blue: 0.24)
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
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Add \"\(issue.original)\" to personal dictionary (A)")
                }
                Button(action: onDismiss) {
                    Text("Dismiss")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Dismiss for this session (⌫)")
            }

            HStack(spacing: 6) {
                Text(issue.original)
                    .font(.system(size: 12.5))
                    .strikethrough()
                    .foregroundStyle(dotColor)
                    .lineLimit(1)

                if !issue.suggestions.isEmpty {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)

                    ForEach(Array(issue.suggestions.prefix(3).enumerated()), id: \.offset) { idx, suggestion in
                        Button(action: { onFix(suggestion) }) {
                            Text(suggestion)
                                .font(.system(size: 12, weight: idx == 0 ? .semibold : .medium))
                                .foregroundStyle(idx == 0 ? .white : .primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    idx == 0
                                        ? AnyShapeStyle(Color(red: 0.12, green: 0.62, blue: 0.38))
                                        : AnyShapeStyle(Color.primary.opacity(0.09)),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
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
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.11) : Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(selected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.06), lineWidth: 0.8)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}
