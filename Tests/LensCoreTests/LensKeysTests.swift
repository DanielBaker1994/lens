import Foundation
import Testing
@testable import LensCore

@Suite("LensKeys")
struct LensKeysTests {
    typealias C = NavigationKey.Code
    private let plan = HotkeyPlan.resolve(top: [:], table: [:])

    @Test func everyScopeHasRows() {
        for s in KeyScope.allCases { #expect(!LensKeys.rows(for: s, plan: plan).isEmpty, "scope \(s) has no keys") }
        #expect(LensKeys.table.allSatisfy { KeyScope(rawValue: $0.scope) != nil })
    }

    @Test func globalKeysFollowTheConfig() {
        #expect(LensKeys.globalRows(plan: plan).map(\.keys).contains("⌃⌥⇧⌘/"))
        let off = HotkeyPlan.resolve(top: [:], table: ["keys": .string(""), "palette": .string("")])
        let keys = LensKeys.globalRows(plan: off).map(\.keys)
        #expect(!keys.contains("⌃⌥⇧⌘/") && !keys.contains("⌃⌥⇧⌘S"))
    }

    @Test func sheetIsOwnThenPaletteThenGlobal() {
        let rows = LensKeys.sheet(for: .recent, plan: plan)
        #expect(rows.first?.scope == "recent" && rows.last?.scope == "global")
        #expect(rows.contains { $0.scope == "palette" && $0.keys == "⌘/" })
        #expect(LensKeys.everything(plan: plan).count > rows.count)
    }

    @Test func shotsHasNoForgetButRecentHas() {
        #expect(LensKeys.rows(for: .recent).contains { $0.keys == "⌘⌫" })
        #expect(!LensKeys.rows(for: .shots).contains { $0.keys.contains("⌘⌫") })
    }

    @Test func jsonRoundTrips() throws {
        let rows = LensKeys.everything(plan: plan)
        let back = try JSONDecoder().decode([KeyRow].self, from: Data(LensKeys.json(rows).utf8))
        #expect(back == rows)
        #expect(LensKeys.text(rows).contains("Recent pill"))
    }

    /// Every key a classifier claims is on the sheet (K11).
    @Test func classifiedKeysAreListed() {
        func has(_ s: KeyScope, _ k: String) -> Bool { LensKeys.rows(for: s, plan: plan).contains { $0.keys.contains(k) } }
        let cmd = { (code: UInt16, ch: String, shift: Bool) in KeyStroke(keyCode: code, characters: ch, cmd: true, shift: shift) }
        let recent: [(KeyStroke, RecentKey, String)] = [
            (cmd(31, "o", false), .open, "⌘O"), (cmd(15, "r", true), .reveal, "⌘⇧R"), (cmd(15, "r", false), .rename, "⌘R"),
            (cmd(8, "c", true), .copyFile, "⌘⇧C"), (cmd(C.delete, "", false), .forget, "⌘⌫"),
            (KeyStroke(keyCode: 49, characters: " ", shift: true), .quickLook, "⇧Space"),
        ]
        for (k, want, label) in recent {
            #expect(RecentKey.classify(k, queryEmpty: true) == want)
            #expect(has(.recent, label), "\(label) is not on the Recent sheet")
        }
        let shots: [(KeyStroke, RecentKey, String)] = [
            (cmd(14, "e", false), .edit, "⌘E"), (cmd(46, "m", false), .merge, "⌘M"), (cmd(17, "t", false), .copyText, "⌘T"),
            (cmd(46, "m", true), .copyMarkdown, "⌘⇧M"), (cmd(5, "g", false), .recentsGrid, "⌘G"),
        ]
        for (k, want, label) in shots {
            #expect(RecentKey.classify(k, queryEmpty: false, shots: true) == want)
            #expect(has(.shots, label), "\(label) is not on the Shots sheet")
        }
        #expect(RecentKey.classify(cmd(C.delete, "", false), queryEmpty: true, shots: true) == nil, "⌘⌫ must not forget on Shots")
        #expect(has(.palette, "⌘W") && has(.palette, "⌘/") && has(.palette, "⌃W") && has(.palette, "1–9"))
    }

    @Test func systemClashesAreNamed() {
        let bad = HotkeyPlan.resolve(top: [:], table: ["here": .string("cmd+space"), "shots": .string("shift+cmd+4")])
        let c = SystemShortcuts.clashes(bad)
        #expect(c.count == 2 && c[0].contains("Spotlight") && c[1].contains("screenshot of an area"))
        #expect(SystemShortcuts.clashes(plan).isEmpty, "Lens's own defaults must not clash with macOS")
    }
}

@Suite("Phase 5 navigation keys")
struct Phase5NavigationTests {
    typealias C = NavigationKey.Code
    private func classify(_ k: KeyStroke) -> NavigationIntent? { NavigationKey.classify(k) }

    @Test func bareDigitsRunRowsOnlyWhenAsked() {
        let one = KeyStroke(keyCode: C.digits[0], characters: "1")
        #expect(NavigationKey.classify(one, isQueryEmpty: true, allowBareDigits: true) == .quickSelect(0))
        #expect(NavigationKey.classify(one, isQueryEmpty: false, allowBareDigits: true) == nil, "digits typed into a filter stay text")
        #expect(NavigationKey.classify(one, isQueryEmpty: true) == nil, "Ask and the boxes never claim bare digits")
        #expect(NavigationKey.classify(KeyStroke(keyCode: C.digits[8], characters: "9", shift: true), isQueryEmpty: true, allowBareDigits: true) == nil)
    }

    @Test func closeKeysAndWordDelete() {
        #expect(classify(KeyStroke(keyCode: C.w, characters: "w", cmd: true)) == .closeNow)
        #expect(classify(KeyStroke(keyCode: C.slash, characters: "/", cmd: true)) == .showKeys)
        #expect(classify(KeyStroke(keyCode: C.w, characters: "\u{17}", ctrl: true)) == .deleteWordBack)
        #expect(classify(KeyStroke(keyCode: C.w, characters: "w", cmd: true, shift: true)) == nil)
    }
}
