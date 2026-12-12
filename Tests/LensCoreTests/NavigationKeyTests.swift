import Foundation
import Testing
@testable import LensCore

@Suite("NavigationKey")
struct NavigationKeyTests {
    typealias C = NavigationKey.Code

    private func classify(_ k: KeyStroke, vim: Bool = false, tab: Bool = false, empty: Bool = false) -> NavigationIntent? {
        NavigationKey.classify(k, allowBareVimKeys: vim, allowTabCycle: tab, isQueryEmpty: empty)
    }

    // MARK: arrows, pages, ends

    @Test func arrowsMove() {
        #expect(classify(KeyStroke(keyCode: C.down)) == .moveDown)
        #expect(classify(KeyStroke(keyCode: C.up)) == .moveUp)
        #expect(classify(KeyStroke(keyCode: C.down, shift: true)) == .moveDown)
    }

    @Test func optionArrowsPage() {
        #expect(classify(KeyStroke(keyCode: C.down, opt: true)) == .pageDown)
        #expect(classify(KeyStroke(keyCode: C.up, opt: true)) == .pageUp)
    }

    @Test func commandArrowsJump() {
        #expect(classify(KeyStroke(keyCode: C.down, cmd: true)) == .jumpLast)
        #expect(classify(KeyStroke(keyCode: C.up, cmd: true)) == .jumpFirst)
    }

    @Test func arrowsWithControlOrCmdOptAreLeftAlone() {
        #expect(classify(KeyStroke(keyCode: C.down, ctrl: true)) == nil)   // ⌃↓: Mission Control / app windows
        #expect(classify(KeyStroke(keyCode: C.up, cmd: true, opt: true)) == nil)
    }

    @Test func pageAndHomeEndKeys() {
        #expect(classify(KeyStroke(keyCode: C.pageDown)) == .pageDown)
        #expect(classify(KeyStroke(keyCode: C.pageUp)) == .pageUp)
        #expect(classify(KeyStroke(keyCode: C.home)) == .jumpFirst)
        #expect(classify(KeyStroke(keyCode: C.end)) == .jumpLast)
        #expect(classify(KeyStroke(keyCode: C.home, cmd: true)) == nil)
    }

    // MARK: Emacs ⌃N / ⌃P and vim j / k

    @Test func controlNPMoveByCharacter() {
        #expect(classify(KeyStroke(keyCode: C.n, characters: "n", ctrl: true)) == .moveDown)
        #expect(classify(KeyStroke(keyCode: C.p, characters: "p", ctrl: true)) == .moveUp)
    }

    @Test func controlNPWithControlCharactersFallBack() {
        #expect(classify(KeyStroke(keyCode: C.n, characters: "\u{0E}", ctrl: true)) == .moveDown)
        #expect(classify(KeyStroke(keyCode: C.p, characters: "\u{10}", ctrl: true)) == .moveUp)
    }

    @Test func syntheticTapsWithoutCharactersUseKeyCode() {
        #expect(classify(KeyStroke(keyCode: C.n, ctrl: true)) == .moveDown)
        #expect(classify(KeyStroke(keyCode: C.p, ctrl: true)) == .moveUp)
        #expect(classify(KeyStroke(keyCode: C.j, ctrl: true)) == .accept)
        #expect(classify(KeyStroke(keyCode: C.m, ctrl: true)) == .accept)
        #expect(classify(KeyStroke(keyCode: C.leftBracket, ctrl: true)) == .escape)
        #expect(classify(KeyStroke(keyCode: C.k, cmd: true)) == .actionMenu)
        #expect(classify(KeyStroke(keyCode: C.l, cmd: true)) == .focusSearch)
        #expect(classify(KeyStroke(keyCode: C.comma, cmd: true)) == .openSettings)
    }

    @Test func printedCharacterWinsOverKeyCodeOnOtherLayouts() {
        // Dvorak: keyCode 45 prints "b": ⌃B must stay "back one character"
        #expect(classify(KeyStroke(keyCode: C.n, characters: "b", ctrl: true)) == nil)
        // and the key that prints "n" (keyCode 37 on Dvorak) still moves down
        #expect(classify(KeyStroke(keyCode: 37, characters: "n", ctrl: true)) == .moveDown)
    }

    @Test func controlNPWithOtherModifiersIgnored() {
        #expect(classify(KeyStroke(keyCode: C.n, characters: "n", cmd: true, ctrl: true)) == nil)
        #expect(classify(KeyStroke(keyCode: C.n, characters: "n", ctrl: true, shift: true)) == nil)
    }

    @Test func bareVimKeysOnlyWhenAllowed() {
        #expect(classify(KeyStroke(keyCode: C.j, characters: "j"), vim: true) == .moveDown)
        #expect(classify(KeyStroke(keyCode: C.k, characters: "k"), vim: true) == .moveUp)
        #expect(classify(KeyStroke(keyCode: C.j, characters: "j")) == nil)
        #expect(classify(KeyStroke(keyCode: C.k, characters: "k")) == nil)
        #expect(classify(KeyStroke(keyCode: C.j, characters: "J", shift: true), vim: true) == nil)
    }

