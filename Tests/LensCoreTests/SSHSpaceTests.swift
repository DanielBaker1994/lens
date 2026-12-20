import Foundation
import Testing
@testable import LensCore

/// SSH to server…: ssh.ini `[rc]` / `[pam]`, host globs, pane split ratios, the remote command, the password handoff.
@Suite struct SSHRulesTests {
    static let ini = """
    [hosts]
    mediaserver

    [rc]
    prod*    = prod.bashrc      # files in ~/external/lens/rc/
    uat dev  = work.bashrc
    !legacy-db legacy-* = "legacy.bashrc"
    *        = default.bashrc

    [pam]
    legacy-* bastion
    prompt = Password:

    [mediaserver]
    /srv/media
    """

    @Test func rcAndPamSectionsAreNeverHosts() {
        let s = SSHServersINI.parse(Self.ini)
        #expect(s.hosts == ["mediaserver"], "[rc] / [pam] are settings, not servers")
        #expect(s.paths.keys.sorted() == ["mediaserver"])
        #expect(s.rules.rc.count == 4)
        #expect(s.rules.pam == ["legacy-* bastion"])
        #expect(s.rules.pamPrompt == "Password:" && s.rules.prompt == "Password:")
    }

    @Test func firstMatchingRcLineWins() {
        let r = SSHRules.parse(Self.ini)
        #expect(r.rcFile(for: "prod-web1") == "prod.bashrc")
        #expect(r.rcFile(for: "PROD") == "prod.bashrc", "case-insensitive, as ssh_config")
        #expect(r.rcFile(for: "dev") == "work.bashrc")
        #expect(r.rcFile(for: "uat") == "work.bashrc")
        #expect(r.rcFile(for: "legacy-app") == "legacy.bashrc", "quotes stripped")
        #expect(r.rcFile(for: "legacy-db") == "default.bashrc", "a negated pattern skips the line")
        #expect(r.rcFile(for: "deve") == "default.bashrc", "whole-name match only")
        #expect(r.rcFile(for: "root@prod-2") == "prod.bashrc", "user@server: the server decides")
        #expect(SSHRules.parse("[rc]\nprod = p.bashrc").rcFile(for: "other") == nil, "no match: plain ssh")
    }

    @Test func pamHostsMatchTheirPatterns() {
        let r = SSHRules.parse(Self.ini)
        #expect(r.isPAM("legacy-db") && r.isPAM("bastion") && r.isPAM("me@bastion"))
        #expect(!r.isPAM("prod") && !r.isPAM("") && !r.isPAM("bastion2"))
        #expect(SSHRules.parse("[pam]\nx").prompt == "assword", "sshpass's default prompt")
    }

    @Test func globs() {
        #expect(SSHHostPattern.glob("p?od*", "prod-1"))
        #expect(SSHHostPattern.glob("*", ""))
        #expect(!SSHHostPattern.glob("a*b", "acd"))
        #expect(SSHHostPattern.glob("*.example.com", "db.example.com"))
        #expect(SSHHostPattern.matches("a, b", host: "b"))
        #expect(!SSHHostPattern.matches("* !b", host: "b"))
    }
}

@Suite struct SSHSpaceTests {
    @Test func panesBox() {
        #expect(SSHSpace.panes("") == 2 && SSHSpace.panes("  ") == 2)
        #expect(SSHSpace.panes("1") == 1 && SSHSpace.panes("8") == 8)
        #expect(SSHSpace.panes("0") == nil && SSHSpace.panes("9") == nil && SSHSpace.panes("two") == nil)
    }

