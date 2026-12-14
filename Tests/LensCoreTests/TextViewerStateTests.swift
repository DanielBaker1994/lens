import Foundation
import Testing
@testable import LensCore

@Suite("Text viewer: Vim keys, Find, double Esc")
struct TextViewerStateTests {
    static let t0 = Date(timeIntervalSince1970: 1_000)
    static func text(_ n: Int) -> String { (1...n).map { "line \($0) foo" }.joined(separator: "\n") }
    func k(_ code: UInt16, _ ch: String = "", cmd: Bool = false, ctrl: Bool = false, shift: Bool = false) -> KeyStroke {
        KeyStroke(keyCode: code, characters: ch, cmd: cmd, ctrl: ctrl, shift: shift)
    }
    func intent(_ code: UInt16, _ ch: String, cmd: Bool = false, ctrl: Bool = false, shift: Bool = false, find: Bool = false) -> TextViewerKey? {
        TextViewerKey.intent(k(code, ch, cmd: cmd, ctrl: ctrl, shift: shift), findOpen: find)
    }
    func make(_ n: Int = 100, rows: Int = 20) -> TextViewerState { TextViewerState(text: Self.text(n), pageRows: rows) }

    // MARK: lines

    @Test func linesAndPosition() {
        #expect(TextViewerState.lines(of: "a\nb\n").count == 2, "a final newline is not another line")
        #expect(TextViewerState.lines(of: "").count == 1 && TextViewerState.lines(of: "\n\n").count == 2)
        #expect(TextViewerState.normalize("a\r\nb\rc") == "a\nb\nc")
        let s = make(40)
        #expect(s.lineCount == 40 && s.line == 0 && s.position == "Ln 1 / 40" && s.lastLine == 39)
    }

    // MARK: movement

    @Test func jkAndArrowsClamp() {
        var s = make(3)
        s.press(.up, now: Self.t0); #expect(s.line == 0, "k at the top stays")
        s.press(.down, now: Self.t0); s.press(.down, now: Self.t0); s.press(.down, now: Self.t0)
        #expect(s.line == 2, "j at the bottom stays")
        s.press(.up, now: Self.t0); #expect(s.line == 1 && s.position == "Ln 2 / 3")
    }

    @Test func hAndLScrollWideLines() {
        var s = TextViewerState(text: String(repeating: "x", count: 30) + "\nshort")
        s.press(.left, now: Self.t0); #expect(s.column == 0)
        s.press(.right, now: Self.t0); s.press(.right, now: Self.t0)
        #expect(s.column == 2 * TextViewerState.hStep)
        for _ in 0..<10 { s.press(.right, now: Self.t0) }
        #expect(s.column == 29, "never past the end of the longest line")
        s.press(.left, now: Self.t0); #expect(s.column == 21)
        var short = TextViewerState(text: "ab")
        short.press(.right, now: Self.t0); #expect(short.column == 1)
    }

    @Test func ggAndG() {
        var s = make(100)
        s.press(.bottom, now: Self.t0); #expect(s.line == 99)
        s.press(.g, now: Self.t0)
        #expect(s.line == 99 && s.gPending(now: Self.t0), "the first g only waits")
        s.press(.g, now: Self.t0.addingTimeInterval(0.3)); #expect(s.line == 0 && !s.gPending(now: Self.t0.addingTimeInterval(0.3)))
        s.press(.top, now: Self.t0); #expect(s.line == 0)
    }

    @Test func pendingGExpiresAndOtherKeysCancelIt() {
        var s = make(100)
        s.press(.down, now: Self.t0); s.press(.down, now: Self.t0)
        s.press(.g, now: Self.t0)
        s.press(.g, now: Self.t0.addingTimeInterval(TextViewerState.gWindow + 0.5))
        #expect(s.line == 2 && s.gPending(now: Self.t0.addingTimeInterval(TextViewerState.gWindow + 0.5)), "a late g is a new first g")
        var t = make(100)
        t.press(.g, now: Self.t0)
        t.press(.down, now: Self.t0.addingTimeInterval(0.1))
        #expect(t.line == 0, "`g` then `j` is not a command (Vim drops it)")
        t.press(.down, now: Self.t0.addingTimeInterval(0.2)); #expect(t.line == 1, "and the next key works again")
    }

    @Test func halfPageAndPage() {
        var s = make(100, rows: 20)
        s.press(.halfDown, now: Self.t0); #expect(s.line == 10)
        s.press(.halfDown, now: Self.t0); #expect(s.line == 20)
        s.press(.halfUp, now: Self.t0); #expect(s.line == 10)
        s.press(.pageDown, now: Self.t0); #expect(s.line == 29, "a page keeps one line of context")
        s.press(.pageUp, now: Self.t0); #expect(s.line == 10)
        s.press(.halfUp, now: Self.t0); s.press(.halfUp, now: Self.t0); #expect(s.line == 0)
        var e = make(5, rows: 20)
        e.press(.halfDown, now: Self.t0); #expect(e.line == 4, "clamped to the last line")
        var tiny = make(10, rows: 1)
        tiny.press(.halfDown, now: Self.t0); #expect(tiny.line == 1, "at least one line")
    }

