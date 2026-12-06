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

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(issue: WritingIssue, wordRect: NSRect) {
        dismissTimer?.invalidate()
        dismissTimer = nil
        if currentIssue?.id == issue.id, isVisible { return }
        currentIssue = issue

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

        let width: CGFloat = 296 // 272 visual + 12 pt transparent margin per side
        let height: CGFloat = issue.suggestions.isEmpty ? 94 : 110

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

        var x = wordRect.minX - 12
        var y = wordRect.minY - height + 8
        if y < screen.minY + 8 {
            y = wordRect.maxY - 6
        }
        x = max(screen.minX + 8, min(x, screen.maxX - width - 8))
        y = max(screen.minY + 8, min(y, screen.maxY - height - 8))

        p.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        p.orderFrontRegardless()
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
        isPointerInside = false
    }
}

private final class IssuePopoverPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 296, height: 110),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class IssuePopoverHost: NSHostingView<IssuePopoverView> {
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

private struct IssuePopoverView: View {
    @Environment(\.colorScheme) private var colorScheme
    let issue: WritingIssue
    let onFix: (String) -> Void
    let onDismiss: () -> Void
    let onAddDict: () -> Void

    /// Category dot + struck-through original; lighter in Dark Mode so it reads on dark glass.
    private var accentColor: Color {
        if issue.category == .clarity {
            return colorScheme == .dark ? Color(red: 0.50, green: 0.72, blue: 1.00) : Color(red: 0.16, green: 0.48, blue: 0.92)
        }
        return colorScheme == .dark ? DiffInk.removed(.dark) : Color(red: 0.90, green: 0.26, blue: 0.24)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Circle()
                    .fill(accentColor)
                    .frame(width: 7, height: 7)
                Text(issue.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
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
                                        ? AnyShapeStyle(Color(red: 0.12, green: 0.62, blue: 0.38))
                                        : AnyShapeStyle(Color.primary.opacity(0.09)),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text(issue.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 10) {
                Button(action: onDismiss) {
                    Text("Dismiss")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                if issue.category == .spelling {
                    Button(action: onAddDict) {
                        Text("Add to dictionary")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassEffect(DiffInk.glass(colorScheme), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.35), lineWidth: 0.75))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.black.opacity(0.20), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2.5)
        .padding(12)
        .background(Color.clear)
    }
}
