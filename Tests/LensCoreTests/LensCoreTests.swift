import Testing
import Foundation

@testable import LensCore

struct EntityTests {
    @Test func findsPathJiraUrlEmail() {
        let e = Entities.detect("See /Users/me/report.pdf, PAY-1234 and https://x.io/a?b=1. Mail bob@corp.com")
        #expect(e == [
            Entity(.path, "/Users/me/report.pdf"), Entity(.jira, "PAY-1234"),
            Entity(.url, "https://x.io/a?b=1"), Entity(.email, "bob@corp.com"),
        ])
    }

    @Test func pathInsideUrlIsNotAPath() {
        #expect(Entities.detect("https://host/a/b/c") == [Entity(.url, "https://host/a/b/c")])
    }

    @Test func tildeAndUnc() {
        let e = Entities.detect(#"open ~/notes/a.md or \\fs01\share\Q3\plan.xlsx"#)
        #expect(e == [Entity(.path, "~/notes/a.md"), Entity(.path, #"\\fs01\share\Q3\plan.xlsx"#)])
        #expect(e[1].target == "smb://fs01/share/Q3/plan.xlsx")
    }

    @Test func notJiraOrPaths() {
        #expect(Entities.detect("UTF-8 and SHA-256, and/or 1/2").isEmpty)
    }
}

