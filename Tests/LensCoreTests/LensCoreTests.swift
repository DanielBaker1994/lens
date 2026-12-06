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
        #expect(e[0].isUNC == false)
        #expect(e[1].isUNC == true)
        #expect(e[1].target == "smb://fs01/share/Q3/plan.xlsx")
    }

    @Test func notJiraOrPaths() {
        #expect(Entities.detect("UTF-8 and SHA-256, and/or 1/2").isEmpty)
        #expect(Entities.detect("HTTP-2, S3-1, EC-2, PR-42, Q3-2026, TLS-13, AWS-1").isEmpty)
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
        #expect(!l.actions.contains { $0.id == "press-download" })
    }

    @Test func defaultTitlesAreShortAndClean() {
        let actions = ActionConfig.load(user: nil).actions
        for a in actions {
            #expect(a.title.count <= 42, "Title too long: \(a.id) -> \(a.title)")
            #expect(!a.title.contains("("), "Parenthetical instruction in title: \(a.id) -> \(a.title)")
            #expect(!a.title.lowercased().contains("sending"), "Misleading 'sending' copy: \(a.id) -> \(a.title)")
        }
        for id in ["fix-grammar-email", "fix-grammar-email-desktop", "polish-email", "polish-email-desktop"] {
            let a = actions.first { $0.id == id }
            #expect(a?.preview == true, "\(id) must require preview")
        }
        let webexPolish = actions.first { $0.id == "webex-polish" }
        #expect(webexPolish?.mineOnly == false, "webex-polish must not apply email reply splitting")
    }

    @Test func userOverridesAndDisables() {
        let l = ActionConfig.load(user: """
        jira_url = "https://j"
        [[action]]
        id = "path-copy"
        title = "x"
        enabled = false
        [[action]]
        id = "mine"
        title = "Mine"
        run = "echo"
        """)
        #expect(l.errors.isEmpty)
        #expect(!l.actions.contains { $0.id == "path-copy" })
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
        for url in [
            "https://outlook.live.com/mail/0/",
            "https://outlook.office.com/mail/0/",
            "https://outlook.office365.com/mail/0/",
            "https://outlook.office365.us/mail/0/",
            "https://outlook.cloud.microsoft/mail/0/",
            "https://mail.google.com/mail/u/0/",
        ] {
            let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = url; $0.focusedEditable = true; $0.focusedRole = "AXTextArea"; $0.selectionReliable = true }
            let items = ActionMatcher.items(actions, for: c)
            #expect(items.map(\.action.id) == ["polish-email", "fix-grammar-email", "chrome-tabs"], "URL failed: \(url)")
        }
    }

    @Test func emailContextHelperMatchesOnlyMail() {
        #expect(DefaultActions.isEmailContext(bundleID: "com.microsoft.Outlook", url: nil))
        #expect(DefaultActions.isEmailContext(bundleID: "com.apple.mail", url: nil))
        #expect(DefaultActions.isEmailContext(bundleID: "com.google.Chrome", url: "https://outlook.cloud.microsoft/mail/"))
        #expect(DefaultActions.isEmailContext(bundleID: "com.google.Chrome", url: "https://outlook.office365.us/mail/"))
        #expect(!DefaultActions.isEmailContext(bundleID: "com.google.Chrome", url: "https://github.com"))
        #expect(!DefaultActions.isEmailContext(bundleID: "Cisco-Systems.Spark", url: nil))
        #expect(!DefaultActions.isEmailContext(bundleID: "com.tinyspeck.slackmacgap", url: nil))
        #expect(!DefaultActions.isEmailContext(bundleID: "com.microsoft.teams2", url: nil))
    }

    @Test func otherSiteHidesPolishEmail() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://news.ycombinator.com" }
        #expect(!ActionMatcher.items(actions, for: c).contains { $0.action.id == "polish-email" })
    }

    @Test func jiraPageWithoutEntitiesShowsOnlyTabSwitcher() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://jira.corp.com" }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["chrome-tabs"])
    }

    @Test func terminalGetsServersOnly() {
        let c = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.focusedEditable = true; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["scp-down"])
    }

    @Test func webexNotConnected() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark" }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["webex-polish", "webex-connect"])
    }

    @Test func webexConnected() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark"; $0.capabilities = ["webex"] }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["webex-files", "webex-attach", "webex-polish"])
    }

    @Test func localPathOffersLocalActionsNotScpDown() {
        let c = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.capabilities = ["webex"]; $0.selection = "/Users/me/q3.pdf"; $0.selectionReliable = true }
        let ids = ActionMatcher.items(actions, for: c, fileExists: { $0 == "/Users/me/q3.pdf" }).map(\.action.id)
        #expect(ids.contains("path-open"))
        #expect(ids.contains("path-reveal"))
        #expect(ids.contains("path-webex"))
        #expect(ids.contains("path-scp-up"))
        #expect(!ids.contains("path-scp-down"))
    }

    @Test func remotePathOffersCopyAndScpDownOnly() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark"; $0.capabilities = ["webex"]; $0.underMouse = "logs are in /var/log/app/x.log ok" }
        let items = ActionMatcher.items(actions, for: c, fileExists: { _ in false })
        let pathIDs = items.filter { $0.action.id.hasPrefix("path-") }.map(\.action.id)
        #expect(pathIDs == ["path-scp-down"])
    }

    @Test func uncPathOffersOpenOnly() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark"; $0.underMouse = #"see \\fs01\share\Q3\plan.xlsx"# }
        let pathIDs = ActionMatcher.items(actions, for: c, fileExists: { _ in false })
            .filter { $0.action.id.hasPrefix("path-") }.map(\.action.id)
        #expect(pathIDs == ["path-open"])
    }

    @Test func jiraOpenGatedOnJiraURL() {
        let noURL = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.underMouse = "working on PAY-123" }
        let noIDs = ActionMatcher.items(actions, for: noURL).map(\.action.id)
        #expect(!noIDs.contains("jira-open"))

        let withURL = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.capabilities = ["jira_url"]; $0.underMouse = "working on PAY-123" }
        let yesIDs = ActionMatcher.items(actions, for: withURL).map(\.action.id)
        #expect(yesIDs.contains("jira-open"))
    }

    @Test func finderEmlOnlyForMarkdown() {
        let empty = ctx { $0.bundleID = "com.apple.finder"; $0.selectedFilesReliable = true; $0.selectedFiles = [] }
        #expect(ActionMatcher.items(actions, for: empty).isEmpty)

        let pdf = ctx { $0.bundleID = "com.apple.finder"; $0.selectedFilesReliable = true; $0.selectedFiles = ["/Users/me/a.pdf"] }
        let pdfIDs = ActionMatcher.items(actions, for: pdf).map(\.action.id)
        #expect(pdfIDs == ["finder-scp"])
        #expect(!pdfIDs.contains("finder-eml"))

        let mixed = ctx { $0.bundleID = "com.apple.finder"; $0.selectedFilesReliable = true; $0.selectedFiles = ["/Users/me/a.md", "/Users/me/b.pdf"] }
        #expect(!ActionMatcher.items(actions, for: mixed).map(\.action.id).contains("finder-eml"))

        let md = ctx { $0.bundleID = "com.apple.finder"; $0.selectedFilesReliable = true; $0.selectedFiles = ["/Users/me/note.md"] }
        #expect(ActionMatcher.items(actions, for: md).map(\.action.id) == ["finder-scp", "finder-eml"])

        // Finder selection unreadable: offer both (the eml command skips non-Markdown files itself)
        let unknown = ctx { $0.bundleID = "com.apple.finder" }
        #expect(ActionMatcher.items(actions, for: unknown).map(\.action.id) == ["finder-scp", "finder-eml"])
    }

    @Test func rejectedRowsStayOut() {   // the user rejected rows that only repeat right-click / ⌘C (2026-12-05)
        let ids = Set(actions.map(\.id))
        for gone in ["path-copy", "url-open", "url-download", "url-copy", "jira-copy", "email-new", "email-copy", "ssh"] {
            #expect(!ids.contains(gone))
        }
        #expect(ids.isSuperset(of: ["polish-draft-eml", "finder-eml", "polish-email", "fix-grammar-email", "webex-files"]))
    }

    @Test func sshHostsFollowIncludes() {
        let files = ["/h/.ssh/extra": "Host pve pve-226\r\n  HostName 10.0.0.2\r\nHost *.lan\r\n"]
        let hosts = SSHHosts.list(configText: "Include ~/.ssh/extra\r\nHost github.com\r\nHost box\r\n  Port 22\r\nHost *\r\n",
                                  home: "/h", read: { files[$0] })
        #expect(hosts == ["pve", "pve-226", "github.com", "box"])
    }

    @Test func nothingGenericInAnEmail() {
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
}

