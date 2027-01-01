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
    case dormant                           // the quiet orb: click opens Lens
    case polishing                         // Grammar fast: at least one polish is running
    case polished                          // Grammar fast: a polish finished (green ✓)
    case polishFailed                      // Grammar fast: a polish failed, the text is kept (red ✕)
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
        case .polishing, .polished, .polishFailed: return NSSize(width: 66, height: 48)
        case .dormant: return compact ? NSSize(width: 48, height: 48) : NSSize(width: 50, height: 48)
        }
    }

    private static func tooltip(for state: WidgetVisualState, hotkey: String, appName: String) -> String {
        switch state {
        case .polishing:
            return "Lens: polishing… · click to see it"
        case .polished:
            return "Lens: polished · click to open the result and copy it"
        case .polishFailed:
            return "Lens: Grammar fast failed · your text is kept · click to see why"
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
        case .polishing, .polished, .polishFailed: 1.0
        case .dormant: compact ? 0.62 : 0.74
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            LensIrisIcon(size: 14)
                .foregroundStyle(.primary.opacity(0.88))
            switch state {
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
            case .dormant:
                EmptyView()
            }
        }
        // the 18 pt count circle nests concentrically in the 28 pt endcap: 5 pt trailing inset = (28 - 18) / 2
        .padding(.leading, hasAccessory ? 7 : 0)
        .padding(.trailing, hasAccessory ? 7 : 0)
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

/// AX geometry helpers shared by the orb, the toast and the drag-out target.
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
        return FieldFrame.visible(field: f, scrollArea: scroll, window: window)
    }

    static var primaryScreenHeight: CGFloat {
        NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height ?? CGDisplayBounds(CGMainDisplayID()).height
    }

    /// AX (top-left of primary display) rect → Cocoa (bottom-left of primary display) rect across all monitors.
    static func cocoa(_ r: CGRect) -> NSRect {
        NSRect(x: r.minX, y: primaryScreenHeight - r.maxY, width: r.width, height: r.height)
    }
}