struct TOMLTests {
    @Test func parsesTablesArraysAndEscapes() throws {
        let doc = try MiniTOML.parse(#"""
        hotkey = "hyper+space"  # comment
        ocr = true
        [[action]]
        id = 'a'
        apps = [
          "x", # one
          "y",
        ]
        run = "echo \"hi\"\n"
        ok_exit = [0, 4]
        """#)
        #expect(doc.top["hotkey"]?.string == "hyper+space")
        #expect(doc.top["ocr"]?.bool == true)
        let a = try #require(doc.tables["action"]?.first)
        #expect(a["apps"]?.strings == ["x", "y"])
        #expect(a["run"]?.string == "echo \"hi\"\n")
        #expect(a["ok_exit"]?.ints == [0, 4])
    }

    @Test func reportsLine() {
        #expect(throws: TOMLError.self) { try MiniTOML.parse("a = 1\nb = nope") }
    }

    @Test func defaultsParseCleanly() {
        let l = ActionConfig.load(user: nil)
        #expect(l.errors.isEmpty)
        #expect(l.actions.contains { $0.id == "polish-email" })
    }

    @Test func userOverridesAndDisables() {
        let l = ActionConfig.load(user: """
        jira_url = "https://j"
        [[action]]
        id = "path-quicklook"
        title = "x"
        enabled = false
        [[action]]
        id = "mine"
        title = "Mine"
        run = "echo"
        """)
        #expect(l.errors.isEmpty)
        #expect(!l.actions.contains { $0.id == "path-quicklook" })
        #expect(l.actions.last?.id == "mine")
        #expect(l.settings["jira_url"]?.string == "https://j")
    }
}

struct MatcherTests {
    let actions = ActionConfig.load(user: nil).actions

    func ctx(_ f: (inout AppContext) -> Void) -> AppContext {
        var c = AppContext()
        f(&c)
        c.refreshEntities()
        return c
    }

    @Test func outlookWebShowsPolishFirst() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://outlook.live.com/mail/0/"; $0.focusedEditable = true; $0.focusedRole = "AXTextArea"; $0.selectionReliable = true }
        let items = ActionMatcher.items(actions, for: c)
        #expect(items.first?.action.id == "polish-email")
        #expect(!items.contains { $0.action.id == "polish-selection" })   // nothing selected, and AX says so
    }

    @Test func otherSiteHidesPolishEmail() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://news.ycombinator.com" }
        #expect(!ActionMatcher.items(actions, for: c).contains { $0.action.id == "polish-email" })
    }

    @Test func webexFileCardOffersDownloadFirst() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark"; $0.nearbyButtons = ["Download"]; $0.capabilities = ["webex"] }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["press-download", "webex-files", "webex-attach", "webex-polish"])
    }

    @Test func terminalGetsServersOnly() {
        let c = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.focusedEditable = true; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["ssh", "scp-down"])
    }

    @Test func webexNotConnected() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark" }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["webex-polish", "webex-connect"])
    }

    @Test func terminalPathOffersCopyAndWebexAttach() {
        let c = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.capabilities = ["webex"]; $0.selection = "~/reports/q3.pdf"; $0.selectionReliable = true }
        let ids = ActionMatcher.items(actions, for: c).map(\.action.id)
        #expect(ids.contains("path-copy") && ids.contains("path-webex"))
    }

    @Test func sshHostsFollowIncludes() {
        let files = ["/h/.ssh/extra": "Host pve pve-226\n  HostName 10.0.0.2\nHost *.lan\n"]
        let hosts = SSHHosts.list(configText: "Include ~/.ssh/extra\nHost github.com\nHost box\n  Port 22\nHost *\n",
                                  home: "/h", read: { files[$0] })
        #expect(hosts == ["pve", "pve-226", "github.com", "box"])
    }

    @Test func pathUnderMouseGetsPathActions() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark"; $0.underMouse = "logs are in /var/log/app/x.log ok" }
        let items = ActionMatcher.items(actions, for: c)
        #expect(items.first?.action.id == "path-open")
        #expect(items.first?.title == "Open /var/log/app/x.log")
    }



    @Test func nothingGenericInAnEmail() {
        // Outlook Web compose, nothing selected, nothing under the mouse: only email actions
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://outlook.live.com/mail/0/"; $0.focusedEditable = true; $0.focusedRole = "AXTextArea"; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["polish-email", "fix-grammar-email", "chrome-tabs"])
    }

    @Test func searchBoxIsNotWriting() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://www.google.com/search?q=x"; $0.focusedEditable = true; $0.focusedRole = "AXComboBox"; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["chrome-tabs"])
    }

    @Test func plainPageShowsOnlyTheTabSwitcher() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://news.ycombinator.com"; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["chrome-tabs"])
    }


    @Test func finderGetsFileActions() {
        let c = ctx { $0.bundleID = "com.apple.finder" }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id).contains("finder-scp"))
    }

}

struct TemplateTests {
    @Test func quotesValues() {
        #expect(Template.expand("open {target} {nope}", ["target": "/a b/it's"]) == #"open '/a b/it'\''s' {nope}"#)
    }

    @Test func hotkeys() throws {
        let (code, mods) = try HotkeySpec.parse("hyper+space")
        #expect(code == 49)
        #expect(mods == HotkeySpec.cmd | HotkeySpec.ctrl | HotkeySpec.opt | HotkeySpec.shift)
        #expect(throws: HotkeySpec.ParseError.self) { try HotkeySpec.parse("space") }
    }
}

struct FrontmatterTests {
    @Test func splitsSubject() {
        let (m, b) = Frontmatter.split("---\nsubject: \"Hi\"\n---\n\nHello\n")
        #expect(m == "subject: \"Hi\"")
        #expect(b == "Hello\n")
    }

    @Test func leavesPlainText() {
        #expect(Frontmatter.split("Hello --- there").meta == nil)
    }
}

struct EmailSplitTests {
    @Test func outlookReplyHeader() {
        let body = "Hi Sam,\n\nsounds good, thx\n\nDan\n\n________________________________\nFrom: Sam Lee <sam@x.com>\nSent: Friday, December 5, 2026 9:00 AM\nTo: Dan\nSubject: Re: plan\n\nOld text"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Hi Sam,\n\nsounds good, thx\n\nDan")
        #expect(s.rest.hasPrefix("________________________________"))
        #expect(s.mineLength == (s.mine as NSString).length)
    }

    @Test func fromWithoutHeaderIsMine() {
        #expect(EmailSplit.split("From: the start of the year we grew.\nIt was good.").rest.isEmpty)
    }

    @Test func gmailStyle() {
        let s = EmailSplit.split("ok see u then\n\nOn Fri, Dec 5, 2026 at 9:00 AM Sam <sam@x.com> wrote:\n> hi")
        #expect(s.mine == "ok see u then")
    }

    @Test func newEmailIsAllMine() {
        let s = EmailSplit.split("hello there\n")
        #expect(s.mine == "hello there")
        #expect(s.rest == "")
    }
}
