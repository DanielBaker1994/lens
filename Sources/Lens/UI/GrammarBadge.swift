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
            // upper-left specular crescent on the glass element (reads as an optical lens, not a smile)
            Circle()
                .trim(from: 0.58, to: 0.85)
                .stroke(style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                .frame(width: size * 0.62, height: size * 0.62)
                .opacity(0.8)
            Circle()
                .fill(.primary)
                .frame(width: size * 0.24, height: size * 0.24)
                .opacity(0.9)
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
    case polishing                         // Grammar fast: Haiku is polishing the pasted text
    case polished                          // Grammar fast: polished text is on the clipboard (green ✓)
    case polishFailed                      // Grammar fast: refused or failed, the original is on the clipboard (red ✕)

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
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        // The panel keeps the size `size(for:)` gives it (SwiftUI must not shrink it): placement and drag math
        // both use the panel's center as the capsule's center.
        host.sizingOptions = []
        contentView = host
        host.onHover = { [weak self] hovering in
            MainActor.assumeIsolated { self?.render(hovering: hovering) }
        }
    }

    override var canBecomeKey: Bool { false }

    /// Drag start (hide hover UI) and drop (visible capsule's center, Cocoa screen coordinates).
    var onDragBegan: (() -> Void)?
    var onDragEnded: ((NSPoint) -> Void)?
    /// True while the user drags the orb: placement ticks leave its position alone.
    private(set) var isDragging = false

    /// Press → release under `OrbLayout.dragThreshold` pt of travel is a click; more drags the orb live with the pointer.
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showMenu(with: event)
            return
        }
        let start = NSEvent.mouseLocation
        let startOrigin = frame.origin
        var dragged = false
        while let e = nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true),
              e.type == .leftMouseDragged {
            let now = NSEvent.mouseLocation
            if !dragged, OrbLayout.isDrag(from: start, to: now) {
                dragged = true
                isDragging = true
                onDragBegan?()
            }
            if dragged { setFrameOrigin(NSPoint(x: startOrigin.x + now.x - start.x, y: startOrigin.y + now.y - start.y)) }
        }
        isDragging = false
        if dragged {
            onDragEnded?(NSPoint(x: frame.midX, y: frame.midY))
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

    /// Shows the orb with its visible capsule centered on `rightEdgeCenter` (Cocoa screen coordinates).
    @MainActor func showWidget(at rightEdgeCenter: NSPoint, state: WidgetVisualState, compact: Bool, hotkey: String, appName: String) {
        currentState = state
        currentCompact = compact
        let sz = Self.size(for: state, compact: compact)
        if frame.size != sz { setContentSize(sz) }
        render(hovering: host.hovering)
        if !isDragging {
            let target = NSPoint(x: rightEdgeCenter.x - sz.width / 2, y: rightEdgeCenter.y - sz.height / 2)
            // Moving a window over Outlook resets its cursor rects (I-beam ↔ arrow flicker): only move when it moved.
            if abs(target.x - frame.origin.x) > 0.5 || abs(target.y - frame.origin.y) > 0.5 { setFrameOrigin(target) }
        }
        if !isVisible { orderFrontRegardless() }
        let tip = Self.tooltip(for: state, hotkey: hotkey, appName: appName)
        if toolTip != tip { toolTip = tip }
    }

    /// Last values handed to SwiftUI: a new rootView per tick rebuilds the tracking area and flickers the cursor.
    private var lastRendered: (state: WidgetVisualState, compact: Bool, hovering: Bool)?

    @MainActor private func render(hovering: Bool) {
        if let last = lastRendered, last.state == currentState, last.compact == currentCompact, last.hovering == hovering { return }
        lastRendered = (currentState, currentCompact, hovering)
        host.rootView = WidgetPillView(state: currentState, compact: currentCompact, hovering: hovering)
    }

    static func size(for state: WidgetVisualState, compact: Bool) -> NSSize {
        // Extra transparent padding (10 pt per side) guarantees the capsule's soft shadow fades to 0 alpha well inside the panel (zero visible bounding rectangle).
        switch state {
        case .issues: return NSSize(width: 78, height: 48)
        case .clean, .polishing, .polished, .polishFailed: return NSSize(width: 66, height: 48)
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
        case .polishing:
            return "Lens: Haiku is polishing the text…"
        case .polished:
            return "Lens: polished text copied · ⌘V to paste"
        case .polishFailed:
            return "Lens: Grammar fast failed · the original text is still on the clipboard · see Activity (⌘Y)"
        case .dormant:
            return "Lens (\(hotkey)) in \(appName) · Drag to move, right-click to hide"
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
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // `.inVisibleRect` follows the view's bounds by itself: re-creating it on every update flickers the cursor.
        if let a = hoverArea, trackingAreas.contains(a) { return }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        hoverArea = a
        addTrackingArea(a)
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; onHover?(true) }
    override func mouseExited(with event: NSEvent) { hovering = false; onHover?(false) }
}

/// Adaptive neutral Liquid Glass pill: never uses opaque saturated fill; semantic color appears only in the compact status dot/count.
struct WidgetPillView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: WidgetVisualState
    let compact: Bool
    let hovering: Bool

    private var restOpacity: Double {
        switch state {
        case .issues: 0.96
        case .clean: 0.78
        case .paused: 0.50
        case .polishing, .polished, .polishFailed: 1.0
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
                let badgeColor = corr > 0 ? DiffInk.correctnessBadge : DiffInk.clarityBadge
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
                    .background(DiffInk.confirm(.light), in: Circle())
            case .polishing:
                ProgressView().controlSize(.mini).frame(width: 14, height: 14)
            case .polished:
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(Color.green, in: Circle())
            case .polishFailed:
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(Color.red, in: Circle())
            case .paused:
                Image(systemName: "pause.fill")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.secondary)
            case .dormant:
                EmptyView()
            }
        }
        // the 18 pt count circle nests concentrically in the 28 pt endcap: 5 pt trailing inset = (28 - 18) / 2
        .padding(.leading, hasAccessory ? 7 : 0)
        .padding(.trailing, hasAccessory ? (state.totalIssues > 0 ? 5 : 7) : 0)
        .frame(minWidth: 28, minHeight: 28)
        .frame(height: 28)
        .lensGlassCapsule(boost: hovering)
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.26 : 0.16), radius: 4, y: 1.5)
        .opacity(hovering ? 1.0 : restOpacity)
        .scaleEffect(hovering && !reduceMotion ? 1.04 : 1.0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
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

    /// Computes AX screen rects for a batch of writing issues.
    /// - Native editors (Outlook Desktop, TextEdit): `AXBoundsForRange` on the field itself: crisp and fast.
    /// - Chrome web editors (Outlook Web, Gmail): `AXBoundsForRange` on the field's `AXStaticText` leaves first
    ///   (exact per-word rects; the field-level marker API returned line-wide/oversized boxes when a marker landed
    ///   on a line break or the field text occurred twice on the page), then `AXBoundsForTextMarkerRange` for the rest.
    ///   Web rects are accepted in either AX or Cocoa coordinates (normalized to AX).
    /// Every rect must pass `UnderlineLayout.isPlausibleWordRect` against `fieldFrame` (or the field's own frame):
    /// garbage is dropped, never clamped.
    static func boundsForIssues(
        _ issues: [WritingIssue],
        in el: AXUIElement,
        fieldTextValue: String,
        isWeb: Bool,
        fieldFrame: CGRect? = nil
    ) -> [(issue: WritingIssue, axRect: CGRect)] {
        let capped = Array(issues.prefix(80))
        guard !capped.isEmpty, let field = fieldFrame ?? frame(of: el) else { return [] }
        let h = primaryScreenHeight

        if !isWeb {
            return capped.compactMap { issue in
                guard let r = bounds(of: issue.range, in: el), UnderlineLayout.isPlausibleWordRect(r, in: field) else { return nil }
                return (issue, r)
            }
        }

        var results: [(issue: WritingIssue, axRect: CGRect)] = []
        var remaining: [WritingIssue] = []

        // 1. Static-text leaves (each leaf answers AXBoundsForRange for its own string).
        let leaves = staticTextLeaves(of: el)
        let leafTexts = leaves.map(\.text)
        if UnderlineLayout.leavesMatch(value: fieldTextValue, leaves: leafTexts) {
            var leafFrames: [Int: CGRect?] = [:]
            for issue in capped {
                guard let span = UnderlineLayout.leafSpan(for: issue.range, in: fieldTextValue, leaves: leafTexts),
                      let raw = bounds(of: span.range, in: leaves[span.leaf].el) else {
                    remaining.append(issue)
                    continue
                }
                let lf = leafFrames[span.leaf] ?? frame(of: leaves[span.leaf].el)
                leafFrames[span.leaf] = lf
                let whole = UnderlineLayout.looksLikeWholeElement(raw, elementFrame: lf, rangeLength: span.range.length,
                                                                  elementTextLength: (leafTexts[span.leaf] as NSString).length)
                if !whole, let r = UnderlineLayout.normalizedAXRect(raw, in: field, primaryScreenHeight: h) {
                    results.append((issue, r))
                } else {
                    remaining.append(issue)
                }
            }
        } else {
            remaining = capped
        }

        // 2. Text markers for whatever the leaves couldn't place.
        if !remaining.isEmpty {
            results += markerBounds(remaining, in: el, fieldTextValue: fieldTextValue, field: field, primaryHeight: h)
        }
        if let first = results.first {
            Log.info("underlines", "web bounds: \(results.count)/\(capped.count) issues, \(leaves.count) leaves (first '\(first.issue.original)' -> \(Int(first.axRect.minX)),\(Int(first.axRect.minY)) \(Int(first.axRect.width))x\(Int(first.axRect.height)))")
        }
        return results
    }

    /// `AXStaticText` descendants of a web text field in document order (bounded walk: hung/huge trees can't stall).
    static func staticTextLeaves(of el: AXUIElement) -> [(el: AXUIElement, text: String)] {
        var out: [(el: AXUIElement, text: String)] = []
        var visited = 0
        func walk(_ node: AXUIElement, depth: Int) {
            guard depth < 14, visited < 800 else { return }
            for child in AX.elements(node, kAXChildrenAttribute) {
                visited += 1
                guard visited < 800 else { return }
                if AX.role(child) == "AXStaticText" {
                    if let t = AX.string(child, kAXValueAttribute), !t.isEmpty { out.append((child, t)) }
                } else {
                    walk(child, depth: depth + 1)
                }
            }
        }
        walk(el, depth: 0)
        return out
    }

    /// Chrome's field-level marker API: map UTF-16 ranges via AXTextMarker + AXBoundsForTextMarkerRange.
    private static func markerBounds(
        _ issues: [WritingIssue],
        in el: AXUIElement,
        fieldTextValue: String,
        field: CGRect,
        primaryHeight h: CGFloat
    ) -> [(issue: WritingIssue, axRect: CGRect)] {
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
            return issues.compactMap { issue in
                guard let raw = bounds(of: issue.range, in: el),
                      let r = UnderlineLayout.normalizedAXRect(raw, in: field, primaryScreenHeight: h) else { return nil }
                return (issue, r)
            }
        }

        let d = doc as NSString
        let at = d.range(of: fieldText)
        // The field text appearing twice on the page would map every marker to the wrong copy: give up instead.
        guard at.location != NSNotFound,
              d.range(of: fieldText, range: NSRange(location: NSMaxRange(at), length: d.length - NSMaxRange(at))).location == NSNotFound
        else { return [] }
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

        var results: [(issue: WritingIssue, axRect: CGRect)] = []
        for issue in issues {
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
            var raw = CGRect.zero
            if AXValueGetValue(rectVal as! AXValue, .cgRect, &raw),
               let r = UnderlineLayout.normalizedAXRect(raw, in: field, primaryScreenHeight: h) {
                results.append((issue, r))
            }
        }
        return results
    }

    /// Part of a text field actually on screen: clipped to its enclosing `AXScrollArea` (if any) and the window.
    static func visibleFrame(of el: AXUIElement, window: CGRect?) -> CGRect? {
        guard let f = frame(of: el) else { return nil }
        var scroll: CGRect?
        var node = AX.element(el, kAXParentAttribute)
        for _ in 0..<4 {
            guard let n = node else { break }
            if AX.role(n) == "AXScrollArea" { scroll = frame(of: n); break }
            node = AX.element(n, kAXParentAttribute)
        }
        return UnderlineLayout.visibleFieldFrame(field: f, scrollArea: scroll, window: window)
    }

    static var primaryScreenHeight: CGFloat {
        NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height ?? CGDisplayBounds(CGMainDisplayID()).height
    }

    /// AX (top-left of primary display) rect → Cocoa (bottom-left of primary display) rect across all monitors.
    static func cocoa(_ r: CGRect) -> NSRect {
        NSRect(x: r.minX, y: primaryScreenHeight - r.maxY, width: r.width, height: r.height)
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
        let newLines: [(rect: NSRect, isClarity: Bool)] = items.compactMap { item in
            UnderlineLayout.localRect(item.rect, inAXField: fieldFrame).map { ($0, item.isClarity) }
        }
        guard !newLines.isEmpty else { orderOut(nil); return }
        // Every tick calls this: touch the window/view only on a real change (each setFrame over Outlook resets
        // its cursor rects and flickers the I-beam).
        let f = GrammarBadge.cocoa(fieldFrame)
        if Self.moved(frame, f) { setFrame(f, display: false) }
        if !Self.sameLines(view.lines, newLines) {
            view.lines = newLines
            view.needsDisplay = true
        }
        if !isVisible { orderFrontRegardless() }
    }

    private static func moved(_ a: NSRect, _ b: NSRect) -> Bool {
        abs(a.minX - b.minX) > 0.5 || abs(a.minY - b.minY) > 0.5 || abs(a.width - b.width) > 0.5 || abs(a.height - b.height) > 0.5
    }

    private static func sameLines(_ a: [(rect: NSRect, isClarity: Bool)], _ b: [(rect: NSRect, isClarity: Bool)]) -> Bool {
        guard a.count == b.count else { return false }
        return zip(a, b).allSatisfy { x, y in
            x.isClarity == y.isClarity && abs(x.rect.minX - y.rect.minX) <= 0.25 && abs(x.rect.minY - y.rect.minY) <= 0.25
                && abs(x.rect.width - y.rect.width) <= 0.25 && abs(x.rect.height - y.rect.height) <= 0.25
        }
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
