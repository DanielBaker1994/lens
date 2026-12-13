import Foundation

/// One key press, stripped of AppKit: what the panels' key monitors classify.
/// Usage: `KeyStroke(keyCode: 45, characters: "n", ctrl: true)` → ⌃N
public struct KeyStroke: Sendable, Equatable {
    public var keyCode: UInt16
    /// `charactersIgnoringModifiers` (may be a control character, e.g. "\u{0E}" for ⌃N, or empty for synthetic taps)
    public var characters: String
    public var cmd: Bool
    public var ctrl: Bool
    public var opt: Bool
    public var shift: Bool

    public init(keyCode: UInt16, characters: String = "", cmd: Bool = false, ctrl: Bool = false, opt: Bool = false, shift: Bool = false) {
        self.keyCode = keyCode
        self.characters = characters
        self.cmd = cmd
        self.ctrl = ctrl
        self.opt = opt
        self.shift = shift
    }

    public var noModifiers: Bool { !cmd && !ctrl && !opt && !shift }
    /// ⌘ and nothing else (⌘K, ⌘1 …)
    public var cmdOnly: Bool { cmd && !ctrl && !opt && !shift }
    /// ⌃ and nothing else (⌃N, ⌃P, ⌃J, ⌃M, ⌃[)
    public var ctrlOnly: Bool { ctrl && !cmd && !opt && !shift }
}

/// What a key means in a Lens list surface (Raycast / Bansho list navigation).
public enum NavigationIntent: Sendable, Equatable {
    case moveDown, moveUp
    /// Tab / ⇧Tab where a list owns Tab
    case wrapDown, wrapUp
    /// PageDown / PageUp, ⌥↓ / ⌥↑
    case pageDown, pageUp
    /// Home / End, ⌘↑ / ⌘↓
    case jumpFirst, jumpLast
    /// ⏎ ⌤ ⌃M ⌃J
    case accept
    /// Esc ⌃[
    case escape
    /// ⌫ with an empty search field
    case backOnEmpty
    /// ⌘K: the searchable action menu of the row or panel (the ⚙ chip is the settings menu)
    case actionMenu
    /// ⌘L: the search field
    case focusSearch
    /// ⌘,: settings.toml
    case openSettings
    /// ⌘1–⌘9 → row 0–8
    case quickSelect(Int)
    /// → where a row opens (a file set or a folder in Upload › Pick files)
    case openRow
    /// ← back out of what → opened
    case closeRow
    /// ⌘W: close the panel at once, whatever is on the stack
    case closeNow
    /// ⌘/: the key sheet for this step
    case showKeys
    /// ⌃W: delete the word before the cursor (in a field)
    case deleteWordBack
}

/// Classifies a key press. Text-editing keys of macOS fields (⌃A ⌃E ⌃B ⌃F ⌃D ⌃H ⌃K ⌃W ⌃U, ⌃C) are never claimed.
/// Usage: `NavigationKey.classify(stroke, allowBareVimKeys: true)` → `.moveDown` for "j"
public enum NavigationKey {
    public enum Code {
        public static let returnKey: UInt16 = 36, enter: UInt16 = 76, escape: UInt16 = 53, tab: UInt16 = 48
        public static let delete: UInt16 = 51, forwardDelete: UInt16 = 117
        public static let down: UInt16 = 125, up: UInt16 = 126, left: UInt16 = 123, right: UInt16 = 124
        public static let pageUp: UInt16 = 116, pageDown: UInt16 = 121, home: UInt16 = 115, end: UInt16 = 119
        public static let n: UInt16 = 45, p: UInt16 = 35, j: UInt16 = 38, k: UInt16 = 40, m: UInt16 = 46
        public static let l: UInt16 = 37, leftBracket: UInt16 = 33, comma: UInt16 = 43, w: UInt16 = 13, slash: UInt16 = 44
        /// ANSI keyCodes of 1…9
        public static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    }

