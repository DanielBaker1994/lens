import CoreGraphics
import Foundation
import Testing
@testable import LensCore

@Suite struct SSHServersINITests {
    @Test func parsesHostsAndPerHostPaths() {
        let ini = SSHServersINI.parse("""
        # comment
        [hosts]
        mediaserver
        pve-226   # inline comment

        [mediaserver]
        /srv/media
        /root/scripts
        ; another comment
        /srv/media

        [pve-226]
        path = /etc/pve
        "/tmp/with space"

        [extra-box]
        ~/drop
        """)
        #expect(ini.hosts == ["mediaserver", "pve-226", "extra-box"])
        #expect(ini.paths["mediaserver"] == ["/srv/media", "/root/scripts"])
        #expect(ini.paths["pve-226"] == ["/etc/pve", "/tmp/with space"])
        #expect(ini.paths["extra-box"] == ["~/drop"])
    }

    @Test func templateHasNoActiveEntries() {
        let ini = SSHServersINI.parse(SSHServersINI.template)
        #expect(ini.hosts.isEmpty)
        #expect(ini.paths.isEmpty)
    }

    @Test func emptyAndJunkInputIsSafe() {
        #expect(SSHServersINI.parse("") == SSHServersINI())
        #expect(SSHServersINI.parse("orphan line\n[]\nx").hosts.isEmpty)
    }
}

@Suite struct SSHChoicesTests {
    @Test func hostsAreActiveThenConfiguredThenRecentThenConfigDeduplicated() {
        let hosts = SSHChoices.hosts(active: "pve-226", configured: ["mediaserver", "pve-226"],
                                     recent: ["pihole", "mediaserver"], sshConfig: ["a", "pihole", "b"])
        #expect(hosts == ["pve-226", "mediaserver", "pihole", "a", "b"])
    }

    @Test func hostsWithoutActiveOrConfig() {
        #expect(SSHChoices.hosts(active: nil, configured: [], recent: [], sshConfig: ["x"]) == ["x"])
        #expect(SSHChoices.hosts(active: "", configured: [" "], recent: [], sshConfig: []) == [])
    }

    @Test func dirsAreRecentThenConfiguredThenHome() {
        #expect(SSHChoices.dirs(recent: ["/tmp"], configured: ["/srv/media", "/tmp"]) == ["/tmp", "/srv/media", "~"])
        #expect(SSHChoices.dirs(recent: [], configured: []) == ["~"])
        #expect(SSHChoices.dirs(recent: ["~"], configured: ["/etc/pve"]) == ["~", "/etc/pve"])
    }
}

@Suite struct SSHArgvTests {
    @Test func findsHostPastOptions() {
        #expect(SSHArgv.host(["ssh", "mediaserver"]) == "mediaserver")
        #expect(SSHArgv.host(["/usr/bin/ssh", "-p", "2222", "-i", "~/.ssh/k", "root@pve-226"]) == "pve-226")
        #expect(SSHArgv.host(["ssh", "-t", "-o", "ServerAliveInterval=5", "pihole", "tmux", "a"]) == "pihole")
        #expect(SSHArgv.host(["ssh", "ssh://me@box:22"]) == "box")
        #expect(SSHArgv.host(["ssh", "-v"]) == nil)
        #expect(SSHArgv.host(["sshd", "x"]) == nil)
        #expect(SSHArgv.host(["claude"]) == nil)
    }
}

@Suite struct RexTests {
    @Test func focusedBlockIsTheActiveWindowsFocusedBlock() throws {
        let f = Rex.focusedBlock(try fixture("rex-session-inspect.json"))
        #expect(f?.session == "session:01a26a9e-fa41-7b9c-8cbe-cf6b8ffee4c0")
        #expect(f?.label == "probe1")
        #expect(f?.block == "block:01a26aa0-70e7-7c9a-938e-c43d5a5661aa")
        #expect(Rex.focusedBlock("unknown option: --json") == nil)
        #expect(Rex.focusedBlock(#"{"session_id":"s","active_window_id":"w2","windows":[{"window_id":"w1","focused_block_id":"b"}]}"#) == nil)
        let two = #"{"session_id":"s","label":"L","active_window_id":"w2","windows":[{"window_id":"w1","focused_block_id":"a"},{"window_id":"w2","focused_block_id":"b"}]}"#
        #expect(Rex.focusedBlock(two)?.block == "b", "the active window, not the first")
    }

