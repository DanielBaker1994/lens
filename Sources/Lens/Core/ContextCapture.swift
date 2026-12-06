import AppKit
import ApplicationServices
import LensCore

/// Reads the app Lens was invoked over: frontmost app, window, page URL, focused field, selection,
/// and the text under the mouse (Accessibility; OCR fallback in OCR.swift). No keystrokes, no clipboard.
/// Usage: `var ctx = ContextCapture.capture(); ctx.selection`
@MainActor
enum ContextCapture {
    /// Full focused field text captured while the target app was frontmost (before Lens activates).
    static var lastFieldSnapshot: (pid: pid_t, value: String)?

    static func capture(mouse: Bool = true, config: Config? = nil) -> AppContext {
        lastFieldSnapshot = nil
        var ctx = AppContext()
        ctx.axTrusted = AXIsProcessTrusted()
        guard let front = NSWorkspace.shared.frontmostApplication else {
            ctx.notes.append("no frontmost app")
            return ctx
        }
        ctx.bundleID = front.bundleIdentifier ?? ""
        if Webex.connected { ctx.capabilities.append("webex") }
        let cfg = config ?? Config.load()
        if !(cfg.settings["jira_url"]?.string ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            ctx.capabilities.append("jira_url")
        }
        ctx.appName = front.localizedName ?? ""
        ctx.pid = front.processIdentifier
        guard ctx.axTrusted else {
            ctx.notes.append("Accessibility not granted: only the app is known")
            return ctx
        }
        let app = AX.app(front.processIdentifier)
        ctx.webAX = AX.enableWeb(app, bundleID: ctx.bundleID)

        var focused = AX.element(app, kAXFocusedUIElementAttribute)
        if ctx.webAX == "enhanced-new" {
            // a freshly enabled web tree is built asynchronously: wait up to 1.2 s for the focused element
            for _ in 0..<12 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
                focused = AX.element(app, kAXFocusedUIElementAttribute)
                if let f = focused, AX.role(f) == "AXWebArea" || AX.editableRoles.contains(AX.role(f) ?? "") { break }
            }
        } else if focused == nil {
            for _ in 0..<4 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
                focused = AX.element(app, kAXFocusedUIElementAttribute)
                if focused != nil { break }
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
            if editable, let v = AX.string(f, kAXValueAttribute) {
                ctx.fieldLength = v.count
                lastFieldSnapshot = (ctx.pid, v)
            }
            ctx.url = webURL(from: f)
        }
        if ctx.url == nil, let window { ctx.url = findWebArea(in: window).flatMap { AX.string($0, "AXURL") } }

        if ctx.bundleID == "com.apple.finder" {
            let sel = selectedFinderFiles(focused: focused, window: window)
            ctx.selectedFiles = sel.paths
            ctx.selectedFilesReliable = sel.reliable
        }

