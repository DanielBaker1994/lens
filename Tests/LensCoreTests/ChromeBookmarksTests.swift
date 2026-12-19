import Foundation
import Testing
@testable import LensCore

@Suite struct ChromeBookmarksTests {
    private static let sampleJSON = """
    {
      "roots": {
        "bookmark_bar": {
          "type": "folder",
          "name": "Bookmarks Bar",
          "children": [
            { "type": "url", "name": "Grafana Prod", "url": "https://grafana.internal.example.com/d/prod" },
            {
              "type": "folder",
              "name": "Work",
              "children": [
                { "type": "url", "name": "Oracle Runbook", "url": "https://wiki.example.com/oracle/runbook" },
                { "type": "url", "name": "Bookmarklet", "url": "javascript:void(0)" },
                { "type": "url", "name": "Duplicate Grafana", "url": "https://grafana.internal.example.com/d/prod" }
              ]
            }
          ]
        },
        "other": {
          "type": "folder",
          "name": "Other Bookmarks",
          "children": [
            { "type": "url", "name": "GitHub Lens", "url": "https://github.com/DanielBaker1994/lens" }
          ]
        }
      }
    }
    """

    @Test func parsesNestedFoldersDedupesAndSkipsJavascript() {
        let parsed = ChromeBookmarks.parse(Data(Self.sampleJSON.utf8))
        #expect(parsed.count == 3)
        #expect(parsed[0] == ChromeBookmark(name: "Grafana Prod", url: "https://grafana.internal.example.com/d/prod", folder: ""))
        #expect(parsed[1] == ChromeBookmark(name: "Oracle Runbook", url: "https://wiki.example.com/oracle/runbook", folder: "Work"))
        #expect(parsed[2] == ChromeBookmark(name: "GitHub Lens", url: "https://github.com/DanielBaker1994/lens", folder: ""))
    }

    @Test func parsesOpenTabsAndSwitchValues() {
        let raw = "1\t2\tInbox - Outlook\thttps://outlook.office.com/mail/\n2\t1\tPR #42\thttps://github.com/DanielBaker1994/lens/pull/42\n"
        let tabs = ChromeBookmarks.parseTabs(raw)
        #expect(tabs.count == 2)
        #expect(tabs[0] == ChromeTab(windowIndex: 1, tabIndex: 2, title: "Inbox - Outlook", url: "https://outlook.office.com/mail/"))
        #expect(tabs[1] == ChromeTab(windowIndex: 2, tabIndex: 1, title: "PR #42", url: "https://github.com/DanielBaker1994/lens/pull/42"))
        #expect(ChromeBookmarks.parseTabValue("tab:2:1")?.windowIndex == 2)
        #expect(ChromeBookmarks.parseTabValue("tab:2:1")?.tabIndex == 1)
        #expect(ChromeBookmarks.parseTabValue("url:https://example.com") == nil)
        #expect(ChromeBookmarks.switchTabAppleScript(windowIndex: 2, tabIndex: 1).contains("set active tab index of w to 1"))
    }

    @Test func pickOptionsCombineTabsBookmarksAndPermissionRow() {
        let tabs = [ChromeTab(windowIndex: 1, tabIndex: 3, title: "Datadog Logs", url: "https://app.datadoghq.com/logs")]
        let bms = ChromeBookmarks.parse(Data(Self.sampleJSON.utf8))
        let options = ChromeBookmarks.pickOptions(tabs: tabs, bookmarks: bms, bookmarksPermissionDenied: true)
        #expect(options.first?.value == "tab:1:3")
        #expect(options.first?.title.hasPrefix("[Tab] Datadog Logs") == true)
        #expect(options.last?.value == ChromeBookmarks.openFDASettingsValue)
        #expect(PickOption.filter(options, query: "datadog").first?.value == "tab:1:3")
        #expect(PickOption.filter(options, query: "grf").first?.value == "url:https://grafana.internal.example.com/d/prod")
        #expect(PickOption.filter(options, query: "work oracle").first?.value == "url:https://wiki.example.com/oracle/runbook")
        #expect(PickOption.filter(options, query: "github lens").first?.value == "url:https://github.com/DanielBaker1994/lens")
    }

