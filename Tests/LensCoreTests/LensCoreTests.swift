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
        #expect(l.actions.contains { $0.id == "fix-grammar-email" })
        #expect(!l.actions.contains { $0.id == "press-download" })
    }

    @Test func defaultTitlesAreShortAndClean() {
        let actions = ActionConfig.load(user: nil).actions
        for a in actions {
            #expect(a.title.count <= 42, "Title too long: \(a.id) -> \(a.title)")
            #expect(!a.title.contains("("), "Parenthetical instruction in title: \(a.id) -> \(a.title)")
            #expect(!a.title.lowercased().contains("sending"), "Misleading 'sending' copy: \(a.id) -> \(a.title)")
        }
        for id in ["fix-grammar-email", "fix-grammar-email-desktop", "rewrite-email", "rewrite-email-desktop", "webex-rewrite", "draft-reply", "draft-reply-desktop"] {
            let a = actions.first { $0.id == id }
            #expect(a?.preview == true, "\(id) must require preview")
        }
        for id in ["rewrite-email", "rewrite-email-desktop"] {
            let a = actions.first { $0.id == id }
            #expect(a?.title == "Rewrite as…")
            #expect(a?.ask == "How should it change?")
            #expect(a?.askPlaceholder?.contains("shorter") == true)
            #expect(a?.askPlaceholder?.contains("decline politely") == true)
            #expect(a?.mineOnly == true, "\(id) must set mine_only")
            #expect(a?.role == "AXTextArea", "\(id) must gate on AXTextArea")
            #expect(a?.htmlRun == DefaultActions.emailHTMLRun, "\(id) must produce Outlook HTML")
            #expect(a?.okExit == [0, 4])
            #expect(a?.run.contains("mdgen polish {file}") == true)
            #expect(a?.run.contains("'{input}'") == true, "\(id) must keep {input} outside single quotes for safe shell expansion")
        }
        let webexRewrite = actions.first { $0.id == "webex-rewrite" }
        #expect(webexRewrite?.title == "Rewrite as…")
        #expect(webexRewrite?.ask == "How should it change?")
        #expect(webexRewrite?.askPlaceholder?.contains("decline politely") == true)
        #expect(webexRewrite?.mineOnly == false)
        #expect(webexRewrite?.htmlRun == nil)
        #expect(webexRewrite?.okExit == [0, 4])
        #expect(webexRewrite?.run.contains("Webex") == true)
        #expect(webexRewrite?.run.contains("'{input}'") == true)

        for id in ["paste-md-outlook", "paste-md-outlook-desktop"] {
            let a = actions.first { $0.id == id }
            #expect(a?.input == .clipboard)
            #expect(a?.role == "AXTextArea")
            #expect(a?.clipboardMarkdown == true)
            #expect(a?.run == "lens:paste-md-outlook")
            #expect(a?.preview == false, "\(id) must not show preview")
            #expect(a?.htmlRun == DefaultActions.emailHTMLRun)
        }
        #expect(actions.allSatisfy { $0.prompt == nil }, "No default rows for user-defined prompts")
        for id in ["draft-reply", "draft-reply-desktop"] {
            let a = actions.first { $0.id == id }
            #expect(a?.mineOnly == true, "\(id) must set mine_only")
            #expect(a?.replyContext == true, "\(id) must set reply_context")
            #expect(a?.input == .field, "\(id) must read the full field")
            #expect(a?.output == .replace, "\(id) must replace")
            #expect(a?.role == "AXTextArea", "\(id) must gate on AXTextArea")
            #expect(a?.htmlRun == "mdgen email {file} {base} --no-clipboard", "\(id) must produce Outlook HTML")
            #expect(a?.okExit == [0, 4], "\(id) must accept exit 0 and 4")
            #expect(a?.run.contains("mdgen polish {file}") == true, "\(id) must invoke mdgen polish")
            #expect(a?.run.contains("MY NOTES") == true && a?.run.contains("THREAD") == true, "\(id) --note must describe MY NOTES and THREAD sections")
        }

        let pathOutlook = actions.first { $0.id == "path-outlook" }
        #expect(pathOutlook?.entity == .path)
        #expect(pathOutlook?.pathScope == .local)
        #expect(pathOutlook?.run == "lens:outlook-attach")
        #expect(pathOutlook?.apps.contains("com.mitchellh.ghostty") == true)

        let finderOutlook = actions.first { $0.id == "finder-outlook" }
        #expect(finderOutlook?.apps == ["com.apple.finder"])
        #expect(finderOutlook?.input == .files)
        #expect(finderOutlook?.run == "lens:outlook-attach")

        let termWebexCode = actions.first { $0.id == "terminal-webex-code" }
        #expect(termWebexCode?.apps.contains("com.mitchellh.ghostty") == true)
        #expect(termWebexCode?.input == .selection)
        #expect(termWebexCode?.needs == "webex")
        #expect(termWebexCode?.pick == "lens:webex-rooms")
        #expect(termWebexCode?.run == "lens:webex-code")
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
            #expect(items.map(\.action.id) == ["fix-grammar-email", "rewrite-email"], "URL failed: \(url)")
        }
    }

    @Test func emailContextHelperMatchesOnlyMail() {
        #expect(DefaultActions.isEmailContext(bundleID: "com.microsoft.Outlook", url: nil))
        #expect(!DefaultActions.isEmailContext(bundleID: "com.apple.mail", url: nil))   // Apple Mail dropped (Outlook only)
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

    @Test func jiraPageWithoutEntitiesShowsNothing() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://jira.corp.com" }
        #expect(ActionMatcher.items(actions, for: c).isEmpty)
    }

    @Test func terminalGetsServersOnly() {
        let c = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.focusedEditable = true; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["scp-down"])
    }

    @Test func webexNotConnected() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark" }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["webex-attach", "webex-rewrite", "webex-connect"])
    }

    @Test func webexConnected() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark"; $0.capabilities = ["webex"] }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["webex-files", "webex-attach", "webex-rewrite"])
    }

    @Test func localPathOffersLocalActionsNotScpDown() {
        let c = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.capabilities = ["webex"]; $0.selection = "/Users/me/q3.pdf"; $0.selectionReliable = true }
        let ids = ActionMatcher.items(actions, for: c, fileExists: { $0 == "/Users/me/q3.pdf" }).map(\.action.id)
        #expect(ids.contains("path-outlook"))
        #expect(ids.contains("path-webex"))
        #expect(ids.contains("path-scp-up"))
        #expect(!ids.contains("path-scp-down"))
    }

    @Test func remotePathOffersCopyAndScpDownOnly() {
        let c = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.capabilities = ["webex"]; $0.underMouse = "logs are in /var/log/app/x.log ok" }
        let items = ActionMatcher.items(actions, for: c, fileExists: { _ in false })
        let pathIDs = items.filter { $0.action.id.hasPrefix("path-") }.map(\.action.id)
        #expect(pathIDs == ["path-scp-down"])
    }

    @Test func pathRowsOnlyInTheTerminal() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark"; $0.underMouse = #"see \\fs01\share\Q3\plan.xlsx"# }
        let pathIDs = ActionMatcher.items(actions, for: c, fileExists: { _ in false })
            .filter { $0.action.id.hasPrefix("path-") }.map(\.action.id)
        #expect(pathIDs.isEmpty)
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
        #expect(pdfIDs == ["finder-scp", "finder-outlook"])
        #expect(!pdfIDs.contains("finder-eml"))

        let mixed = ctx { $0.bundleID = "com.apple.finder"; $0.selectedFilesReliable = true; $0.selectedFiles = ["/Users/me/a.md", "/Users/me/b.pdf"] }
        #expect(!ActionMatcher.items(actions, for: mixed).map(\.action.id).contains("finder-eml"))

        let md = ctx { $0.bundleID = "com.apple.finder"; $0.selectedFilesReliable = true; $0.selectedFiles = ["/Users/me/note.md"] }
        #expect(ActionMatcher.items(actions, for: md).map(\.action.id) == ["finder-scp", "finder-outlook", "finder-eml"])

        // Finder selection unreadable: offer all non-webex Finder actions (the eml command skips non-Markdown files itself)
        let unknown = ctx { $0.bundleID = "com.apple.finder" }
        #expect(ActionMatcher.items(actions, for: unknown).map(\.action.id) == ["finder-scp", "finder-outlook", "finder-eml"])
    }

    @Test func pathOutlookGatedToTerminalLocalPaths() {
        let ghosttySelected = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.selection = "/Users/me/report.pdf"; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: ghosttySelected, fileExists: { $0 == "/Users/me/report.pdf" }).map(\.action.id).contains("path-outlook"))

        let ghosttyMouse = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.underMouse = "saved to /Users/me/report.pdf"; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: ghosttyMouse, fileExists: { $0 == "/Users/me/report.pdf" }).map(\.action.id).contains("path-outlook"))

        let remotePath = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.selection = "/var/log/app/x.log"; $0.selectionReliable = true }
        #expect(!ActionMatcher.items(actions, for: remotePath, fileExists: { _ in false }).map(\.action.id).contains("path-outlook"))

        let uncPath = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.underMouse = #"\\fs01\share\plan.xlsx"#; $0.selectionReliable = true }
        #expect(!ActionMatcher.items(actions, for: uncPath, fileExists: { _ in true }).map(\.action.id).contains("path-outlook"))

        for nonTerminal in ["com.google.Chrome", "Cisco-Systems.Spark", "com.microsoft.Outlook", "com.apple.finder"] {
            let c = ctx { $0.bundleID = nonTerminal; $0.underMouse = "/Users/me/report.pdf" }
            #expect(!ActionMatcher.items(actions, for: c, fileExists: { $0 == "/Users/me/report.pdf" }).map(\.action.id).contains("path-outlook"),
                    "path-outlook leaked into \(nonTerminal)")
        }
    }

    @Test func finderOutlookGatedToFinderWithFiles() {
        let selected = ctx { $0.bundleID = "com.apple.finder"; $0.selectedFilesReliable = true; $0.selectedFiles = ["/Users/me/a.pdf", "/Users/me/b.png"] }
        #expect(ActionMatcher.items(actions, for: selected).map(\.action.id).contains("finder-outlook"))

        let empty = ctx { $0.bundleID = "com.apple.finder"; $0.selectedFilesReliable = true; $0.selectedFiles = [] }
        #expect(!ActionMatcher.items(actions, for: empty).map(\.action.id).contains("finder-outlook"))

        let ghostty = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.selectedFilesReliable = true; $0.selectedFiles = ["/Users/me/a.pdf"] }
        #expect(!ActionMatcher.items(actions, for: ghostty).map(\.action.id).contains("finder-outlook"))
    }

    @Test func terminalWebexCodeGatedToTerminalSelectionAndWebex() {
        let ok = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.capabilities = ["webex"]; $0.selection = "git status"; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: ok).map(\.action.id).contains("terminal-webex-code"))

        let noSelection = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.capabilities = ["webex"]; $0.selectionReliable = true }
        #expect(!ActionMatcher.items(actions, for: noSelection).map(\.action.id).contains("terminal-webex-code"))

        let noWebex = ctx { $0.bundleID = "com.mitchellh.ghostty"; $0.selection = "git status"; $0.selectionReliable = true }
        #expect(!ActionMatcher.items(actions, for: noWebex).map(\.action.id).contains("terminal-webex-code"))

        for nonTerminal in ["com.google.Chrome", "Cisco-Systems.Spark", "com.microsoft.Outlook", "com.apple.finder"] {
            let c = ctx { $0.bundleID = nonTerminal; $0.capabilities = ["webex"]; $0.selection = "git status"; $0.selectionReliable = true }
            #expect(!ActionMatcher.items(actions, for: c).map(\.action.id).contains("terminal-webex-code"),
                    "terminal-webex-code leaked into \(nonTerminal)")
        }
    }

    @Test func rejectedRowsStayOut() {   // the user rejected rows that only repeat right-click / ⌘C (2026-12-05)
        let ids = Set(actions.map(\.id))
        for gone in ["path-copy", "url-open", "url-download", "url-copy", "jira-copy", "email-new", "email-copy", "ssh",
                     "polish-email", "polish-email-desktop", "webex-polish", "polish-draft-eml", "chrome-tabs", "path-open", "path-reveal"] {
            #expect(!ids.contains(gone))
        }
        #expect(ids.isSuperset(of: ["finder-eml", "finder-outlook", "path-outlook", "terminal-webex-code", "fix-grammar-email", "rewrite-email", "rewrite-email-desktop", "webex-rewrite", "paste-md-outlook", "paste-md-outlook-desktop", "draft-reply", "draft-reply-desktop", "webex-files"]))
    }

    @Test func sshHostsFollowIncludes() {
        let files = ["/h/.ssh/extra": "Host pve pve-226\r\n  HostName 10.0.0.2\r\nHost *.lan\r\n"]
        let hosts = SSHHosts.list(configText: "Include ~/.ssh/extra\r\nHost github.com\r\nHost box\r\n  Port 22\r\nHost *\r\n",
                                  home: "/h", read: { files[$0] })
        #expect(hosts == ["pve", "pve-226", "github.com", "box"])
    }

    @Test func nothingGenericInAnEmail() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://outlook.live.com/mail/0/"; $0.focusedEditable = true; $0.focusedRole = "AXTextArea"; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: c).map(\.action.id) == ["fix-grammar-email", "rewrite-email"])
    }

    @Test func searchBoxIsNotWriting() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://www.google.com/search?q=x"; $0.focusedEditable = true; $0.focusedRole = "AXComboBox"; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: c).isEmpty)
    }

    @Test func plainPageShowsNothing() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://news.ycombinator.com"; $0.selectionReliable = true }
        #expect(ActionMatcher.items(actions, for: c).isEmpty)
    }

    @Test func draftReplyOfferedOnlyOnReplies() {
        // Matches Tests/fixtures/outlook-web-compose.html (#reply vs #new)
        let replyBody = """
        yes friday, ask for budget, cc Sam

        From: Sarah Chen <sarah.chen@contoso.com>
        Sent: Thursday, December 3, 2026 4:18 PM
        To: Daniel Baker <daniel.baker@contoso.com>
        Cc: Marcus Reed <marcus.reed@contoso.com>
        Subject: Q3 launch timeline & vendor sign-off

        Hi Daniel,
        To hold our December 18 launch target, we need to close out three items before end of day Friday.
        """
        let newBody = """
        Hi everyone,

        Quick update on the staging environment.

        Thanks,
        Daniel
        """
        #expect(EmailSplit.hasQuotedThread(replyBody) == true)
        #expect(EmailSplit.hasQuotedThread(newBody) == false)
        #expect(EmailSplit.hasQuotedThread("Sounds good\n\n> quoted line without header") == false)

        // Outlook Web & Gmail: reply offers draft-reply; new message hides it
        for url in [
            "https://outlook.live.com/mail/0/",
            "https://outlook.office.com/mail/0/",
            "https://outlook.office365.com/mail/0/",
            "https://outlook.office365.us/mail/0/",
            "https://outlook.cloud.microsoft/mail/0/",
            "https://mail.google.com/mail/u/0/",
        ] {
            let replyCtx = ctx {
                $0.bundleID = "com.google.Chrome"
                $0.url = url
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.hasQuotedThread = EmailSplit.hasQuotedThread(replyBody)
            }
            #expect(ActionMatcher.items(actions, for: replyCtx).map(\.action.id) == ["fix-grammar-email", "rewrite-email", "draft-reply"], "Reply URL failed: \(url)")

            let newCtx = ctx {
                $0.bundleID = "com.google.Chrome"
                $0.url = url
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.hasQuotedThread = EmailSplit.hasQuotedThread(newBody)
            }
            #expect(ActionMatcher.items(actions, for: newCtx).map(\.action.id) == ["fix-grammar-email", "rewrite-email"], "New URL failed: \(url)")
        }

        // Outlook desktop & Apple Mail: reply offers draft-reply-desktop; new message hides it
        for app in ["com.microsoft.Outlook"] {
            let replyCtx = ctx {
                $0.bundleID = app
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.hasQuotedThread = true
            }
            #expect(ActionMatcher.items(actions, for: replyCtx).map(\.action.id) == ["fix-grammar-email-desktop", "rewrite-email-desktop", "draft-reply-desktop"])

            let newCtx = ctx {
                $0.bundleID = app
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.hasQuotedThread = false
            }
            #expect(ActionMatcher.items(actions, for: newCtx).map(\.action.id) == ["fix-grammar-email-desktop", "rewrite-email-desktop"])
        }

        // Subject / search box (AXTextField) or non-webmail page hides draft-reply even if hasQuotedThread is true
        let subjectBox = ctx {
            $0.bundleID = "com.google.Chrome"
            $0.url = "https://outlook.cloud.microsoft/mail/0/"
            $0.focusedEditable = true
            $0.focusedRole = "AXTextField"
            $0.selectionReliable = true
            $0.hasQuotedThread = true
        }
        #expect(!ActionMatcher.items(actions, for: subjectBox).map(\.action.id).contains("draft-reply"))

        let otherSite = ctx {
            $0.bundleID = "com.google.Chrome"
            $0.url = "https://github.com/org/repo/issues/1"
            $0.focusedEditable = true
            $0.focusedRole = "AXTextArea"
            $0.selectionReliable = true
            $0.hasQuotedThread = true
        }
        #expect(!ActionMatcher.items(actions, for: otherSite).map(\.action.id).contains("draft-reply"))
    }

    @Test func rewriteGatedLikePolish() {
        let subjectBox = ctx {
            $0.bundleID = "com.google.Chrome"
            $0.url = "https://outlook.cloud.microsoft/mail/0/"
            $0.focusedEditable = true
            $0.focusedRole = "AXTextField"
            $0.selectionReliable = true
        }
        #expect(!ActionMatcher.items(actions, for: subjectBox).map(\.action.id).contains("rewrite-email"))

        let otherSite = ctx {
            $0.bundleID = "com.google.Chrome"
            $0.url = "https://github.com/org/repo/issues/1"
            $0.focusedEditable = true
            $0.focusedRole = "AXTextArea"
            $0.selectionReliable = true
        }
        #expect(!ActionMatcher.items(actions, for: otherSite).map(\.action.id).contains("rewrite-email"))

        let ghostty = ctx {
            $0.bundleID = "com.mitchellh.ghostty"
            $0.focusedEditable = true
            $0.focusedRole = "AXTextArea"
            $0.selectionReliable = true
        }
        let ghosttyIDs = ActionMatcher.items(actions, for: ghostty).map(\.action.id)
        #expect(!ghosttyIDs.contains("rewrite-email"))
        #expect(!ghosttyIDs.contains("rewrite-email-desktop"))
        #expect(!ghosttyIDs.contains("webex-rewrite"))
    }

    @Test func pasteMarkdownOutlookGatedToOutlookComposeAndMarkdownClipboard() {
        for url in [
            "https://outlook.live.com/mail/0/",
            "https://outlook.office.com/mail/0/",
            "https://outlook.office365.com/mail/0/",
            "https://outlook.office365.us/mail/0/",
            "https://outlook.cloud.microsoft/mail/0/",
        ] {
            let withMD = ctx {
                $0.bundleID = "com.google.Chrome"
                $0.url = url
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.clipboardHasMarkdown = true
            }
            #expect(ActionMatcher.items(actions, for: withMD).map(\.action.id).contains("paste-md-outlook"), "Expected paste-md-outlook on \(url)")

            let withoutMD = ctx {
                $0.bundleID = "com.google.Chrome"
                $0.url = url
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.clipboardHasMarkdown = false
            }
            #expect(!ActionMatcher.items(actions, for: withoutMD).map(\.action.id).contains("paste-md-outlook"), "Should hide paste-md-outlook without Markdown on \(url)")
        }

        // Gmail and non-Outlook sites do not offer paste-md-outlook
        for url in ["https://mail.google.com/mail/u/0/", "https://github.com/org/repo"] {
            let c = ctx {
                $0.bundleID = "com.google.Chrome"
                $0.url = url
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.clipboardHasMarkdown = true
            }
            #expect(!ActionMatcher.items(actions, for: c).map(\.action.id).contains("paste-md-outlook"), "Leaked to \(url)")
        }

        // Subject / search box or non-editable reading pane hides paste-md-outlook
        let subjectBox = ctx {
            $0.bundleID = "com.google.Chrome"
            $0.url = "https://outlook.cloud.microsoft/mail/0/"
            $0.focusedEditable = true
            $0.focusedRole = "AXTextField"
            $0.selectionReliable = true
            $0.clipboardHasMarkdown = true
        }
        #expect(!ActionMatcher.items(actions, for: subjectBox).map(\.action.id).contains("paste-md-outlook"))

        let readingPane = ctx {
            $0.bundleID = "com.google.Chrome"
            $0.url = "https://outlook.cloud.microsoft/mail/0/"
            $0.focusedEditable = false
            $0.focusedRole = "AXWebArea"
            $0.selectionReliable = true
            $0.clipboardHasMarkdown = true
        }
        #expect(!ActionMatcher.items(actions, for: readingPane).map(\.action.id).contains("paste-md-outlook"))

        // Outlook desktop & Apple Mail: offered only with Markdown clipboard in AXTextArea
        for app in ["com.microsoft.Outlook"] {
            let ok = ctx {
                $0.bundleID = app
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.clipboardHasMarkdown = true
            }
            #expect(ActionMatcher.items(actions, for: ok).map(\.action.id).contains("paste-md-outlook-desktop"))

            let noMD = ctx {
                $0.bundleID = app
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.clipboardHasMarkdown = false
            }
            #expect(!ActionMatcher.items(actions, for: noMD).map(\.action.id).contains("paste-md-outlook-desktop"))

            let notBody = ctx {
                $0.bundleID = app
                $0.focusedEditable = true
                $0.focusedRole = "AXTextField"
                $0.selectionReliable = true
                $0.clipboardHasMarkdown = true
            }
            #expect(!ActionMatcher.items(actions, for: notBody).map(\.action.id).contains("paste-md-outlook-desktop"))
        }

        // Non-mail apps never offer paste-md-outlook*
        for app in ["Cisco-Systems.Spark", "com.mitchellh.ghostty", "com.apple.finder"] {
            let c = ctx {
                $0.bundleID = app
                $0.focusedEditable = true
                $0.focusedRole = "AXTextArea"
                $0.selectionReliable = true
                $0.clipboardHasMarkdown = true
            }
            let ids = ActionMatcher.items(actions, for: c).map(\.action.id)
            #expect(!ids.contains("paste-md-outlook") && !ids.contains("paste-md-outlook-desktop"), "Leaked to \(app)")
        }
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

struct ReplyPromptTests {
    @Test func separatesNotesAndReadOnlyThread() throws {
        let body = """
        yes friday, ask for budget, cc Sam

        From: Sarah Chen <sarah.chen@contoso.com>
        Sent: Thursday, December 3, 2026 4:18 PM
        To: Daniel Baker <daniel.baker@contoso.com>
        Subject: Q3 launch timeline & vendor sign-off

        Hi Daniel,
        Can we close out the three items before end of day Friday?
        """
        let parts = EmailSplit.split(body)
        #expect(parts.mine == "yes friday, ask for budget, cc Sam")
        #expect(parts.rest.hasPrefix("From: Sarah Chen"))

        let prompt = ReplyPrompt.format(notes: parts.mine, thread: parts.rest)
        let notesRange = try #require(prompt.range(of: ReplyPrompt.notesHeading))
        let notesBodyRange = try #require(prompt.range(of: parts.mine))
        let threadRange = try #require(prompt.range(of: ReplyPrompt.threadHeading))
        let threadBodyRange = try #require(prompt.range(of: "From: Sarah Chen <sarah.chen@contoso.com>"))

        #expect(prompt.hasPrefix(ReplyPrompt.notesHeading))
        #expect(notesRange.upperBound < notesBodyRange.lowerBound)
        #expect(notesBodyRange.upperBound < threadRange.lowerBound)
        #expect(threadRange.upperBound < threadBodyRange.lowerBound)
        // Divider between sections must never be misread as YAML front matter
        #expect(Frontmatter.split(prompt).meta == nil)
    }

    @Test func cleanOutputPassesCleanReplyThrough() {
        let reply = "Hi Sarah,\n\nFriday works for me. Could you share the budget numbers?\n\n---\n\nBest,\nDaniel\n"
        #expect(ReplyPrompt.cleanOutput(reply) == reply)
    }

    @Test func cleanOutputStripsLeakedHeadingsAndThread() {
        let leaked = """
        # MY NOTES

        Hi Sarah,

        Friday works for me — I'll loop in Sam and follow up on budget.

        ---

        # THREAD (context, do not rewrite)

        From: Sarah Chen <sarah.chen@contoso.com>
        Sent: Thursday, December 3, 2026 4:18 PM
        """
        #expect(ReplyPrompt.cleanOutput(leaked) == "Hi Sarah,\n\nFriday works for me — I'll loop in Sam and follow up on budget.")

        let onlyNotesHeading = "# MY NOTES\n\nHi Sarah,\n\nSounds good."
        #expect(ReplyPrompt.cleanOutput(onlyNotesHeading) == "Hi Sarah,\n\nSounds good.")

        let onlyThreadLeaked = "Hi Sarah,\n\nSounds good.\n\n# THREAD (context, do not rewrite)\n\nFrom: Sarah"
        #expect(ReplyPrompt.cleanOutput(onlyThreadLeaked) == "Hi Sarah,\n\nSounds good.")

        let emptyAfterStrip = "# MY NOTES\n\n---\n\n# THREAD (context, do not rewrite)\n\nFrom: Sarah"
        #expect(ReplyPrompt.cleanOutput(emptyAfterStrip) == "")
    }
}

@Suite struct EmailTextTests {
    @Test func webEditorLinesBecomeParagraphs() {
        #expect(EmailText.paragraphs("Hi Sarah,\nThanks.\nBest,\nDaniel") == "Hi Sarah,\n\nThanks.\n\nBest,\n\nDaniel")
        #expect(EmailText.paragraphs("Hi\n\nalready paragraphs\nkept") == "Hi\n\nalready paragraphs\nkept")
        #expect(EmailText.paragraphs("one line") == "one line")
    }

    @Test func plainTextStaysPlainMarkdownGetsHTML() {
        #expect(!EmailText.wantsHTML(original: "Hi Sarah,\nThanks for the schedule.\nBest,\nDaniel",
                                     produced: "Hi Sarah,\nThanks for the schedule.\nBest,\nDaniel"))
        #expect(EmailText.wantsHTML(original: "notes", produced: "- one\n- two\n- three"))
        #expect(EmailText.wantsHTML(original: "see **this**", produced: "see **this**"))
    }

    @Test func inPlaceEditsChangeOnlyWords() throws {
        let o = "Hi Sarah,\nThanks for the scheduel. There is two seperate clauses.\nBest,\nDaniel"
        let r = "Hi Sarah,\nThanks for the schedule. There are two separate clauses.\nBest,\nDaniel"
        let e = try #require(InPlaceEdits.edits(original: o, revised: r))
        // applied last-first to the original they give the revision
        var t = o as NSString
        for x in e { t = t.replacingCharacters(in: x.range, with: x.replacement) as NSString }
        #expect(t as String == r)
        #expect(e.count == 3)
        #expect(e.allSatisfy { !$0.replacement.contains("\n") })
        #expect(e.first!.range.location > e.last!.range.location)   // last first
    }

    @Test func inPlaceEditsInsertionTakesWordBefore() throws {
        let e = try #require(InPlaceEdits.edits(original: "see you friday", revised: "see you on friday"))
        var t = "see you friday" as NSString
        for x in e { t = t.replacingCharacters(in: x.range, with: x.replacement) as NSString }
        #expect(t as String == "see you on friday")
        #expect(e.allSatisfy { $0.range.length > 0 })
    }

    @Test func inPlaceEditsRefuseLineChanges() {
        #expect(InPlaceEdits.edits(original: "Best,\nDaniel", revised: "Best,\n\nDaniel") == nil)
        #expect(InPlaceEdits.edits(original: "a b", revised: "a b") == [])
    }

    @Test func blankCountMapsAcrossLineBreaks() {
        let value = "Hi Sarah,\nThanks for the scheduel."      // AXValue
        let page = "Hi Sarah,\n\nThanks for the scheduel."    // page text: an extra blank line
        let r = (value as NSString).range(of: "scheduel")
        let k0 = BlankCount.nonBlank((value as NSString).substring(to: r.location))
        let p0 = BlankCount.offset(in: page, nonBlank: k0, startOfNext: true)!
        let p1 = BlankCount.offset(in: page, nonBlank: k0 + 8, startOfNext: false)!
        #expect((page as NSString).substring(with: NSRange(location: p0, length: p1 - p0)) == "scheduel")
        #expect(BlankCount.offset(in: "ab", nonBlank: 5, startOfNext: false) == nil)
    }

    @Test func grammarRowsKeepLines() {
        let a = ActionConfig.load(user: nil).actions
        for id in ["fix-grammar-email", "fix-grammar-email-desktop"] { #expect(a.first { $0.id == id }?.keepLines == true) }
        #expect(a.first { $0.id == "rewrite-email" }?.keepLines == false)
    }
}

