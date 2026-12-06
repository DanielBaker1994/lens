import AppKit
import ApplicationServices
import LensCore
import SwiftUI

/// Custom geometric Lens optical iris/aperture mark — replaces the generic magnifying glass search icon.
struct LensIrisIcon: View {
    var size: CGFloat = 15
    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(lineWidth: 1.5)
                .frame(width: size, height: size)
            Circle()
                .trim(from: 0.08, to: 0.42)
                .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
                .frame(width: size * 0.62, height: size * 0.62)
            Circle()
                .fill(.primary)
                .frame(width: size * 0.24, height: size * 0.24)
        }
        .frame(width: size, height: size)
    }
}

/// Visual state of the unified Liquid Glass floating Lens widget.
enum WidgetVisualState: Equatable {
    case dormant                           // non-compose app (Ghostty/Finder) or empty compose
    case clean                             // compose checked, 0 issues
    case issues(correctness: Int, clarity: Int) // compose checked, N spelling/grammar/clarity issues
    case paused                            // live checking paused by user

    var totalIssues: Int {
        if case .issues(let c, let cl) = self { return c + cl }
        return 0
    }
}

/// Unified adaptive Liquid Glass floating panel (replaces both the old opaque cobalt FAB and separate GrammarBadge).
/// Never takes focus; accepts first click; right-click opens a native context menu.
final class BadgePanel: NSPanel {
    var onClick: (() -> Void)?
    var onContextMenu: (() -> NSMenu)?
    private let host = BadgeHost(rootView: WidgetPillView(state: .dormant, compact: true, hovering: false))
    private var currentState: WidgetVisualState = .dormant
    private var currentCompact = true

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 54, height: 48),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = host
        host.onHover = { [weak self] hovering in
            MainActor.assumeIsolated { self?.render(hovering: hovering) }
        }
    }

    override var canBecomeKey: Bool { false }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showMenu(with: event)
        } else {
            DispatchQueue.main.async { [weak self] in self?.onClick?() }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        showMenu(with: event)
    }

    private func showMenu(with event: NSEvent) {
        guard let menu = onContextMenu?(), let view = contentView else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    @MainActor func showWidget(at rightEdgeCenter: NSPoint, state: WidgetVisualState, compact: Bool, hotkey: String, appName: String) {
        currentState = state
        currentCompact = compact
        let sz = Self.size(for: state, compact: compact)
        if frame.size != sz { setContentSize(sz) }
        render(hovering: host.hovering)
        let origin = NSPoint(x: rightEdgeCenter.x - sz.width / 2, y: rightEdgeCenter.y - sz.height / 2)
        setFrameOrigin(origin)
        if !isVisible { orderFrontRegardless() }
        toolTip = Self.tooltip(for: state, hotkey: hotkey, appName: appName)
    }

    @MainActor private func render(hovering: Bool) {
        host.rootView = WidgetPillView(state: currentState, compact: currentCompact, hovering: hovering)
    }

    static func size(for state: WidgetVisualState, compact: Bool) -> NSSize {
        // Extra transparent padding (10 pt per side) guarantees the capsule's soft shadow fades to 0 alpha well inside the panel (zero visible bounding rectangle).
        switch state {
        case .issues: return NSSize(width: 78, height: 48)
        case .clean: return NSSize(width: 66, height: 48)
        case .dormant, .paused: return compact ? NSSize(width: 48, height: 48) : NSSize(width: 50, height: 48)
        }
    }

    private static func tooltip(for state: WidgetVisualState, hotkey: String, appName: String) -> String {
        switch state {
        case .issues(let corr, let clar):
            let total = corr + clar
            return "Lens (\(hotkey)): \(total) suggestion\(total == 1 ? "" : "s") · Click to review, right-click for options"
        case .clean:
            return "Lens (\(hotkey)): looks clean · Click for rewrite/strip formatting, right-click for options"
        case .paused:
            return "Lens (\(hotkey)): live checking paused · Right-click to resume"
        case .dormant:
            return "Lens (\(hotkey)) in \(appName) · Right-click to hide"
        }
    }

    private var toolTip: String? {
        get { contentView?.toolTip }
        set { contentView?.toolTip = newValue }
    }
}

/// Accepts first click while another app is active and tracks hover cleanly.
final class BadgeHost: NSHostingView<WidgetPillView> {
    var hovering = false
    var onHover: ((Bool) -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; onHover?(true) }
    override func mouseExited(with event: NSEvent) { hovering = false; onHover?(false) }
}

