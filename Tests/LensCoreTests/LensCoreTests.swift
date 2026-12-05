import Testing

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
        id = "refresh-aerospace"
        title = "x"
        enabled = false
        [[action]]
        id = "mine"
        title = "Mine"
        run = "echo"
        """)
        #expect(l.errors.isEmpty)
        #expect(!l.actions.contains { $0.id == "refresh-aerospace" })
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
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://outlook.live.com/mail/0/"; $0.focusedEditable = true; $0.selectionReliable = true }
        let items = ActionMatcher.items(actions, for: c)
        #expect(items.first?.action.id == "polish-email")
        #expect(!items.contains { $0.action.id == "polish-selection" })   // nothing selected, and AX says so
    }

    @Test func otherSiteHidesPolishEmail() {
        let c = ctx { $0.bundleID = "com.google.Chrome"; $0.url = "https://news.ycombinator.com" }
        #expect(!ActionMatcher.items(actions, for: c).contains { $0.action.id == "polish-email" })
    }

    @Test func pathUnderMouseGetsPathActions() {
        let c = ctx { $0.bundleID = "Cisco-Systems.Spark"; $0.underMouse = "logs are in /var/log/app/x.log ok" }
        let items = ActionMatcher.items(actions, for: c)
        #expect(items.first?.action.id == "path-open")
        #expect(items.first?.title == "Open /var/log/app/x.log")
    }

    @Test func unknownSelectionStillOffersSelectionActions() {
        let c = ctx { $0.bundleID = "com.electron.x"; $0.selectionReliable = false }
        #expect(ActionMatcher.items(actions, for: c).contains { $0.action.id == "polish-selection" })
    }

    @Test func fuzzyFilter() {
        let c = ctx { $0.bundleID = "x" }
        let f = ActionMatcher.filter(ActionMatcher.items(actions, for: c), query: "refaero")
        #expect(f.map(\.action.id) == ["refresh-aerospace"])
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