@Suite struct CodeBlockTests {
    @Test func wrapsPlainTextAndTrimsTrailingNewlines() {
        #expect(CodeBlock.wrap("echo hi") == "```\necho hi\n```")
        #expect(CodeBlock.wrap("echo hi\n") == "```\necho hi\n```")
        #expect(CodeBlock.wrap("line1\nline2\n\n") == "```\nline1\nline2\n```")
        #expect(CodeBlock.wrap("line1\r\nline2\r\n") == "```\nline1\nline2\n```")
    }

    @Test func preservesIndentationAndInternalBlankLines() {
        let code = "    if ok {\n\n        run()\n    }\n"
        #expect(CodeBlock.wrap(code) == "```\n    if ok {\n\n        run()\n    }\n```")
    }

    @Test func widensFenceWhenTextContainsTripleBackticks() {
        #expect(CodeBlock.wrap("use `foo` and ``bar``") == "```\nuse `foo` and ``bar``\n```")
        #expect(CodeBlock.wrap("```bash\necho hi\n```\n") == "````\n```bash\necho hi\n```\n````")
        #expect(CodeBlock.wrap("````\nnested\n````") == "`````\n````\nnested\n````\n`````")
    }

    @Test func emptyOrNewlinesOnlyReturnsEmpty() {
        #expect(CodeBlock.wrap("") == "")
        #expect(CodeBlock.wrap("\n\n\r\n") == "")
    }
}

