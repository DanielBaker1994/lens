import Testing
import Foundation
@testable import LensCore

@Suite struct HotkeyPlanTests {
    @Test func defaults() {
        let p = HotkeyPlan.resolve(top: [:], table: [:])
        #expect(p.entries.map(\.slot) == [.palette, .screenshot, .here, .keys])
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
        let p = HotkeyPlan.resolve(top: [:], table: ["recent": .string("hyper+r"), "tools": .string("hyper+t")])
        #expect(p.spec(.recent) == "hyper+r" && p.spec(.tools) == "hyper+t")
    }
    @Test func badAndDuplicateKeysGetOwnProblemLines() {
        let p = HotkeyPlan.resolve(top: [:], table: ["screenshot": .string("nonsense+x"), "recent": .string("hyper+s"), "tools": .string("space")])
        #expect(p.problems.count == 3, "\(p.problems)")
        #expect(p.problems.contains { $0.hasPrefix("Hotkey screenshot:") })
        #expect(p.problems.contains { $0.contains("recent") && $0.contains("already palette") })
        #expect(p.spec(.palette) == "hyper+s" && p.spec(.screenshot) == nil)
    }
    @Test func loadsTheTableFromSettingsText() {
        let l = ActionConfig.load(user: "hotkey = \"hyper+l\"\n[hotkeys]\nrecent = \"hyper+r\"\n")
        let p = HotkeyPlan.resolve(top: l.settings, table: l.hotkeys)
        #expect(p.spec(.here) == "hyper+l" && p.spec(.recent) == "hyper+r" && l.errors.isEmpty)
    }
    /// The Shots pill is gone: an old `shots = …` line is ignored, no error, no problem line, no key.
    @Test func oldShotsLineIsIgnored() {
        let l = ActionConfig.load(user: "[hotkeys]\nshots = \"hyper+r\"\n")
        let p = HotkeyPlan.resolve(top: l.settings, table: l.hotkeys)
        #expect(l.errors.isEmpty && p.problems.isEmpty && p.entries.map(\.slot) == [.palette, .screenshot, .here, .keys])
    }
}

@Suite struct PillTests {
    @Test func cycleWraps() {
        #expect(Pill.allCases == [.tools, .recent, .screenshots, .ssh, .here], "Tab order")
        #expect(Pill.allCases.map(\.title) == ["Tools", "Recent Files", "Recent Screenshots", "SSH", "Here"], "one name per tab, everywhere")
        #expect(Pill.tools.next == .recent && Pill.recent.next == .screenshots && Pill.screenshots.next == .ssh && Pill.ssh.next == .here && Pill.here.next == .tools)
        #expect(Pill.here.previous == .ssh && Pill.tools.previous == .here && Pill.recent.previous == .tools)
        #expect(Pill(rawValue: "shots") == nil)
        #expect(Pill.allCases.filter(\.isFileList) == [.recent, .screenshots] && Pill.allCases.filter(\.isNumbered) == [.tools, .ssh])
        #expect(Pill.allCases.map(\.keyScope.title) == ["Tools tab", "Recent Files tab", "Recent Screenshots tab", "SSH tab", "Here tab"])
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
        #expect(PillKeys.press(.palette, open: false, current: .here) == .open(.tools), "Hyper+S opens on Tools")
        #expect(PillKeys.press(.recent, open: false, current: .here) == .open(.recent))
        #expect(PillKeys.press(.palette, open: true, current: .recent) == .switchTo(.screenshots))
        #expect(PillKeys.press(.palette, open: true, current: .ssh) == .switchTo(.here))
        #expect(PillKeys.press(.palette, open: true, current: .tools) == .switchTo(.recent))
        #expect(PillKeys.press(.palette, open: true, current: .here) == .switchTo(.tools))
        #expect(PillKeys.press(.here, open: false, current: .tools) == .open(.here))
        #expect(PillKeys.press(.here, open: true, current: .recent) == .switchTo(.here))
        #expect(PillKeys.press(.here, open: true, current: .here) == .close)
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
        // bare Tab / ⇧Tab: one press, one pill, with or without a filter
        #expect(mv(tab) == .next && mv(tab, shift: true) == .previous)
        #expect(mv(tab, empty: false) == .next && mv(tab, shift: true, empty: false) == .previous)
        #expect(mv(tab, other: true) == nil)                       // ⌘Tab / ⌥Tab are not ours
        #expect(mv(right) == .next && mv(left) == .previous)
        #expect(mv(right, empty: false) == nil && mv(left, empty: false) == nil)   // the caret needs them
        #expect(mv(right, opens: true) == nil)
        #expect(mv(right, other: true) == nil && mv(right, shift: true) == nil)
    }
}

