import AppKit
import LensCore
import SwiftUI

/// Compact floating Liquid Glass diff card shown beside the Lens orb right after an edit is applied.
/// Non-activating by default so typing in Outlook/Webex continues uninterrupted:
/// - Click × (or Undo) with a single click (acceptsFirstMouse, no focus theft)
/// - Auto-dismisses after 9 s (pauses while hovering over the card)
/// - Click the card + Esc (or ⌃[) also dismisses cleanly without Outlook ever receiving Esc; ⌘Z undoes the edit
@MainActor
final class ChangeToast {
    var onUndo: (() -> Void)?

    private var panel: ToastPanel?
    private var dismissTimer: Timer?
    private var appObserver: Any?
    private var targetPID: pid_t = 0
    private var hovering = false

    /// `warning`: nothing was done (SSH to server…'s "Didn't see a prompt on HOST: nothing typed"): the orange
    /// triangle instead of the green check, never an Undo.
    func show(title: String, subtitle: String? = nil, changes: [ChangeDiff.Pair],
              anchorPill: NSRect?, windowFrame: CGRect?, targetPID: pid_t, canUndo: Bool, warning: Bool = false, onOpen: (() -> Void)? = nil) {
        hide()
        PhotoStore.shared.panelOpened()
        self.targetPID = targetPID
        let view = ChangeToastView(
            title: title,
            subtitle: subtitle,
            changes: changes,
            canUndo: canUndo && !warning,
            warning: warning,
            onUndo: { [weak self] in
                self?.onUndo?()
                self?.hide()
            },
            onClose: { [weak self] in self?.hide() },
            onOpen: onOpen.map { open in { [weak self] in self?.hide(); open() } }
        )
        let width: CGFloat = 316
        let listHeight: CGFloat = changes.isEmpty ? (subtitle != nil ? 26 : 0) : min(CGFloat(changes.count) * 26 + 8, 168)
        // a warning's title may take two lines (the width stays 316: VM hit-test coordinates)
        let height: CGFloat = 66 + listHeight + (changes.isEmpty ? 6 : 10) + (warning ? 16 : 0)

        let p = ToastPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height))
        p.onEscape = { [weak self] in self?.hide(restoreFocus: true) }
        if canUndo {
            p.onUndo = { [weak self] in
                self?.onUndo?()
                self?.hide()
            }
        }
        let host = ToastHost(rootView: view)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        let isSimpleConfirm = changes.isEmpty && !canUndo && !warning
        let dismissAfter: TimeInterval = isSimpleConfirm ? 1.5 : warning ? 4.0 : 6.0
        host.onHover = { [weak self] isHovering in
            MainActor.assumeIsolated {
                // Simple confirmations ("Path copied", "Saved…") always auto-dismiss quickly — never stall forever under the cursor.
                guard !isSimpleConfirm else { return }
                self?.hovering = isHovering
                if isHovering {
                    self?.dismissTimer?.invalidate()
                    self?.dismissTimer = nil
                } else {
                    self?.scheduleDismiss(after: 2.5)
                }
            }
        }
        p.contentView = host

        // Place directly below the Lens orb when anchored inside an email compose header, else to the left of a right-edge orb.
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
        var x: CGFloat
        var y: CGFloat
        if isInComposePill {
            x = anchorRect.maxX - width
            y = anchorRect.minY - height - 8
        } else {
            x = anchorRect.minX - width - 10
            if x < screen.minX + 8 { x = anchorRect.maxX + 10 }
            y = anchorRect.midY - height / 2
        }
        x = max(screen.minX + 8, min(x, screen.maxX - width - 8))
        y = max(screen.minY + 8, min(y, screen.maxY - height - 8))

        p.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        p.orderFrontRegardless()
        panel = p

        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier ?? 0
            MainActor.assumeIsolated {
                guard let self, pid != 0, pid != self.targetPID, pid != getpid() else { return }
                self.hide()
            }
        }
        scheduleDismiss(after: dismissAfter)
        Log.info("toast", "shown beside orb: \(title) (\(changes.count) change(s))")
    }

    func hide(restoreFocus: Bool = false) {
        dismissTimer?.invalidate()
        dismissTimer = nil
        if let obs = appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            appObserver = nil
        }
        let wasKey = panel?.isKeyWindow ?? false
        panel?.orderOut(nil)
        panel = nil
        hovering = false
        if restoreFocus && wasKey && targetPID > 0 {
            NSRunningApplication(processIdentifier: targetPID)?.activate()
        }
    }

    private func scheduleDismiss(after seconds: TimeInterval) {
        dismissTimer?.invalidate()
        dismissTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.hovering else { return }
                self.hide()
            }
        }
    }
}

private final class ToastPanel: NSPanel {
    var onEscape: (() -> Void)?
    /// ⌘Z (set only when the edit can be undone)
    var onUndo: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func keyDown(with event: NSEvent) {
        if NavigationKey.classify(KeyStroke(event)) == .escape { onEscape?(); return }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let k = KeyStroke(event)
        if k.cmdOnly, k.characters.lowercased() == "z", let onUndo { onUndo(); return true }
        return super.performKeyEquivalent(with: event)
    }
}

private final class ToastHost: NSHostingView<ChangeToastView> {
    var onHover: ((Bool) -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

private struct ChangeToastView: View {
    private let colorScheme = ColorScheme.dark   // cards are always dark (lensCard)
    let title: String
    let subtitle: String?
    let changes: [ChangeDiff.Pair]
    let canUndo: Bool
    var warning = false
    let onUndo: () -> Void
    let onClose: () -> Void
    /// the toast opens something (a Grammar fast entry): a click on it
    var onOpen: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: warning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(warning ? AnyShapeStyle(Color.orange) : AnyShapeStyle(DiffInk.confirm(colorScheme)))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(warning ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: warning)
                Spacer()
                if canUndo {
                    Button(action: onUndo) {
                        Text("Undo")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary.opacity(colorScheme == .dark ? 0.88 : 0.78))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.07), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                            .padding(.vertical, 5).contentShape(Rectangle()).padding(.vertical, -5)   // ≥ 24 pt hit area, same layout
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help("Undo this edit (⌘Z)")
                }
                Button(action: onClose) { LensCloseChip(size: 18) }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help("Close (Esc)")
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(LensInk.dim)
                    .lineLimit(1)   // the panel gives it one 26 pt row
            }

            if !changes.isEmpty {
                Divider().opacity(0.35)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(changes) { pair in
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                if !pair.before.isEmpty {
                                    Text(pair.before)
                                        .font(.system(size: 12))
                                        .strikethrough()
                                        .foregroundStyle(DiffInk.removed(colorScheme))
                                        .lineLimit(1)
                                }
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(LensInk.dim)
                                if !pair.after.isEmpty {
                                    Text(pair.after)
                                        .font(.system(size: 12, weight: colorScheme == .dark ? .semibold : .medium))
                                        .foregroundStyle(DiffInk.added(colorScheme))
                                        .lineLimit(1)
                                } else {
                                    Text("removed")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(LensInk.dim)
                                        .italic()
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 1)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lensCard(cornerRadius: LensRadius.card, photoBlur: 10)
        .shadow(color: .black.opacity(0.16), radius: 5.5, y: 2)
        .padding(14)
        .background(Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { onOpen?() }
    }
}