    @Test func controlJAndKAreNeverMovement() {
        #expect(classify(KeyStroke(keyCode: C.j, characters: "j", ctrl: true), vim: true) == .accept)
        #expect(classify(KeyStroke(keyCode: C.k, characters: "k", ctrl: true), vim: true) == nil)
    }

    // MARK: Tab

    @Test func tabCyclesOnlyWhenAllowed() {
        #expect(classify(KeyStroke(keyCode: C.tab), tab: true) == .wrapDown)
        #expect(classify(KeyStroke(keyCode: C.tab, shift: true), tab: true) == .wrapUp)
        #expect(classify(KeyStroke(keyCode: C.tab)) == nil)
        #expect(classify(KeyStroke(keyCode: C.tab, cmd: true), tab: true) == nil)   // ⌘Tab: app switcher
        #expect(classify(KeyStroke(keyCode: C.tab, ctrl: true), tab: true) == nil)
    }

    // MARK: accept, escape, back

    @Test func acceptKeys() {
        #expect(classify(KeyStroke(keyCode: C.returnKey, characters: "\r")) == .accept)
        #expect(classify(KeyStroke(keyCode: C.enter, characters: "\u{3}")) == .accept)
        #expect(classify(KeyStroke(keyCode: C.m, characters: "m", ctrl: true)) == .accept)
        #expect(classify(KeyStroke(keyCode: C.m, characters: "\r", ctrl: true)) == .accept)
        #expect(classify(KeyStroke(keyCode: C.j, characters: "\n", ctrl: true)) == .accept)
    }

    @Test func modifiedReturnIsNotAccept() {
        #expect(classify(KeyStroke(keyCode: C.returnKey, shift: true)) == nil)   // ⇧⏎ batch fix in the drawer
        #expect(classify(KeyStroke(keyCode: C.returnKey, cmd: true)) == nil)
        #expect(classify(KeyStroke(keyCode: C.returnKey, opt: true)) == nil)
    }

    @Test func escapeKeys() {
        #expect(classify(KeyStroke(keyCode: C.escape, characters: "\u{1B}")) == .escape)
        #expect(classify(KeyStroke(keyCode: C.leftBracket, characters: "[", ctrl: true)) == .escape)
        #expect(classify(KeyStroke(keyCode: C.leftBracket, characters: "\u{1B}", ctrl: true)) == .escape)
        #expect(classify(KeyStroke(keyCode: C.escape, cmd: true)) == nil)
        #expect(classify(KeyStroke(keyCode: C.leftBracket, characters: "[")) == nil)   // bare [ is typing
    }

    @Test func deleteStepsBackOnlyOnEmptyQuery() {
        #expect(classify(KeyStroke(keyCode: C.delete, characters: "\u{7F}"), empty: true) == .backOnEmpty)
        #expect(classify(KeyStroke(keyCode: C.delete, characters: "\u{7F}"), empty: false) == nil)
        #expect(classify(KeyStroke(keyCode: C.delete, opt: true), empty: true) == nil)   // ⌥⌫ deletes a word
        #expect(classify(KeyStroke(keyCode: C.delete, cmd: true), empty: true) == nil)
    }

    // MARK: ⌘ shortcuts

    @Test func commandShortcuts() {
        #expect(classify(KeyStroke(keyCode: C.k, characters: "k", cmd: true)) == .actionMenu)
        #expect(classify(KeyStroke(keyCode: C.l, characters: "l", cmd: true)) == .focusSearch)
        #expect(classify(KeyStroke(keyCode: C.comma, characters: ",", cmd: true)) == .openSettings)
        #expect(classify(KeyStroke(keyCode: C.k, characters: "k", cmd: true, shift: true)) == nil)
        #expect(classify(KeyStroke(keyCode: C.k, characters: "k", cmd: true, opt: true)) == nil)
    }

    @Test func commandDigitsQuickSelect() {
        for (i, code) in C.digits.enumerated() {
            #expect(classify(KeyStroke(keyCode: code, characters: "\(i + 1)", cmd: true)) == .quickSelect(i))
            #expect(classify(KeyStroke(keyCode: code, cmd: true)) == .quickSelect(i))   // synthetic: keyCode only
            #expect(classify(KeyStroke(keyCode: code, characters: "\(i + 1)")) == nil)   // bare digits are typing
        }
        #expect(classify(KeyStroke(keyCode: 29, characters: "0", cmd: true)) == nil)
    }

    @Test func existingLensShortcutsAreNotClaimed() {
        for ch in ["y", "d", "c", "q", "r", "z", "."] {
            #expect(classify(KeyStroke(keyCode: 0, characters: ch, cmd: true)) == nil, "⌘\(ch)")
        }
    }

    // MARK: Emacs text editing stays native