/// Adaptive neutral Liquid Glass pill: never uses opaque saturated fill; semantic color appears only in the compact status dot/count.
struct WidgetPillView: View {
    let state: WidgetVisualState
    let compact: Bool
    let hovering: Bool

    private var restOpacity: Double {
        switch state {
        case .issues: 0.96
        case .clean: 0.78
        case .paused: 0.50
        case .dormant: compact ? 0.62 : 0.74
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            LensIrisIcon(size: 14)
                .foregroundStyle(.primary.opacity(state == .paused ? 0.45 : 0.88))
            switch state {
            case .issues(let corr, let clar):
                let n = corr + clar
                let badgeColor = corr > 0
                    ? Color(red: 0.90, green: 0.26, blue: 0.24)
                    : Color(red: 0.16, green: 0.48, blue: 0.92)
                Text(n > 99 ? "99+" : "\(n)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(badgeColor, in: Capsule())
            case .clean:
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(Color(red: 0.12, green: 0.70, blue: 0.44), in: Circle())
            case .paused:
                Image(systemName: "pause.fill")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.secondary)
            case .dormant:
                EmptyView()
            }
        }
        .padding(.horizontal, hasAccessory ? 7 : 0)
        .frame(minWidth: 28, minHeight: 28)
        .frame(height: 28)
        .glassEffect(.regular.interactive(), in: .capsule)
        .overlay(Capsule().strokeBorder(Color.white.opacity(hovering ? 0.45 : 0.28), lineWidth: 0.75))
        .overlay(Capsule().stroke(Color.black.opacity(0.20), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 4, y: 1.5)
        .opacity(hovering ? 1.0 : restOpacity)
        .scaleEffect(hovering ? 1.04 : 1.0)
        .animation(.easeOut(duration: 0.16), value: hovering)
        .padding(10)
        .background(Color.clear)
    }

    private var hasAccessory: Bool {
        if case .dormant = state { return false }
        return true
    }
}

/// Utilities shared for AX geometry conversion, Chrome/native range bounds, and smooth non-blocking underlines.
@MainActor
enum GrammarBadge {
    /// AX frame (top-left origin of the primary display).
    static func frame(of el: AXUIElement) -> CGRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = AX.copy(el, kAXPositionAttribute), CFGetTypeID(pv) == AXValueGetTypeID(),
              let sv = AX.copy(el, kAXSizeAttribute), CFGetTypeID(sv) == AXValueGetTypeID(),
              AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }

    /// Screen rect of a text range via AXBoundsForRange (nil when the app doesn't support it).
    static func bounds(of range: NSRange, in el: AXUIElement) -> CGRect? {
        var cf = CFRange(location: range.location, length: range.length)
        guard let arg = AXValueCreate(.cfRange, &cf) else { return nil }
        var out: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(el, kAXBoundsForRangeParameterizedAttribute as CFString, arg, &out) == .success,
              let v = out, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var r = CGRect.zero
        guard AXValueGetValue(v as! AXValue, .cgRect, &r), r.width > 0, r.height > 0 else { return nil }
        return r
    }

    /// Computes AX screen rects for a batch of writing issues in both native editors (`AXBoundsForRange`)
    /// and Chrome web editors (`AXBoundsForTextMarkerRange`, caching the page text once per batch).
    static func boundsForIssues(
        _ issues: [WritingIssue],
        in el: AXUIElement,
        fieldTextValue: String,
        isWeb: Bool
    ) -> [(issue: WritingIssue, axRect: CGRect)] {
        let capped = Array(issues.prefix(80))
        guard !capped.isEmpty else { return [] }

        // Native fast path first (Outlook Desktop, TextEdit, etc.)
        if !isWeb {
            return capped.compactMap { issue in
                bounds(of: issue.range, in: el).map { (issue, $0) }
            }
        }

        // Chrome web editors (Outlook Web, Gmail): map UTF-16 ranges via AXTextMarker + AXBoundsForTextMarkerRange.
        func param(_ n: String, _ arg: CFTypeRef) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyParameterizedAttributeValue(el, n as CFString, arg, &v) == .success ? v : nil
        }

        guard let s0 = AX.copy(el, "AXStartTextMarker"),
              let e0 = AX.copy(el, "AXEndTextMarker"),
              let fieldMarkerRange = param("AXTextMarkerRangeForUIElement", el),
              let fieldText = param("AXStringForTextMarkerRange", fieldMarkerRange) as? String, !fieldText.isEmpty,
              let all = param("AXTextMarkerRangeForUnorderedTextMarkers", [s0, e0] as CFArray),
              let doc = param("AXStringForTextMarkerRange", all) as? String else {
            // Fallback to native AXBoundsForRange just in case
            return capped.compactMap { issue in
                bounds(of: issue.range, in: el).map { (issue, $0) }
            }
        }

