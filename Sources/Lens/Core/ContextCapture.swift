import AppKit
import ApplicationServices
import LensCore

/// Reads the app Lens was invoked over: frontmost app, window, page URL, focused field, selection,
/// and the text under the mouse (Accessibility, including line-at-point for large terminal buffers). No keystrokes, no clipboard.
/// Usage: `var ctx = ContextCapture.capture(); ctx.selection`
@MainActor
enum ContextCapture {
    /// Full focused field text captured while the target app was frontmost (before Lens activates).
    static var lastFieldSnapshot: (pid: pid_t, value: String)?

    /// `Lens probe --at X,Y`: read "under the mouse" at this point instead (diagnostics; the mouse is not moved).
    static var probePoint: CGPoint?
    /// `Lens probe --app BUNDLE_ID`: read this running app instead of the frontmost one (diagnostics; nothing is activated).
    static var probeApp: NSRunningApplication?

    static func capture(mouse: Bool = true, config: Config? = nil) -> AppContext {
        lastFieldSnapshot = nil
        var ctx = AppContext()
        ctx.axTrusted = AXIsProcessTrusted()
        guard let front = probeApp ?? NSWorkspace.shared.frontmostApplication else {
            ctx.notes.append("no frontmost app")
            return ctx
        }
        ctx.bundleID = front.bundleIdentifier ?? ""
        let cfg = config ?? Config.load()
        ctx.appName = front.localizedName ?? ""
        ctx.pid = front.processIdentifier
        guard ctx.axTrusted else {
            ctx.notes.append("Accessibility not granted: only the app is known")
            return ctx
        }
        if let clip = NSPasteboard.general.string(forType: .string) {
            ctx.clipboardHasMarkdown = MarkdownDetect.isMarkdown(clip)
            ctx.clipboardHasTable = !ctx.clipboardHasMarkdown && TextTable.looksLikeTable(clip)
        }
        let app = AX.app(front.processIdentifier)
        ctx.webAX = AX.enableWeb(app, bundleID: ctx.bundleID)

        var focused = AX.element(app, kAXFocusedUIElementAttribute)
        if ctx.webAX == "enhanced-new" {
            // a freshly enabled web tree is built asynchronously: brief cap (100 ms) so Hyper+S stays snappy
            for _ in 0..<2 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
                focused = AX.element(app, kAXFocusedUIElementAttribute)
                if let f = focused, AX.role(f) == "AXWebArea" || AX.editableRoles.contains(AX.role(f) ?? "") { break }
            }
        }
        let window = AX.element(app, kAXFocusedWindowAttribute)
        if let window { ctx.windowTitle = AX.string(window, kAXTitleAttribute); ctx.windowFrame = AX.frame(window) }

        let isEmail = DefaultActions.isEmailContext(bundleID: ctx.bundleID, url: ctx.url)
            || (ctx.bundleID == "com.google.Chrome" && ((ctx.windowTitle ?? "").lowercased().contains("outlook") || (ctx.windowTitle ?? "").lowercased().contains("gmail")))
        let isWritingApp = isEmail || ctx.bundleID == "Cisco-Systems.Spark"
        let resolvedField = isWritingApp ? (resolveComposeTextArea(from: focused, window: window, isEmail: isEmail) ?? focused) : focused

        if let f = resolvedField {
            ctx.focusedRole = AX.role(f)
            ctx.fieldFrame = AX.frame(f)
            let selSource = focused ?? f
            var sel: CFTypeRef?
            let st = AXUIElementCopyAttributeValue(selSource, kAXSelectedTextAttribute as CFString, &sel)
            if st == .success {
                ctx.selectionReliable = true
                ctx.selection = (sel as? String).flatMap { $0.isEmpty ? nil : $0 }
                var rv: CFTypeRef?
                var cr = CFRange()
                if ctx.selection != nil, AXUIElementCopyAttributeValue(selSource, kAXSelectedTextRangeAttribute as CFString, &rv) == .success,
                   let rv, CFGetTypeID(rv) == AXValueGetTypeID(), AXValueGetValue(rv as! AXValue, .cfRange, &cr), cr.length > 0 {
                    ctx.selectionRange = NSRange(location: cr.location, length: cr.length)
                }
            }
            lastWebSelection = ctx.selection != nil ? AX.copy(selSource, "AXSelectedTextMarkerRange") : nil
            if ctx.selection == nil, let web = AX.webSelection(selSource) ?? AX.webSelection(f) {
                lastWebSelection = AX.copy(selSource, "AXSelectedTextMarkerRange") ?? AX.copy(f, "AXSelectedTextMarkerRange")
                ctx.selectionReliable = true
                ctx.selection = web.isEmpty ? nil : web
            }
            let editable = AX.editableRoles.contains(ctx.focusedRole ?? "")
                || AX.isSettable(f, kAXValueAttribute)
                || AX.copy(f, "AXEditableAncestor") != nil
            ctx.focusedEditable = editable
            if editable, let v = AX.string(f, kAXValueAttribute) {
                ctx.fieldLength = v.count
                ctx.hasQuotedThread = EmailSplit.hasQuotedThread(v)
                lastFieldSnapshot = (ctx.pid, v)
            }
            ctx.url = webURL(from: f) ?? focused.flatMap { webURL(from: $0) }
        }
        if ctx.url == nil, DefaultActions.browserIDs.contains(ctx.bundleID), let window { ctx.url = findWebArea(in: window).flatMap { AX.string($0, "AXURL") } }
        // Outlook Web's inbox often exposes no URL to Accessibility: trust the window title (as for compose above)
        if ctx.url == nil, DefaultActions.browserIDs.contains(ctx.bundleID), let u = DefaultActions.webmailURL(fromTitle: ctx.windowTitle) {
            ctx.url = u
            ctx.notes.append("url from window title")
        }

