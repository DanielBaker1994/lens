import AppKit
import LensCore
import SwiftUI

/// The orb's activity segment: a small capsule on the inner edge of the Lens orb while background jobs run (it grows
/// out of the orb; a shimmer when there is no percentage, a fill when there is), then tinted by the outcome — green
/// done, amber ready to review, red failed — shrinking to a dot that stays until you have seen it. Click = Activity.
/// Its own panel, so it never touches the orb's layout; follows the orb while shown. Usage: `pip.start()`
@MainActor
final class ActivityPip {
    /// the orb's frame on screen (Cocoa coordinates), nil when the orb is hidden
    var orbFrame: () -> NSRect? = { nil }
    /// true while something covers the orb (the popup, the review drawer)
    var suppressed: () -> Bool = { false }
    var onClick: (() -> Void)?

    private let panel = PipPanel()
    private let model = PipModel()
    private var follow: Timer?
    private var collapse: DispatchWorkItem?
    private var lastIndicator: ActivityIndicator = .idle
    private var lastRunning = 0

    /// Panels carry a transparent `inset` margin so the glass capsule's soft shadow never clips.
    static let inset: CGFloat = 5
    static let expandedSize = NSSize(width: 132 + 2 * inset, height: 36)   // 26 pt capsule, beside the 28 pt orb
    static let dotSize = NSSize(width: 38, height: 26)   // a small capsule with the outcome glyph (↑✓ ↓✓ ✕), not a bare dot

    func start() {
        panel.onClick = { [weak self] in self?.onClick?() }
        panel.contentView = NSHostingView(rootView: PipView(model: model))
        JobCenter.shared.observe { [weak self] in self?.refresh() }
        refresh()
    }

