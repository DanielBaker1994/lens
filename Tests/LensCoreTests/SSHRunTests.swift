import Foundation
import Testing
@testable import LensCore

/// SSH to server…: ssh.ini `[run]` (typed after login) and `[ssh]` (extra options), the Then run box's memory,
/// and the herdr answers the typing waits on.
@Suite struct SSHRunTests {
    static let ini = """
    [hosts]
    mediaserver

    [rc]
    utm = vm.bashrc

    [pam]
    legacy-*

    [run]                                   # typed into each pane once the prompt shows
    prod*  = sudo -iu appsvc | tail -f /var/log/app.log   # per pane
    uat    = cd /srv/app; ls -la            # `;` is the shell's, not a comment
    pipe   = ps aux|grep ssh                # a|b stays a pipe
    quoted = "cd /tmp"
    both   = 'a' | 'b'
    empty  =
    *      = export A=b

    [ssh]                                   # extra options
    prod*  = -A -J bastion
    bad    = -A bastion
    quote  = -o "ProxyCommand=ssh -W %h:%p jump"
    *      = -o ServerAliveInterval=30

    [mediaserver]
    /srv/media
    """

    // MARK: parsing

    @Test func runAndSSHSectionsAreSettingsNeverServers() {
        let s = SSHServersINI.parse(Self.ini)
        #expect(s.hosts == ["mediaserver"], "[run] / [ssh] are settings, not servers")
        #expect(s.paths.keys.sorted() == ["mediaserver"])
        #expect(SSHServersINI.reservedSections.isSuperset(of: ["run", "ssh"]))
        #expect(s.rules.run.count == 7 && s.rules.ssh.count == 4)
    }

    @Test func runLinesFirstMatchWins() {
        let r = SSHRules.parse(Self.ini)
        #expect(r.runLine(for: "prod-web1") == "sudo -iu appsvc | tail -f /var/log/app.log")
        #expect(r.runLine(for: "uat") == "cd /srv/app; ls -la", "only ` #` starts a comment in [run]")
        #expect(r.runLine(for: "pipe") == "ps aux|grep ssh")
        #expect(r.runLine(for: "quoted") == "cd /tmp", "surrounding quotes stripped")
        #expect(r.runLine(for: "both") == "'a' | 'b'", "quotes that also appear inside stay")
        #expect(r.runLine(for: "empty") == "", "an empty line matches and types nothing")
        #expect(r.runLine(for: "other") == "export A=b", "split at the first `=`")
        #expect(SSHRules.parse("[rc]\nx = y").runLine(for: "x") == nil)
    }

    @Test func promptDefaultAndOverride() {
        #expect(SSHRules.parse(Self.ini).promptRegex == SSHRun.defaultPrompt)
        #expect(SSHRun.defaultPrompt == "[$#%>❯] ?$")
        let r = SSHRules.parse("[run]\nprompt = ❯ $\nutm = ls")
        #expect(r.promptRegex == "❯ $")
        #expect(r.run == [SSHRules.Line(patterns: "utm", value: "ls")], "prompt is a key, not a server")
        #expect(SSHRules.parse("[run]\nprompt = '[$#] $'").promptRegex == "[$#] $", "quotes stripped, `#` inside kept")
        #expect(SSHRules.parse("[run]\nprompt =").promptRegex == SSHRun.defaultPrompt, "empty = the default")
        #expect(SSHRules.parse("[pam]\nprompt = Password:").promptRegex == SSHRun.defaultPrompt, "[pam] prompt is sshpass's")
    }

    @Test func rcAndPamStillParseBesideRunAndSSH() {
        let r = SSHRules.parse(Self.ini)
        #expect(r.rcFile(for: "utm") == "vm.bashrc")
        #expect(r.isPAM("legacy-1"))
        #expect(SSHRules.parse("[rc]\nx = a.bashrc ; old").rcFile(for: "x") == "a.bashrc", "`;` still comments in [rc]")
    }

    // MARK: per-pane split

    @Test func oneCommandGoesToEveryPane() {
        #expect(SSHRun.commands("cd /srv/app", panes: 3) == ["cd /srv/app", "cd /srv/app", "cd /srv/app"])
    }