@Suite struct OutlookAttachTests {
    @Test func matchesOutlookWebHostsAndCustomURL() {
        for url in [
            "https://outlook.live.com/mail/0/",
            "https://outlook.office.com/mail/deeplink/compose",
            "https://outlook.office365.com/mail/0/",
            "https://outlook.office365.us/mail/0/",
            "https://outlook.cloud.microsoft/mail/0/",
            "https://outlook.cloud.com/mail/0/",
        ] {
            #expect(DefaultActions.isOutlookWebURL(url), "expected Outlook Web: \(url)")
            #expect(OutlookWeb.matchesURL(url), "expected OutlookWeb.matchesURL: \(url)")
        }
        #expect(!DefaultActions.isOutlookWebURL("https://mail.google.com/mail/u/0/"))
        #expect(!DefaultActions.isOutlookWebURL("https://evil.com/?next=outlook.office.com"))
        #expect(!DefaultActions.isOutlookWebURL("https://not-outlook.office.com/"))

        let fixture = "http://localhost:8731/outlook-web-compose.html"
        #expect(OutlookWeb.matchesURL("http://localhost:8731/outlook-web-compose.html#reply", customURL: fixture))
        #expect(!OutlookWeb.matchesURL("http://localhost:8731/other.html", customURL: fixture))
        #expect(!OutlookWeb.matchesURL("http://localhost:9999/outlook-web-compose.html", customURL: fixture))
    }