    @Test func emacsEditingKeysAreNeverHijacked() {
        // ⌃A ⌃E ⌃B ⌃F ⌃D ⌃H ⌃K ⌃U ⌃C (⌃W is `.deleteWordBack`: Lens routes it to the field, K8), with printed letters and as control characters + ANSI keyCode
        let keys: [(String, UInt16, String)] = [("a", 0, "\u{01}"), ("e", 14, "\u{05}"), ("b", 11, "\u{02}"),
                                                ("f", 3, "\u{06}"), ("d", 2, "\u{04}"), ("h", 4, "\u{08}"),
                                                ("k", 40, "\u{0B}"), ("u", 32, "\u{15}"),
                                                ("c", 8, "\u{03}")]
        for (ch, code, control) in keys {
            for vim in [false, true] {
                #expect(classify(KeyStroke(keyCode: code, characters: ch, ctrl: true), vim: vim, tab: true, empty: true) == nil, "⌃\(ch)")
                #expect(classify(KeyStroke(keyCode: code, characters: control, ctrl: true), vim: vim, tab: true, empty: true) == nil, "⌃\(ch) ctl")
                #expect(classify(KeyStroke(keyCode: code, ctrl: true), vim: vim, tab: true, empty: true) == nil, "⌃\(ch) code")
            }
        }
    }

    @Test func plainTypingIsNeverNavigation() {
        for ch in "abcdefghilmnopqrstuvwxyz0123456789,[" {
            #expect(classify(KeyStroke(keyCode: 0, characters: String(ch)), empty: true) == nil, "\(ch)")
        }
    }
}

@Suite("ListCursor")
struct ListCursorTests {
    @Test func movesWrap() {
        #expect(ListCursor.index(for: .moveDown, from: 4, count: 5) == 0)
        #expect(ListCursor.index(for: .moveUp, from: 0, count: 5) == 4)
        #expect(ListCursor.index(for: .wrapDown, from: 1, count: 5) == 2)
        #expect(ListCursor.index(for: .wrapUp, from: 1, count: 5) == 0)
    }

    @Test func movesSkipDisabled() {
        let enabled: (Int) -> Bool = { $0 != 1 && $0 != 2 }
        #expect(ListCursor.index(for: .moveDown, from: 0, count: 5, isEnabled: enabled) == 3)
        #expect(ListCursor.index(for: .moveUp, from: 3, count: 5, isEnabled: enabled) == 0)
    }

    @Test func allDisabledStillMoves() {
        #expect(ListCursor.index(for: .moveDown, from: 0, count: 3) { _ in false } == 1)
    }

    @Test func pagesClampAndSkipDisabled() {
        #expect(ListCursor.index(for: .pageDown, from: 2, count: 20) == 7)
        #expect(ListCursor.index(for: .pageDown, from: 18, count: 20) == 19)
        #expect(ListCursor.index(for: .pageUp, from: 3, count: 20) == 0)
        #expect(ListCursor.index(for: .pageDown, from: 0, count: 20) { $0 != 5 } == 6)
        #expect(ListCursor.index(for: .pageDown, from: 15, count: 20) { $0 < 18 } == 17)   // tail disabled: back off
    }

    @Test func jumpsFindEnabledEnds() {
        #expect(ListCursor.index(for: .jumpFirst, from: 7, count: 10) == 0)
        #expect(ListCursor.index(for: .jumpLast, from: 0, count: 10) == 9)
        #expect(ListCursor.index(for: .jumpFirst, from: 7, count: 10) { $0 >= 2 } == 2)
        #expect(ListCursor.index(for: .jumpLast, from: 0, count: 10) { $0 <= 6 } == 6)
    }

    @Test func quickSelect() {
        #expect(ListCursor.index(for: .quickSelect(2), from: 0, count: 5) == 2)
        #expect(ListCursor.index(for: .quickSelect(5), from: 0, count: 5) == nil)
        #expect(ListCursor.index(for: .quickSelect(1), from: 0, count: 5) { $0 != 1 } == nil)
    }

    @Test func emptyListAndNonMoves() {
        #expect(ListCursor.index(for: .moveDown, from: 0, count: 0) == nil)
        #expect(ListCursor.index(for: .accept, from: 0, count: 5) == nil)
        #expect(ListCursor.index(for: .escape, from: 0, count: 5) == nil)
    }

    @Test func nothingSelectedYet() {
        #expect(ListCursor.index(for: .moveDown, from: -1, count: 5) == 0)
        #expect(ListCursor.index(for: .moveUp, from: 5, count: 5) == 4)
    }
}

@Suite struct NavigationKeyHorizontalTests {
    @Test func arrowsOpenAndCloseOnlyWhereAllowed() {
        let right = KeyStroke(keyCode: NavigationKey.Code.right), left = KeyStroke(keyCode: NavigationKey.Code.left)
        #expect(NavigationKey.classify(right) == nil && NavigationKey.classify(left) == nil, "the field's caret keeps ← → by default")
        #expect(NavigationKey.classify(right, allowHorizontal: true) == .openRow)
        #expect(NavigationKey.classify(left, allowHorizontal: true) == .closeRow)
        #expect(NavigationKey.classify(KeyStroke(keyCode: NavigationKey.Code.right, shift: true), allowHorizontal: true) == nil)
        #expect(NavigationKey.classify(KeyStroke(keyCode: NavigationKey.Code.left, cmd: true), allowHorizontal: true) == nil)
    }
}