    @Test func loadsBookmarksAndAccountBookmarksAcrossProfiles() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("lens-chrome-bm-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let def = tmp.appendingPathComponent("Default", isDirectory: true)
        let p1 = tmp.appendingPathComponent("Profile 1", isDirectory: true)
        try FileManager.default.createDirectory(at: def, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: p1, withIntermediateDirectories: true)
        let j1 = #"{"roots":{"bookmark_bar":{"type":"folder","name":"Bar","children":[{"type":"url","name":"A","url":"https://a.example.com"}]}}}"#
        let jAcc = #"{"roots":{"bookmark_bar":{"type":"folder","name":"Bar","children":[{"type":"url","name":"Acct","url":"https://acct.example.com"}]}}}"#
        let j2 = #"{"roots":{"bookmark_bar":{"type":"folder","name":"Bar","children":[{"type":"url","name":"A dup","url":"https://a.example.com"},{"type":"url","name":"B","url":"https://b.example.com"}]}}}"#
        try Data(j1.utf8).write(to: def.appendingPathComponent("Bookmarks"))
        try Data(jAcc.utf8).write(to: def.appendingPathComponent("AccountBookmarks"))
        try Data(j2.utf8).write(to: p1.appendingPathComponent("Bookmarks"))

        let res = ChromeBookmarks.loadAllResult(chromeDir: tmp)
        #expect(!res.permissionDenied)
        #expect(res.bookmarks.map(\.name) == ["A", "Acct", "B"])
    }

    @Test func sectionsSeparateTabsAndBookmarksWithCapAndOpenJoin() {
        let tabs = (1...8).map { i in
            ChromeTab(windowIndex: i <= 4 ? 1 : 2, tabIndex: i, title: "Tab \(i)", url: i == 2 ? "https://grafana.internal.example.com/d/prod/" : "https://example.com/\(i)", active: i == 3)
        }
        let bms = ChromeBookmarks.parse(Data(Self.sampleJSON.utf8))
        let all = ChromeBookmarks.sections(query: "", scope: .all, tabs: tabs, bookmarks: bms, tabCapInAll: 6)
        #expect(all.count == 2)
        #expect(all[0].title == "OPEN TABS · 8")
        #expect(all[0].items.count == 7, "6 capped tabs + 1 moreTabs row")
        if case .tab(_, let idx, let active) = all[0].items[0].kind {
            #expect(idx == 3 && active, "active tab comes first on empty query")
        } else { Issue.record("expected active tab first") }
        #expect(all[0].items.last?.kind == .moreTabs(hiddenCount: 2))
        #expect(all[1].title == "BOOKMARKS · 3")
        if case .bookmark(_, let openTab) = all[1].items[0].kind {
            #expect(openTab == ChromeItem.TabRef(window: 1, index: 2), "already-open bookmark joins by URL")
        } else { Issue.record("expected bookmark with openTab") }

        let tabsOnly = ChromeBookmarks.sections(query: "", scope: .tabs, tabs: tabs, bookmarks: bms, tabCapInAll: 6)
        #expect(tabsOnly.count == 1 && tabsOnly[0].items.count == 8, "Open Tabs scope is uncapped")

        let bmFiltered = ChromeBookmarks.sections(query: "work oracle", scope: .bookmarks, tabs: tabs, bookmarks: bms)
        #expect(bmFiltered.count == 1 && bmFiltered[0].items.first?.title == "Oracle Runbook")

        let tcc = ChromeBookmarks.sections(query: "", scope: .all, tabs: [], bookmarks: [], bookmarksPermissionDenied: true)
        #expect(tcc.count == 1 && tcc[0].items.first?.kind == .allowFullDiskAccess)

        #expect(ChromeScope.all.next == .tabs && ChromeScope.tabs.next == .bookmarks && ChromeScope.bookmarks.next == .all)
    }

