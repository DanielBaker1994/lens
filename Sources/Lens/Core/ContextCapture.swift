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

    static func capture(mouse: Bool = true, config: Config? = nil) -> AppContext {
        lastFieldSnapshot = nil
        var ctx = AppContext()
        ctx.axTrusted = AXIsProcessTrusted()
        guard let front = NSWorkspace.shared.frontmostApplication else {
            ctx.notes.append("no frontmost app")
            return ctx
        }
        ctx.bundleID = front.bundleIdentifier ?? ""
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
        if let clip = NSPasteboard.general.string(forType: .string) {
            ctx.clipboardHasMarkdown = MarkdownDetect.isMarkdown(clip)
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
        if let window { ctx.windowTitle = AX.string(window, kAXTitleAttribute); ctx.windowFrame = AX.frame(window) }

        if let f = focused {
            ctx.focusedRole = AX.role(f)
            ctx.fieldFrame = AX.frame(f)
            var sel: CFTypeRef?
            let st = AXUIElementCopyAttributeValue(f, kAXSelectedTextAttribute as CFString, &sel)
            if st == .success {
                ctx.selectionReliable = true
                ctx.selection = (sel as? String).flatMap { $0.isEmpty ? nil : $0 }
                var rv: CFTypeRef?
                var cr = CFRange()
                if ctx.selection != nil, AXUIElementCopyAttributeValue(f, kAXSelectedTextRangeAttribute as CFString, &rv) == .success,
                   let rv, CFGetTypeID(rv) == AXValueGetTypeID(), AXValueGetValue(rv as! AXValue, .cfRange, &cr), cr.length > 0 {
                    ctx.selectionRange = NSRange(location: cr.location, length: cr.length)
                }
            }
            lastWebSelection = ctx.selection != nil ? AX.copy(f, "AXSelectedTextMarkerRange") : nil
            if ctx.selection == nil, let web = AX.webSelection(f) {
                lastWebSelection = AX.copy(f, "AXSelectedTextMarkerRange")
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

    /// Page URL of the focused element (or the focused window's web area) for a browser process.
    static func focusedWebURL(pid: pid_t) -> String? {
        let app = AX.app(pid)
        if let f = AX.element(app, kAXFocusedUIElementAttribute), let u = webURL(from: f) { return u }
        if let w = AX.element(app, kAXFocusedWindowAttribute) { return findWebArea(in: w).flatMap { AX.string($0, "AXURL") } }
        return nil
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
        guard let f = AX.element(app, kAXFocusedUIElementAttribute) else { return false }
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
                      !s.isEmpty else { continue }
                // Large terminal buffers (e.g. Ghostty AXTextArea > 4000 chars): read only the line(s) at the mouse point
                if attr == kAXValueAttribute && s.count >= 4000 {
                    if let nearby = lineUnderMouse(in: el, at: p) {
                        if !Entities.detect(nearby).isEmpty {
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

    /// Queries `herdr` (when installed and frontmost app is a terminal) for focused pane cwd and active ssh host.
    static func enrichTerminal(_ ctx: AppContext, env: [String: String]) async -> AppContext {
        guard DefaultActions.terminalIDs.contains(ctx.bundleID),
              let herdr = Executor.findExecutable("herdr") else { return ctx }
        let r = await Runner.run("\(Template.quote(herdr)) pane list --json", env: env, timeout: 1.5)
        guard r.status == 0, let data = r.stdout.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return ctx }
        let active = arr.first(where: { ($0["focused"] as? Bool) == true || ($0["is_active"] as? Bool) == true }) ?? arr.first
        guard let pane = active else { return ctx }
        var updated = ctx
        if let cwd = (pane["foreground_cwd"] as? String) ?? (pane["cwd"] as? String), !cwd.isEmpty {
            updated.terminalCwd = cwd
        }
        if let paneID = pane["id"].map({ "\($0)" }), !paneID.isEmpty {
            let pr = await Runner.run("\(Template.quote(herdr)) pane process-info --pane \(Template.quote(paneID)) --json", env: env, timeout: 1.5)
            if pr.status == 0, let pdata = pr.stdout.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: pdata) as? [String: Any],
               let argv = obj["argv"] as? [String],
               let first = argv.first, (first == "ssh" || first.hasSuffix("/ssh")) {
                // First non-flag token after `ssh` (skipping option values like -p 22, -i key, -o Opt)
                let takesArg: Set<String> = ["-b", "-c", "-D", "-E", "-e", "-F", "-I", "-i", "-J", "-L", "-l", "-m", "-O", "-o", "-p", "-Q", "-R", "-S", "-W", "-w"]
                var skip = false
                for tok in argv.dropFirst() {
                    if skip { skip = false; continue }
                    if takesArg.contains(tok) { skip = true; continue }
                    if tok.hasPrefix("-") { continue }
                    let host = tok.split(separator: "@").last.map(String.init) ?? tok
                    if !host.isEmpty { updated.terminalSSHHost = host; break }
                }
            }
        }
        if updated.terminalCwd != ctx.terminalCwd || updated.terminalSSHHost != ctx.terminalSSHHost {
            updated.refreshEntities()
            Log.info("terminal", "herdr cwd=\(updated.terminalCwd ?? "-") ssh=\(updated.terminalSSHHost ?? "-")")
        }
        return updated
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
