import AppKit
import LensCore
import SwiftUI

/// Compact floating Liquid Glass diff card shown beside the Lens orb right after an edit is applied.
/// Non-activating by default so typing in Outlook/Webex continues uninterrupted:
/// - Click × (or Undo) with a single click (acceptsFirstMouse, no focus theft)
/// - Auto-dismisses after 9 s (pauses while hovering over the card)
/// - Click the card + Esc also dismisses cleanly without Outlook ever receiving Esc
@MainActor
final class ChangeToast {
    var onUndo: (() -> Void)?

    private var panel: ToastPanel?
    private var dismissTimer: Timer?
    private var appObserver: Any?
    private var targetPID: pid_t = 0
    private var hovering = false

    func show(title: String, subtitle: String? = nil, changes: [ChangeDiff.Pair],
              anchorPill: NSRect?, windowFrame: CGRect?, targetPID: pid_t, canUndo: Bool) {
        hide()
        self.targetPID = targetPID
        let view = ChangeToastView(
            title: title,
            subtitle: subtitle,
            changes: changes,
            canUndo: canUndo,
            onUndo: { [weak self] in
                self?.onUndo?()
                self?.hide()
            },
            onClose: { [weak self] in self?.hide() }
        )
        let width: CGFloat = 316
        let listHeight: CGFloat = changes.isEmpty ? (subtitle != nil ? 26 : 0) : min(CGFloat(changes.count) * 26 + 8, 168)
        let height: CGFloat = 66 + listHeight + (changes.isEmpty ? 6 : 10)

        let p = ToastPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height))
        p.onEscape = { [weak self] in self?.hide(restoreFocus: true) }
        let host = ToastHost(rootView: view)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.onHover = { [weak self] isHovering in
            MainActor.assumeIsolated {
                self?.hovering = isHovering
                if isHovering {
                    self?.dismissTimer?.invalidate()
                    self?.dismissTimer = nil
                } else {
                    self?.scheduleDismiss(after: 3.0)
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
        scheduleDismiss(after: 9.0)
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
        if event.keyCode == 53 { onEscape?(); return }
        super.keyDown(with: event)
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

/// Red/green ink for removed/added words that stays legible on light glass and on dark frosted glass
/// (dark glass over a page is mid-grey, where the light-mode reds/greens fall under 2:1 contrast).
/// Usage: `.foregroundStyle(DiffInk.removed(colorScheme))`
enum DiffInk {
    static func removed(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1.00, green: 0.66, blue: 0.64) : Color(red: 0.85, green: 0.24, blue: 0.22)
    }
    static func added(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.52, green: 0.96, blue: 0.66) : Color(red: 0.10, green: 0.60, blue: 0.36)
    }
    static func removedFill(_ scheme: ColorScheme) -> Color { Color.red.opacity(scheme == .dark ? 0.18 : 0.14) }
    static func addedFill(_ scheme: ColorScheme) -> Color { Color.green.opacity(scheme == .dark ? 0.15 : 0.16) }
    /// Dark glass gets a light smoky tint so coloured text has a calmer, darker base than the page behind it.
    static func glass(_ scheme: ColorScheme) -> Glass {
        scheme == .dark ? .regular.tint(.black.opacity(0.30)).interactive() : .regular.interactive()
    }
}

private struct ChangeToastView: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let subtitle: String?
    let changes: [ChangeDiff.Pair]
    let canUndo: Bool
    let onUndo: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(red: 0.12, green: 0.70, blue: 0.44))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                if canUndo {
                    Button("Undo", action: onUndo)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(Color.primary.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Close")
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if !changes.isEmpty {
                Divider().opacity(0.35)
                ScrollView {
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
                                    .foregroundStyle(.tertiary)
                                if !pair.after.isEmpty {
                                    Text(pair.after)
                                        .font(.system(size: 12, weight: colorScheme == .dark ? .semibold : .medium))
                                        .foregroundStyle(DiffInk.added(colorScheme))
                                        .lineLimit(1)
                                } else {
                                    Text("removed")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .italic()
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 1)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassEffect(DiffInk.glass(colorScheme), in: .rect(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.35), lineWidth: 0.75))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Color.black.opacity(0.20), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 7, y: 3)
        .padding(14)
        .background(Color.clear)
    }
}