    /// Recomputes what the segment shows after any change to the jobs.
    func refresh() {
        let c = JobCenter.shared
        let ind = c.indicator
        if ind != lastIndicator {
            collapse?.cancel()
            model.expanded = true
            if case .finished = ind {
                let w = DispatchWorkItem { [weak self] in self?.model.expanded = false; self?.place() }
                collapse = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
            }
            lastIndicator = ind
        }
        model.indicator = ind
        model.glyph = c.store.unseenGlyph ?? ""
        // a job went to the background: pulse once (the palette closed at once, UI audit F11)
        let running = c.backgroundActive.count
        if running > lastRunning { model.pulse += 1 }
        lastRunning = running
        let bg = c.backgroundActive
        model.label = Self.label(ind, jobs: bg)
        model.help = bg.first?.title ?? c.store.records.first(where: { !$0.seen && $0.state.isFinished && $0.kind != .edit })?.title ?? "Lens activity"
        if ind == .idle {
            follow?.invalidate(); follow = nil
            panel.orderOut(nil)
            return
        }
        if follow == nil {
            follow = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            }
        }
        place()
    }

    /// Beside the orb on its inner (left) edge, flipping right if near the left screen edge; clamped inside screen.
    private func place() {
        guard model.indicator != .idle, let orb = orbFrame(), !suppressed() else { panel.orderOut(nil); return }
        let size = model.expanded ? Self.expandedSize : Self.dotSize
        let screen = (NSScreen.screens.first { $0.frame.intersects(orb) } ?? NSScreen.main)?.visibleFrame
        let gap = 6 - Self.inset   // same visible gap as before the shadow margin
        let leftX = orb.minX - size.width - gap
        let flipRight = screen.map { leftX < $0.minX + 6 } ?? false
        model.onRight = flipRight
        var x = flipRight ? orb.maxX + gap : leftX
        var y = orb.midY - size.height / 2
        if let v = screen {
            x = max(v.minX + 6, min(x, v.maxX - size.width - 6))
            y = max(v.minY + 6, min(y, v.maxY - size.height - 6))
        }
        let f = NSRect(x: x, y: y, width: size.width, height: size.height)
        if panel.frame != f { panel.setFrame(f, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    static func label(_ ind: ActivityIndicator, jobs: [JobRecord]) -> String {
        switch ind {
        case .idle: return ""
        case .running(let count, let fraction):
            let pct = fraction.map { " \(Int(($0 * 100).rounded(.down)))%" } ?? ""
            if count == 1, let j = jobs.first {
                if j.state == .queued { return "Waiting…" }
                let arrow = j.kind == .transfer ? (j.actionID == "path-scp-down" ? "↓" : "↑") : ""
                return pct.isEmpty ? (arrow.isEmpty ? "Working…" : "\(arrow) Sending…") : "\(arrow)\(pct)"
            }
            return "\(count) running\(pct.isEmpty ? "" : " ·\(pct)")"
        case .finished(let s):
            switch s {
            case .ready: return "Review"
            case .failed, .interrupted: return "Failed"
            default:
                let glyph = JobCenter.shared.store.unseenGlyph
                return glyph == "↑✓" ? "Sent" : glyph == "↓✓" ? "Saved" : "Done"
            }
        }
    }

    private final class PipPanel: NSPanel {
        var onClick: (() -> Void)?
        init() {
            super.init(contentRect: NSRect(origin: .zero, size: ActivityPip.expandedSize),
                       styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            isFloatingPanel = true
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            hidesOnDeactivate = false
            isOpaque = false
            backgroundColor = .clear
            hasShadow = false
        }
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func mouseDown(with event: NSEvent) {
            DispatchQueue.main.async { [weak self] in self?.onClick?() }
        }
    }
}

@MainActor
@Observable
final class PipModel {
    var indicator: ActivityIndicator = .idle
    var expanded = true
    var onRight = false
    var label = ""
    var help = ""
    /// ↑✓ / ↓✓ / ✓ / ✕ / ◉ for unseen finished jobs (`JobStore.unseenGlyph`)
    var glyph = ""
    /// bumped when a job starts in the background: the pip pulses once
    var pulse = 0
}

struct PipView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var model: PipModel
    @State private var grown = false
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color {
        switch model.indicator {
        case .idle, .running: .accentColor
        case .finished(let s): JobLook.color(s)
        }
    }

    var body: some View {
        Group {
            if model.expanded { capsule } else { dot }
        }
        .scaleEffect(pulsing ? 1.15 : 1)
        .padding(ActivityPip.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.onRight ? .leading : .trailing)
        .contentShape(Rectangle())
        .help(model.help)
        .onChange(of: model.pulse) {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.18)) { pulsing = true } completion: {
                withAnimation(.easeIn(duration: 0.32)) { pulsing = false }
            }
        }
        .accessibilityLabel("Lens activity: \(model.label)")
    }

    /// Collapsed: the outcome as a glyph (↑✓ upload done, ↓✓ download done, ✕ failed), so it never reads as the orb's ✓.
    private var dot: some View {
        Text(model.glyph.isEmpty ? "•" : model.glyph)
            .font(.system(size: 10.5, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .frame(height: 16)
            .lensGlassCapsule()
            .shadow(color: tint.opacity(0.3), radius: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var capsule: some View {
        HStack(spacing: 5) {
            icon
            Text(model.label).font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(1).monospacedDigit()
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background { fill.clipShape(Capsule()) }
        .lensGlassCapsule()
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.14), radius: 3, y: 1)
        .scaleEffect(x: grown || reduceMotion ? 1 : 0.15, y: 1, anchor: model.onRight ? .leading : .trailing)
        .opacity(grown || reduceMotion ? 1 : 0)
        .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.8)) { grown = true } }
        .onDisappear { grown = false }
    }

    @ViewBuilder private var icon: some View {
        switch model.indicator {
        case .running: ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 12, height: 12)
        case .finished:
            Text(model.glyph).font(.system(size: 10.5, weight: .bold, design: .rounded)).foregroundStyle(tint)
        case .idle: EmptyView()
        }
    }

    /// Inset bottom progress bar (known fraction), a soft feathered shimmer (unknown), or a soft tint (finished).
    /// Nothing cuts vertically through the spinner or label.
    @ViewBuilder private var fill: some View {
        switch model.indicator {
        case .running(_, let fraction?):
            GeometryReader { g in
                let track = g.size.width - 20
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule().fill(tint)
                        .frame(width: max(2.5, track * fraction))
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: fraction)
                }
                .frame(width: track, height: 2.5)
                .position(x: g.size.width / 2, y: g.size.height - 3.5)
            }
        case .running:
            if reduceMotion {
                tint.opacity(0.18)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 20)) { t in
                    GeometryReader { g in
                        let phase = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                        LinearGradient(colors: [.clear, tint.opacity(0.10), tint.opacity(0.22), tint.opacity(0.10), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.6)
                            .offset(x: (g.size.width * 1.5) * phase - g.size.width * 0.5)
                    }
                }
            }
        case .finished:
            tint.opacity(colorScheme == .dark ? 0.22 : 0.16)
        case .idle:
            Color.clear
        }
    }
}