    /// - allowBareVimKeys: bare j / k move (only where no text field takes typing).
    /// - allowTabCycle: Tab / ⇧Tab wrap-move (off where Tab means something else, e.g. the Review drawer).
    /// - isQueryEmpty: ⌫ steps back only when there is nothing left to delete.
    /// - allowHorizontal: bare → / ← open and close rows (only where no text caret needs them).
    /// - allowBareDigits: bare 1–9 run row 1–9 while the filter is empty (K2; off where digits are text, e.g. Ask).
    public static func classify(_ k: KeyStroke, allowBareVimKeys: Bool = false, allowTabCycle: Bool = false,
                                isQueryEmpty: Bool = false, allowHorizontal: Bool = false, allowBareDigits: Bool = false) -> NavigationIntent? {
        switch k.keyCode {
        case Code.left, Code.right:
            guard allowHorizontal, !k.cmd && !k.ctrl && !k.opt && !k.shift else { return nil }
            return k.keyCode == Code.right ? .openRow : .closeRow
        case Code.down, Code.up:
            guard !k.ctrl else { return nil }
            let down = k.keyCode == Code.down
            if k.cmd && !k.opt { return down ? .jumpLast : .jumpFirst }
            if k.opt && !k.cmd { return down ? .pageDown : .pageUp }
            if !k.cmd && !k.opt { return down ? .moveDown : .moveUp }
            return nil
        case Code.pageDown, Code.pageUp, Code.home, Code.end:
            guard !k.cmd && !k.ctrl && !k.opt else { return nil }
            switch k.keyCode {
            case Code.pageDown: return .pageDown
            case Code.pageUp: return .pageUp
            case Code.home: return .jumpFirst
            default: return .jumpLast
            }
        case Code.tab:
            guard allowTabCycle, !k.cmd && !k.ctrl && !k.opt else { return nil }
            return k.shift ? .wrapUp : .wrapDown
        case Code.returnKey, Code.enter:
            return k.noModifiers ? .accept : nil
        case Code.escape:
            return (!k.cmd && !k.opt) ? .escape : nil
        case Code.delete:
            return (k.noModifiers && isQueryEmpty) ? .backOnEmpty : nil
        default:
            break
        }
        if k.ctrlOnly {
            if key(k, "n", Code.n, control: "\u{0E}") { return .moveDown }
            if key(k, "p", Code.p, control: "\u{10}") { return .moveUp }
            if key(k, "j", Code.j, control: "\n") || key(k, "m", Code.m, control: "\r") { return .accept }
            if key(k, "[", Code.leftBracket, control: "\u{1B}") { return .escape }
            if key(k, "w", Code.w, control: "\u{17}") { return .deleteWordBack }
            return nil
        }
        if k.cmdOnly {
            if key(k, "k", Code.k) { return .actionMenu }
            if key(k, "l", Code.l) { return .focusSearch }
            if key(k, ",", Code.comma) { return .openSettings }
            if key(k, "w", Code.w) { return .closeNow }
            if key(k, "/", Code.slash) { return .showKeys }
            if let d = digit(k) { return .quickSelect(d) }
            return nil
        }
        if allowBareDigits, isQueryEmpty, k.noModifiers, let d = digit(k) { return .quickSelect(d) }
        if allowBareVimKeys, k.noModifiers {
            if key(k, "j", Code.j) { return .moveDown }
            if key(k, "k", Code.k) { return .moveUp }
        }
        return nil
    }

    /// The printed character decides when there is one (any layout); a control character or none (synthetic
    /// CGEvent taps) falls back to the ANSI keyCode.
    public static func key(_ k: KeyStroke, _ char: String, _ code: UInt16, control: String? = nil) -> Bool {
        let c = k.characters.lowercased()
        if let control, c == control { return true }
        if let s = c.unicodeScalars.first, c.unicodeScalars.count == 1, !CharacterSet.controlCharacters.contains(s) {
            return c == char
        }
        return k.keyCode == code
    }

    static func digit(_ k: KeyStroke) -> Int? {
        if let s = k.characters.unicodeScalars.first, k.characters.unicodeScalars.count == 1,
           !CharacterSet.controlCharacters.contains(s) {
            guard let v = Int(k.characters), (1...9).contains(v) else { return nil }
            return v - 1
        }
        return Code.digits.firstIndex(of: k.keyCode)
    }
}

/// Where a list's selection lands for a navigation intent: moves wrap, pages and jumps clamp, disabled rows are
/// skipped (a list with no enabled row still moves, so the selection never sticks).
/// Usage: `ListCursor.index(for: .pageDown, from: 2, count: 20)` → 7
public enum ListCursor {
    public static let page = 5

    public static func index(for intent: NavigationIntent, from current: Int, count: Int, page: Int = page,
                             isEnabled: (Int) -> Bool = { _ in true }) -> Int? {
        guard count > 0 else { return nil }
        let cur = min(max(current, 0), count - 1)
        switch intent {
        case .moveDown, .wrapDown: return step(from: current, by: 1, count: count, isEnabled: isEnabled)
        case .moveUp, .wrapUp: return step(from: current, by: -1, count: count, isEnabled: isEnabled)
        case .pageDown: return settle(min(cur + page, count - 1), toward: 1, count: count, isEnabled: isEnabled)
        case .pageUp: return settle(max(cur - page, 0), toward: -1, count: count, isEnabled: isEnabled)
        case .jumpFirst: return settle(0, toward: 1, count: count, isEnabled: isEnabled)
        case .jumpLast: return settle(count - 1, toward: -1, count: count, isEnabled: isEnabled)
        case .quickSelect(let n): return (0..<count).contains(n) && isEnabled(n) ? n : nil
        default: return nil
        }
    }

    /// One step with wrap-around, past disabled rows. `from` may be -1 / `count` ("nothing selected yet").
    static func step(from current: Int, by d: Int, count n: Int, isEnabled: (Int) -> Bool) -> Int {
        let wrap = { (i: Int) in ((i % n) + n) % n }
        for s in 1...n where isEnabled(wrap(current + d * s)) { return wrap(current + d * s) }
        return wrap(current + d)
    }

    /// The nearest enabled row from `i`, looking `toward` first, then back the other way.
    static func settle(_ i: Int, toward d: Int, count n: Int, isEnabled: (Int) -> Bool) -> Int {
        var j = i
        while (0..<n).contains(j) { if isEnabled(j) { return j }; j += d }
        j = i - d
        while (0..<n).contains(j) { if isEnabled(j) { return j }; j -= d }
        return i
    }
}