        if ctx.bundleID == "com.apple.finder" {
            let sel = selectedFinderFiles(focused: focused, window: window)
            ctx.selectedFiles = sel.paths
            ctx.selectedFilesReliable = sel.reliable
            ctx.finderFolder = finderFolder(window: window)
        }

        lastTerminalScreen = nil
        if DefaultActions.terminalIDs.contains(ctx.bundleID), let f = focused, AX.role(f) == "AXTextArea",
           let screen = AX.string(f, kAXValueAttribute) {
            lastTerminalScreen = screen
            // without rex: the focused text area's rows (split at pane borders), for paths in recent output
            ctx.terminalRecent = TerminalText.splitPanes(screen).suffix(80).joined(separator: "\n")
        }

        if mouse { readUnderMouse(&ctx) }
        ctx.refreshEntities()
        return ctx
    }

    /// Reads Finder's selected file paths via Accessibility (no keystrokes). On macOS 26 the focused element is often
    /// the sidebar (an AXOutline with nothing selected) and items carry file *reference* URLs (`file:///.file/id=…`),
    /// so every file view in the window is checked and reference URLs are resolved to real paths.
    private static func selectedFinderFiles(focused: AXUIElement?, window: AXUIElement?) -> (paths: [String], reliable: Bool) {
        let listRoles: Set<String> = ["AXOutline", "AXList", "AXBrowser", "AXIconGroup", "AXTable", "AXGroup"]
        var containers: [AXUIElement] = []
        if let f = focused {
            containers.append(f)
            if let p = AX.element(f, kAXParentAttribute) { containers.append(p) }
        }
        containers += finderLists(in: window)
        var fileViewEmpty = false, unreadable = false
        var paths: [String] = [], seen = Set<String>()
        for c in containers where listRoles.contains(AX.role(c) ?? "") {
            var answered = false, selectedAny = false
            for attr in [kAXSelectedRowsAttribute, kAXSelectedChildrenAttribute, kAXSelectedCellsAttribute] {
                var raw: CFTypeRef?
                guard AXUIElementCopyAttributeValue(c, attr as CFString, &raw) == .success, let arr = raw as? [AnyObject] else { continue }
                answered = true
                let els = arr.filter { CFGetTypeID($0) == AXUIElementGetTypeID() }.map { $0 as! AXUIElement }
                if els.isEmpty { continue }
                selectedAny = true
                for el in els { if let p = filePath(from: el), seen.insert(p).inserted { paths.append(p) } }
                if !paths.isEmpty { return (paths, true) }
            }
            if selectedAny { unreadable = true; continue }
            // an empty answer counts only from a file view inside a scroll area (not the sidebar or the path bar)
            if answered, AX.element(c, kAXParentAttribute).flatMap(AX.role) == "AXScrollArea",
               AX.elements(c, kAXChildrenAttribute).prefix(4).contains(where: { filePath(from: $0) != nil }) {
                fileViewEmpty = true
            }
        }
        return ([], fileViewEmpty && !unreadable)
    }

    /// The window's list containers (sidebar, file view): a bounded breadth-first walk that does not descend into their rows.
    private static func finderLists(in window: AXUIElement?) -> [AXUIElement] {
        guard let window else { return [] }
        var out: [AXUIElement] = [], queue = [window], seen = 0
        while !queue.isEmpty && seen < 300 {
            let el = queue.removeFirst()
            seen += 1
            if ["AXOutline", "AXList", "AXBrowser", "AXIconGroup", "AXTable"].contains(AX.role(el) ?? "") { out.append(el); continue }
            queue += AX.elements(el, kAXChildrenAttribute)
        }
        return out
    }

    /// The folder Finder's window shows. Finder gives no AXDocument, but its items have file URLs: the folder the first
    /// few share (`FileDoor.folder`); in column view the last column with files.
    private static func finderFolder(window: AXUIElement?) -> String? {
        for list in finderLists(in: window) {
            var shown: [String] = []
            if AX.role(list) == "AXBrowser" {
                var columns: [AXUIElement] = [], queue = [list], seen = 0
                while !queue.isEmpty && seen < 60 {
                    let el = queue.removeFirst()
                    seen += 1
                    if AX.role(el) == "AXList" { columns.append(el) } else { queue += AX.elements(el, kAXChildrenAttribute) }
                }
                for c in columns.reversed() where shown.isEmpty { shown = shownPaths(in: c) }
            } else { shown = shownPaths(in: list) }
            if !shown.isEmpty { return FileDoor.folder(ofShown: shown) }
        }
        return nil
    }

    /// Paths of the first items under a file view (icon view nests them in groups).
    private static func shownPaths(in list: AXUIElement) -> [String] {
        var out: [String] = [], queue = [list], seen = 0
        while !queue.isEmpty && seen < 80 && out.count < 8 {
            let el = queue.removeFirst()
            seen += 1
            if let p = AX.string(el, "AXURL").flatMap(filePath(fromURL:)) { out.append(p) } else { queue += AX.elements(el, kAXChildrenAttribute).prefix(12) }
        }
        return out
    }

    /// A file URL (Finder's AXURL, often a `file:///.file/id=` reference URL) on the element or a near descendant, as a path.
    private static func filePath(from el: AXUIElement, depth: Int = 0) -> String? {
        if let s = AX.string(el, "AXURL"), let path = filePath(fromURL: s) { return path }
        guard depth < 3 else { return nil }
        for child in AX.elements(el, kAXChildrenAttribute).prefix(8) {
            if let p = filePath(from: child, depth: depth + 1) { return p }
        }
        return nil
    }

    static func filePath(fromURL s: String) -> String? {
        guard let u = URL(string: s), u.isFileURL else { return nil }
        if u.path.hasPrefix("/.file/id=") { return (u as NSURL).filePathURL?.path }
        return u.path
    }

    /// Walks up from a nested web-editor child (`AXStaticText`/`AXGroup` inside RoosterJS/Outlook Web) to its
    /// enclosing `AXTextArea`, or locates the compose `AXTextArea` inside an email `AXWebArea` if Chrome focused the web area.
    static let nonBodyInputs: Set<String> = ["AXTextField", "AXSearchField", "AXComboBox", "AXSecureTextField"]

    /// The text area the focus is in (itself, or the one around a nested web-editor child); never one found by searching the page.
    static func textAreaOfFocus(_ focused: AXUIElement?) -> AXUIElement? {
        guard let f = focused else { return nil }
        let role = AX.role(f) ?? ""
        if role == "AXTextArea" { return f }
        if nonBodyInputs.contains(role) { return nil }
        var cur: AXUIElement? = AX.element(f, kAXParentAttribute)
        for _ in 0..<12 {
            guard let c = cur else { break }
            let r = AX.role(c) ?? ""
            if r == "AXTextArea" { return c }
            if r == "AXWebArea" || r == "AXWindow" || nonBodyInputs.contains(r) { break }
            cur = AX.element(c, kAXParentAttribute)
        }
        return nil
    }

    /// The text of the message body, only when the focus is in it right now (live Accessibility, no snapshot): `nil` element-wise = the
    /// focus is in a search box, To, Subject, the reading pane or anything else (`GrammarFast.isDraftBody`). `isBody` with a nil value = a
    /// body Accessibility can't read.
    static func focusedDraftBody(pid: pid_t) -> (isBody: Bool, value: String?) {
        guard let area = textAreaOfFocus(AX.element(AX.app(pid), kAXFocusedUIElementAttribute)) else { return (false, nil) }
        let editable = AX.isSettable(area, kAXValueAttribute) || AX.copy(area, "AXEditableAncestor") != nil || AX.editableRoles.contains(AX.role(area) ?? "")
        guard GrammarFast.isDraftBody(role: AX.role(area), editable: editable, height: AX.frame(area).map { Double($0.height) }) else { return (false, nil) }
        return (true, AX.string(area, kAXValueAttribute))
    }

    static func resolveComposeTextArea(from focused: AXUIElement?, window: AXUIElement?, isEmail: Bool) -> AXUIElement? {
        if let f = focused {
            let role = AX.role(f) ?? ""
            if role == "AXTextArea" { return f }
            if nonBodyInputs.contains(role) { return nil }
            var cur: AXUIElement? = AX.element(f, kAXParentAttribute)
            for _ in 0..<12 {
                guard let c = cur else { break }
                let r = AX.role(c) ?? ""
                if r == "AXTextArea" { return c }
                if r == "AXWebArea" || r == "AXWindow" || nonBodyInputs.contains(r) { break }
                cur = AX.element(c, kAXParentAttribute)
            }
        }
        guard isEmail, let window else { return nil }
        // Only fall back to searching the email web area when focus wasn't explicitly on another input field
        if let f = focused, let r = AX.role(f), nonBodyInputs.contains(r) { return nil }
        let root = findWebArea(in: window) ?? window
        var queue = [root]
        var seen = 0
        var best: (el: AXUIElement, area: CGFloat, focused: Bool)?
        while !queue.isEmpty && seen < 300 {
            let el = queue.removeFirst()
            seen += 1
            if AX.role(el) == "AXTextArea" {
                let val = AX.string(el, kAXValueAttribute) ?? ""
                let frame = AX.frame(el) ?? .zero
                if !val.isEmpty && frame.height >= 50 {
                    let isFocused = (AX.copy(el, kAXFocusedAttribute) as? Bool) == true
                    let area = frame.width * frame.height
                    if best == nil || (isFocused && !best!.focused) || (isFocused == best!.focused && area > best!.area) {
                        best = (el, area, isFocused)
                    }
                }
            }
            queue += AX.elements(el, kAXChildrenAttribute)
        }
        return best?.el
    }

    /// The focused field's full text (Accessibility), for "field" input without touching the clipboard.
    static func focusedValue(pid: pid_t) -> String? {
        let app = AX.app(pid)
        let focused = AX.element(app, kAXFocusedUIElementAttribute)
        let window = AX.element(app, kAXFocusedWindowAttribute)
        let f = resolveComposeTextArea(from: focused, window: window, isEmail: true) ?? focused
        return f.flatMap { AX.string($0, kAXValueAttribute) }
    }

    /// Snapshot of focused element's role, editability, and text value for pre-paste verification.
    static func focusedState(pid: pid_t) -> (role: String?, editable: Bool, value: String?) {
        let app = AX.app(pid)
        let focused = AX.element(app, kAXFocusedUIElementAttribute)
        let window = AX.element(app, kAXFocusedWindowAttribute)
        guard let f = resolveComposeTextArea(from: focused, window: window, isEmail: true) ?? focused else { return (nil, false, nil) }
        let role = AX.role(f)
        let editable = AX.editableRoles.contains(role ?? "")
            || AX.isSettable(f, kAXValueAttribute)
            || AX.copy(f, "AXEditableAncestor") != nil
        return (role, editable, AX.string(f, kAXValueAttribute))
    }

    /// Chrome's own marker for the selection seen when the popup opened (web fields: offsets don't round-trip).
    nonisolated(unsafe) static var lastWebSelection: CFTypeRef?

    /// Put back the selection seen at capture: the web marker first, else the character range; confirm the text.
    static func restoreSelection(_ range: NSRange?, expect: String, pid: pid_t) -> Bool {
        guard let f = AX.element(AX.app(pid), kAXFocusedUIElementAttribute) else { return false }
        let squash = { (t: String) in t.filter { !$0.isWhitespace } }   // page text drops line breaks between blocks
        if let m = lastWebSelection, AXUIElementSetAttributeValue(f, "AXSelectedTextMarkerRange" as CFString, m) == .success {
            for _ in 0..<10 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
                if let sel = AX.string(f, kAXSelectedTextAttribute) ?? AX.webSelection(f), squash(sel) == squash(expect) { return true }
            }
        }
        if let range, selectByRange(range, in: f), let sel = AX.string(f, kAXSelectedTextAttribute), squash(sel) == squash(expect) { return true }
        return false
    }

    /// Select `range` (UTF-16) in the focused field of `pid`; true when the app reports it took effect.
    /// `exact`: only methods that place the selection by position (word edits: never another occurrence of the word).
    static func select(_ range: NSRange, pid: pid_t, exact: Bool = false) -> Bool {
        let app = AX.app(pid)
        let focused = AX.element(app, kAXFocusedUIElementAttribute)
        let window = AX.element(app, kAXFocusedWindowAttribute)
        guard let f = resolveComposeTextArea(from: focused, window: window, isEmail: true) ?? focused else { return false }
        // a range the app accepts must also select the right text: Chrome counts offsets differently past blank lines
        let want = AX.string(f, kAXValueAttribute).flatMap { v in NSMaxRange(range) <= (v as NSString).length ? (v as NSString).substring(with: range) : nil }
        let squash = { (t: String) in t.filter { !$0.isWhitespace } }
        if selectByRange(range, in: f) {
            let sel = AX.string(f, kAXSelectedTextAttribute) ?? AX.webSelection(f)
            if let want, let sel, squash(sel) == squash(want) { return true }
            Log.info("select", "range accepted but selected [\((sel ?? "").prefix(30))], wanted [\((want ?? "").prefix(30))]: trying web markers")
        }
        if selectWebByCount(range, in: f) { return true }
        if exact { Log.info("select", "exact selection failed for [\((want ?? "").prefix(30))]"); return false }
        let ok = selectWeb(range, in: f)
        Log.info("select", "character range refused; web text markers \(ok ? "selected" : "failed too")")
        return ok
    }

    /// Plain text fields: AXSelectedTextRange, read back to confirm.
    private static func selectByRange(_ range: NSRange, in f: AXUIElement) -> Bool {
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

    /// Web editors (Outlook Web's contenteditable body): Chrome only takes page-wide text markers, so find where the
    /// field's text starts in the page text, select from there, and confirm the selection is exactly that text.
    private static func selectWeb(_ range: NSRange, in f: AXUIElement) -> Bool {
        func param(_ n: String, _ arg: CFTypeRef) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyParameterizedAttributeValue(f, n as CFString, arg, &v) == .success ? v : nil
        }
        guard let value = AX.string(f, kAXValueAttribute), NSMaxRange(range) <= (value as NSString).length,
              let s0 = AX.copy(f, "AXStartTextMarker"), let e0 = AX.copy(f, "AXEndTextMarker"),
              let all = param("AXTextMarkerRangeForUnorderedTextMarkers", [s0, e0] as CFArray),
              let doc = param("AXStringForTextMarkerRange", all) as? String else { return false }
        // the field's leading words, any whitespace (or none) between them: escalate prefix length if the inbox preview duplicates the opening words
        let allWords = value.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
        let ns = doc as NSString
        guard !allWords.isEmpty else { return false }
        var uniqueHit: NSRange?
        var lastCount = 0
        for count in [8, 16, 32, min(allWords.count, 64)] {
            let prefix = allWords.prefix(count)
            guard let fieldRE = try? NSRegularExpression(pattern: prefix.joined(separator: "\\s*")) else { continue }
            let hits = fieldRE.matches(in: doc, range: NSRange(location: 0, length: ns.length))
            lastCount = hits.count
            if hits.count == 1, let r = hits.first?.range { uniqueHit = r; break }
            if count >= allWords.count || hits.isEmpty { break }
        }
        guard let first = uniqueHit else {
            Log.info("select", "web: field text found \(lastCount) times in page"); return false   // never guess
        }
        // page text counts line breaks differently from AXValue, so find both ends of the wanted text by content
        let want = (value as NSString).substring(with: range)
        // match the first/last few words with any whitespace between them (line breaks differ between the two texts)
        let words = want.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count >= 1 else { return false }
        func find(_ ws: ArraySlice<String>, from: Int) -> NSRange? {
            let pat = ws.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "\\s*")
            guard let re = try? NSRegularExpression(pattern: pat) else { return nil }
            return re.firstMatch(in: doc, range: NSRange(location: from, length: ns.length - from))?.range
        }
        guard let startHit = find(words.prefix(5), from: first.location),
              let endHit = find(words.suffix(5), from: startHit.location) else { Log.info("select", "web: words not found"); return false }
        // Chrome's marker index and the page string count some characters differently: correct until they agree
        func marker(atTextOffset target: Int) -> CFTypeRef? {
            var i = target
            for _ in 0..<6 {
                guard let m = param("AXTextMarkerForIndex", NSNumber(value: i)),
                      let r = param("AXTextMarkerRangeForUnorderedTextMarkers", [s0, m] as CFArray),
                      let upTo = param("AXStringForTextMarkerRange", r) as? String else { return nil }
                let d = target - (upTo as NSString).length
                if d == 0 { return m }
                i += d
            }
            return nil
        }
        guard let sm = marker(atTextOffset: startHit.location),
              let em = marker(atTextOffset: NSMaxRange(endHit)),
              let rng = param("AXTextMarkerRangeForUnorderedTextMarkers", [sm, em] as CFArray),
              AXUIElementSetAttributeValue(f, "AXSelectedTextMarkerRange" as CFString, rng) == .success else { Log.info("select", "web: marker set refused"); return false }
        let squash = { (t: String) in t.filter { !$0.isWhitespace } }   // page text drops line breaks between blocks
        for _ in 0..<10 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            if let sel = AX.string(f, kAXSelectedTextAttribute) ?? AX.webSelection(f), squash(sel) == squash(want) { return true }
        }
        let sel = AX.string(f, kAXSelectedTextAttribute) ?? AX.webSelection(f) ?? ""
        Log.info("select", "web: selected \(sel.count) chars, wanted \(want.count): [\(sel.prefix(30))…\(sel.suffix(30))] vs [\(want.prefix(30))…\(want.suffix(30))]")
        return false
    }

    /// Web editors: select `range` (UTF-16 in the field's AXValue) inside the field's own text, found by counting
    /// non-blank characters: the page text and AXValue differ only in blanks and line breaks. Confirms the selection.
    private static func selectWebByCount(_ range: NSRange, in f: AXUIElement) -> Bool {
        func param(_ n: String, _ arg: CFTypeRef) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyParameterizedAttributeValue(f, n as CFString, arg, &v) == .success ? v : nil
        }
        guard let value = AX.string(f, kAXValueAttribute), NSMaxRange(range) <= (value as NSString).length else { return false }
        guard let s0 = AX.copy(f, "AXStartTextMarker") else { Log.info("select", "web count: no start marker"); return false }
        guard let fieldRange = param("AXTextMarkerRangeForUIElement", f) else { Log.info("select", "web count: no marker range for the field"); return false }
        guard let fieldText = param("AXStringForTextMarkerRange", fieldRange) as? String, !fieldText.isEmpty else { Log.info("select", "web count: no field text"); return false }
        // where the field starts in the page text: Chrome has no start marker for a range, so find its whole text (once)
        guard let e0 = AX.copy(f, "AXEndTextMarker"),
              let all = param("AXTextMarkerRangeForUnorderedTextMarkers", [s0, e0] as CFArray),
              let doc = param("AXStringForTextMarkerRange", all) as? String else { Log.info("select", "web count: no page text"); return false }
        let d = doc as NSString
        let at = d.range(of: fieldText)
        guard at.location != NSNotFound,
              d.range(of: fieldText, range: NSRange(location: NSMaxRange(at), length: d.length - NSMaxRange(at))).location == NSNotFound else {
            Log.info("select", "web count: field text not found exactly once in the page"); return false
        }
        let v = value as NSString
        let want = v.substring(with: range)
        let k0 = BlankCount.nonBlank(v.substring(to: range.location))
        let k1 = k0 + BlankCount.nonBlank(want)
        guard let p0 = BlankCount.offset(in: fieldText, nonBlank: k0, startOfNext: !(want.first?.isWhitespace ?? false)),
              let p1 = BlankCount.offset(in: fieldText, nonBlank: k1, startOfNext: want.last?.isWhitespace ?? false) else {
            Log.info("select", "web count: field text has \(BlankCount.nonBlank(fieldText)) non-blank, value \(BlankCount.nonBlank(value))"); return false
        }
        let base = at.location
        func marker(atTextOffset target: Int) -> CFTypeRef? {   // marker index and string length can disagree: correct
            var i = target
            for _ in 0..<6 {
                guard let m = param("AXTextMarkerForIndex", NSNumber(value: i)),
                      let r = param("AXTextMarkerRangeForUnorderedTextMarkers", [s0, m] as CFArray),
                      let upTo = param("AXStringForTextMarkerRange", r) as? String else { return nil }
                let d = target - (upTo as NSString).length
                if d == 0 { return m }
                i += d
            }
            return nil
        }
        guard let sm = marker(atTextOffset: base + p0), let em = marker(atTextOffset: base + p1),
              let rng = param("AXTextMarkerRangeForUnorderedTextMarkers", [sm, em] as CFArray),
              AXUIElementSetAttributeValue(f, "AXSelectedTextMarkerRange" as CFString, rng) == .success else {
            Log.info("select", "web count: markers refused"); return false
        }
        let squash = { (t: String) in t.filter { !$0.isWhitespace } }
        for _ in 0..<10 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.03))
            if let sel = AX.string(f, kAXSelectedTextAttribute) ?? AX.webSelection(f), squash(sel) == squash(want) { return true }
        }
        Log.info("select", "web count: selection didn't match [\(want.prefix(40))]")
        return false
    }

    /// Mouse position in the Accessibility/CoreGraphics space (top-left origin of the primary display).
    static func mousePoint() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    /// Element under the mouse, then up to 4 parents: the first text with an entity in it wins, else the first text.
    static func readUnderMouse(_ ctx: inout AppContext) {
        let p = probePoint ?? mousePoint()
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.5)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &hit) == .success, var el = hit else {
            ctx.notes.append("nothing under the mouse (Accessibility)")
            return
        }
        guard AX.pid(el) != getpid() else { return }
        var firstText: String?
        let terminal = DefaultActions.terminalIDs.contains(ctx.bundleID)
        for _ in 0..<5 {
            if AX.role(el) == "AXWebArea" { break }   // the page itself: its URL is ctx.url, not "under the mouse"
            for attr in ["AXURL", kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
                guard let s = AX.string(el, attr)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !s.isEmpty else { continue }
                // Terminals and large buffers: read only the line(s) at the mouse point, never the whole screen
                if attr == kAXValueAttribute && (s.count >= 4000 || (terminal && AX.role(el) == "AXTextArea")) {
                    let raw = AX.string(el, kAXValueAttribute) ?? s
                    if let nearby = lineUnderMouse(in: el, at: p) ?? cellUnderMouse(in: el, text: raw, at: p) {
                        // a terminal's row is the answer even without an absolute path (relative names resolve later)
                        if terminal || !Entities.detect(nearby).isEmpty {
                            ctx.underMouse = nearby
                            ctx.underMouseSource = "ax-line"
                            ctx.notes.append("mouse line from \(AX.role(el) ?? "?") at \(Int(p.x)),\(Int(p.y))")
                            return
                        }
                        if firstText == nil { firstText = nearby }
                    }
                    continue
                }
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

    /// Reads the text line (plus immediate neighbors, for wrapped paths) under `point` in a large AXTextArea (e.g. Ghostty).
    private static func lineUnderMouse(in el: AXUIElement, at point: CGPoint) -> String? {
        func param(_ attr: String, _ arg: CFTypeRef) -> CFTypeRef? {
            var out: CFTypeRef?
            return AXUIElementCopyParameterizedAttributeValue(el, attr as CFString, arg, &out) == .success ? out : nil
        }
        func cfRange(from val: CFTypeRef?) -> CFRange? {
            guard let val, CFGetTypeID(val) == AXValueGetTypeID() else { return nil }
            var r = CFRange()
            return AXValueGetValue(val as! AXValue, .cfRange, &r) ? r : nil
        }
        func cgRect(from val: CFTypeRef?) -> CGRect? {
            guard let val, CFGetTypeID(val) == AXValueGetTypeID() else { return nil }
            var r = CGRect.zero
            return AXValueGetValue(val as! AXValue, .cgRect, &r) ? r : nil
        }
        func lineText(_ line: Int) -> String? {
            guard line >= 0,
                  let r = cfRange(from: param(kAXRangeForLineParameterizedAttribute, NSNumber(value: line))),
                  r.length > 0 else { return nil }
            var mut = r
            guard let arg = AXValueCreate(.cfRange, &mut),
                  let s = param(kAXStringForRangeParameterizedAttribute, arg) as? String else { return nil }
            return s
        }
        func lineRect(_ line: Int) -> CGRect? {
            guard line >= 0,
                  let r = cfRange(from: param(kAXRangeForLineParameterizedAttribute, NSNumber(value: line))),
                  r.length > 0 else { return nil }
            var mut = CFRange(location: r.location, length: min(r.length, 1))
            guard let arg = AXValueCreate(.cfRange, &mut) else { return nil }
            return cgRect(from: param(kAXBoundsForRangeParameterizedAttribute, arg))
        }

        var hitLine: Int?
        var pt = point
        if let ptVal = AXValueCreate(.cgPoint, &pt),
           let r = cfRange(from: param(kAXRangeForPositionParameterizedAttribute, ptVal)),
           let lineNum = param(kAXLineForIndexParameterizedAttribute, NSNumber(value: r.location)) as? NSNumber {
            hitLine = lineNum.intValue
        }

        // Fallback: binary search visible/scrollable lines by Y using AXBoundsForRange
        if hitLine == nil,
           let count = AX.copy(el, kAXNumberOfCharactersAttribute) as? NSNumber, count.intValue > 0,
           let lastLineNum = param(kAXLineForIndexParameterizedAttribute, NSNumber(value: count.intValue - 1)) as? NSNumber {
            var lo = 0, hi = lastLineNum.intValue
            var best: (line: Int, dy: CGFloat)?
            for _ in 0..<24 where lo <= hi {
                let mid = (lo + hi) / 2
                guard let rect = lineRect(mid), rect.height > 0 else { break }
                let dy = point.y < rect.minY ? rect.minY - point.y : (point.y > rect.maxY ? point.y - rect.maxY : 0)
                if best == nil || dy < best!.dy { best = (mid, dy) }
                if dy == 0 { hitLine = mid; break }
                if point.y < rect.minY { hi = mid - 1 } else { lo = mid + 1 }
            }
            if hitLine == nil, let b = best, b.dy <= 30 { hitLine = b.line }
        }

        guard let line = hitLine else { return nil }
        let pieces = [line - 1, line, line + 1].compactMap(lineText)
            .map { $0.trimmingCharacters(in: .newlines) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !pieces.isEmpty else { return nil }
        return pieces.joined(separator: "\n")
    }

    /// Terminals whose text area has no position queries (Ghostty: only AXStringForRange/AXLineForIndex): the row and
    /// column under the mouse from the element's frame, then the split pane at that column (Rex/tmux borders) and the
    /// word there when it reads like a path; a path wrapped onto the next row is joined.
    private static func cellUnderMouse(in el: AXUIElement, text: String, at point: CGPoint) -> String? {
        var text = text
        var vr = CFRange()
        if let v = AX.copy(el, kAXVisibleCharacterRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID(),
           AXValueGetValue(v as! AXValue, .cfRange, &vr), vr.length > 0, vr.location + vr.length <= (text as NSString).length {
            text = (text as NSString).substring(with: NSRange(location: vr.location, length: vr.length))   // scrollback: on-screen rows only
        }
        guard let frame = AX.frame(el), let cell = TerminalText.cell(text: text, frame: frame, point: point) else { return nil }
        let rows = TerminalText.lines(text)
        let line = rows[cell.row]
        let seg = TerminalText.paneSegment(line, column: cell.column)
        if let w = TerminalText.word(in: line, at: cell.column), w.contains("/") || w.contains(".") {
            if !Entities.detect(w).isEmpty || TerminalText.looksLikeFile(w) { return w }
        }
        if !Entities.detect(seg).isEmpty { return seg }
        for (a, b) in [(cell.row, cell.row + 1), (cell.row - 1, cell.row)] where a >= 0 && b < rows.count {
            let joined = TerminalText.paneSegment(rows[a], column: cell.column) + TerminalText.paneSegment(rows[b], column: cell.column)
            if !Entities.detect(joined).isEmpty { return joined }
        }
        return seg.isEmpty ? nil : seg
    }

    /// The terminal's visible screen (focused text area), kept to check that the Rex block we read is what is on screen.
    static var lastTerminalScreen: String?

    /// Asks `rex` (when installed and a terminal is in front) for the focused block's folder, its ssh host and its recent
    /// output: the focused block of each session's front window, the session named in the window title first. A block
    /// whose text is not on the screen in front (Rex running in another window or app) is ignored.
    static func enrichTerminal(_ ctx: AppContext, env: [String: String]) async -> AppContext {
        guard DefaultActions.terminalIDs.contains(ctx.bundleID), let rex = Executor.findRex() else { return ctx }
        let r = Template.quote(rex)
        // never starts a server: a Mac without Rex running has nothing to ask
        let list = await Runner.run("\(r) --autostart=false ls --json", env: env, timeout: 1.5)
        let sessions = list.status == 0 ? Rex.sessions(list.stdout) : []
        guard !sessions.isEmpty else {
            Log.info("terminal", "rex ls: exit \(list.status), no sessions")
            return ctx
        }
        var found: [Rex.Candidate] = []
        await withTaskGroup(of: Rex.Candidate?.self) { group in
            for s in sessions {
                group.addTask {
                    let i = await Runner.run("\(r) session inspect \(Template.quote(s.id)) --json", env: env, timeout: 1.5)
                    guard i.status == 0, let f = Rex.focusedBlock(i.stdout) else { return nil }
                    return Rex.Candidate(session: f.session, label: f.label, block: f.block)
                }
            }
            for await c in group { if let c { found.append(c) } }
        }
        let (candidates, titled) = Rex.ordered(found.sorted { $0.session < $1.session }, windowTitle: ctx.windowTitle)
        for c in candidates {
            let cap = await RexCLI.capture(rex: rex, session: c.session, block: c.block, env: env, timeout: 2)
            let recent = cap.status == 0 ? TerminalText.lines(cap.stdout).suffix(80).joined(separator: "\n") : ""
            // a block with no text, or text that is not on the screen in front, is not the one in front (Terminal.app next to a blank Rex session)
            guard Rex.isFrontBlock(recentText: recent, onScreen: lastTerminalScreen.map { onScreen(recent, screen: $0) },
                                   titledFirst: titled && c == candidates.first, candidates: candidates.count) else { continue }
            let info = await RexCLI.processInfo(rex: rex, session: c.session, block: c.block, env: env, timeout: 1.5)
            var updated = ctx
            if let cwd = Rex.foreground(info.json)?.cwd { updated.terminalCwd = cwd }
            if let host = Rex.sshHost(processJSON: info.json, args: info.args) { updated.terminalSSHHost = host }
            if !recent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { updated.terminalRecent = recent }
            updated.terminalBlock = c.block
            updated.notes.append("rex block \(c.block)")
            updated.refreshEntities()
            Log.info("terminal", "rex session=\(c.label) block=\(c.block) cwd=\(updated.terminalCwd ?? "-") ssh=\(updated.terminalSSHHost ?? "-") paths=\(updated.entities.filter { $0.kind == .path }.count)")
            return updated
        }
        Log.info("terminal", "rex: none of \(candidates.count) focused block(s) is the screen in front: ignored")
        return ctx
    }

    /// True when one of the block's longer recent lines appears on `screen` (whitespace squashed).
    static func onScreen(_ paneText: String, screen: String) -> Bool {
        let squash = { (t: String) in t.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let flat = squash(screen)
        let candidates = TerminalText.lines(paneText).suffix(15).map(squash).filter { $0.count >= 12 }
        guard !candidates.isEmpty else { return true }
        return candidates.contains { flat.contains($0) }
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
    static func findWebArea(in window: AXUIElement) -> AXUIElement? {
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
