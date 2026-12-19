import Testing
import Foundation
@testable import LensCore

@Suite struct HotkeyPlanTests {
    @Test func defaults() {
        let p = HotkeyPlan.resolve(top: [:], table: [:])
        #expect(p.entries.map(\.slot) == [.palette, .screenshot, .here, .keys, .chrome])
        #expect(p.spec(.palette) == "hyper+s" && p.spec(.screenshot) == "hyper+x" && p.spec(.here) == "hyper+space" && p.spec(.chrome) == "hyper+y")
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
        #expect(l.errors.isEmpty && p.problems.isEmpty && p.entries.map(\.slot) == [.palette, .screenshot, .here, .keys, .chrome])
    }
}

@Suite struct PillTests {
    @Test func cycleWraps() {
        #expect(Pill.allCases == [.tools, .recent, .screenshots], "Tab order: three tabs")
        #expect(Pill.allCases.map(\.title) == ["Tools", "Recent Files", "Recent Screenshots"], "one name per tab, everywhere")
        #expect(Pill.tools.next == .recent && Pill.recent.next == .screenshots && Pill.screenshots.next == .tools)
        #expect(Pill.tools.previous == .screenshots && Pill.screenshots.previous == .recent && Pill.recent.previous == .tools)
        #expect(Pill(rawValue: "shots") == nil && Pill(rawValue: "ssh") == nil && Pill(rawValue: "here") == nil, "SSH and Here are no tabs any more")
        #expect(Pill.allCases.filter(\.isFileList) == [.recent, .screenshots] && Pill.allCases.filter(\.isNumbered) == [.tools])
        #expect(Pill.allCases.map(\.keyScope.title) == ["Tools tab", "Recent Files tab", "Recent Screenshots tab"])
        #expect(PillState().current == .tools, "the palette starts on Tools")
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
        s.open(on: .screenshots)   // closed and reopened: fresh
        #expect(s.remembered(.tools) == PillState.Memory() && s.current == .screenshots)
    }
    @Test func hotkeys() {
        #expect(PillKeys.press(.palette, open: false, current: .tools) == .open(.tools), "Hyper+S opens on Tools")
        #expect(PillKeys.press(.recent, open: false, current: .tools) == .open(.recent))
        #expect(PillKeys.press(.palette, open: true, current: .tools) == .switchTo(.recent), "Hyper+S while open cycles")
        #expect(PillKeys.press(.palette, open: true, current: .recent) == .switchTo(.screenshots))
        #expect(PillKeys.press(.palette, open: true, current: .screenshots) == .switchTo(.tools))
        #expect(HotkeySlot.here.pill == .tools, "Hyper+Space (and an old `hotkey = …`) opens on Tools")
        #expect(PillKeys.press(.here, open: false, current: .tools) == .open(.tools))
        #expect(PillKeys.press(.here, open: true, current: .recent) == .switchTo(.tools))
        #expect(PillKeys.press(.here, open: true, current: .tools) == .close, "Hyper+Space on Tools closes")
        #expect(PillKeys.press(.tools, open: true, current: .tools) == .close)
        #expect(PillKeys.press(.recent, open: true, current: .recent) == .close && PillKeys.press(.recent, open: true, current: .tools) == .switchTo(.recent))
        #expect(PillKeys.press(.screenshot, open: false, current: .tools) == nil)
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
        #expect(ids(.recent).isEmpty && ids(.screenshots).isEmpty, "the Recent tabs are native lists, no forwarded row")
        #expect(ids(.tools) == ["Create File", "Grammar fast…", "Chrome Tabs & Bookmarks", "SSH & SCP", "File Sets", "Format Text", "Find Window"], "rows 1–7, fixed order, Pane Shot is never global")
        #expect(ids(.tools, rex: false) == ids(.tools), "Rex or not, the global rows are the same seven")
        let all = ToolRows.rows.map(\.command)
        #expect(Set(all) == ["filefast", "grammar-fast", "chrome-bookmarks", "ssh-scp", "file-sets", "format-text", "find-window"])
        let chrome = ToolRows.actions(for: .tools, rex: true)[2]
        #expect(chrome.id == "tool-chrome-bookmarks" && chrome.run == "lens:chrome-view" && chrome.pick == nil && chrome.icon == "bookmark")
        let ssh = ToolRows.actions(for: .tools, rex: true)[3]
        #expect(ssh.id == "tool-ssh-scp" && ssh.run == "lens:ssh-scp" && ssh.icon == "terminal")
        let sets = ToolRows.actions(for: .tools, rex: true)[4]
        #expect(sets.id == "tool-file-sets" && sets.run == "lens:file-set-open" && sets.pick == "lens:file-sets")
        #expect(ToolRows.detail(id: "tool-ssh-scp") == "SSH · SCP ↓ Download · SCP ↑ Upload")
        #expect(ToolRows.detail(id: "tool-format-text") == "Pretty Print · Table · To Grep · To SQL · Timestamp")
        for k in ["ssh", "scp", "connect", "login", "server", "shell", "panes", "rex", "download", "fetch", "pull", "get", "upload", "send", "put", "remote", "local"] { #expect(ssh.keywords.contains(k), "keyword \(k)") }
    }
    /// The Tab key's two meanings: a pill key on every list step; filter ↔ list only in the palette opened from the Review Drawer.
    @Test func tabInTheDrawerPaletteTogglesTheControl() {
        #expect(TabKey.next(focus: .filter) == .list && TabKey.next(focus: .list) == .filter)
    }
    @Test func paneShotIsTerminalOnly() {
        for id in DefaultActions.terminalIDs { #expect(ToolRows.paneShotAction(bundleID: id, rex: true)?.id == "shot-pane-shot", "\(id)") }
        for id in ["com.google.Chrome", "com.apple.finder", "com.microsoft.Outlook", ""] { #expect(ToolRows.paneShotAction(bundleID: id, rex: true) == nil, "never in \(id)") }
        #expect(ToolRows.paneShotAction(bundleID: "com.apple.Terminal", rex: false) == nil, "no Rex, no Pane Shot")
        #expect(!ToolRows.rows.contains { $0.id == "shot-pane-shot" })
    }
    @Test func runStringsGoToLensOwnSteps() {
        let a = ToolRows.actions(for: .tools, rex: false)
        // Pane Shot goes to lens-shot, Create File / Format Text / Find Window are Lens's own steps
        #expect(a.compactMap { PasteTool.tool(ofRun: $0.run) } == [.createFile, .formatText, .findWindow])
        #expect(a.compactMap { ShotHelper.request(ofRun: $0.run) }.isEmpty)
        #expect(ToolRows.actions(for: .tools, rex: true).compactMap { ShotHelper.request(ofRun: $0.run) }.isEmpty, "Pane Shot is not a global row")
        let pane = ToolRows.paneShotAction(bundleID: "com.apple.Terminal", rex: true)
        #expect(pane?.id == "shot-pane-shot" && pane?.run == "lens:shot:pane-shot" && pane?.icon == "rectangle.split.2x1")
        #expect(ShotHelper.request(ofRun: pane?.run ?? "") == .paneShot([]))
        #expect(ToolRows.detail(id: "shot-pane-shot") == "a Rex pane as a picture")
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

@Suite struct SSHPanelModeTests {
    let hosts = ["utm", "prod-web1", "prod-web2", "Mediaserver"]
    func initial(_ q: String, remote: Bool = false, local: Bool = false) -> SSHPanelMode {
        SSHPanelMode.initial(query: q, sshHosts: hosts, inRemoteShell: remote, hasLocalFiles: local)
    }

    @Test func titlesAndKeys() {
        #expect(SSHPanelMode.allCases == [.ssh, .download, .upload])
        #expect(SSHPanelMode.allCases.map(\.title) == ["SSH", "SCP ↓ Download", "SCP ↑ Upload"])
        #expect(SSHPanelMode.allCases.map(\.number) == [1, 2, 3])
        #expect(SSHPanelMode.stripTitle == "SSH · SCP ↓ Download · SCP ↑ Upload")
        #expect(SSHPanelMode.ssh.next == .download && SSHPanelMode.upload.next == .ssh && SSHPanelMode.ssh.previous == .upload)
        func key(_ c: String, cmd: Bool = true, ctrl: Bool = false, shift: Bool = false, code: UInt16 = 18) -> KeyStroke {
            KeyStroke(keyCode: code, characters: c, cmd: cmd, ctrl: ctrl, shift: shift)
        }
        #expect(SSHPanelMode.mode(for: key("1"), current: .upload) == .ssh)
        #expect(SSHPanelMode.mode(for: key("2"), current: .ssh) == .download)
        #expect(SSHPanelMode.mode(for: key("3"), current: .ssh) == .upload)
        #expect(SSHPanelMode.mode(for: key("4"), current: .ssh) == nil && SSHPanelMode.mode(for: key("1", shift: true), current: .ssh) == nil)
        let tab = NavigationKey.Code.tab
        #expect(SSHPanelMode.mode(for: key("\t", cmd: false, ctrl: true, code: tab), current: .ssh) == .download)
        #expect(SSHPanelMode.mode(for: key("\t", cmd: false, ctrl: true, shift: true, code: tab), current: .ssh) == .upload)
        #expect(SSHPanelMode.mode(for: key("\t", cmd: false, code: tab), current: .ssh) == nil, "bare Tab moves between the fields")
    }

    @Test func initialModeFromTheTypedFilter() {
        #expect(initial("") == .ssh && initial("ssh") == .ssh)
        for q in ["upload", "up", "send", "put", "send report", "Upload to prod"] { #expect(initial(q) == .upload, Comment(rawValue: q)) }
        for q in ["download", "down", "fetch", "pull", "get", "get logs"] { #expect(initial(q) == .download, Comment(rawValue: q)) }
        #expect(initial("utm") == .ssh && initial("PROD-WEB1") == .ssh && initial("media") == .ssh, "a server's name: SSH")
        #expect(initial("backup") == .ssh, "`up` inside a word is not upload")
        #expect(initial("upl") == .upload && initial("dow") == .download, "a typed prefix is enough")
        #expect(initial("upload utm") == .upload && initial("get utm") == .download, "the verb beats the server's name")
    }

    @Test func scpAloneReadsTheSituation() {
        #expect(initial("scp", remote: true, local: true) == .download, "in a remote shell: fetch")
        #expect(initial("scp", local: true) == .upload, "local files at hand: send")
        #expect(initial("scp") == .download)
        #expect(initial("scp utm", local: true) == .upload, "scp next to a server's name is still an scp")
    }

    @Test func matchingHostPrefillsOnlyWhenSure() {
        #expect(SSHPanelMode.matchingHost(query: "utm", sshHosts: hosts) == "utm")
        #expect(SSHPanelMode.matchingHost(query: "Prod-Web2", sshHosts: hosts) == "prod-web2")
        #expect(SSHPanelMode.matchingHost(query: "upload prod-web1", sshHosts: hosts) == "prod-web1")
        #expect(SSHPanelMode.matchingHost(query: "media", sshHosts: hosts) == "Mediaserver", "one host contains it")
        #expect(SSHPanelMode.matchingHost(query: "prod", sshHosts: hosts) == nil, "two hosts contain it: nothing is filled")
        #expect(SSHPanelMode.matchingHost(query: "", sshHosts: hosts) == nil && SSHPanelMode.matchingHost(query: "zzz", sshHosts: hosts) == nil)
    }
}

@Suite struct ToolsTabSectionsTests {
    func item(_ id: String, _ title: String, kw: [String] = []) -> PaletteItem {
        var a = Action(id: id, title: title, run: "x"); a.keywords = kw
        return PaletteItem(action: a, entity: nil, score: 0)
    }
    var tools: [PaletteItem] { ToolRows.actions(for: .tools, rex: true).map { PaletteItem(action: $0, entity: nil, score: 0) } }

    @Test func appRowsFollowUnderADividerAndNumberingContinues() {
        let app = [item("terminal-mark-files", "Mark files on screen…"), item("grammar-fast", "Grammar fast…"), item("terminal-x", "Other")]
        let s = PaletteSections.tools(tools, appItems: app, appName: "Terminal", query: "")
        #expect(s.count == 2 && s[0].divider == nil && s[0].header == nil)
        #expect(s[1].divider == "IN TERMINAL")
        let flat = s.flatMap(\.items).map(\.action.id)
        #expect(flat.prefix(7) == ["tool-create-file", "grammar-fast", "tool-chrome-bookmarks", "tool-ssh-scp", "tool-file-sets", "tool-format-text", "tool-find-window"])
        #expect(flat.suffix(2) == ["terminal-mark-files", "terminal-x"], "8, 9: the app's rows; Grammar fast… is not shown twice")
        #expect(flat.filter { $0 == "grammar-fast" }.count == 1)
    }

    @Test func noAppRowsNoDivider() {
        let s = PaletteSections.tools(tools, appItems: [item("grammar-fast", "Grammar fast…")], appName: "Notes", query: "")
        #expect(s.count == 1 && s[0].divider == nil && s[0].items.count == 7)
        #expect(PaletteSections.tools(tools, appItems: [], appName: "", query: "").allSatisfy { $0.divider == nil })
    }

    @Test func filterSpansBothLists() {
        let app = [item("finder-x", "Compress selection", kw: ["zip"]), item("finder-y", "Reveal")]
        let zip = PaletteSections.tools(tools, appItems: app, appName: "Finder", query: "zip")
        #expect(zip.flatMap(\.items).map(\.action.id) == ["finder-x"] && zip[0].divider == "IN FINDER")
        let ssh = PaletteSections.tools(tools, appItems: app, appName: "Finder", query: "ssh")
        #expect(ssh.flatMap(\.items).map(\.action.id) == ["tool-ssh-scp"] && ssh.allSatisfy { $0.divider == nil })
    }

    @Test func headerCountsDividers() {
        let s = PaletteSections.tools(tools, appItems: [item("a", "A")], appName: "Finder", query: "")
        #expect(PaletteSections.headerCount(s, within: 10) == 1)
    }
}

@Suite("Inline Recent rename")
struct RecentRenameTests {
    @Test func stemSelectionKeepsExtension() {
        #expect(RecentRename.stemRange("Screenshot 1.png") == NSRange(location: 0, length: 12))
        #expect(RecentRename.stemRange("a.tar.gz") == NSRange(location: 0, length: 5))
        #expect(RecentRename.stemRange(".zshrc") == NSRange(location: 0, length: 6))
        #expect(RecentRename.stemRange("README") == NSRange(location: 0, length: 6))
        #expect(RecentRename.stemRange("trailing.") == NSRange(location: 0, length: 9))
    }
    @Test func validation() {
        let taken: (String) -> Bool = { $0 == "b.png" }
        #expect(RecentRename.validate(typed: "  ", old: "a.png", exists: taken) == .invalid("Type a name"))
        #expect(RecentRename.validate(typed: "x/y.png", old: "a.png", exists: taken) == .invalid("A name can't contain “/”"))
        #expect(RecentRename.validate(typed: "b.png", old: "a.png", exists: taken) == .invalid("“b.png” already exists"))
        #expect(RecentRename.validate(typed: "a.png", old: "a.png", exists: taken) == .unchanged)
        #expect(RecentRename.validate(typed: " c.png ", old: "a.png", exists: taken) == .ok("c.png"))
        #expect(RecentRename.validate(typed: "A.PNG", old: "a.png", exists: { _ in true }) == .ok("A.PNG"))   // case-only rename of itself
    }
}

@Suite("Recent Files footer")
struct RecentFooterTests {
    @Test func filterTypedSaysDownFirst() {
        let f = RecentList.filesFooter(marked: 0, verb: "Open", filterTyped: true)
        #expect(f == "⏎ Open   ↓ Space Mark   Tab Next tab")
        let g = RecentList.filesFooter(marked: 2, verb: "Open", filterTyped: false)
        #expect(g == "⏎ Open 2   Space Mark   Tab Next tab", "quiet footer (RAYCAST-UI-PRINCIPLES §1): no Look, Edit, Text, SCP, Esc clutter")
        #expect(RecentList.filesFooter(marked: 0, verb: "Attach", filterTyped: false).hasPrefix("⏎ Attach"))
    }
}


/// `PaletteModel.ctx.didSet`: the terminal's late context refresh (`ContextCapture.enrichTerminal`) must not move the
/// highlight. Both lists are built through `PaletteSections.tools` (the same path as `sections`), then `reselect` runs.
@Suite struct ContextRefreshFocusTests {
    func item(_ id: String) -> PaletteItem { PaletteItem(action: Action(id: id, title: id, run: "x"), entity: nil, score: 0) }
    var tools: [PaletteItem] { ToolRows.actions(for: .tools, rex: true).map { PaletteItem(action: $0, entity: nil, score: 0) } }
    func list(_ app: [String]) -> [PaletteItem] {
        PaletteSections.tools(tools, appItems: app.map(item), appName: "Terminal", query: "").flatMap(\.items)
    }
    // before the enrichment Terminal has fewer rows; after it a mark / ssh row appears in front
    var before: [PaletteItem] { list(["terminal-a", "terminal-b"]) }
    var after: [PaletteItem] { list(["terminal-new", "terminal-a", "terminal-b"]) }

    @Test func rowOneStaysOnCreateFile() {
        #expect(PaletteSections.reselect(0, previous: before, next: after) == 0)
        #expect(after[0].action.id == "tool-create-file")
    }
    @Test func theOldCalculationWouldHaveJumpedToTheTerminalRow() {
        // what the bug did: the old list was built from the app's rows alone, so index 0 was "terminal-a" and the new list moved the highlight to row 6
        let appOnly = PaletteSections.build(["terminal-a", "terminal-b"].map(item)).flatMap(\.items)
        #expect(PaletteSections.reselect(0, previous: appOnly, next: after) == 8)
        #expect(PaletteSections.reselect(0, previous: before, next: after) == 0, "the same path for both lists: no jump")
    }
    @Test func anAppRowKeepsItsHighlightWhereverItMoves() {
        let i = before.firstIndex { $0.action.id == "terminal-b" }!
        let j = PaletteSections.reselect(i, previous: before, next: after)
        #expect(after[j].action.id == "terminal-b" && j == i + 1)
    }
    @Test func aVanishedRowClampsToTheList() {
        #expect(PaletteSections.reselect(before.count - 1, previous: before, next: list([])) == 6)
        #expect(PaletteSections.reselect(0, previous: [], next: []) == 0)
    }

    @Test func lastPillDecodesAndRecords() {
        #expect(LastPill.pill(from: nil) == .tools)
        #expect(LastPill.pill(from: "nonsense") == .tools)
        for p in Pill.allCases { #expect(LastPill.pill(from: p.rawValue) == p) }
        #expect(LastPill.recorded(.recent, fromDrawer: false) == .recent)
        #expect(LastPill.recorded(.recent, fromDrawer: true) == nil, "the drawer's palette has no tabs")
    }

    @Test func hyperSOpensOnTheLastPillHyperSpaceAndOthersKeepTheirOwn() {
        #expect(PillKeys.press(.palette, open: false, current: .tools, last: .recent) == .open(.recent))
        #expect(PillKeys.press(.here, open: false, current: .tools, last: .screenshots) == .open(.tools), "Hyper+Space is always Tools")
        #expect(PillKeys.press(.here, open: false, current: .recent, last: .recent) == .open(.tools))
        #expect(PillKeys.press(.tools, open: false, current: .tools, last: .recent) == .open(.tools), "[hotkeys] tools is fixed")
        #expect(PillKeys.press(.recent, open: false, current: .tools, last: .screenshots) == .open(.recent), "[hotkeys] recent is fixed")
        #expect(PillKeys.press(.palette, open: false, current: .tools) == .open(.tools), "nothing run yet = Tools")
        // while open nothing changes: Hyper+S cycles, Hyper+Space goes to / closes on Tools
        #expect(PillKeys.press(.palette, open: true, current: .recent, last: .recent) == .switchTo(.screenshots))
        #expect(PillKeys.press(.here, open: true, current: .recent, last: .recent) == .switchTo(.tools))
        #expect(PillKeys.press(.here, open: true, current: .tools, last: .recent) == .close)
        #expect(HotkeySlot.palette.followsLastPill && !HotkeySlot.here.followsLastPill && !HotkeySlot.recent.followsLastPill && !HotkeySlot.tools.followsLastPill)
        // a fresh open: filter + selection 0 on that pill
        var s = PillState(); s.open(on: .recent)
        #expect(s.current == .recent && s.remembered(.recent) == PillState.Memory())
    }
}