    @Test func pipeWithSpacesSplitsPerPane() {
        #expect(SSHRun.commands("sudo -iu appsvc | tail -f /var/log/app.log", panes: 2) == ["sudo -iu appsvc", "tail -f /var/log/app.log"])
        #expect(SSHRun.commands("a | b", panes: 4) == ["a", "b", nil, nil], "more panes than commands: the rest get nothing")
        #expect(SSHRun.commands("a | b | c", panes: 2) == ["a", "b"], "extra commands are dropped")
        #expect(SSHRun.commands("a\t|\tb", panes: 2) == ["a", "b"], "tabs count as spaces")
    }

    @Test func pipeWithoutSpacesStaysAPipe() {
        #expect(SSHRun.commands("ps aux|grep ssh", panes: 2) == ["ps aux|grep ssh", "ps aux|grep ssh"])
        #expect(SSHRun.commands("make || echo failed", panes: 1) == ["make || echo failed"], "`||` is the shell's")
        #expect(SSHRun.commands("a| b", panes: 1) == ["a| b"])
    }

    @Test func emptyPartsSkipAPane() {
        #expect(SSHRun.commands("| tail -f log", panes: 2) == [nil, "tail -f log"], "leading `| ` = pane 1 nothing")
        #expect(SSHRun.commands("a | | c", panes: 3) == ["a", nil, "c"])
        #expect(SSHRun.commands("", panes: 2) == [nil, nil], "an empty box types nothing")
        #expect(SSHRun.commands("   ", panes: 1) == [nil])
        #expect(SSHRun.commands("a", panes: 0) == [])
    }

    // MARK: the Then run box

    @Test func prefillIsTheLastTypedElseTheRunLine() {
        #expect(SSHRun.prefill(host: "prod-1", remembered: [:], configured: "cd /srv") == "cd /srv")
        #expect(SSHRun.prefill(host: "PROD-1", remembered: ["prod-1": "htop"], configured: "cd /srv") == "htop", "per server, case-insensitive")
        #expect(SSHRun.prefill(host: "prod-1", remembered: ["prod-1": ""], configured: "cd /srv") == "", "an emptied box stays empty")
        #expect(SSHRun.prefill(host: "x", remembered: [:], configured: nil) == "")
    }

    @Test func historyRemembersOnlyWhatDiffersFromRun() {
        var h = HistoryStore()
        h.recordSSHRun(host: "Prod-1", typed: "htop ", configured: "cd /srv")
        #expect(h.sshRun == ["prod-1": "htop"])
        h.recordSSHRun(host: "prod-1", typed: "cd /srv", configured: "cd /srv")
        #expect(h.sshRun.isEmpty, "back to the [run] line: forgotten, so ssh.ini edits show next time")
        h.recordSSHRun(host: "prod-1", typed: "", configured: "cd /srv")
        #expect(h.sshRun == ["prod-1": ""], "emptied on purpose: remembered empty")
        h.recordSSHRun(host: "nohost", typed: "", configured: nil)
        #expect(h.sshRun["nohost"] == nil, "empty and no [run]: nothing to remember")
        h.clearRecentHistory()
        #expect(h.sshRun.isEmpty, "Clear Recent History forgets it with the servers")
    }