    @Test func foregroundAndCwdFromProcess() throws {
        let sh = Rex.foreground(try fixture("rex-process-shell.json"))
        #expect(sh?.name == "zsh" && sh?.cwd == "/private/tmp" && sh?.pid == 57513)
        let ssh = Rex.foreground(try fixture("rex-process-ssh.json"))
        #expect(ssh?.name == "ssh" && ssh?.path == "/usr/bin/ssh" && ssh?.pid == 57749)
        #expect(Rex.foreground("not json") == nil)
    }

    @Test func sshHostFromTheForegroundCommandLine() throws {
        let ssh = try fixture("rex-process-ssh.json")
        let ps = try fixture("rex-ps-ssh.txt")
        #expect(Rex.sshHost(processJSON: ssh, args: ps) == "pihole")
        #expect(Rex.sshHost(processJSON: ssh, args: "/usr/bin/ssh -p 22 root@mediaserver") == "mediaserver")
        #expect(Rex.sshHost(processJSON: ssh, args: nil) == nil)
        #expect(Rex.sshHost(processJSON: try fixture("rex-process-shell.json"), args: "-zsh") == nil, "the local shell has no host")
    }

    @Test func appClientIsTheConnectedApp() {
        let json = #"{"clients":[{"client_id":"c1","info":{"kind":"cli"},"connection_state":"connected"},{"client_id":"c2","info":{"kind":"app"},"connection_state":"lost"},{"client_id":"c3","info":{"kind":"app"},"connection_state":"connected"}]}"#
        #expect(Rex.appClient(json) == "c3")
        #expect(Rex.appClient(#"{"clients":[]}"#) == nil)
    }

    @Test func windowTitleNamesTheSession() {
        let a = Rex.Candidate(session: "s1", label: "probe1", block: "b1")
        let b = Rex.Candidate(session: "s2", label: "Onboarding", block: "b2")
        let o = Rex.ordered([a, b], windowTitle: "Onboarding — Welcome")
        #expect(o.list == [b, a] && o.titled)
        let n = Rex.ordered([a, b], windowTitle: "Terminal")
        #expect(n.list == [a, b] && !n.titled)
        #expect(!Rex.ordered([a], windowTitle: nil).titled)
    }

    @Test func aBlankRexBlockIsNotTheTerminalInFront() {
        // Terminal.app in front, a blank Rex session "Onboarding" running beside it: its folder and paths must not leak in (audit 03)
        #expect(!Rex.isFrontBlock(recentText: "  \n", onScreen: true, titledFirst: false, candidates: 3))
        #expect(!Rex.isFrontBlock(recentText: "", onScreen: nil, titledFirst: false, candidates: 1))
        #expect(Rex.isFrontBlock(recentText: "", onScreen: true, titledFirst: true, candidates: 3))      // Rex.app's title names it
        #expect(Rex.isFrontBlock(recentText: "ls\nfile", onScreen: true, titledFirst: false, candidates: 3))
        #expect(!Rex.isFrontBlock(recentText: "ls\nfile", onScreen: false, titledFirst: true, candidates: 3))
        #expect(Rex.isFrontBlock(recentText: "ls", onScreen: nil, titledFirst: false, candidates: 1))   // no screen text, one session
        #expect(!Rex.isFrontBlock(recentText: "ls", onScreen: nil, titledFirst: false, candidates: 2))
    }

    @Test func rexIsATerminal() {
        #expect(DefaultActions.terminalIDs.contains(Rex.bundleID))
        #expect(Rex.bundleID == "com.superlogical.rex")
    }
}

@Suite struct RexSessionPickerTests {
    static let ls = #"{"sessions":[{"session_id":"session:1","label":"selftest"},{"session_id":"session:2","label":"prod"},{"session_id":"session:3","label":"selftest"}]}"#

    @Test func sessionsGiveLabelsAndIDsForTheOpenSessionCheck() {
        let all = Rex.sessions(Self.ls)
        #expect(all.map(\.label) == ["selftest", "prod", "selftest"])
        #expect(Rex.sessionIDs(labelled: "selftest", in: Self.ls) == ["session:1", "session:3"], "⌘⏎ replaces every session of that name")
        #expect(Rex.sessionIDs(labelled: "SELFTEST", in: Self.ls).isEmpty, "labels are case-sensitive, as Rex shows them")
    }

    @Test func focusedBlockNeedsAnActiveWindowWithAFocusedBlock() {
        let ok = #"{"session_id":"session:2","label":"prod","active_window_id":"w1","windows":[{"window_id":"w1","focused_block_id":"block:9"}]}"#
        #expect(Rex.focusedBlock(ok)?.block == "block:9" && Rex.focusedBlock(ok)?.label == "prod")
        let none = #"{"session_id":"session:2","label":"x","active_window_id":"w1","windows":[{"window_id":"w1"}]}"#
        #expect(Rex.focusedBlock(none) == nil, "a session without a focused block is not offered in Pane Shot's picker")
    }
}