struct FuzzyMatchTests {
    @Test func multiWordOutOfOrderMatches() {
        let options = [
            PickOption(title: "Inbox — Outlook"),
            PickOption(title: "Q3 Plan — Jira"),
            PickOption(title: "Jira Settings"),
        ]
        let hits = PickOption.filter(options, query: "jira q3")
        #expect(hits.map(\.title) == ["Q3 Plan — Jira"])
    }

    @Test func wordPrefixRanksAboveSubsequence() {
        let options = [
            PickOption(title: "Archive of daily logs"),
            PickOption(title: "Daily Standup"),
        ]
        let hits = PickOption.filter(options, query: "dai")
        #expect(hits.map(\.title) == ["Daily Standup", "Archive of daily logs"])
    }

    @Test func subsequenceStillMatches() {
        let options = [PickOption(title: "Switch to a tab or bookmark…"), PickOption(title: "Connect Webex")]
        #expect(PickOption.filter(options, query: "swtb").map(\.title) == ["Switch to a tab or bookmark…"])
    }

    @Test func emptyQueryPreservesOrder() {
        let options = [PickOption(title: "B"), PickOption(title: "A")]
        #expect(PickOption.filter(options, query: "   ") == options)
    }
}

struct TextDiffTests {
    @Test func wordReplacementAndInvariants() {
        let old = "Hi Sam,\n\nI recieve the file yesterday.\n\nDan"
        let new = "Hi Sam,\n\nI received the file yesterday.\n\nDan"
        let segs = TextDiff.diff(original: old, revised: new)
        let reconstructedOld = segs.compactMap { switch $0 { case .same(let s), .removed(let s): s; case .added: nil } }.joined()
        let reconstructedNew = segs.compactMap { switch $0 { case .same(let s), .added(let s): s; case .removed: nil } }.joined()
        #expect(reconstructedOld == old)
        #expect(reconstructedNew == new)
        #expect(segs.contains(.removed("recieve")))
        #expect(segs.contains(.added("received")))
    }