    @Test func resolvesComposeURLFromCustomOrBookmarks() {
        #expect(OutlookWeb.composeURL() == "https://outlook.cloud.microsoft/mail/deeplink/compose")
        #expect(OutlookWeb.composeURL(bookmarkURLs: ["https://github.com", "https://outlook.office365.us/mail/0/"])
                == "https://outlook.office365.us/mail/deeplink/compose")
        #expect(OutlookWeb.composeURL(customURL: "https://outlook.live.com/mail/0/")
                == "https://outlook.live.com/mail/deeplink/compose")
        #expect(OutlookWeb.composeURL(customURL: "http://localhost:8731/outlook-web-compose.html")
                == "http://localhost:8731/outlook-web-compose.html")
    }

    @Test func appleScriptAttachesToDraftOrNewOutgoingMessageAndNeverSends() {
        let s = OutlookAppleScript.attachSource
        #expect(s.contains("draft window"))
        #expect(s.contains("make new outgoing message"))
        #expect(s.contains("make new attachment at msg with properties {file:"))
        #expect(s.contains("POSIX file"))
        #expect(s.range(of: #"\bsend\b"#, options: [.regularExpression, .caseInsensitive]) == nil)
    }
}

@Suite struct MarkdownDetectTests {
    @Test func detectsHeadingsBoldListsLinksAndCodeFences() {
        #expect(MarkdownDetect.isMarkdown("# Q3 Update\n\nAll green."))
        #expect(MarkdownDetect.isMarkdown("## Next steps"))
        #expect(MarkdownDetect.isMarkdown("  ### Indented heading"))
        #expect(MarkdownDetect.isMarkdown("Please review **before Friday**."))
        #expect(MarkdownDetect.isMarkdown("**a**"))
        #expect(MarkdownDetect.isMarkdown("- First item\n- Second item"))
        #expect(MarkdownDetect.isMarkdown("* Alpha\n  * Beta"))
        #expect(MarkdownDetect.isMarkdown("+ One\n+ Two"))
        #expect(MarkdownDetect.isMarkdown("1. First step\n2. Second step"))
        #expect(MarkdownDetect.isMarkdown("- [ ] Follow up with Sarah"))
        #expect(MarkdownDetect.isMarkdown("- [x] Shipped v2"))
        #expect(MarkdownDetect.isMarkdown("See [Q3 plan](https://corp.example/q3) for details."))
        #expect(MarkdownDetect.isMarkdown("Email [Sam](mailto:sam@corp.com) directly."))
        #expect(MarkdownDetect.isMarkdown("```swift\nlet x = 1\n```"))
        #expect(MarkdownDetect.isMarkdown("~~~\nplain fence\n~~~"))
        #expect(MarkdownDetect.isMarkdown("````md\n```bash\necho hi\n```\n````"))
    }

