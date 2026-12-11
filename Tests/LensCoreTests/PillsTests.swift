import Testing
import Foundation
@testable import LensCore

@Suite struct HotkeyPlanTests {
    @Test func defaults() {
        let p = HotkeyPlan.resolve(top: [:], table: [:])
        #expect(p.entries.map(\.slot) == [.palette, .screenshot, .here])
        #expect(p.spec(.palette) == "hyper+s" && p.spec(.screenshot) == "hyper+x" && p.spec(.here) == "hyper+space")
        #expect(p.problems.isEmpty)
    }
    @Test func oldTopLevelKeyMeansHere() {
        let p = HotkeyPlan.resolve(top: ["hotkey": .string("cmd+shift+l")], table: [:])
        #expect(p.spec(.here) == "cmd+shift+l")
        // the table wins over the old key; an empty value turns a key off
        let q = HotkeyPlan.resolve(top: ["hotkey": .string("cmd+shift+l")], table: ["here": .string(""), "palette": .string("hyper+p")])
        #expect(q.spec(.here) == nil && q.spec(.palette) == "hyper+p")
    }
    @Test func pillKeysAreOffUntilSet() {
        let p = HotkeyPlan.resolve(top: [:], table: ["shots": .string("hyper+r"), "tools": .string("hyper+t")])
        #expect(p.spec(.shots) == "hyper+r" && p.spec(.tools) == "hyper+t" && p.spec(.recent) == nil)
    }
    @Test func badAndDuplicateKeysGetOwnProblemLines() {
        let p = HotkeyPlan.resolve(top: [:], table: ["screenshot": .string("nonsense+x"), "recent": .string("hyper+s"), "tools": .string("space")])
        #expect(p.problems.count == 3, "\(p.problems)")
        #expect(p.problems.contains { $0.hasPrefix("Hotkey screenshot:") })
        #expect(p.problems.contains { $0.contains("recent") && $0.contains("already palette") })
        #expect(p.spec(.palette) == "hyper+s" && p.spec(.screenshot) == nil)
    }
    @Test func loadsTheTableFromSettingsText() {
        let l = ActionConfig.load(user: "hotkey = \"hyper+l\"\n[hotkeys]\nshots = \"hyper+r\"\n")
        let p = HotkeyPlan.resolve(top: l.settings, table: l.hotkeys)
        #expect(p.spec(.here) == "hyper+l" && p.spec(.shots) == "hyper+r" && l.errors.isEmpty)
    }
}

@Suite struct PillTests {
    @Test func cycleWraps() {
        #expect(Pill.allCases == [.here, .recent, .shots, .tools])
        #expect(Pill.recent.next == .shots && Pill.shots.next == .tools && Pill.tools.next == .here)
        #expect(Pill.here.previous == .tools && Pill.recent.previous == .here)
    }
    @Test func eachPillKeepsItsFilterAndSelectionUntilClose() {
        var s = PillState()
        s.open(on: .recent)
        #expect(s.current == .recent)
        var m = s.switchTo(.tools, query: "pre", selected: 2)
        #expect(m == PillState.Memory())
        m = s.switchTo(.recent, query: "x", selected: 1)
        #expect(s.current == .recent && m.query == "pre" && m.selected == 2)
        m = s.switchTo(.tools, query: "pre", selected: 2)
        #expect(m == PillState.Memory(query: "x", selected: 1))
        s.open(on: .here)   // closed and reopened: fresh
        #expect(s.remembered(.tools) == PillState.Memory() && s.current == .here)
    }
    @Test func hotkeys() {
        #expect(PillKeys.press(.palette, open: false, current: .here) == .open(.recent))
        #expect(PillKeys.press(.palette, open: true, current: .recent) == .switchTo(.shots))
        #expect(PillKeys.press(.palette, open: true, current: .tools) == .switchTo(.here))
        #expect(PillKeys.press(.here, open: false, current: .tools) == .open(.here))
        #expect(PillKeys.press(.here, open: true, current: .recent) == .switchTo(.here))
        #expect(PillKeys.press(.here, open: true, current: .here) == .close)
        #expect(PillKeys.press(.shots, open: false, current: .here) == .open(.shots))
        #expect(PillKeys.press(.tools, open: true, current: .tools) == .close)
        #expect(PillKeys.press(.screenshot, open: false, current: .here) == nil)
    }
    @Test func switchKeys() {
        let tab = NavigationKey.Code.tab, left = NavigationKey.Code.left, right = NavigationKey.Code.right
        func mv(_ code: UInt16, ctrl: Bool = false, shift: Bool = false, other: Bool = false, empty: Bool = true, opens: Bool = false) -> PillKeys.Move? {
            PillKeys.move(keyCode: code, ctrl: ctrl, shift: shift, otherModifiers: other, queryEmpty: empty, rightOpensRow: opens)
        }
        #expect(mv(tab, ctrl: true) == .next && mv(tab, ctrl: true, shift: true) == .previous)
        #expect(mv(tab, ctrl: true, empty: false) == .next)       // ⌃Tab works with a filter typed
        #expect(mv(tab) == nil)                                    // bare Tab is the list's own
        #expect(mv(right) == .next && mv(left) == .previous)
        #expect(mv(right, empty: false) == nil && mv(left, empty: false) == nil)   // the caret needs them
        #expect(mv(right, opens: true) == nil)
        #expect(mv(right, other: true) == nil && mv(right, shift: true) == nil)
    }
}

@Suite struct BanshoQuickTests {
    @Test func socketPathIsUnderTmpdir() {
        #expect(BanshoQuick.socketPath(tmpdir: "/var/folders/zz/T/") == "/var/folders/zz/T/ks-quick.sock")
        #expect(BanshoQuick.socketPath(tmpdir: "/var/folders/zz/T") == "/var/folders/zz/T/ks-quick.sock")
        #expect(BanshoQuick.socketPath(tmpdir: nil) == "/tmp/ks-quick.sock")
    }
    @Test func messages() {
        #expect(BanshoQuick.line(.open("filefast")) == "open\tfilefast\n")
        #expect(BanshoQuick.line(.screenshot) == "screenshot\n" && BanshoQuick.line(.ping) == "ping\n")
    }
    @Test func replies() {
        #expect(BanshoQuick.parse("ok\n") == .ok && BanshoQuick.parse("pong") == .ok && BanshoQuick.parse("") == .ok)
        #expect(BanshoQuick.parse("error: unknown id nope\n") == .failed("unknown id nope"))
    }
    @Test func rowsPerPill() {
        func ids(_ p: Pill, herdr: Bool = true) -> [String] { BanshoQuick.actions(for: p, herdr: herdr).map(\.title) }
        #expect(ids(.here).isEmpty)
        #expect(ids(.recent) == ["Find Recent Files"] && ids(.shots) == ["Screenshot Recents"])
        #expect(ids(.tools) == ["Screenshot", "Create File", "Pretty Print", "Text to Table", "Find Window", "Pane Shot", "Grammar fast…"])
        #expect(!ids(.tools, herdr: false).contains("Pane Shot"))
        let all = BanshoQuick.rows.map(\.command)
        #expect(Set(all) == ["paths", "screenshot-recents", "filefast", "text-table", "prettyprint", "find-window", "pane-shot", "screenshot"])
    }
    @Test func runStringsCarryTheCommandID() {
        let a = BanshoQuick.actions(for: .tools, herdr: false)
        #expect(a.compactMap { BanshoQuick.commandID(ofRun: $0.run) } == ["screenshot", "filefast", "prettyprint", "text-table", "find-window"])
        #expect(BanshoQuick.commandID(ofRun: GrammarFast.run) == nil)
    }
}