    /// Splitting the bottom block each time, the new one taking (rows left − 1)/(rows left) percent, gives equal rows.
    @Test func splitPercentsMakeEqualRows() {
        #expect(Rex.splitPercents(1).isEmpty)
        #expect(Rex.splitPercents(2) == [50])
        #expect(Rex.splitPercents(3) == [67, 50])
        for n in 2...SSHSpace.maxPanes {
            let percents = Rex.splitPercents(n)
            #expect(percents.count == n - 1)
            var rows: [Double] = [1.0]
            for p in percents {   // split the last (bottom) block: the new one below gets p percent of it
                let last = rows.removeLast()
                rows += [last * (1 - Double(p) / 100), last * Double(p) / 100]
            }
            #expect(rows.count == n)
            for h in rows { #expect(abs(h - 1.0 / Double(n)) < 0.012, "\(n) blocks: \(rows)") }   // whole percents: within 1.2 %
        }
    }

    @Test func hostsAreOneSafeWord() {
        for ok in ["utm", "prod-web.example.com", "root@10.0.0.1", "fe80::1%en0", "[::1]", "a_b+c"] { #expect(SSHSpace.isValidHost(ok), "\(ok)") }
        for bad in ["", "-oProxyCommand=x", "a b", "a;b", "a'b", "$(x)", "a`b", "é", "a\nb"] { #expect(!SSHSpace.isValidHost(bad), "\(bad)") }
    }

    /// The rc file reaches the server whatever it holds: base64 has no characters a shell or ssh would touch.
    @Test func remoteCommandRoundTripsAnyRcFile() {
        let rc = """
        export PS1='\\u@\\h:\\w$ '   # "quoted" `ticks` $HOME !history \\back\\slash
        alias ll='ls -la'; echo "it's $((1+1))" ! ' " \\ ` # spaces   and	tabs
        printf '%s\\n' "ünïcödé ✓"
        """
        let cmd = SSHSpace.remoteCommand(rc: rc)
        #expect(cmd.hasPrefix("exec bash --rcfile <(echo ") && cmd.hasSuffix(" | base64 -d) -i"))
        let b64 = cmd.dropFirst("exec bash --rcfile <(echo ".count).prefix { $0 != " " }
        #expect(b64.allSatisfy { $0.isLetter || $0.isNumber || "+/=".contains($0) }, "only base64 characters reach the shell")
        #expect(SSHSpace.rcFromRemoteCommand(cmd) == rc)
        #expect(SSHSpace.sshArguments(host: "prod", rc: rc, pam: false) == ["-t", "prod", cmd])
        #expect(SSHSpace.sshArguments(host: "prod", rc: nil, pam: false) == ["prod"])
        #expect(SSHSpace.sshArguments(host: "old", rc: nil, pam: true)
                == ["-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=keyboard-interactive,password", "old"])
        #expect(SSHSpace.sshpassArguments(ssh: "/usr/bin/ssh", host: "old", rc: nil, prompt: "assword")
                == ["-v", "-e", "-P", "assword", "/usr/bin/ssh", "-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=keyboard-interactive,password", "old"])
    }

    @Test func paneCommandNeverHoldsThePassword() {
        let c = SSHSpace.paneCommand(lens: "/Applications/Lens 2.app/Contents/MacOS/Lens", host: "utm", handoff: "123-abcd")
        #expect(c == "'/Applications/Lens 2.app/Contents/MacOS/Lens' ssh 'utm' --handoff '123-abcd'")
        #expect(SSHSpace.paneCommand(lens: "/x/Lens", host: "utm", handoff: nil) == "'/x/Lens' ssh 'utm'")
    }

    @Test func readsRexJSON() throws {
        let ls = try fixture("rex-ls.json")
        #expect(Rex.sessions(ls).map(\.label) == ["probe1", "Onboarding"])
        #expect(Rex.sessionIDs(labelled: "probe1", in: ls) == ["session:01a26a9e-fa41-7b9c-8cbe-cf6b8ffee4c0"])
        #expect(Rex.sessionIDs(labelled: "x", in: "not json").isEmpty)
        let created = Rex.created(try fixture("rex-new.json"))
        #expect(created?.session == "session:01a26a9e-fa41-7b9c-8cbe-cf6b8ffee4c0")
        #expect(created?.window == "window:01a26a9e-fa76-76a3-b510-5a11f9a835fb")
        #expect(created?.block == "block:01a26a9e-fa42-709c-b50e-d6e917c66ee6")
        #expect(Rex.newBlock(try fixture("rex-split.json")) == "block:01a26aa0-70e7-7c9a-938e-c43d5a5661aa")
        #expect(Rex.newBlock("not json") == nil)
    }
}

@Suite struct SSHPassMonitorTests {
    @Test func swallowsItsOwnLinesAndPassesTheRest() {
        var m = SSHPassMonitor()
        var ev = m.feed("SSHPASS: searching for password prompt using match \"assword\"\nSSHPASS: read: me@h password: \n")
        #expect(ev.isEmpty)
        ev = m.feed("SSHPASS: detected prompt. Sending password.\nSSHPASS: read: \r\n")
        #expect(ev == [.sentPassword])
        ev = m.feed("Connection to h closed.\n")
        #expect(ev == [.output("Connection to h closed.\n")])
        #expect(m.feed("partial") == [.output("partial")], "ssh's text without a newline is not held back")
    }

    @Test func anExtraPromptAfterThePasswordMeansOTP() {
        var m = SSHPassMonitor()
        _ = m.feed("SSHPASS: detected prompt. Sending password.\n")
        #expect(m.feed("SSHPASS: read: Verification code: \n") == [.extraPrompt])
    }

    @Test func thePasswordPromptAgainIsAWrongPasswordNotAnOTP() {
        var m = SSHPassMonitor(prompt: "assword")
        _ = m.feed("SSHPASS: detected prompt. Sending password.\n")
        #expect(m.feed("SSHPASS: read: me@h's password: \n").isEmpty, "sshpass exits 5 by itself")
    }

    @Test func anEchoedPasswordIsNeverAPrompt() {
        let secret = "p@ss: w0rd?"
        var m = SSHPassMonitor(isSecret: { $0 == secret })
        _ = m.feed("SSHPASS: detected prompt. Sending password.\n")
        #expect(m.feed("SSHPASS: read: \(secret)\n").isEmpty)
    }

    @Test func promptsBeforeThePasswordAreSshpasssBusiness() {
        var m = SSHPassMonitor()
        #expect(m.feed("SSHPASS: read: The authenticity of host 'x' can't be established.\n").isEmpty)
        #expect(!m.passwordSent)
    }