    // MARK: key mapping

    @Test func keysMap() {
        #expect(intent(38, "j") == .down && intent(40, "k") == .up && intent(125, "") == .down && intent(126, "") == .up)
        #expect(intent(4, "h") == .left && intent(37, "l") == .right && intent(123, "") == .left && intent(124, "") == .right)
        #expect(intent(5, "g") == .g && intent(5, "G", shift: true) == .bottom && intent(5, "g", shift: true) == .bottom)
        #expect(intent(2, "d", ctrl: true) == .halfDown && intent(32, "u", ctrl: true) == .halfUp && intent(11, "b", ctrl: true) == .pageUp)
        #expect(intent(44, "/") == .openFind && intent(3, "f", cmd: true) == .openFind && intent(3, "f", ctrl: true) == .openFind)
        #expect(intent(44, "/", shift: true) == nil, "? is not Find")
        #expect(intent(45, "n") == .matchNext && intent(45, "N", shift: true) == .matchPrevious && intent(45, "n", shift: true) == .matchPrevious)
        #expect(intent(12, "q") == .quit && intent(13, "w", cmd: true) == .quit)
        #expect(intent(8, "c", ctrl: true) == .copyPath && intent(8, "c", cmd: true, shift: true) == .copyText)
        #expect(intent(49, " ") == .pageDown && intent(49, " ", shift: true) == .pageUp)
        #expect(intent(53, "") == .escape)
        #expect(intent(0, "a") == nil && intent(8, "c", cmd: true) == nil, "⌘C stays the system's (copy the selection)")
    }

    @Test func findBarOwnsTheKeyboard() {
        for (code, ch) in [(38, "j"), (40, "k"), (5, "g"), (12, "q"), (45, "n"), (44, "/")] {
            #expect(intent(UInt16(code), ch, find: true) == nil, "`\(ch)` is typing while the Find box is open")
        }
        #expect(intent(36, "\r", find: true) == .findNext && intent(36, "\r", shift: true, find: true) == .findPrevious)
        #expect(intent(53, "", find: true) == .closeFindBar)
        #expect(intent(5, "g", cmd: true, find: true) == .findNext && intent(5, "g", cmd: true, shift: true, find: true) == .findPrevious)
        #expect(intent(3, "f", cmd: true, find: true) == .openFind, "⌘F again refocuses the box")
        #expect(intent(13, "w", cmd: true, find: true) == .quit)
    }

    // MARK: find

    @Test func findCursorCounterAndNextPrevious() {
        var s = TextViewerState(text: "alpha\nbeta\nfoo one\nbar\nfoo two\nbaz foo")
        #expect(s.press(.openFind, now: Self.t0) == .openFind && s.findOpen)
        s.setQuery("foo")
        #expect(s.find.counter == "1 / 3" && s.line == 2, "the cursor goes to the first match")
        s.press(.findNext, now: Self.t0); #expect(s.find.counter == "2 / 3" && s.line == 4)
        s.press(.findNext, now: Self.t0); #expect(s.line == 5)
        s.press(.findNext, now: Self.t0); #expect(s.find.counter == "1 / 3" && s.line == 2, "wraps")
        s.press(.findPrevious, now: Self.t0); #expect(s.find.counter == "3 / 3" && s.line == 5)
        s.setQuery("zzz"); #expect(s.find.counter == "0 matches" && s.line == 5, "no match: the cursor stays")
        s.setQuery(""); #expect(s.find.counter == "")
    }

    @Test func typingAlwaysStartsAtTheFirstMatch() {
        var s = TextViewerState(text: "foo\nx\nfoo\nx\nfoo")
        s.press(.bottom, now: Self.t0)
        s.setQuery("foo")
        #expect(s.line == 0 && s.find.counter == "1 / 3", "the counter reads 1 / N, like a browser")
        s.setQuery("foox"); #expect(s.find.counter == "0 matches" && s.line == 0)
    }

    @Test func nAndNWorkAfterTheBarCloses() {
        var s = TextViewerState(text: "foo\nx\nfoo\nx\nfoo")
        s.press(.openFind, now: Self.t0); s.setQuery("foo")
        #expect(s.press(.escape, now: Self.t0) == .closeFind && !s.findOpen)
        #expect(s.find.query == "foo" && s.find.count == 3, "the highlights stay")
        s.press(.matchNext, now: Self.t0); #expect(s.line == 2 && s.find.counter == "2 / 3")
        s.press(.matchPrevious, now: Self.t0); #expect(s.line == 0)
        s.press(.matchPrevious, now: Self.t0); #expect(s.line == 4, "N wraps")
        var none = TextViewerState(text: "a\nb")
        none.press(.matchNext, now: Self.t0); #expect(none.line == 0, "n without a query does nothing")
    }

