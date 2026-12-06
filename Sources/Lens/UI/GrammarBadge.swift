import AppKit
import ApplicationServices
import LensCore
import SwiftUI

/// Grammarly-style indicator: while you type in an email body (Outlook, Mail, Outlook Web, Gmail), a badge sits
/// in the field's corner (✓ or issue count) and red underlines mark spelling/grammar (on-device macOS checker).
/// Clicking the badge opens the diff preview for "Fix spelling and grammar". Checks every 0.8 s on changes.
@MainActor
final class GrammarBadge {
    var onFix: (() -> Void)?
    var isSuppressed: () -> Bool = { false }

    private let badge = BadgePanel()
    private let lines = UnderlinePanel()
    private var timer: Timer?
    private var lastText = ""
    private var lastIssues: [NSRange] = []
    private var lastFrame = CGRect.zero
    private let tag = NSSpellChecker.uniqueSpellDocumentTag()

    func start() {
        timer?.invalidate()
        timer = nil
        badge.onClick = { [weak self] in self?.onFix?() }
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        Log.info("grammar", "badge on (email apps + webmail)")
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        hide()
    }

    private func hide() {
        badge.orderOut(nil)
        lines.orderOut(nil)
        lastText = ""
    }

    private func tick() {
        guard AXIsProcessTrusted(), !isSuppressed(),
              let front = NSWorkspace.shared.frontmostApplication else { return hide() }
        let bundleID = front.bundleIdentifier ?? ""
        guard DefaultActions.mailAppIDs.contains(bundleID) || DefaultActions.browserIDs.contains(bundleID) else { return hide() }
        let app = AX.app(front.processIdentifier)
        guard let f = AX.element(app, kAXFocusedUIElementAttribute),
              AX.role(f) == "AXTextArea" else { return hide() }   // email bodies only, not search boxes or address bars
        let url = DefaultActions.browserIDs.contains(bundleID) ? ContextCapture.webURL(from: f) : nil
        guard DefaultActions.isEmailContext(bundleID: bundleID, url: url),
              let text = AX.string(f, kAXValueAttribute), text.count >= 3, text.count < 20000,
              let frame = Self.frame(of: f), frame.width > 80, frame.height > 18 else { return hide() }

        if text != lastText {
            lastText = text
            lastIssues = check(EmailSplit.split(text).mine)   // your message only, never the quoted thread
        }
        if frame != lastFrame || !badge.isVisible {
            lastFrame = frame
        }
        badge.show(issues: lastIssues.count, fieldFrame: frame)
        let rects = lastIssues.prefix(200).compactMap { Self.bounds(of: $0, in: f, text: text) }
        lines.show(rects: rects, fieldFrame: frame)
    }

    /// Spelling + grammar issues as UTF-16 ranges.
    private func check(_ text: String) -> [NSRange] {
        let results = NSSpellChecker.shared.check(text, range: NSRange(location: 0, length: (text as NSString).length),
                                                  types: NSTextCheckingResult.CheckingType.spelling.rawValue | NSTextCheckingResult.CheckingType.grammar.rawValue,
                                                  options: nil, inSpellDocumentWithTag: tag, orthography: nil, wordCount: nil)
        var ranges: [NSRange] = []
        for r in results {
            if r.resultType == .grammar, let details = r.grammarDetails {
                for d in details { if let v = d[NSGrammarRange] as? NSValue { ranges.append(NSRange(location: r.range.location + v.rangeValue.location, length: v.rangeValue.length)) } }
                if details.isEmpty { ranges.append(r.range) }
            } else {
                ranges.append(r.range)
            }
        }
        return ranges
    }

    /// AX frame (top-left origin of the primary display).
    static func frame(of el: AXUIElement) -> CGRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = AX.copy(el, kAXPositionAttribute), CFGetTypeID(pv) == AXValueGetTypeID(),
              let sv = AX.copy(el, kAXSizeAttribute), CFGetTypeID(sv) == AXValueGetTypeID(),
              AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }

    /// Screen rect of a text range via AXBoundsForRange (nil when the app doesn't support it).
    static func bounds(of range: NSRange, in el: AXUIElement, text: String) -> CGRect? {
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
}

/// The round badge in the field's bottom-right corner. Clickable, never takes focus.
final class BadgePanel: NSPanel {
    var onClick: (() -> Void)?
    private let host = NSHostingView(rootView: BadgeView(issues: 0))

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 26, height: 26), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        contentView = host
    }

    override var canBecomeKey: Bool { false }
    override func mouseDown(with event: NSEvent) { onClick?() }

    @MainActor func show(issues: Int, fieldFrame: CGRect) {
        host.rootView = BadgeView(issues: issues)
        let f = GrammarBadge.cocoa(fieldFrame)
        var origin = NSPoint(x: f.maxX - 32, y: f.minY + 6)
        if let screen = NSScreen.screens.first(where: { $0.frame.intersects(f) }) {
            let v = screen.visibleFrame
            origin.x = max(v.minX + 4, min(origin.x, v.maxX - 30))
            origin.y = max(v.minY + 4, min(origin.y, v.maxY - 30))
        }
        setFrameOrigin(origin)
        if !isVisible { orderFrontRegardless() }
        toolTip = issues == 0 ? "Lens: no spelling or grammar issues" : "Lens: \(issues) issue\(issues == 1 ? "" : "s"), click to preview fixes"
    }

    private var toolTip: String? {
        get { contentView?.toolTip }
        set { contentView?.toolTip = newValue }
    }
}

struct BadgeView: View {
    let issues: Int
    var body: some View {
        ZStack {
            Circle().fill(issues == 0 ? Color.green.opacity(0.9) : Color.red.opacity(0.92))
            if issues == 0 {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            } else {
                Text(issues > 99 ? "99+" : "\(issues)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: 22, height: 22)
        .padding(2)
    }
}

/// Transparent overlay over the field drawing red squiggles under each issue. Clicks pass through.
final class UnderlinePanel: NSPanel {
    private let view = SquiggleView()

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
        // rects in the overlay's own coordinates (bottom-left origin), clipped to the field
        view.lines = rects.map { GrammarBadge.cocoa($0) }.map { NSRect(x: $0.minX - f.minX, y: $0.minY - f.minY, width: $0.width, height: $0.height) }
            .filter { $0.maxY > 0 && $0.minY < f.height }
        view.needsDisplay = true
        if !isVisible { orderFrontRegardless() }
    }
}

final class SquiggleView: NSView {
    var lines: [NSRect] = []
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemRed.withAlphaComponent(0.9).setStroke()
        for r in lines {
            let path = NSBezierPath()
            path.lineWidth = 1.4
            var x = r.minX
            let y = r.minY + 1
            path.move(to: NSPoint(x: x, y: y))
            var up = true
            while x < r.maxX {
                x += 2
                path.line(to: NSPoint(x: min(x, r.maxX), y: up ? y + 1.6 : y))
                up.toggle()
            }
            path.stroke()
        }
    }
}