    @Test func rejectsPlainTextAndCommonNonMarkdownPatterns() {
        #expect(!MarkdownDetect.isMarkdown(""))
        #expect(!MarkdownDetect.isMarkdown("   \n\t  "))
        #expect(!MarkdownDetect.isMarkdown("Hi Sarah,\n\nCan we move Friday's meeting to 3pm?\n\nThanks,\nDaniel"))
        #expect(!MarkdownDetect.isMarkdown("https://outlook.cloud.microsoft/mail/0/"))
        #expect(!MarkdownDetect.isMarkdown("/Users/danielbaker/src/lens/README.md"))
        #expect(!MarkdownDetect.isMarkdown("Ticket #1234 and #hashtag"))
        #expect(!MarkdownDetect.isMarkdown("#!/bin/bash\necho hello"))
        #expect(!MarkdownDetect.isMarkdown("####### not a heading"))
        #expect(!MarkdownDetect.isMarkdown("2 ** 3 ** 4"))
        #expect(!MarkdownDetect.isMarkdown("** not bold **"))
        #expect(!MarkdownDetect.isMarkdown("****"))
        #expect(!MarkdownDetect.isMarkdown("__init__ and __main__"))
        #expect(!MarkdownDetect.isMarkdown("\"Ship fast\"\n- Daniel"))
        #expect(!MarkdownDetect.isMarkdown("-42"))
        #expect(!MarkdownDetect.isMarkdown("2026-12-05 - meeting notes"))
        #expect(!MarkdownDetect.isMarkdown("1. Only a single numbered line"))
        #expect(!MarkdownDetect.isMarkdown("arr[0](arg) and [1](see note)"))
        #expect(!MarkdownDetect.isMarkdown("```unclosed fence only"))
    }
}