@Suite struct TerminalTextTests {
    @Test func promptFolderFormats() {
        #expect(TerminalText.promptFolder("me@mac:~/src/lens$ ls") == "~/src/lens")
        #expect(TerminalText.promptFolder("root@mediaserver:/srv/media# ") == "/srv/media")
        #expect(TerminalText.promptFolder("[me@box ~/proj]$ make") == "~/proj")
        #expect(TerminalText.promptFolder("~/src/lens ❯ cat CLAUDE.md") == "~/src/lens")
        // starship-style: folder line, prompt symbol on the next line
        #expect(TerminalText.promptFolder("~/.dotfiles   main [!?]", next: "(INS) ❌ 1 ❯") == "~/.dotfiles")
        #expect(TerminalText.promptFolder("~/.dotfiles   main [!?]", next: "some output") == nil)
        #expect(TerminalText.promptFolder("/usr/bin/env is a path in output") == nil)
        #expect(TerminalText.promptFolder("hello world") == nil)
    }

    @Test func expandHome() {
        #expect(TerminalText.expand("~/src/lens/", home: "/Users/me") == "/Users/me/src/lens")
        #expect(TerminalText.expand("~", home: "/Users/me") == "/Users/me")
        #expect(TerminalText.expand("/", home: "/Users/me") == "/")
    }

    @Test func paneSegmentPicksTheSplitUnderTheColumn() {
        let row = "  sidebar  ││left pane CLAUDE.md      ││right /etc/hosts    ▕│"
        let leftCol = (row as NSString).range(of: "CLAUDE").location
        let rightCol = (row as NSString).range(of: "/etc").location
        #expect(TerminalText.paneSegment(row, column: leftCol) == "left pane CLAUDE.md")
        #expect(TerminalText.paneSegment(row, column: rightCol) == "right /etc/hosts")
        #expect(TerminalText.paneSegment("no borders here", column: 3) == "no borders here")
        #expect(TerminalText.splitPanes("a │ b\nc").sorted() == ["a", "b", "c"])
    }

    @Test func wordAtColumn() {
        let line = "open '/Users/me/a b.md' and CLAUDE.md, ok"
        #expect(TerminalText.word(in: line, at: (line as NSString).range(of: "CLAUDE").location + 2) == "CLAUDE.md")
        #expect(TerminalText.word(in: line, at: 4) == nil)
        #expect(TerminalText.word(in: "x", at: 9) == nil)
    }

    @Test func cellFromFrame() {
        let text = "0123456789\nabcdefghij\nklmnopqrst\n"
        let frame = CGRect(x: 100, y: 200, width: 100, height: 30)   // 3 rows of 10 px, 10 cols of 10 px
        #expect(TerminalText.cell(text: text, frame: frame, point: CGPoint(x: 135, y: 215))! == (1, 3))
        #expect(TerminalText.cell(text: text, frame: frame, point: CGPoint(x: 199, y: 229))! == (2, 9))
        #expect(TerminalText.cell(text: text, frame: frame, point: CGPoint(x: 50, y: 215)) == nil)
    }

    @Test func looksLikeFile() {
        #expect(TerminalText.looksLikeFile("/srv/notes.md"))
        #expect(TerminalText.looksLikeFile("~/.bashrc"))
        #expect(TerminalText.looksLikeFile("docs/a.txt"))
        #expect(!TerminalText.looksLikeFile("/x/e.g"))
        #expect(!TerminalText.looksLikeFile("/x/1.2.3"))
        #expect(!TerminalText.looksLikeFile("/x/README"))
    }

    @Test func recentPathsNewestFirstResolvedAgainstPromptFolder() {
        let home = "/Users/me"
        let exists: Set<String> = ["/Users/me/src/lens/CLAUDE.md", "/Users/me/src/lens/docs/SHOWCASE.md",
                                   "/Users/me/.dotfiles/setup.sh", "/etc/hosts", "/Users/me/src/lens"]
        let text = """
        ~/.dotfiles   main
        ❯ ./setup.sh check
        ok
        ~/src/lens   main
        ❯ cat CLAUDE.md
        # Lens
        see docs/SHOWCASE.md and /etc/hosts and missing.md
        ~/src/lens   main
        ❯
        """
        let got = TerminalText.recentPaths(text, cwd: nil, home: home, limit: 5, fileExists: exists.contains)
        #expect(got == ["/etc/hosts", "/Users/me/src/lens/docs/SHOWCASE.md", "/Users/me/src/lens/CLAUDE.md", "/Users/me/.dotfiles/setup.sh"])
        #expect(TerminalText.recentPaths(text, cwd: nil, home: home, limit: 2, fileExists: exists.contains).count == 2)
    }

