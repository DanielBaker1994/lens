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
    case dormant              // non-compose app (Ghostty/Finder) or empty compose
    case clean                // compose checked, 0 issues
    case issues(Int)          // compose checked, N spelling/grammar issues
    case paused               // live checking paused by user
}

/// Unified adaptive Liquid Glass floating panel (replaces both the old opaque cobalt FAB and separate GrammarBadge).
/// Never takes focus; accepts first click; right-click opens a native context menu (replaces fragile 14 pt hover ×).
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
            onClick?()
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
        case .issues(let n):
            return "Lens (\(hotkey)): \(n) spelling/grammar issue\(n == 1 ? "" : "s") · Click to open, right-click for options"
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
            case .issues(let n):
                Text(n > 99 ? "99+" : "\(n)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(Color(red: 0.90, green: 0.26, blue: 0.24), in: Capsule())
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

/// Utilities shared for AX geometry conversion and smooth non-blocking underlines.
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

    /// AX (top-left of primary display) rect → Cocoa (bottom-left of primary display) rect across all monitors.
    static func cocoa(_ r: CGRect) -> NSRect {
        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? CGDisplayBounds(CGMainDisplayID()).height
        return NSRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Spelling + grammar issues in `text` as UTF-16 ranges, skipping URLs/paths/emails/Jira keys/@mentions/acronyms and the active caret word.
    static func check(_ text: String, caretLocation: Int?, tag: Int) -> [NSRange] {
        let ns = text as NSString
        guard ns.length >= 3 else { return [] }
        let skipRanges = ignoredRanges(in: text)
        let results = NSSpellChecker.shared.check(
            text, range: NSRange(location: 0, length: ns.length),
            types: NSTextCheckingResult.CheckingType.spelling.rawValue | NSTextCheckingResult.CheckingType.grammar.rawValue,
            options: nil, inSpellDocumentWithTag: tag, orthography: nil, wordCount: nil
        )
        var ranges: [NSRange] = []
        for r in results {
            let subRanges: [NSRange]
            if r.resultType == .grammar, let details = r.grammarDetails, !details.isEmpty {
                subRanges = details.compactMap { ($0[NSGrammarRange] as? NSValue).map { NSRange(location: r.range.location + $0.rangeValue.location, length: $0.rangeValue.length) } }
            } else {
                subRanges = [r.range]
            }
            for sr in subRanges where sr.length > 0 && NSMaxRange(sr) <= ns.length {
                if let caret = caretLocation, caret >= sr.location && caret <= NSMaxRange(sr) { continue }
                if skipRanges.contains(where: { NSIntersectionRange($0, sr).length > 0 }) { continue }
                let word = ns.substring(with: sr)
                if r.resultType == .spelling {
                    if word.contains(where: { $0.isNumber || $0 == "_" }) { continue }
                    if word.count >= 2 && word.count <= 5 && word.allSatisfy({ $0.isUppercase }) { continue }
                }
                ranges.append(sr)
            }
        }
        return ranges
    }

    /// Ranges of URLs, emails, paths, Jira keys, inline code, and @mentions to exempt from spell-checking.
    private static func ignoredRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        var out: [NSRange] = []
        for e in Entities.detect(text) {
            var search = NSRange(location: 0, length: ns.length)
            while search.length > 0 {
                let hit = ns.range(of: e.value, range: search)
                guard hit.location != NSNotFound else { break }
                out.append(hit)
                let next = NSMaxRange(hit)
                search = NSRange(location: next, length: ns.length - next)
            }
        }
        if let re = try? NSRegularExpression(pattern: #"(?:@[A-Za-z0-9._-]+|`[^`\n]+`)"#) {
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                out.append(m.range)
            }
        }
        return out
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

    @MainActor func show(rects: [CGRect], fieldFrame: CGRect) {
        guard !rects.isEmpty else { orderOut(nil); return }
        let f = GrammarBadge.cocoa(fieldFrame)
        setFrame(f, display: false)
        view.lines = rects.map { GrammarBadge.cocoa($0) }
            .map { NSRect(x: $0.minX - f.minX, y: $0.minY - f.minY, width: $0.width, height: $0.height) }
            .filter { $0.maxY > 0 && $0.minY < f.height && $0.maxX > 0 && $0.minX < f.width }
        view.needsDisplay = true
        if !isVisible { orderFrontRegardless() }
    }
}

final class SmoothUnderlineView: NSView {
    var lines: [NSRect] = []
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemRed.withAlphaComponent(0.82).setStroke()
        for r in lines {
            let path = NSBezierPath()
            path.lineWidth = 1.6
            path.lineCapStyle = .round
            let y = max(1.0, r.minY + 1.0)
            path.move(to: NSPoint(x: r.minX, y: y))
            path.line(to: NSPoint(x: r.maxX, y: y))
            path.stroke()
        }
    }
}