        if mouse { readUnderMouse(&ctx) }
        ctx.refreshEntities()
        return ctx
    }

    /// Reads Finder's selected file paths via Accessibility (no keystrokes).
    private static func selectedFinderFiles(focused: AXUIElement?, window: AXUIElement?) -> (paths: [String], reliable: Bool) {
        let listRoles: Set<String> = ["AXOutline", "AXList", "AXBrowser", "AXIconGroup", "AXTable"]
        var containers: [(el: AXUIElement, isFocusedList: Bool)] = []
        if let f = focused {
            let role = AX.role(f) ?? ""
            containers.append((f, listRoles.contains(role) || role == "AXGroup"))
            if let p = AX.element(f, kAXParentAttribute) {
                let pRole = AX.role(p) ?? ""
                containers.append((p, listRoles.contains(pRole)))
            }
        }
        if let w = window { containers.append((w, false)) }
        var reliableEmpty = false
        var sawNonEmptyWithoutURL = false
        var paths: [String] = []
        var seen = Set<String>()
        for (c, isFocusedList) in containers {
            for attr in [kAXSelectedChildrenAttribute, kAXSelectedRowsAttribute, kAXSelectedCellsAttribute] {
                var raw: CFTypeRef?
                guard AXUIElementCopyAttributeValue(c, attr as CFString, &raw) == .success,
                      let arr = raw as? [AnyObject] else { continue }
                if arr.isEmpty {
                    if isFocusedList { reliableEmpty = true }
                    continue
                }
                for obj in arr where CFGetTypeID(obj) == AXUIElementGetTypeID() {
                    if let path = filePath(from: obj as! AXUIElement), seen.insert(path).inserted {
                        paths.append(path)
                    }
                }
                if !paths.isEmpty { return (paths, true) }
                sawNonEmptyWithoutURL = true
            }
        }
        return ([], reliableEmpty && !sawNonEmptyWithoutURL)
    }

    private static func filePath(from el: AXUIElement, depth: Int = 0) -> String? {
        if let s = AX.string(el, "AXURL"), let u = URL(string: s), u.isFileURL { return u.path }
        guard depth < 3 else { return nil }
        for child in AX.elements(el, kAXChildrenAttribute).prefix(8) {
            if let p = filePath(from: child, depth: depth + 1) { return p }
        }
        return nil
    }

    /// The focused field's full text (Accessibility), for "field" input without touching the clipboard.
    static func focusedValue(pid: pid_t) -> String? {
        let app = AX.app(pid)
        guard let f = AX.element(app, kAXFocusedUIElementAttribute) else { return nil }
        return AX.string(f, kAXValueAttribute)
    }

    /// Snapshot of focused element's role, editability, and text value for pre-paste verification.
    static func focusedState(pid: pid_t) -> (role: String?, editable: Bool, value: String?) {
        let app = AX.app(pid)
        guard let f = AX.element(app, kAXFocusedUIElementAttribute) else { return (nil, false, nil) }
        let role = AX.role(f)
        let editable = AX.editableRoles.contains(role ?? "")
            || AX.isSettable(f, kAXValueAttribute)
            || AX.copy(f, "AXEditableAncestor") != nil
        return (role, editable, AX.string(f, kAXValueAttribute))
    }

    /// Select `range` (UTF-16) in the focused field of `pid`; true when the app reports it took effect.
    static func select(_ range: NSRange, pid: pid_t) -> Bool {
        let app = AX.app(pid)
        guard let f = AX.element(app, kAXFocusedUIElementAttribute) else { return false }
        var cf = CFRange(location: range.location, length: range.length)
        guard let v = AXValueCreate(.cfRange, &cf),
              AXUIElementSetAttributeValue(f, kAXSelectedTextRangeAttribute as CFString, v) == .success else { return false }
        // read back (Chrome applies it a moment later; some apps accept the write and ignore it): up to 0.5 s
        for _ in 0..<10 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            var out: CFTypeRef?
            var got = CFRange()
            if AXUIElementCopyAttributeValue(f, kAXSelectedTextRangeAttribute as CFString, &out) == .success,
               let out, CFGetTypeID(out) == AXValueGetTypeID(),
               AXValueGetValue(out as! AXValue, .cfRange, &got), got.location == range.location, got.length == range.length { return true }
        }
        return false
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
        lastHover = el
        lastButtons = buttons(near: el)
        ctx.nearbyButtons = lastButtons.map(\.title)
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

    /// The element under the mouse at the last capture (for `press` actions).
    nonisolated(unsafe) static var lastHover: AXUIElement?
    /// the buttons found around it at that moment (pressed directly: the tree can change once the popup is up)
    nonisolated(unsafe) static var lastButtons: [(title: String, el: AXUIElement)] = []

    /// Pressable buttons around `el`: its own subtree, then each ancestor's (4 levels up, 300 nodes each).
    static func buttons(near el: AXUIElement) -> [(title: String, el: AXUIElement)] {
        var out: [(String, AXUIElement)] = []
        var anchor: AXUIElement? = el
        for _ in 0..<4 {
            guard let a = anchor else { break }
            var queue = [a], seen = 0
            while !queue.isEmpty && seen < 300 {
                let e = queue.removeFirst()
                seen += 1
                if AX.role(e) == "AXButton" || AX.role(e) == "AXLink" {
                    let t = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute]
                        .compactMap { AX.string(e, $0) }.first { !$0.isEmpty }
                    if let t, !out.contains(where: { $0.0 == t }) { out.append((t, e)) }
                }
                queue += AX.elements(e, kAXChildrenAttribute)
            }
            if !out.isEmpty { break }
            guard let p = AX.element(a, kAXParentAttribute), AX.role(p) != "AXWebArea", AX.role(p) != "AXWindow" else { break }
            anchor = p
        }
        return out
    }

    /// Press the first button near the last hovered element whose title matches `regex`; returns its title.
    static func pressNearby(_ regex: String) -> String? {
        let candidates = lastButtons + (lastHover.map { buttons(near: $0) } ?? [])
        for b in candidates where b.title.range(of: regex, options: [.regularExpression, .caseInsensitive]) != nil {
            if AXUIElementPerformAction(b.el, kAXPressAction as CFString) == .success { return b.title }
        }
        return nil
    }

    static func webURL(from el: AXUIElement) -> String? {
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