    @Test func quickCatalogChromeActionsAdaptToTabVsBookmarkAndMultiSelect() {
        let tabItem = ChromeItem(id: "tab:1:1", title: "Docs", url: "https://docs.example.com", host: "docs.example.com", kind: .tab(window: 1, index: 1, active: true))
        let tabItem2 = ChromeItem(id: "tab:1:3", title: "Jira", url: "https://jira.example.com", host: "jira.example.com", kind: .tab(window: 1, index: 3, active: false))
        let tabActions = QuickCatalog.chrome(targets: [tabItem], scope: .all)
        #expect(tabActions.contains { $0.id == "chrome.close-tab" } && tabActions.contains { $0.id == "chrome.copy-md" })

        let bmOpen = ChromeItem(id: "bm:0", title: "Grafana", url: "https://grafana.example.com", host: "grafana.example.com", kind: .bookmark(folder: "Ops", openTab: .init(window: 1, index: 2)))
        let bm2 = ChromeItem(id: "bm:1", title: "Wiki", url: "https://wiki.example.com", host: "wiki.example.com", kind: .bookmark(folder: "Work", openTab: nil))
        let bmActions = QuickCatalog.chrome(targets: [bmOpen], scope: .bookmarks)
        #expect(bmActions.contains { $0.id == "chrome.switch-open" } && bmActions.contains { $0.id == "chrome.open-window" })

        // Multi-select cardinality (2+ bookmarks & 2+ tabs)
        let multiBM = QuickCatalog.chrome(targets: [bmOpen, bm2], markedCount: 2, scope: .bookmarks)
        #expect(multiBM.first { $0.id == "chrome.open" }?.title == "Open 2 Bookmarks in New Tabs")
        #expect(multiBM.first { $0.id == "chrome.copy-url" }?.title == "Copy 2 URLs")
        #expect(multiBM.contains { $0.id == "chrome.clear-marks" })

        let multiTab = QuickCatalog.chrome(targets: [tabItem, tabItem2], markedCount: 2, scope: .tabs)
        #expect(multiTab.first { $0.id == "chrome.close-tab" }?.title == "Close 2 Tabs")

        // Multi-tab close AppleScript must sort descending so indices never shift
        let closeScript = ChromeBookmarks.closeTabsAppleScript([.init(window: 1, index: 1), .init(window: 1, index: 5), .init(window: 2, index: 2)])
        let idxW2 = closeScript.range(of: "close tab 2 of window 2")!.lowerBound
        let idxW1T5 = closeScript.range(of: "close tab 5 of window 1")!.lowerBound
        let idxW1T1 = closeScript.range(of: "close tab 1 of window 1")!.lowerBound
        #expect(idxW2 < idxW1T5 && idxW1T5 < idxW1T1)

        // targets() and toggleAll()
        let shown = [tabItem, tabItem2, ChromeItem(id: "more-tabs", title: "+ 1", url: "", host: "", kind: .moreTabs(hiddenCount: 1))]
        let marked = ChromeBookmarks.toggleAll(shown, marked: [])
        #expect(marked == Set(["tab:1:1", "tab:1:3"]), "toggleAll skips non-markable rows")
        #expect(ChromeBookmarks.targets(shown, marked: marked, cursor: 0).count == 2)
        #expect(ChromeBookmarks.toggleAll(shown, marked: marked).isEmpty)
    }

    @Test func displayURLAndFolder() {
        #expect(ChromeBookmarks.displayURL("https://www.github.com/a/b?x=1#y") == "github.com/a/b")
        #expect(ChromeBookmarks.displayURL("https://github.com/a/b/") == "github.com/a/b")
        #expect(ChromeBookmarks.displayURL("https://example.com/") == "example.com")
        #expect(ChromeBookmarks.displayURL("https://example.com?q=1") == "example.com")
        #expect(ChromeBookmarks.displayURL("not a url") == "not a url")
        #expect(ChromeBookmarks.displayFolder("Work / Docs / API") == "Work › Docs › API")
        #expect(ChromeBookmarks.displayFolder("Bar") == "Bar")
        #expect(ChromeBookmarks.displayFolder("") == "")
    }