    @Test func identicalTextIsSingleSameSegment() {
        #expect(TextDiff.diff(original: "hello", revised: "hello") == [.same("hello")])
    }
}

struct UniquePathTests {
    @Test func appendsCounterWhenExists() {
        let existing: Set<String> = ["/dl/report.pdf", "/dl/report (2).pdf", "/dl/README"]
        #expect(UniquePath.next(in: "/dl", name: "fresh.pdf", exists: { existing.contains($0) }) == "/dl/fresh.pdf")
        #expect(UniquePath.next(in: "/dl", name: "report.pdf", exists: { existing.contains($0) }) == "/dl/report (3).pdf")
        #expect(UniquePath.next(in: "/dl", name: "README", exists: { existing.contains($0) }) == "/dl/README (2)")
    }

    @Test func sanitizesTraversalAndUnsafeNames() {
        #expect(UniquePath.sanitize("../../../.zshrc") == ".zshrc")
        #expect(UniquePath.sanitize("Q3/Report.pdf") == "Report.pdf")
        #expect(UniquePath.sanitize("..") == "download")
        #expect(UniquePath.sanitize(".") == "download")
        #expect(UniquePath.sanitize("/") == "download")
        #expect(UniquePath.sanitize("foo/..") == "download")
        #expect(UniquePath.sanitize("a\0b.txt") == "ab.txt")
        #expect(UniquePath.next(in: "/dl", name: "../../etc/passwd", exists: { _ in false }) == "/dl/passwd")
        #expect(UniquePath.next(in: "/dl", name: "..", exists: { _ in false }) == "/dl/download")
        #expect(UniquePath.sanitizeFolder("..") == "chat")
        #expect(UniquePath.sanitizeFolder(".") == "chat")
        #expect(UniquePath.sanitizeFolder("Team A/B") == "Team A-B")
        #expect(UniquePath.sanitizeFolder("foo\0bar") == "foobar")
    }

    @Test func scpDownloadNameAvoidsDotfilesAndTilde() {
        #expect(UniquePath.scpDownloadName(for: ".") == "download")
        #expect(UniquePath.scpDownloadName(for: "..") == "download")
        #expect(UniquePath.scpDownloadName(for: "~") == "download")
        #expect(UniquePath.scpDownloadName(for: "~/") == "download")
        #expect(UniquePath.scpDownloadName(for: "/") == "download")
        #expect(UniquePath.scpDownloadName(for: "/foo/..") == "download")
        #expect(UniquePath.scpDownloadName(for: "/foo/.") == "download")
        #expect(UniquePath.scpDownloadName(for: "") == "download")
        #expect(UniquePath.scpDownloadName(for: "/var/log/app/") == "app")
        #expect(UniquePath.scpDownloadName(for: "~/notes/report.pdf") == "report.pdf")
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
        #expect(s.uncertain == false)
    }

    @Test func unicodeRuleDivider() {
        let body = "Looks great!\n\n──────────\nFrom: Sam\nOld"
        let s = EmailSplit.split(body)
        #expect(s.mine == "Looks great!")
        #expect(s.rest.hasPrefix("──────────"))
        #expect(s.uncertain == false)
    }

    @Test func fromWithoutHeaderIsMine() {
        let s = EmailSplit.split("From: the start of the year we grew.\nIt was good.")
        #expect(s.rest.isEmpty)
        #expect(s.uncertain == false)
    }

