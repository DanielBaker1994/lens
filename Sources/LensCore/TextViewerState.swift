import Foundation

/// What a key means in the lightweight text viewer (`TextPreviewWindow`): Vim-style movement, Find, copy, close.
public enum TextViewerKey: Equatable, Sendable {
    case down, up, left, right
    /// the first `g` of `gg` (the state decides whether it is the second)
    case g
    case top, bottom
    case halfDown, halfUp, pageDown, pageUp
    case openFind, closeFindBar, findNext, findPrevious
    /// `n` / `N` with the Find bar closed
    case matchNext, matchPrevious
    case escape, quit, copyPath, copyText

    /// nil = not ours (typing in the Find box, or a key of the system).
    /// `⌃F` opens Find (as in Format Text); pages are ⌃D / ⌃U, ⌃B, Space, PageDown / PageUp.
    public static func intent(_ k: KeyStroke, findOpen: Bool) -> TextViewerKey? {
        let esc = k.keyCode == NavigationKey.Code.escape && !k.cmd && !k.opt
        if findOpen {   // the Find box owns the keyboard: only its own keys
            if let f = FormatPreviewKey.intent(k, findOpen: true, saveOpen: false) {
                switch f {
                case .openFind: return .openFind
                case .closeFind: return .closeFindBar
                case .findNext: return .findNext
                case .findPrevious: return .findPrevious
                default: return nil
                }
            }
            if k.cmdOnly && NavigationKey.key(k, "w", NavigationKey.Code.w) { return .quit }
            return nil
        }
        if esc { return .escape }
        if k.cmdOnly {
            if NavigationKey.key(k, "f", 3) { return .openFind }
            if NavigationKey.key(k, "w", NavigationKey.Code.w) { return .quit }
            if NavigationKey.key(k, "g", 5) { return .matchNext }
            if k.keyCode == NavigationKey.Code.down { return .bottom }
            if k.keyCode == NavigationKey.Code.up { return .top }
            return nil
        }
        if k.cmd && k.shift && !k.ctrl && !k.opt {
            if NavigationKey.key(k, "c", 8) { return .copyText }
            if NavigationKey.key(k, "g", 5) { return .matchPrevious }
            return nil
        }
        if k.ctrlOnly {
            if NavigationKey.key(k, "c", 8, control: "\u{03}") { return .copyPath }
            if NavigationKey.key(k, "d", 2, control: "\u{04}") { return .halfDown }
            if NavigationKey.key(k, "u", 32, control: "\u{15}") { return .halfUp }
            if NavigationKey.key(k, "b", 11, control: "\u{02}") { return .pageUp }
            if NavigationKey.key(k, "f", 3, control: "\u{06}") { return .openFind }
            if NavigationKey.key(k, "n", NavigationKey.Code.n, control: "\u{0E}") { return .down }
            if NavigationKey.key(k, "p", NavigationKey.Code.p, control: "\u{10}") { return .up }
            if NavigationKey.key(k, "[", NavigationKey.Code.leftBracket, control: "\u{1B}") { return .escape }
            return nil
        }
        if k.cmd || k.ctrl || k.opt { return nil }
        switch k.keyCode {
        case NavigationKey.Code.down: return .down
        case NavigationKey.Code.up: return .up
        case NavigationKey.Code.left: return .left
        case NavigationKey.Code.right: return .right
        case NavigationKey.Code.pageDown: return .pageDown
        case NavigationKey.Code.pageUp: return .pageUp
        case NavigationKey.Code.home: return .top
        case NavigationKey.Code.end: return .bottom
        case 49: return k.shift ? .pageUp : .pageDown   // Space / ⇧Space
        default: break
        }
        let c = k.characters
        if c == "G" || (k.shift && NavigationKey.key(k, "g", 5)) { return .bottom }
        if c == "N" || (k.shift && NavigationKey.key(k, "n", NavigationKey.Code.n)) { return .matchPrevious }
        if k.shift { return nil }
        if NavigationKey.key(k, "j", NavigationKey.Code.j) { return .down }
        if NavigationKey.key(k, "k", NavigationKey.Code.k) { return .up }
        if NavigationKey.key(k, "h", 4) { return .left }
        if NavigationKey.key(k, "l", NavigationKey.Code.l) { return .right }
        if NavigationKey.key(k, "g", 5) { return .g }
        if NavigationKey.key(k, "n", NavigationKey.Code.n) { return .matchNext }
        if NavigationKey.key(k, "q", 12) { return .quit }
        if c == "/" || k.keyCode == NavigationKey.Code.slash { return .openFind }
        return nil
    }
}

/// What the window must do after a key (the state has already moved).
public enum TextViewerEffect: Equatable, Sendable {
    case none, close, openFind, closeFind, copyPath, copyText
}

/// The text viewer's whole state, pure: the active line, the horizontal offset, a pending `g`, Find (`PreviewFind`) and the
/// double-Esc close. The window only draws it and carries out `TextViewerEffect`.
/// Usage: `var s = TextViewerState(text: t); s.press(.down, now: t0); s.line` → 1; `s.press(.escape, now:)` twice within 0.8 s → `.close`.
public struct TextViewerState: Equatable, Sendable {
    /// seconds the first Esc keeps the "Press Esc again" hint (and the second Esc closes)
    public static let escWindow: TimeInterval = 0.8
    /// seconds a lone `g` waits for its second
    public static let gWindow: TimeInterval = 1.0
    /// columns one `h` / `l` scrolls
    public static let hStep = 8
    /// characters drawn per line: a 1 MB single line must not freeze the view (Copy Text still copies everything)
    public static let renderCap = 2000
    public static let hint = "Press Esc again to close"