@Suite struct PromptActionTests {
    @Test func expandsEmailDesktopPromptWithMineOnlyAndOutlookHTML() throws {
        let loaded = ActionConfig.load(user: """
        [[action]]
        id = "status-update"
        title = "Turn into a status update"
        apps = ["com.microsoft.Outlook", "com.apple.mail"]
        prompt = "turn this into a status update"
        """)
        #expect(loaded.errors.isEmpty)
        let a = try #require(loaded.actions.first { $0.id == "status-update" })
        #expect(a.prompt == "turn this into a status update")
        #expect(a.input == .selectionOrField)
        #expect(a.output == .replace)
        #expect(a.preview == true)
        #expect(a.mineOnly == true)
        #expect(a.role == "AXTextArea")
        #expect(a.htmlRun == DefaultActions.emailHTMLRun)
        #expect(a.okExit == [0, 4])
        #expect(a.run == "mdgen polish {file} --note 'turn this into a status update; goes back into an email/message box: body only, no front matter or subject'")
    }

    @Test func expandsWebmailPromptAndGatesByAppsAndURL() throws {
        let loaded = ActionConfig.load(user: #"""
        [[action]]
        id = "exec-summary"
        title = "Executive bullets"
        apps = ["com.google.Chrome"]
        url = "outlook\\.cloud\\.microsoft"
        prompt = "rewrite as 3 executive bullets"
        """#)
        #expect(loaded.errors.isEmpty)
        let a = try #require(loaded.actions.first { $0.id == "exec-summary" })
        #expect(a.mineOnly == true)
        #expect(a.role == "AXTextArea")
        #expect(a.htmlRun == DefaultActions.emailHTMLRun)

        var outlookCtx = AppContext()
        outlookCtx.bundleID = "com.google.Chrome"
        outlookCtx.url = "https://outlook.cloud.microsoft/mail/0/"
        outlookCtx.focusedEditable = true
        outlookCtx.focusedRole = "AXTextArea"
        outlookCtx.selectionReliable = true
        #expect(ActionMatcher.items(loaded.actions, for: outlookCtx).map(\.action.id).contains("exec-summary"))

        var otherSite = outlookCtx
        otherSite.url = "https://github.com/org/repo"
        #expect(!ActionMatcher.items(loaded.actions, for: otherSite).map(\.action.id).contains("exec-summary"))

        var subjectBox = outlookCtx
        subjectBox.focusedRole = "AXTextField"
        #expect(!ActionMatcher.items(loaded.actions, for: subjectBox).map(\.action.id).contains("exec-summary"))
    }

    @Test func expandsWebexAndGenericAppPromptsWithoutMineOnly() throws {
        let loaded = ActionConfig.load(user: """
        [[action]]
        id = "webex-tldr"
        title = "Tighten for Webex"
        apps = ["Cisco-Systems.Spark"]
        prompt = "shorten to two crisp sentences"

        [[action]]
        id = "notes-clean"
        title = "Clean up note"
        apps = ["com.apple.Notes"]
        prompt = "don't drop facts; tighten wording"
        """)
        #expect(loaded.errors.isEmpty)

        let webex = try #require(loaded.actions.first { $0.id == "webex-tldr" })
        #expect(webex.mineOnly == false)
        #expect(webex.role == nil)
        #expect(webex.htmlRun == nil)
        #expect(webex.preview == true)
        #expect(webex.output == .replace)
        #expect(webex.run.contains("Webex"))

        let notes = try #require(loaded.actions.first { $0.id == "notes-clean" })
        #expect(notes.mineOnly == false)
        #expect(notes.role == nil)
        #expect(notes.htmlRun == nil)
        #expect(notes.run.contains("'don'\\''t drop facts; tighten wording; "))

        // Gated strictly to configured app
        var webexCtx = AppContext()
        webexCtx.bundleID = "Cisco-Systems.Spark"
        webexCtx.focusedEditable = true
        webexCtx.selectionReliable = true
        let webexIDs = ActionMatcher.items(loaded.actions, for: webexCtx).map(\.action.id)
        #expect(webexIDs.contains("webex-tldr"))
        #expect(!webexIDs.contains("notes-clean"))
    }

    @Test func rewriteAndPromptShellQuotingHandlesQuotesAndMetacharacters() {
        let cmd = Template.expand(
            DefaultActions.rewriteEmail,
            ["file": "/tmp/a.md", "input": "don't agree; $(whoami) & \"shorter\""]
        )
        #expect(cmd == #"mdgen polish '/tmp/a.md' --note 'rewrite as asked (no instruction = polish: clear, professional, same meaning): ''don'\''t agree; $(whoami) & "shorter"''; goes back into an email/message box: body only, no front matter or subject'"#)

        let withInputPrompt = PromptAction.polishCommand(instruction: "tone: {input}")
        let expanded = Template.expand(withInputPrompt, ["file": "/tmp/b.md", "input": "warm & brief"])
        #expect(expanded == #"mdgen polish '/tmp/b.md' --note 'tone: ''warm & brief''; goes back into an email/message box: body only, no front matter or subject'"#)
    }

    @Test func respectsExplicitOverridesAndValidatesErrors() throws {
        let ok = ActionConfig.load(user: """
        [[action]]
        id = "custom-override"
        title = "Custom"
        apps = ["com.microsoft.Outlook"]
        prompt = "make it brief"
        mine_only = false
        input = "selection"
        preview = false
        """)
        #expect(ok.errors.isEmpty)
        let a = try #require(ok.actions.first { $0.id == "custom-override" })
        #expect(a.mineOnly == false)
        #expect(a.input == .selection)
        #expect(a.preview == false)

        let bad = ActionConfig.load(user: """
        [[action]]
        id = "both"
        title = "Both"
        run = "echo hi"
        prompt = "shorten"

        [[action]]
        id = "empty-prompt"
        title = "Empty"
        prompt = "   "

        [[action]]
        id = "neither"
        title = "Neither"
        """)
        #expect(bad.errors.count == 3)
        #expect(bad.errors.contains { $0.contains("both") && $0.contains("not both") })
        #expect(bad.errors.contains { $0.contains("empty-prompt") && $0.contains("empty") })
        #expect(bad.errors.contains { $0.contains("neither") && $0.contains("needs run or prompt") })
    }
}

@Suite struct InstantGrammarTests {
    @Test func grammarRowsPasteStraightAwayUnlessReplying() {   // fresh draft: no preview; replies keep it
        let a = ActionConfig.load(user: nil).actions
        for id in ["fix-grammar-email", "fix-grammar-email-desktop"] { #expect(a.first { $0.id == id }?.instantUnlessReply == true) }
        #expect(a.first { $0.id == "rewrite-email" }?.instantUnlessReply == false)
        for id in ["rewrite-email", "rewrite-email-desktop", "webex-rewrite"] { #expect(a.first { $0.id == id }?.askOptional == true) }
    }
}