    @Test func splitChunksStillParse() {
        var m = SSHPassMonitor()
        #expect(m.feed("SSH").isEmpty)
        #expect(m.feed("PASS: detected prompt. Sending password.\n") == [.sentPassword])
    }
}

@Suite struct PasswordHandoffTests {
    static let nasty = "p@ss w0rd $HOME !! ' \" \\ ` # ; & | < > ünï ✓"

    @Test func eachIDWorksForExactlyItsUses() {
        let store = HandoffStore(tag: "42")
        let id = store.issue(Array(Self.nasty.utf8), uses: 2)
        #expect(id.hasPrefix("42-") && id.count == 3 + 32)
        #expect(store.take(id).map { String(decoding: $0, as: UTF8.self) } == Self.nasty)
        #expect(store.remaining(id) == 1)
        #expect(store.take(id) != nil)
        #expect(store.take(id) == nil, "used up")
        #expect(store.isEmpty)
        #expect(store.take("42-unknown") == nil)
    }

    @Test func expiresAfterTheTTL() {
        let store = HandoffStore(tag: "7")
        let t0 = Date()
        let id = store.issue([1, 2, 3], uses: 3, ttl: 60, now: t0)
        #expect(store.take(id, now: t0.addingTimeInterval(59)) == [1, 2, 3])
        #expect(store.take(id, now: t0.addingTimeInterval(61)) == nil)
        #expect(store.remaining(id) == 0)
    }

    @Test func zeroOverwrites() {
        var b: [UInt8] = [9, 9, 9]
        HandoffStore.zero(&b)
        #expect(b == [0, 0, 0])
    }

    /// A real round trip over the unix socket: every byte of a password full of shell characters arrives as typed.
    @Test func socketRoundTrip() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lh-\(UInt32.random(in: 0...UInt32.max))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HandoffStore(tag: "\(Int.random(in: 10000...99999))")
        let server = try HandoffServer(store: store, folder: dir)
        server.start()
        defer { server.stop() }
        var mode = stat()
        stat(dir.path, &mode)
        #expect(mode.st_mode & 0o777 == 0o700, "the socket folder is 0700")
        let id = store.issue(Array(Self.nasty.utf8), uses: 2)
        #expect(HandoffServer.fetch(id, folder: dir).map { String(decoding: $0, as: UTF8.self) } == Self.nasty)
        #expect(HandoffServer.fetch(id, folder: dir) != nil)
        #expect(HandoffServer.fetch(id, folder: dir) == nil, "two uses only")
        #expect(HandoffServer.fetch("x-1", folder: dir) == nil)
        #expect(HandoffServer.fetch("\(store.tag)-nope", folder: dir) == nil)
    }
}

@Suite struct SSHCompletionTests {
    @Test func prefixFirstThenContainsInGivenOrder() {
        let all = ["prod-web", "utm", "utm-pam", "my-utm", "dev"]
        #expect(SSHChoices.complete(all, typed: "") == Array(all.prefix(6)))
        #expect(SSHChoices.complete(all, typed: "UT") == ["utm", "utm-pam", "my-utm"])
        #expect(SSHChoices.complete(all, typed: "pwb") == ["prod-web"], "fuzzy fzf-style subsequence match")
        #expect(SSHChoices.complete(all, typed: "zzz").isEmpty)
        #expect(SSHChoices.complete(all, typed: "", limit: 2) == ["prod-web", "utm"])
    }
}

@Suite struct PasswordPasteAndRoundTripTests {
    static let awkward = "  $HOME `id` \"q\" 'q' \\ ! % ; & | < > * ? { } ~ # \u{20}\u{20} é ü 日本 end  "

    @Test func cleanStripsOneTrailingLineBreakOnly() {
        #expect(PasswordPaste.clean("abc") == "abc")
        #expect(PasswordPaste.clean("abc\n") == "abc")
        #expect(PasswordPaste.clean("abc\r\n") == "abc")
        #expect(PasswordPaste.clean("abc\r") == "abc")
        #expect(PasswordPaste.clean("abc\n\n") == "abc\n")
        #expect(PasswordPaste.clean("abc \n") == "abc ")
        #expect(PasswordPaste.clean("abc ") == "abc ")
        #expect(PasswordPaste.clean("") == "")
    }

    @Test func awkwardPasswordIsByteExactOverTheSocket() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lh-\(UInt32.random(in: 0...UInt32.max))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HandoffStore(tag: "\(Int.random(in: 10000...99999))")
        let server = try HandoffServer(store: store, folder: dir)
        server.start()
        defer { server.stop() }
        let bytes = Array(Self.awkward.utf8)
        let id = store.issue(bytes, uses: 1)
        #expect(HandoffServer.fetch(id, folder: dir) == bytes)
    }

    @Test func sshpassArgumentsNeverCarryThePassword() {
        let a = SSHSpace.sshpassArguments(ssh: "/usr/bin/ssh", host: "utm-nopam", rc: nil, prompt: "assword")
        #expect(a.contains("-e") && !a.contains("-p"))
        #expect(!a.joined(separator: " ").contains("HOME") && !a.joined(separator: " ").contains("日本"))
    }
}