@Suite struct ToolRowsTests {
    @Test func rowsPerPill() {
        func ids(_ p: Pill, rex: Bool = true) -> [String] { ToolRows.actions(for: p, rex: rex).map(\.title) }
        #expect(ids(.here).isEmpty)
        #expect(ids(.recent).isEmpty && ids(.screenshots).isEmpty, "the Recent tabs are native lists, no forwarded row")
        #expect(ids(.ssh).isEmpty, "SSH's rows are SSHRows")
        #expect(ids(.tools) == ["Create File", "Grammar fast…", "Pretty Print", "Text to Table", "Find Window", "Pane Shot"])
        #expect(!ids(.tools, rex: false).contains("Pane Shot"))
        let all = ToolRows.rows.map(\.command)
        #expect(Set(all) == ["filefast", "grammar-fast", "text-table", "prettyprint", "find-window", "pane-shot"])
    }
    /// The Tab key's two meanings: a pill key on every list step; filter ↔ list only in the palette opened from the Review Drawer.
    @Test func tabInTheDrawerPaletteTogglesTheControl() {
        #expect(TabKey.next(focus: .filter) == .list && TabKey.next(focus: .list) == .filter)
    }
    @Test func runStringsGoToLensOwnSteps() {
        let a = ToolRows.actions(for: .tools, rex: false)
        // Pane Shot goes to lens-shot, Create File / Pretty Print / Text to Table / Find Window are Lens's own steps
        #expect(a.compactMap { PasteTool.tool(ofRun: $0.run) } == [.createFile, .prettyPrint, .textTable, .findWindow])
        #expect(a.compactMap { ShotHelper.request(ofRun: $0.run) }.isEmpty)
        #expect(ToolRows.actions(for: .tools, rex: true).compactMap { ShotHelper.request(ofRun: $0.run) } == [.paneShot([])])
        #expect(ShotHelper.request(ofRun: GrammarFast.run) == nil && PasteTool.tool(ofRun: GrammarFast.run) == nil)
    }
}