    @Test func historyFileRoundTripsAndOldFilesLoad() throws {
        var h = HistoryStore()
        h.recordSSHRun(host: "utm", typed: "cd /tmp | echo hi", configured: nil)
        let back = try JSONDecoder().decode(HistoryStore.self, from: JSONEncoder().encode(h))
        #expect(back.sshRun == ["utm": "cd /tmp | echo hi"])
        let old = try JSONDecoder().decode(HistoryStore.self, from: Data(#"{"sshHosts":["a"]}"#.utf8))
        #expect(old.sshRun.isEmpty && old.sshHosts == ["a"])
    }

    // MARK: [ssh] flags

    @Test func splitsShellStyle() {
        #expect(SSHFlags.split("-A -J bastion") == ["-A", "-J", "bastion"])
        #expect(SSHFlags.split(#"-o "ProxyCommand=ssh -W %h:%p jump""#) == ["-o", "ProxyCommand=ssh -W %h:%p jump"])
        #expect(SSHFlags.split("-o 'A=b c'  -p\t2222") == ["-o", "A=b c", "-p", "2222"])
        #expect(SSHFlags.split(#"-o A\ B"#) == ["-o", "A B"])
        #expect(SSHFlags.split(#"-o "a\"b\n""#) == ["-o", "a\"b\\n"], "inside double quotes only \\\" \\\\ \\$ \\` escape")
        #expect(SSHFlags.split("-o ''") == ["-o", ""])
        #expect(SSHFlags.split("-o 'open") == nil)
        #expect(SSHFlags.split("") == [])
    }

    @Test func optionsAndTheirValuesPass() {
        for ok in ["-A -J bastion", "-o ServerAliveInterval=30", "-oServerAliveInterval=30", "-p2222 -4", "-Ao Foo=bar",
                   "-L 8080:localhost:80 -C", "-i ~/.ssh/k -l root", #"-o "ProxyCommand=ssh -W %h:%p jump""#] {
            #expect(SSHFlags.check(ok).problems.isEmpty, "\(ok)")
        }
    }

    @Test func aBareWordIsRefused() {
        #expect(SSHFlags.check("-A bastion").problems == ["`bastion` is not an option: ssh would take it as the server or a command"])
        #expect(SSHFlags.check("-A -- evil").problems.count == 2, "`--` and the word after it")
        #expect(SSHFlags.check("-J").problems == ["`-J` needs a value"])
        #expect(SSHFlags.check("-Z").problems == ["`-Z` (in `-Z`) is not an ssh option"])
        #expect(SSHFlags.check("-AZ").problems == ["`-Z` (in `-AZ`) is not an ssh option"])
        #expect(SSHFlags.check("-o 'x").problems == ["an unclosed quote in `-o 'x`"])
        #expect(SSHFlags.check("-").problems.count == 1)
    }

    @Test func sshFlagsForAServerFirstMatchRefusedWhole() {
        let r = SSHRules.parse(Self.ini)
        #expect(r.sshFlags(for: "prod-1")?.words == ["-A", "-J", "bastion"])
        #expect(r.sshFlags(for: "quote")?.words == ["-o", "ProxyCommand=ssh -W %h:%p jump"], "[ssh] keeps its quotes for the split")
        #expect(r.sshFlags(for: "other")?.words == ["-o", "ServerAliveInterval=30"])
        let bad = r.sshFlags(for: "bad")
        #expect(bad?.words == [] && bad?.problems.count == 1, "a refused line gives ssh nothing (not the next line either)")
        #expect(r.badSSHLines == ["bad: `bastion` is not an option: ssh would take it as the server or a command"])
        #expect(SSHRules.parse("[rc]\nx = y").sshFlags(for: "x") == nil)
    }

    // MARK: ssh's argv

    @Test func sshArgumentsPutFlagsBeforeTheHost() {
        let flags = ["-o", "ServerAliveInterval=30"]
        #expect(SSHSpace.sshArguments(host: "utm", rc: nil, pam: false, flags: flags) == ["-o", "ServerAliveInterval=30", "utm"])
        let rc = SSHSpace.sshArguments(host: "utm", rc: "PS1=x", pam: false, flags: flags)
        #expect(Array(rc.prefix(4)) == ["-o", "ServerAliveInterval=30", "-t", "utm"] && rc.count == 5)
        #expect(SSHSpace.rcFromRemoteCommand(rc[4]) == "PS1=x")
        let pam = SSHSpace.sshArguments(host: "legacy", rc: "PS1=x", pam: true, flags: ["-A"])
        #expect(pam == SSHSpace.passwordOptions + ["-A", "-t", "legacy", SSHSpace.remoteCommand(rc: "PS1=x")],
                "[pam] options first (ssh keeps the first -o), then [ssh], then the host")
        #expect(SSHSpace.sshArguments(host: "utm", rc: nil, pam: false) == ["utm"], "no flags: as before")
        let sp = SSHSpace.sshpassArguments(ssh: "/usr/bin/ssh", host: "legacy", rc: nil, prompt: "assword", flags: ["-A"])
        #expect(sp == ["-v", "-e", "-P", "assword", "/usr/bin/ssh"] + SSHSpace.passwordOptions + ["-A", "legacy"])
        #expect(SSHArgv.host(["ssh"] + SSHSpace.sshArguments(host: "utm", rc: nil, pam: false, flags: ["-J", "bastion", "-p", "2"])) == "utm",
                "a checked flag's value is never read as the host")
    }

