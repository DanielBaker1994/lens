import AppKit
import ApplicationServices
import LensCore

/// Reads the email thread for Grammar fast's "Thread context" when Outlook (desktop or Outlook Web) is in front, through Accessibility only
/// (no keystrokes, no clipboard, never attachments). Source 1: the quoted chain below the user's text in the reply compose body
/// (`EmailSplit`, the field was read while the app was in front). Source 2: the text of the message / conversation open in the reading pane
/// (a bounded walk of the web area or window; the compose field itself is never read). The parsing, trimming and file text are `ThreadContext`.
/// Usage: `ThreadCapture.compose(ctx)` (instant) else `await ThreadCapture.readingPane(ctx)` (≤ 0.4 s, off the main thread)
enum ThreadCapture {
    static let timeLimit: TimeInterval = 0.4
    static let nodeLimit = 3000

    /// the Mac user's full name: who "you" is in the thread (best effort; the agent also works it out from the thread).
    /// `LENS_OWNER_NAME` overrides it (tests).
    static var owner: String {
        let v = ProcessInfo.processInfo.environment["LENS_OWNER_NAME"] ?? ""
        return v.isEmpty ? NSFullUserName() : v
    }

    static func isOutlook(_ ctx: AppContext) -> Bool { DefaultActions.isEmailContext(bundleID: ctx.bundleID, url: ctx.url) }

    /// Source 1: the quoted chain under the user's text in the compose body of the app in front. nil when this is not a reply.
    @MainActor
    static func compose(_ ctx: AppContext) -> ThreadContext? {
        guard isOutlook(ctx), ctx.pid != 0 else { return nil }
        let field: String? = ContextCapture.lastFieldSnapshot.flatMap { $0.pid == ctx.pid ? $0.value : nil } ?? ContextCapture.focusedValue(pid: ctx.pid)
        guard let field, !field.isEmpty else { return nil }
        let rest = EmailSplit.split(field).rest
        return ThreadContext.make(raw: rest, source: .composeQuote, owner: owner)
    }

    /// Source 2: the open message / conversation in the reading pane, read off the main thread within `timeLimit`. nil when nothing is open.
    static func readingPane(_ ctx: AppContext) async -> ThreadContext? {
        guard isOutlook(ctx), ctx.pid != 0, !ThreadContext.isNewMessage(windowTitle: ctx.windowTitle) else { return nil }   // a new message replies to nothing
        let pid = ctx.pid, who = owner
        return await Task.detached(priority: .userInitiated) { () -> ThreadContext? in
            guard let raw = readPaneText(pid: pid, deadline: Date().addingTimeInterval(timeLimit)) else { return nil }
            return ThreadContext.make(raw: raw, source: .readingPane, owner: who)
        }.value
    }

    private static let skipRoles: Set<String> = ["AXTextArea", "AXTextField", "AXSearchField", "AXComboBox", "AXSecureTextField", "AXMenu", "AXMenuBar",
                                                 "AXToolbar", "AXImage", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXSlider"]

    /// The text of the reading pane in document order (static text runs; a new line between blocks), nil when it holds none.
    static func readPaneText(pid: pid_t, deadline: Date) -> String? {
        let app = AX.app(pid)
        var windows: [AXUIElement] = []
        if let w = AX.element(app, kAXFocusedWindowAttribute) { windows.append(w) }
        if let w = AX.element(app, kAXMainWindowAttribute) { windows.append(w) }
        var seenRoots = 0
        for window in windows {
            guard Date() < deadline else { break }
            // the web area (Outlook Web, new Outlook); else the window itself; then the reading pane inside it when it is named
            let web = firstElement(in: window, deadline: deadline, limit: 400) { AX.role($0) == "AXWebArea" }
            let base = web ?? window
            let root = firstElement(in: base, deadline: deadline, limit: 1500) { isReadingPane($0) } ?? base
            seenRoots += 1
            var budget = nodeLimit
            var out = ""
            collect(root, deadline: deadline, budget: &budget, into: &out)
            let text = out.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count >= 20 { return text }
        }
        return nil
    }

    private static func isReadingPane(_ el: AXUIElement) -> Bool {
        for attr in [kAXDescriptionAttribute, kAXTitleAttribute, "AXDOMIdentifier", kAXIdentifierAttribute] {
            if let s = AX.string(el, attr)?.lowercased(), s.contains("reading pane") || s.contains("readingpane") { return true }
        }
        return false
    }

    private static func firstElement(in root: AXUIElement, deadline: Date, limit: Int, where match: (AXUIElement) -> Bool) -> AXUIElement? {
        var queue = [root], seen = 0
        while !queue.isEmpty && seen < limit && Date() < deadline {
            let el = queue.removeFirst()
            seen += 1
            if match(el) { return el }
            queue += AX.elements(el, kAXChildrenAttribute)
        }
        return nil
    }

    /// Depth-first, document order. Runs of static text in one block are joined by a space, blocks by a line break.
    private static func collect(_ el: AXUIElement, deadline: Date, budget: inout Int, into out: inout String) {
        var last: Int?
        func walk(_ node: AXUIElement, _ blockID: Int) {
            guard budget > 0, Date() < deadline else { return }
            budget -= 1
            let role = AX.role(node) ?? ""
            if skipRoles.contains(role) { return }
            if AX.copy(node, "AXEditableAncestor") != nil { return }   // the compose field, whatever its role
            if role == "AXStaticText" {
                let t = (AX.string(node, kAXValueAttribute) ?? AX.string(node, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty {
                    if out.isEmpty { out = t } else { out += (last == blockID ? " " : "\n") + t }
                    last = blockID
                }
                return
            }
            let kids = AX.elements(node, kAXChildrenAttribute)
            if kids.isEmpty {   // a leaf that is not static text but carries a value (a link, a heading)
                if role != "AXGroup", let t = AX.string(node, kAXValueAttribute)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                    out += (out.isEmpty ? "" : "\n") + t; last = nil
                }
                return
            }
            let id = Int(bitPattern: CFHash(node))
            for k in kids { walk(k, id) }
        }
        walk(el, 0)
    }
}