    @Test func gmailStyleAndWrappedHeader() {
        let s = EmailSplit.split("ok see u then\n\nOn Fri, Dec 5, 2026 at 9:00 AM Sam <sam@x.com> wrote:\n> hi")
        #expect(s.mine == "ok see u then")
        #expect(s.uncertain == false)

        let wrapped = EmailSplit.split("Got it.\n\nOn Fri, Dec 5, 2026 at 9:00 AM\nSam Lee <sam@x.com> wrote:\n> hi")
        #expect(wrapped.mine == "Got it.")
        #expect(wrapped.rest.hasPrefix("On Fri"))
    }

    @Test func forwardHeaders() {
        let apple = EmailSplit.split("FYI\n\nBegin forwarded message:\nFrom: Bob\n")
        #expect(apple.mine == "FYI")
        #expect(apple.rest.hasPrefix("Begin forwarded message:"))

        let outlook = EmailSplit.split("Please review.\n\n-----Original Message-----\nFrom: Bob")
        #expect(outlook.mine == "Please review.")
        #expect(outlook.rest.hasPrefix("-----Original Message-----"))
    }

    @Test func selectionCrossingReplyHeaderSplitsCleanly() {
        let selection = "Sounds good.\n\nFrom: Sam Lee <sam@x.com>\nSent: Fri 9:00 AM\nHi Dan"
        let s = EmailSplit.split(selection)
        #expect(s.mine == "Sounds good.")
        #expect(!s.rest.isEmpty)
    }

    @Test func uncertainSplitDetectedForUnrecognizedThread() {
        let quoted = EmailSplit.split("Sounds good\n\n> Previous reply line")
        #expect(quoted.rest.isEmpty)
        #expect(quoted.uncertain == true)

        let midBodySent = EmailSplit.split("Looks good.\n\nSam Lee\nSent: Friday 9:00 AM\nOld body")
        #expect(midBodySent.rest.isEmpty)
        #expect(midBodySent.uncertain == true)

        let replyTitleWithTail = EmailSplit.split("Sure thing!\n\nSam Lee <sam@corp.com>\nCan we meet?", windowTitle: "Re: Q3 Plan - Outlook")
        #expect(replyTitleWithTail.rest.isEmpty)
        #expect(replyTitleWithTail.uncertain == true)

        // Clean reply box with no thread text in it should NOT be flagged uncertain, even with bare time or inline email
        let cleanReply = EmailSplit.split("Sure thing, see you at 3!\n\nDan", windowTitle: "Re: Q3 Plan - Outlook")
        #expect(cleanReply.rest.isEmpty)
        #expect(cleanReply.uncertain == false)

        let cleanMeetingTime = EmailSplit.split("Hi Alice,\n\nCan we meet at 2:30 PM?\n\nDan", windowTitle: "Re: Sync - Outlook")
        #expect(cleanMeetingTime.rest.isEmpty)
        #expect(cleanMeetingTime.uncertain == false)

        let cleanInlineEmail = EmailSplit.split("Hi Alice,\n\nPlease cc bob@corp.com on the invite.\n\nDan", windowTitle: "Re: Sync - Outlook")
        #expect(cleanInlineEmail.rest.isEmpty)
        #expect(cleanInlineEmail.uncertain == false)
    }

    @Test func crlfLineEndingsSplitCleanly() {
        let wrapped = EmailSplit.split("Got it.\r\n\r\nOn Fri, Dec 5, 2026 at 9:00 AM\r\nSam Lee <sam@x.com> wrote:\r\n> hi")
        #expect(wrapped.mine == "Got it.")
        #expect(wrapped.mineLength == ("Got it." as NSString).length)
        #expect(wrapped.rest.hasPrefix("On Fri"))
        #expect(wrapped.uncertain == false)

        let outlook = EmailSplit.split("Hi Sam,\r\n\r\nLooks good.\r\n\r\nFrom: Sam Lee <sam@x.com>\r\nSent: Friday 9:00 AM\r\nOld")
        #expect(outlook.mine == "Hi Sam,\r\n\r\nLooks good.")
        #expect(outlook.mineLength == (outlook.mine as NSString).length)
        #expect(outlook.rest.hasPrefix("From: Sam Lee"))
        #expect(outlook.uncertain == false)

        let crlfUncertain = EmailSplit.split("Sure thing!\r\n\r\nSam Lee <sam@corp.com>\r\nOld body", windowTitle: "Re: Plan - Outlook")
        #expect(crlfUncertain.rest.isEmpty)
        #expect(crlfUncertain.uncertain == true)
    }

    @Test func newEmailIsAllMine() {
        let s = EmailSplit.split("hello there\n")
        #expect(s.mine == "hello there")
        #expect(s.rest == "")
        #expect(s.uncertain == false)
    }
}