        let d = doc as NSString
        let at = d.range(of: fieldText)
        guard at.location != NSNotFound else { return [] }
        let base = at.location
        let valNS = fieldTextValue as NSString

        func marker(atTextOffset target: Int) -> CFTypeRef? {
            var i = target
            for _ in 0..<5 {
                guard let m = param("AXTextMarkerForIndex", NSNumber(value: i)),
                      let r = param("AXTextMarkerRangeForUnorderedTextMarkers", [s0, m] as CFArray),
                      let upTo = param("AXStringForTextMarkerRange", r) as? String else { return nil }
                let delta = target - (upTo as NSString).length
                if delta == 0 { return m }
                i += delta
            }
            return nil
        }

        var results: [(WritingIssue, CGRect)] = []
        for issue in capped {
            guard NSMaxRange(issue.range) <= valNS.length else { continue }
            let want = valNS.substring(with: issue.range)
            let k0 = BlankCount.nonBlank(valNS.substring(to: issue.range.location))
            let k1 = k0 + BlankCount.nonBlank(want)
            guard let p0 = BlankCount.offset(in: fieldText, nonBlank: k0, startOfNext: !(want.first?.isWhitespace ?? false)),
                  let p1 = BlankCount.offset(in: fieldText, nonBlank: k1, startOfNext: want.last?.isWhitespace ?? false),
                  let sm = marker(atTextOffset: base + p0),
                  let em = marker(atTextOffset: base + p1),
                  let rng = param("AXTextMarkerRangeForUnorderedTextMarkers", [sm, em] as CFArray),
                  let rectVal = param("AXBoundsForTextMarkerRange", rng),
                  CFGetTypeID(rectVal) == AXValueGetTypeID() else { continue }
            var rect = CGRect.zero
            if AXValueGetValue(rectVal as! AXValue, .cgRect, &rect),
               rect.width > 2, rect.width < 320, rect.height > 6, rect.height < 48 {
                results.append((issue, rect))
            }
        }
        if let first = results.first {
            Log.info("underlines", "web bounds: \(results.count)/\(capped.count) issues (first '\(first.0.original)' -> \(Int(first.1.minX)),\(Int(first.1.minY)) \(Int(first.1.width))x\(Int(first.1.height)))")
        }
        return results
    }

    /// AX (top-left of primary display) rect → Cocoa (bottom-left of primary display) rect across all monitors.
    static func cocoa(_ r: CGRect) -> NSRect {
        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? CGDisplayBounds(CGMainDisplayID()).height
        return NSRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }
}

/// Transparent overlay over the compose field drawing smooth, subtle category underlines. Clicks pass through.
final class UnderlinePanel: NSPanel {
    private let view = SmoothUnderlineView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        contentView = view
    }

    override var canBecomeKey: Bool { false }

    @MainActor func show(items: [(rect: CGRect, isClarity: Bool)], fieldFrame: CGRect) {
        guard !items.isEmpty else { orderOut(nil); return }
        let f = GrammarBadge.cocoa(fieldFrame)
        setFrame(f, display: false)
        view.lines = items.compactMap { item in
            let r = GrammarBadge.cocoa(item.rect)
            let local = NSRect(x: r.minX - f.minX, y: r.minY - f.minY, width: r.width, height: r.height)
            guard local.width > 2, local.width < min(320, f.width * 0.65),
                  local.height > 6, local.height < 48,
                  local.minY >= 2, local.maxY <= f.height,
                  local.minX >= 0, local.maxX <= f.width else { return nil }
            return (local, item.isClarity)
        }
        guard !view.lines.isEmpty else { orderOut(nil); return }
        view.needsDisplay = true
        if !isVisible { orderFrontRegardless() }
    }
}

final class SmoothUnderlineView: NSView {
    var lines: [(rect: NSRect, isClarity: Bool)] = []
    override func draw(_ dirtyRect: NSRect) {
        for item in lines {
            let color = item.isClarity
                ? NSColor.systemBlue.withAlphaComponent(0.78)
                : NSColor.systemRed.withAlphaComponent(0.84)
            color.setStroke()
            let path = NSBezierPath()
            path.lineWidth = 1.6
            path.lineCapStyle = .round
            let y = max(1.0, item.rect.minY + 1.0)
            path.move(to: NSPoint(x: item.rect.minX, y: y))
            path.line(to: NSPoint(x: item.rect.maxX, y: y))
            path.stroke()
        }
    }
}