    public private(set) var lineCount: Int
    /// the longest line, in characters (the limit of horizontal scrolling)
    public private(set) var longestLine: Int
    /// the active (cursor) line, 0-based
    public private(set) var line = 0
    /// columns scrolled to the right
    public private(set) var column = 0
    /// rows the window shows; ⌃D / ⌃U move half of it, pages all of it
    public var pageRows = 30
    public private(set) var findOpen = false
    public private(set) var find: PreviewFind
    private var gPendingSince: Date?
    private var escAt: Date?

    public init(text: String, pageRows: Int = 30) {
        self.pageRows = max(1, pageRows)
        let lines = Self.lines(of: text)
        lineCount = lines.count
        longestLine = min(lines.map(\.count).max() ?? 0, Self.renderCap)
        find = PreviewFind(text: text)
    }

    /// The lines of a text: `\n`-separated, a final newline does not start another line, an empty text is one empty line.
    public static func lines(of text: String) -> [Substring] {
        var l = text.split(separator: "\n", omittingEmptySubsequences: false)
        if l.count > 1, l.last == "" { l.removeLast() }
        return l.isEmpty ? [""] : l
    }

    /// `\r\n` and `\r` as `\n`, so the lines and Find agree.
    public static func normalize(_ s: String) -> String { s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }

    public var lastLine: Int { max(0, lineCount - 1) }
    /// `Ln 12 / 340`
    public var position: String { "Ln \(line + 1) / \(lineCount)" }

    public func gPending(now: Date) -> Bool { gPendingSince.map { now.timeIntervalSince($0) <= Self.gWindow } ?? false }
    /// the first Esc's hint is showing (0.8 s)
    public func hintVisible(now: Date) -> Bool { escAt.map { now.timeIntervalSince($0) < Self.escWindow } ?? false }

    // MARK: keys

    @discardableResult
    public mutating func press(_ key: TextViewerKey, now: Date) -> TextViewerEffect {
        if key == .escape { return escape(now: now) }
        escAt = nil   // any other key ends the double-Esc
        let wasG = gPending(now: now)
        gPendingSince = nil
        switch key {
        case .g:
            if wasG { line = 0 } else { gPendingSince = now }
        case .escape: break
        default:
            if wasG { return .none }   // `g` + something else is not a command: dropped, like Vim
            return run(key)
        }
        return .none
    }

    private mutating func run(_ key: TextViewerKey) -> TextViewerEffect {
        let half = max(1, pageRows / 2), page = max(1, pageRows - 1)
        switch key {
        case .down: move(1)
        case .up: move(-1)
        case .left: column = max(0, column - Self.hStep)
        case .right: column = min(max(0, longestLine - 1), column + Self.hStep)
        case .top: line = 0
        case .bottom: line = lastLine
        case .halfDown: move(half)
        case .halfUp: move(-half)
        case .pageDown: move(page)
        case .pageUp: move(-page)
        case .openFind: findOpen = true; return .openFind
        case .closeFindBar: return closeFind()
        case .findNext, .matchNext: step(1)
        case .findPrevious, .matchPrevious: step(-1)
        case .quit: return .close
        case .copyPath: return .copyPath
        case .copyText: return .copyText
        case .g, .escape: break
        }
        return .none
    }

    private mutating func move(_ d: Int) { line = min(max(0, line + d), lastLine) }

    /// n / N, ⏎ / ⇧⏎: the next or previous match, and the cursor goes to its line. Nothing without a query.
    private mutating func step(_ d: Int) {
        guard !find.isEmpty, find.count > 0 else { return }
        if d > 0 { find.next() } else { find.previous() }
        if let l = find.currentLine { line = min(l, lastLine) }
    }

    private mutating func closeFind() -> TextViewerEffect { findOpen = false; return .closeFind }

    /// Esc: the Find bar first (its matches stay, so n / N work), a pending `g` next, then the double-Esc.
    private mutating func escape(now: Date) -> TextViewerEffect {
        if findOpen { escAt = nil; return closeFind() }
        if gPendingSince != nil { gPendingSince = nil; escAt = nil; return .none }
        if hintVisible(now: now) { escAt = nil; return .close }
        escAt = now
        return .none
    }

    // MARK: find

    /// The Find box changed: new matches, the first one current (`1 / N`), the cursor moves to its line.
    public mutating func setQuery(_ q: String) {
        find.setQuery(q)
        if let l = find.currentLine, find.count > 0 { line = min(l, lastLine) }
    }

    /// The status strip's left side: `Ln 3 / 40`, or the Esc hint for 0.8 s after the first Esc.
    public func status(now: Date) -> String {
        if hintVisible(now: now) { return Self.hint }
        return position
    }
}

/// How much of a file the viewer reads: 1 MB, with the note that says so when the file is bigger.
public enum TextViewerLoad {
    public static let capBytes = 1_000_000

    public struct Loaded: Equatable, Sendable {
        public let text: String
        public let truncated: Bool
        public let totalBytes: Int64
        /// "Showing the first 1.0 MB of 14.2 MB" or nil
        public var note: String? {
            truncated ? "Showing the first \(FilePreview.sizeText(Int64(TextViewerLoad.capBytes))) of \(FilePreview.sizeText(totalBytes))" : nil
        }
    }

    /// `data` = the first bytes read (at most `capBytes`+), `total` = the file's size. Nil when it is not text.
    public static func load(head data: Data, total: Int64) -> Loaded? {
        guard FilePreview.isText(Array(data.prefix(FilePreview.headerSize))) else { return nil }
        let r = FilePreview.textSnippet(from: data, maxBytes: capBytes, maxLines: Int.max)
        return Loaded(text: TextViewerState.normalize(r.text), truncated: r.truncated || total > Int64(capBytes), totalBytes: total)
    }
}