    // MARK: Esc

    @Test func firstEscShowsTheHintSecondClosesWithinTheWindow() {
        var s = make(10)
        #expect(s.press(.escape, now: Self.t0) == .none)
        #expect(s.hintVisible(now: Self.t0.addingTimeInterval(0.5)) && s.status(now: Self.t0.addingTimeInterval(0.5)) == "Press Esc again to close")
        #expect(!s.hintVisible(now: Self.t0.addingTimeInterval(0.9)) && s.status(now: Self.t0.addingTimeInterval(0.9)) == "Ln 1 / 10", "the hint fades after 0.8 s")
        #expect(s.press(.escape, now: Self.t0.addingTimeInterval(0.7)) == .close)
    }

    @Test func lateSecondEscIsAFirstEsc() {
        var s = make(10)
        s.press(.escape, now: Self.t0)
        #expect(s.press(.escape, now: Self.t0.addingTimeInterval(0.85)) == .none, "after the window it is too late: a new first Esc")
        #expect(s.hintVisible(now: Self.t0.addingTimeInterval(1.0)))
        #expect(s.press(.escape, now: Self.t0.addingTimeInterval(1.2)) == .close)
    }

    @Test func anyOtherKeyBreaksTheDoubleEsc() {
        var s = make(10)
        s.press(.escape, now: Self.t0)
        s.press(.down, now: Self.t0.addingTimeInterval(0.2))
        #expect(!s.hintVisible(now: Self.t0.addingTimeInterval(0.3)))
        #expect(s.press(.escape, now: Self.t0.addingTimeInterval(0.4)) == .none, "Esc, j, Esc is two first Escs")
    }

    @Test func escClosesFindFirstThenKeepsVimModeThenDouble() {
        var s = make(10)
        s.press(.openFind, now: Self.t0); s.setQuery("line 3")
        #expect(s.press(.escape, now: Self.t0) == .closeFind)
        #expect(!s.hintVisible(now: Self.t0), "the Esc that closes Find is not the first of the double")
        #expect(s.press(.escape, now: Self.t0.addingTimeInterval(0.1)) == .none && s.hintVisible(now: Self.t0.addingTimeInterval(0.2)))
        #expect(s.press(.escape, now: Self.t0.addingTimeInterval(0.3)) == .close)
    }

    @Test func escCancelsPendingGAndFindEscDoesNotArmTheHint() {
        var s = make(10)
        s.press(.g, now: Self.t0)
        #expect(s.press(.escape, now: Self.t0.addingTimeInterval(0.1)) == .none && !s.gPending(now: Self.t0.addingTimeInterval(0.1)))
        #expect(!s.hintVisible(now: Self.t0.addingTimeInterval(0.1)), "cancelling g is not the first Esc")
        s.press(.g, now: Self.t0.addingTimeInterval(0.2))
        s.press(.g, now: Self.t0.addingTimeInterval(0.3))   // a plain gg afterwards still works
        #expect(s.line == 0)
    }

    @Test func quitAndCopyEffects() {
        var s = make(3)
        #expect(s.press(.quit, now: Self.t0) == .close)
        #expect(s.press(.copyPath, now: Self.t0) == .copyPath && s.press(.copyText, now: Self.t0) == .copyText)
    }

    // MARK: the file read

    @Test func readsTextAndCapsAtOneMegabyte() {
        let small = TextViewerLoad.load(head: Data("a\r\nb\r\n".utf8), total: 6)
        #expect(small?.text == "a\nb" && small?.truncated == false && small?.note == nil)
        let big = Data(repeating: UInt8(ascii: "x"), count: TextViewerLoad.capBytes + 1)
        let r = TextViewerLoad.load(head: big, total: 14_200_000)
        #expect(r?.truncated == true && r?.text.utf8.count == TextViewerLoad.capBytes)
        #expect(r?.note == "Showing the first 1.0 MB of 14.2 MB")
        #expect(TextViewerLoad.load(head: Data([0x00, 0x01, 0x02]), total: 3) == nil, "binary is not opened")
        #expect(TextViewerLoad.load(head: Data(), total: 0)?.text == "", "an empty file is an empty text")
        let cut = Data(("é" + String(repeating: "x", count: 10)).utf8)
        #expect(TextViewerLoad.load(head: cut, total: Int64(cut.count))?.text.hasPrefix("é") == true)
    }

    @Test func veryLongLineIsCappedForDrawing() {
        let s = TextViewerState(text: String(repeating: "y", count: 50_000))
        #expect(s.longestLine == TextViewerState.renderCap)
    }
}
