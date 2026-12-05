import AppKit
import ApplicationServices
import LensCore

/// Reads the app Lens was invoked over: frontmost app, window, page URL, focused field, selection,
/// and the text under the mouse (Accessibility; OCR fallback in OCR.swift). No keystrokes, no clipboard.
/// Usage: `var ctx = ContextCapture.capture(); ctx.selection`
@MainActor
enum ContextCapture {
    static func capture(mouse: Bool = true) -> AppContext {
        var ctx = AppContext()
        ctx.axTrusted = AXIsProcessTrusted()
        guard let front = NSWorkspace.shared.frontmostApplication else {
            ctx.notes.append("no frontmost app")
            return ctx
        }
        ctx.bundleID = front.bundleIdentifier ?? ""
        ctx.appName = front.localizedName ?? ""
        ctx.pid = front.processIdentifier
        guard ctx.axTrusted else {
            ctx.notes.append("Accessibility not granted: only the app is known")
            return ctx
        }
        let app = AX.app(front.processIdentifier)
        ctx.webAX = AX.enableWeb(app, bundleID: ctx.bundleID)

        var focused = AX.element(app, kAXFocusedUIElementAttribute)
        if ctx.webAX == "enhanced-new" || focused == nil {
            // a freshly enabled web tree is built asynchronously: wait (up to 1.5 s) for the focused element
            for _ in 0..<15 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
                focused = AX.element(app, kAXFocusedUIElementAttribute)
                if let f = focused, AX.role(f) == "AXWebArea" || AX.editableRoles.contains(AX.role(f) ?? "") { break }
            }
        }
        let window = AX.element(app, kAXFocusedWindowAttribute)
        if let window { ctx.windowTitle = AX.string(window, kAXTitleAttribute) }

        if let f = focused {
            ctx.focusedRole = AX.role(f)
            var sel: CFTypeRef?
            let st = AXUIElementCopyAttributeValue(f, kAXSelectedTextAttribute as CFString, &sel)
            if st == .success {
                ctx.selectionReliable = true
                ctx.selection = (sel as? String).flatMap { $0.isEmpty ? nil : $0 }
            }
            if ctx.selection == nil, let web = AX.webSelection(f) {
                ctx.selectionReliable = true
                ctx.selection = web.isEmpty ? nil : web
            }
            let editable = AX.editableRoles.contains(ctx.focusedRole ?? "")
                || AX.isSettable(f, kAXValueAttribute)
                || AX.copy(f, "AXEditableAncestor") != nil
            ctx.focusedEditable = editable
            if editable, let v = AX.string(f, kAXValueAttribute) { ctx.fieldLength = v.count }
            ctx.url = webURL(from: f)
        }
        if ctx.url == nil, let window { ctx.url = findWebArea(in: window).flatMap { AX.string($0, "AXURL") } }

        if mouse { readUnderMouse(&ctx) }
        ctx.refreshEntities()
        return ctx
    }

    /// The focused field's full text (Accessibility), for "field" input without touching the clipboard.
    static func focusedValue(pid: pid_t) -> String? {
        let app = AX.app(pid)
        guard let f = AX.element(app, kAXFocusedUIElementAttribute) else { return nil }
        return AX.string(f, kAXValueAttribute)
    }

    /// Mouse position in the Accessibility/CoreGraphics space (top-left origin of the primary display).
    static func mousePoint() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    /// Element under the mouse, then up to 4 parents: the first text with an entity in it wins, else the first text.
    static func readUnderMouse(_ ctx: inout AppContext) {
        let p = mousePoint()
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.5)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &hit) == .success, var el = hit else {
            ctx.notes.append("nothing under the mouse (Accessibility)")
            return
        }
        guard AX.pid(el) != getpid() else { return }
        var firstText: String?
        for _ in 0..<5 {
            if AX.role(el) == "AXWebArea" { break }   // the page itself: its URL is ctx.url, not "under the mouse"
            for attr in ["AXURL", kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
                guard let s = AX.string(el, attr)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !s.isEmpty, s.count < 4000 else { continue }
                if !Entities.detect(s).isEmpty {
                    ctx.underMouse = s
                    ctx.underMouseSource = "ax"
                    ctx.notes.append("mouse text from \(AX.role(el) ?? "?").\(attr) at \(Int(p.x)),\(Int(p.y))")
                    return
                }
                if firstText == nil { firstText = s }
            }
            guard let parent = AX.element(el, kAXParentAttribute), AX.role(parent) != "AXWebArea" else { break }
            el = parent
        }
        if let firstText {
            ctx.underMouse = firstText
            ctx.underMouseSource = "ax"
        }
    }

    private static func webURL(from el: AXUIElement) -> String? {
        var cur: AXUIElement? = el
        for _ in 0..<40 {
            guard let c = cur else { return nil }
            if AX.role(c) == "AXWebArea" { return AX.string(c, "AXURL") }
            cur = AX.element(c, kAXParentAttribute)
        }
        return nil
    }

    /// Breadth-first, bounded: the first AXWebArea under the window.
    private static func findWebArea(in window: AXUIElement) -> AXUIElement? {
        var queue = [window]
        var seen = 0
        while !queue.isEmpty && seen < 400 {
            let el = queue.removeFirst()
            seen += 1
            if AX.role(el) == "AXWebArea" { return el }
            queue += AX.elements(el, kAXChildrenAttribute)
        }
        return nil
    }
}
