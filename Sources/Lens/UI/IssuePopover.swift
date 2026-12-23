import AppKit
import LensCore
import SwiftUI

/// Compact, non-activating Liquid Glass micro-popover shown directly below an underlined word on hover.
/// Never steals keyboard focus from Outlook/Gmail/Webex; supports 1-click replacement, Dismiss, and Add to Dictionary.
@MainActor
final class IssuePopover {
    var onFix: ((WritingIssue, String) -> Void)?
    var onDismiss: ((WritingIssue) -> Void)?
    var onAddDict: ((WritingIssue) -> Void)?

    private var panel: IssuePopoverPanel?
    private(set) var currentIssue: WritingIssue?
    private(set) var isPointerInside = false
    private var dismissTimer: Timer?

    /// The underlined word the popover belongs to (Cocoa); nil once hidden.
    private(set) var anchorRect: NSRect?

    var isVisible: Bool { panel?.isVisible ?? false }
    var currentFrame: NSRect? { isVisible ? panel?.frame : nil }

    func show(issue: WritingIssue, wordRect: NSRect, pointer: NSPoint? = nil) {
        dismissTimer?.invalidate()
        dismissTimer = nil
        if currentIssue?.id == issue.id, isVisible { return }
        currentIssue = issue
        PhotoStore.shared.panelOpened()
        anchorRect = wordRect

        let view = IssuePopoverView(
            issue: issue,
            onFix: { [weak self] rep in
                self?.hide()
                self?.onFix?(issue, rep)
            },
            onDismiss: { [weak self] in
                self?.hide()
                self?.onDismiss?(issue)
            },
            onAddDict: { [weak self] in
                self?.hide()
                self?.onAddDict?(issue)
            }
        )

        // The window is exactly the card: no transparent margin whose faint shadow pixels sit on AppKit's alpha
        // hit-test edge (that flickered Outlook's I-beam ↔ arrow). The native window shadow is click-through.
        let width: CGFloat = 272
        let height: CGFloat = issue.suggestions.isEmpty ? 76 : 92

        let p: IssuePopoverPanel
        if let existing = panel {
            p = existing
        } else {
            p = IssuePopoverPanel()
            panel = p
        }
        let host = IssuePopoverHost(rootView: view)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.layer?.cornerRadius = LensRadius.card
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        host.onHover = { [weak self] inside in
            MainActor.assumeIsolated {
                self?.isPointerInside = inside
                if inside {
                    self?.dismissTimer?.invalidate()
                    self?.dismissTimer = nil
                } else {
                    self?.scheduleHide(after: 0.28)
                }
            }
        }
        p.contentView = host

        let screen = NSScreen.screens.first { $0.frame.intersects(wordRect) }?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)

        // Never on top of the word or the pointer: a window under the pointer swaps the app's I-beam for an arrow.
        let frame = PopoverLayout.frame(forWordRect: wordRect, size: NSSize(width: width, height: height),
                                        screenVisibleFrame: screen, pointer: pointer)
        p.setFrame(frame, display: true)
        p.orderFrontRegardless()
        p.invalidateShadow()
        // SwiftUI draws the glass on the next pass: recompute the rounded shadow from what is actually drawn.
        DispatchQueue.main.async { [weak p] in p?.invalidateShadow() }
    }

    func scheduleHide(after delay: TimeInterval = 0.25) {
        dismissTimer?.invalidate()
        dismissTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isPointerInside else { return }
                self.hide()
            }
        }
    }

    func cancelScheduledHide() {
        dismissTimer?.invalidate()
        dismissTimer = nil
    }

    func hide() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        panel?.orderOut(nil)
        currentIssue = nil
        anchorRect = nil
        isPointerInside = false
    }
}

private final class IssuePopoverPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 272, height: 92),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true   // native window shadow: follows the rounded card, never catches a mouse hit
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class IssuePopoverHost: NSHostingView<IssuePopoverView> {
    var onHover: ((Bool) -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // `.inVisibleRect` follows the bounds by itself: re-creating it on every update flickers the cursor.
        if let a = hoverArea, trackingAreas.contains(a) { return }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        hoverArea = a
        addTrackingArea(a)
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

private struct IssuePopoverView: View {
    private let colorScheme = ColorScheme.dark   // cards are always dark (lensCard)
    let issue: WritingIssue
    let onFix: (String) -> Void
    let onDismiss: () -> Void
    let onAddDict: () -> Void

    /// Category dot + struck-through original; lighter in Dark Mode so it reads on dark glass.
    private var accentColor: Color {
        issue.category == .clarity ? DiffInk.clarity(colorScheme) : DiffInk.correctness(colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Circle()
                    .fill(accentColor)
                    .frame(width: 7, height: 7)
                Text(issue.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(LensInk.dim)
                Spacer()
                Text(issue.original)
                    .font(.system(size: 11))
                    .strikethrough()
                    .foregroundStyle(accentColor)
                    .lineLimit(1)
            }

            if !issue.suggestions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(issue.suggestions.prefix(3).enumerated()), id: \.offset) { idx, suggestion in
                        Button(action: { onFix(suggestion) }) {
                            Text(suggestion)
                                .font(.system(size: 12, weight: idx == 0 ? .semibold : .medium))
                                .foregroundStyle(idx == 0 ? .white : .primary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    idx == 0
                                        ? AnyShapeStyle(DiffInk.fixGreen)
                                        : AnyShapeStyle(Color.primary.opacity(0.09)),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text(issue.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(LensInk.dim)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                Button(action: onDismiss) { secondaryPill("Dismiss") }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()

                if issue.category == .spelling {
                    Button(action: onAddDict) { secondaryPill("Add to dictionary") }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                }
                Spacer()
            }
            .padding(.top, 5)
            .overlay(alignment: .top) { Divider().opacity(0.35) }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lensCard(cornerRadius: LensRadius.card, photoBlur: 10)
    }

    private func secondaryPill(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(LensInk.dim)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06), in: Capsule())
            .padding(.vertical, 5).contentShape(Rectangle()).padding(.vertical, -5)   // ≥ 24 pt hit area, same layout
    }
}