    // MARK: herdr's answers

    @Test func foregroundIsSSHOnlyDuringTheLogin() {
        func info(_ procs: String) -> String { #"{"result":{"process_info":{"foreground_processes":[\#(procs)]}}}"# }
        #expect(!Herdr.foregroundIsSSH(info(#"{"argv":["-zsh"],"argv0":"zsh","name":"zsh"}"#)), "the local shell: never typed into")
        #expect(Herdr.foregroundIsSSH(info(#"{"argv":["ssh","-t","utm","exec bash"],"name":"ssh"}"#)))
        #expect(Herdr.foregroundIsSSH(info(#"{"argv":["/Applications/Lens.app/Contents/MacOS/Lens","ssh","utm-pam","--handoff","x"],"name":"Lens"},{"argv":["sshpass","-v"],"name":"sshpass"}"#)))
        #expect(Herdr.foregroundIsSSH(info(#"{"argv":["/x/Lens","ssh","utm"],"name":"Lens"}"#)), "Lens ssh before it execs ssh")
        #expect(!Herdr.foregroundIsSSH(info(#"{"argv":["/x/Lens","doctor"],"name":"Lens"}"#)))
        #expect(!Herdr.foregroundIsSSH("not json"))
    }

    @Test func waitOutputAnswers() {
        let ok = #"{"id":"cli:pane:wait-output","result":{"matched_line":"lensrc danielbaker ❯","pane_id":"w1:p1"}}"#
        #expect(Herdr.waitResult(status: 0, stdout: ok, stderr: "") == .matched("lensrc danielbaker ❯"))
        let timeout = #"{"error":{"code":"timeout","message":"timed out waiting for output match"},"id":"cli:pane:wait-output"}"#
        #expect(Herdr.waitResult(status: 1, stdout: "", stderr: timeout) == .timeout)
        #expect(Herdr.waitResult(status: 1, stdout: timeout, stderr: "") == .timeout)
        let bad = #"{"error":{"code":"invalid_regex","message":"regex parse error"}}"#
        #expect(Herdr.waitResult(status: 1, stdout: "", stderr: bad) == .failed("regex parse error"))
        #expect(Herdr.waitResult(status: 2, stdout: "", stderr: "boom") == .failed("boom"))
    }

    // MARK: Lens doctor

    @Test func doctorCountsRunAndSSHAndListsRefusedWords() {
        var r = DoctorReport(accessibility: true, ai: .init(usable: true, status: "ok", benchmark: nil), mdgenPath: "/m", herdrPath: "/h",
                             settings: .init(exists: true, actionCount: 1), dictionaryWords: 0,
                             ssh: .init(iniExists: true, iniHosts: 1, iniFolders: 0, sshConfigHosts: 0, runRules: 2, sshRules: 1),
                             hotkey: "hyper+space")
        var text = DoctorReport.formatText(r)
        #expect(text.contains("ok SSH spaces") && text.contains("2 [run] rule(s)") && text.contains("1 [ssh] rule(s)"))
        r.ssh.runPrompt = "❯ $"
        r.ssh.sshBad = ["bad: `bastion` is not an option: ssh would take it as the server or a command"]
        text = DoctorReport.formatText(r)
        #expect(text.contains("-- SSH spaces") && text.contains("(prompt ❯ $)") && text.contains("1 refused"))
        #expect(text.contains("[ssh] bad: `bastion` is not an option") && text.contains("(this line is not used)"))
    }
}