@Suite struct ShotHelperTests {
    @Test func socketPathFollowsTMPDIR() {
        #expect(ShotHelper.socketPath(tmpdir: "/var/folders/zz/T/") == "/var/folders/zz/T/lens-shot.sock")
        #expect(ShotHelper.socketPath(tmpdir: "/var/folders/zz/T") == "/var/folders/zz/T/lens-shot.sock")
        #expect(ShotHelper.socketPath(tmpdir: nil) == "/tmp/lens-shot.sock")
    }
    @Test func requestLines() {
        #expect(ShotHelper.line(.ping) == "ping\n" && ShotHelper.line(.state) == "state\n" && ShotHelper.line(.quit) == "quit\n")
        #expect(ShotHelper.line(.screenshot([])) == "screenshot\n")
        #expect(ShotHelper.line(.screenshot(["--recents"])) == "screenshot\t--recents\n")
        #expect(ShotHelper.line(.screenshot(["--region", "40x30+10+20", "--copy"])) == "screenshot\t--region\t40x30+10+20\t--copy\n")
        #expect(ShotHelper.line(.paneShot([])) == "pane-shot\n")
        #expect(ShotHelper.line(.edit("/a b.png")) == "edit\t/a b.png\n")
        #expect(ShotHelper.line(.merge(["/a.png", "/b.png"])) == "merge\t/a.png\t/b.png\n")
        #expect(ShotHelper.line(.copyText(["/a.png"])) == "copy-text\t/a.png\n")
        #expect(ShotHelper.line(.preview("/a b.png")) == "preview\t/a b.png\n")
    }
    @Test func replies() {
        #expect(ShotHelper.parse("ok\n") == .ok && ShotHelper.parse("") == .ok)
        #expect(ShotHelper.parse("error: no path") == .failed("no path"))
    }
    @Test func stateReply() {
        let raw = #"{"agent":"lens-shot","lensVersion":"1.0.9","pid":412,"ppid":300,"screenshotBusy":true,"socket":"/x","version":"0.1.0"}"#
        #expect(ShotHelper.parseState(raw) == .init(pid: 412, ppid: 300, version: "0.1.0", lensVersion: "1.0.9", busy: true))
        #expect(ShotHelper.parseState(#"{"agent":"quick","pid":1}"#) == nil && ShotHelper.parseState("nope") == nil)
    }
    @Test func restartBackoff() {
        #expect(ShotHelper.restartDelay(afterExit: 1) == 1)
        #expect(ShotHelper.restartDelay(afterExit: 2) == 5)
        #expect(ShotHelper.restartDelay(afterExit: 3) == nil)
    }
    @Test func configFileHoldsOnlyWhatTheUserSetPlusTheHistoryFolder() {
        let none = ShotHelper.configToml([:])
        #expect(none.contains("[screenshot]") && none.contains(#"history-dir = "~/Library/Application Support/Lens/screenshots""#))
        #expect(!none.contains("\n[pane-shot]"))
        let t = ShotHelper.configToml([
            "screenshot": ["enabled": .bool(false), "history": .int(50), "help-opacity": .string("0.14"), "toast": .string(#"a "b""#), "list": .array([.string("x")])],
            "pane-shot": ["lines": .int(300)],
        ])
        #expect(t.contains("enabled = false") && t.contains("history = 50") && t.contains(#"help-opacity = "0.14""#))
        #expect(t.contains(#"toast = "a \"b\"""#) && !t.contains("list ="))
        #expect(t.contains("[pane-shot]\nlines = 300"))
        let own = ShotHelper.configToml(["screenshot": ["history-dir": .string("/tmp/h")]])
        #expect(own.contains(#"history-dir = "/tmp/h""#) && !own.contains("Application Support"))
    }
    @Test func settingsTomlSectionsAreRead() throws {
        let l = ActionConfig.load(user: "[screenshot]\nhistory = 5\nhelp-opacity = 0.14\n\n[pane-shot]\nlines = 9\n")
        #expect(l.errors.isEmpty)
        #expect(l.shot["screenshot"]?["history"] == .int(5) && l.shot["screenshot"]?["help-opacity"] == .string("0.14"))
        #expect(l.shot["pane-shot"]?["lines"] == .int(9))
    }
    @Test func doctorLine() {
        let st = ShotHelper.State(pid: 5, ppid: 4, version: "0.1.0", lensVersion: "1.0.9", busy: false)
        let ok = ShotHelper.Status(binaryExists: true, state: st, ownVersion: "1.0.9").doctorLine
        #expect(ok.mark == "ok" && ok.text.contains("pid 5") && ok.text.contains("started by pid 4") && ok.text.contains("same Lens build"))
        #expect(ShotHelper.Status(binaryExists: true, state: st, ownVersion: "1.0.10").doctorLine.mark == "!!")
        var old = st; old.lensVersion = ""
        #expect(ShotHelper.Status(binaryExists: true, state: old, ownVersion: "1.0.9").doctorLine.mark == "--")
        #expect(ShotHelper.Status(binaryExists: true, state: nil, ownVersion: "1").doctorLine.text.contains("not answering"))
        #expect(ShotHelper.Status(binaryExists: false, state: nil, ownVersion: "1").doctorLine.text.contains("missing from the bundle"))
    }
}

@Suite struct OutlookDraftTests {
    @Test func commandQuotesAndDropsTheExtension() {
        let f = OutlookDraft.file(tmpdir: "/var/T/", stamp: "20261212-101500")
        #expect(f == "/var/T/lens-draft-20261212-101500/draft.md")
        #expect(OutlookDraft.command(file: f) == "mdgen email '\(f)' '/var/T/lens-draft-20261212-101500/draft' --open --no-clipboard")
        #expect(OutlookDraft.command(file: "/tmp/it's/draft.md").contains("--open --no-clipboard"))
    }
}