    @Test func bookmarkFoldersOpenAllNestedAndPreserveCrossFolderURLs() throws {
        let json = """
        {
          "roots": {
            "bookmark_bar": {
              "type": "folder",
              "name": "Bookmarks Bar",
              "children": [
                { "type": "url", "name": "Grafana", "url": "https://grafana.example.com" },
                {
                  "type": "folder",
                  "name": "Work",
                  "children": [
                    { "type": "url", "name": "Jira", "url": "https://jira.example.com" },
                    {
                      "type": "folder",
                      "name": "Ops",
                      "children": [
                        { "type": "url", "name": "Grafana Ops", "url": "https://grafana.example.com" },
                        { "type": "url", "name": "PagerDuty", "url": "https://pagerduty.example.com" }
                      ]
                    }
                  ]
                },
                {
                  "type": "folder",
                  "name": "Solo",
                  "children": [
                    { "type": "url", "name": "Only One", "url": "https://solo.example.com" }
                  ]
                }
              ]
            }
          }
        }
        """
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("lens-chrome-folders-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let def = tmp.appendingPathComponent("Default", isDirectory: true)
        try FileManager.default.createDirectory(at: def, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: def.appendingPathComponent("Bookmarks"))
        // AccountBookmarks duplicates the same folder — must deduplicate within each folder
        try Data(json.utf8).write(to: def.appendingPathComponent("AccountBookmarks"))

        let res = ChromeBookmarks.loadAllData(chromeDir: tmp)
        #expect(!res.permissionDenied)
        // Globally deduped bookmarks still have 4 unique URLs
        #expect(res.bookmarks.count == 4)
        // Folders with >= 2 bookmarks: "Work" (Jira + Grafana Ops + PagerDuty = 3) and "Work / Ops" (Grafana Ops + PagerDuty = 2); "Solo" (1) omitted
        #expect(res.folders.map(\.path) == ["Work", "Work / Ops"])
        #expect(res.folders[0].urls == ["https://jira.example.com", "https://grafana.example.com", "https://pagerduty.example.com"])
        #expect(res.folders[1].urls == ["https://grafana.example.com", "https://pagerduty.example.com"])

        // Sections: folders appear in .all and .bookmarks, not .tabs
        let all = ChromeBookmarks.sections(query: "", scope: .all, tabs: [], bookmarks: res.bookmarks, folders: res.folders)
        #expect(all.map(\.id) == ["folders", "bookmarks"])
        #expect(all[0].title == "BOOKMARK FOLDERS · 2")
        #expect(all[0].items.map(\.title) == ["Work", "Work › Ops"])
        #expect(all[0].items[0].host == "Jira · Grafana Ops · PagerDuty")

        let tabsOnly = ChromeBookmarks.sections(query: "", scope: .tabs, tabs: [], bookmarks: res.bookmarks, folders: res.folders)
        #expect(tabsOnly.isEmpty)

        // Query "open all" finds all folders; query "pagerduty" matches only the bookmark (never opens the whole folder on Enter)
        let openAllQuery = ChromeBookmarks.sections(query: "open all", scope: .all, tabs: [], bookmarks: res.bookmarks, folders: res.folders)
        #expect(openAllQuery.map(\.id) == ["folders"])
        #expect(openAllQuery[0].items.count == 2)

        let bookmarkQuery = ChromeBookmarks.sections(query: "pagerduty", scope: .all, tabs: [], bookmarks: res.bookmarks, folders: res.folders)
        #expect(bookmarkQuery.map(\.id) == ["bookmarks"])
        #expect(bookmarkQuery[0].items.first?.title == "PagerDuty")

        // pickOptions includes [Folder] entries with folder: prefix
        let picks = ChromeBookmarks.pickOptions(tabs: [], bookmarks: res.bookmarks, folders: res.folders)
        #expect(picks.contains { $0.value == "folder:Work" && $0.title.contains("Open all 3 bookmarks") })
        #expect(picks.contains { $0.value == "folder:Work / Ops" && $0.title.contains("Open all 2 bookmarks") })
    }

    @Test func chromeFolderQuickActionsMultiSelectAndToggleAll() {
        let bmA = ChromeBookmark(name: "Jira", url: "https://jira.example.com", folder: "Work")
        let bmB = ChromeBookmark(name: "Wiki", url: "https://wiki.example.com", folder: "Work")
        let bmC = ChromeBookmark(name: "News", url: "https://news.example.com", folder: "Morning")
        let bmD = ChromeBookmark(name: "Mail", url: "https://mail.example.com", folder: "Morning")
        let workFolder = ChromeBookmarkFolder(path: "Work", bookmarks: [bmA, bmB])
        let morningFolder = ChromeBookmarkFolder(path: "Morning", bookmarks: [bmC, bmD])

        let folderItem1 = ChromeItem(id: "folder:Work", title: "Work", url: "", host: "Jira · Wiki", kind: .bookmarkFolder(path: "Work", bookmarks: [bmA, bmB]))
        let folderItem2 = ChromeItem(id: "folder:Morning", title: "Morning", url: "", host: "News · Mail", kind: .bookmarkFolder(path: "Morning", bookmarks: [bmC, bmD]))
        let bmItem = ChromeItem(id: "bm:0", title: "Jira", url: "https://jira.example.com", host: "jira.example.com", kind: .bookmark(folder: "Work", openTab: nil))

        // Single folder QuickActions
        let folderActions = QuickCatalog.chrome(targets: [folderItem1], scope: .bookmarks, folders: [workFolder, morningFolder])
        #expect(folderActions.first { $0.id == "chrome.open" }?.title == "Open All 2 Bookmarks in New Tabs")
        #expect(folderActions.first { $0.id == "chrome.open-window" }?.title == "Open All 2 in New Window")
        #expect(folderActions.first { $0.id == "chrome.copy-url" }?.title == "Copy 2 URLs")
        #expect(folderActions.first { $0.id == "chrome.copy-md" }?.title == "Copy 2 Markdown Links")

        // Single bookmark inside a multi-bookmark folder offers Open All in Folder in ⌘K
        let bmActions = QuickCatalog.chrome(targets: [bmItem], scope: .bookmarks, folders: [workFolder])
        #expect(bmActions.first { $0.id == "chrome.open-folder" }?.title == "Open All in “Work” (2)")
        #expect(bmActions.contains { $0.id == "chrome.open-folder-window" })

        // Multi-select 2 folders (4 unique URLs)
        let multiFolders = QuickCatalog.chrome(targets: [folderItem1, folderItem2], markedCount: 2, scope: .bookmarks, folders: [workFolder, morningFolder])
        #expect(multiFolders.first { $0.id == "chrome.open" }?.title == "Open 4 Bookmarks in New Tabs")
        #expect(multiFolders.first { $0.id == "chrome.copy-url" }?.title == "Copy 4 URLs")
        #expect(ChromeBookmarks.bookmarkURLs(for: [folderItem1, bmItem]).count == 2, "overlapping bookmark + folder deduplicates URLs")

        // ⌃A skips folder rows when individual bookmarks are shown too, but marks folder rows when only folders are shown
        let mixedShown = [folderItem1, bmItem]
        #expect(ChromeBookmarks.toggleAll(mixedShown, marked: []) == Set(["bm:0"]))
        let foldersOnlyShown = [folderItem1, folderItem2]
        #expect(ChromeBookmarks.toggleAll(foldersOnlyShown, marked: []) == Set(["folder:Work", "folder:Morning"]))
    }
}