    @Test func recentPathsFallBackToCwdAndRemoteKeepsAbsoluteOnly() {
        let exists: Set<String> = ["/Users/me/proj/a.txt"]
        #expect(TerminalText.recentPaths("cat a.txt\n", cwd: "/Users/me/proj", home: "/Users/me", fileExists: exists.contains)
                == ["/Users/me/proj/a.txt"])
        let remote = "root@mediaserver:/srv# ls\nfilm.mkv\nlog at /var/log/syslog\n"
        #expect(TerminalText.recentPaths(remote, cwd: nil, remote: true, fileExists: { _ in false }) == ["/var/log/syslog"])
    }
}

@Suite struct TerminalContextTests {
    func ghostty() -> AppContext {
        var c = AppContext()
        c.bundleID = "com.mitchellh.ghostty"
        c.appName = "Ghostty"
        return c
    }

    @Test func relativeNameUnderMouseResolvesAgainstPromptWithoutRex() {
        var c = ghostty()
        c.underMouse = "CLAUDE.md"
        c.terminalRecent = "~/src/lens   main\n❯ ls\nCLAUDE.md  README.md\n~/src/lens   main\n❯ "
        c.refreshEntities(home: "/Users/me", fileExists: { $0 == "/Users/me/src/lens/CLAUDE.md" })
        #expect(c.entities.first == Entity(.path, "/Users/me/src/lens/CLAUDE.md"))
    }

    @Test func rexCwdWinsOverPrompt() {
        var c = ghostty()
        c.underMouse = "a.md"
        c.terminalCwd = "/Users/me/other"
        c.terminalRecent = "~/src/lens ❯ ls"
        c.refreshEntities(home: "/Users/me", fileExists: { $0 == "/Users/me/other/a.md" })
        #expect(c.entities == [Entity(.path, "/Users/me/other/a.md")])
    }

    @Test func absolutePathUnderMouseAndRecentOutput() {
        var c = ghostty()
        c.underMouse = "/Users/me/src/lens/CLAUDE.md"
        c.terminalRecent = "❯ ls /Users/me/x.pdf\n"
        c.refreshEntities(home: "/Users/me", fileExists: { _ in true })
        #expect(c.entities.map(\.value) == ["/Users/me/src/lens/CLAUDE.md", "/Users/me/x.pdf"])
    }

    @Test func sshPaneResolvesRemotelyAndOffersDownloadOnly() {
        var c = ghostty()
        c.terminalSSHHost = "mediaserver"
        c.terminalCwd = "/Users/me"                 // ssh's local folder: must not be used
        c.underMouse = "notes.md"
        c.terminalRecent = "root@mediaserver:/srv/media# ls\nnotes.md\nroot@mediaserver:/srv/media# "
        c.refreshEntities(home: "/Users/me", fileExists: { _ in true })
        #expect(c.entities.first == Entity(.path, "/srv/media/notes.md"))
        let items = ActionMatcher.items(ActionConfig.load(user: nil).actions, for: c, fileExists: { _ in true })
        #expect(!items.contains { SSHRows.isRow(id: $0.action.id) }, "server rows live in the SSH tab, not in Here")
        #expect(c.capabilities.contains(AppContext.downloadCapability))   // the download line starts at this folder's listing
    }

    @Test func localPaneOffersUploadForExistingFile() {
        var c = ghostty()
        c.underMouse = "/Users/me/src/lens/CLAUDE.md"
        c.terminalRecent = "~/src/lens ❯ ls\nCLAUDE.md"
        c.refreshEntities(home: "/Users/me", fileExists: { $0 == "/Users/me/src/lens/CLAUDE.md" }, isFolder: { _ in false })
        let items = ActionMatcher.items(ActionConfig.load(user: nil).actions, for: c, fileExists: { $0 == "/Users/me/src/lens/CLAUDE.md" })
        #expect(!items.contains { SSHRows.isRow(id: $0.action.id) }, "server rows live in the SSH tab, not in Here")
        #expect(!c.capabilities.contains(AppContext.downloadCapability))   // a local pane, no server folders known yet
    }
}
