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

        // No folder section anywhere: only individual bookmarks
        let all = ChromeBookmarks.sections(query: "", scope: .all, tabs: [], bookmarks: res.bookmarks)
        #expect(all.map(\.id) == ["bookmarks"])
        #expect(!all.flatMap(\.items).contains { $0.title.contains("Work ›") || $0.url.isEmpty })
        let bmScope = ChromeBookmarks.sections(query: "", scope: .bookmarks, tabs: [], bookmarks: res.bookmarks)
        #expect(bmScope.map(\.id) == ["bookmarks"])
        #expect(ChromeBookmarks.sections(query: "", scope: .tabs, tabs: [], bookmarks: res.bookmarks).isEmpty)

        // Typing a folder name finds the bookmarks inside it, never a folder row
        let folderQuery = ChromeBookmarks.sections(query: "ops", scope: .all, tabs: [], bookmarks: res.bookmarks)
        #expect(folderQuery.map(\.id) == ["bookmarks"])
        #expect(Set(folderQuery[0].items.map(\.title)).contains("PagerDuty"))
        #expect(folderQuery[0].items.allSatisfy { $0.isBookmark })

        let bookmarkQuery = ChromeBookmarks.sections(query: "pagerduty", scope: .all, tabs: [], bookmarks: res.bookmarks)
        #expect(bookmarkQuery[0].items.first?.title == "PagerDuty")

        // The pick list has tabs and single bookmarks only
        let picks = ChromeBookmarks.pickOptions(tabs: [], bookmarks: res.bookmarks)
        #expect(picks.count == res.bookmarks.count)
        #expect(!picks.contains { $0.value.hasPrefix("folder:") || $0.title.contains("[Folder]") })
    }

    @Test func chromeOpenAllInFolderOnlyInQuickActions() {
        let bmA = ChromeBookmark(name: "Jira", url: "https://jira.example.com", folder: "Work / Ops")
        let bmB = ChromeBookmark(name: "Wiki", url: "https://wiki.example.com", folder: "Work / Ops")
        let root = ChromeBookmark(name: "Root", url: "https://root.example.com", folder: "")
        let folder = ChromeBookmarkFolder(path: "Work / Ops", bookmarks: [bmA, bmB])
        let item = ChromeItem(id: "bm:0", title: "Jira", url: bmA.url, host: "jira.example.com", kind: .bookmark(folder: "Work / Ops", openTab: nil))
        let rootItem = ChromeItem(id: "bm:1", title: "Root", url: root.url, host: "root.example.com", kind: .bookmark(folder: "", openTab: nil))

        let acts = QuickCatalog.chrome(targets: [item], scope: .bookmarks, folders: [folder])
        #expect(acts.first { $0.id == "chrome.open" }?.title == "Open in New Tab")
        #expect(acts.first { $0.id == "chrome.open-folder" }?.title == "Open All in “Work › Ops” (2)")
        #expect(acts.contains { $0.id == "chrome.open-folder-window" })
        let ids = acts.map(\.id)
        #expect(ids.firstIndex(of: "chrome.open-window")! < ids.firstIndex(of: "chrome.open-folder")!)

        let rootActs = QuickCatalog.chrome(targets: [rootItem], scope: .bookmarks, folders: [folder])
        #expect(!rootActs.contains { $0.id == "chrome.open-folder" || $0.id == "chrome.open-folder-window" })

        // ⌃A marks every shown tab/bookmark row
        #expect(ChromeBookmarks.toggleAll([item, rootItem], marked: []) == Set(["bm:0", "bm:1"]))
        // 2+ marked bookmarks: open exactly those
        let multi = QuickCatalog.chrome(targets: [item, rootItem], markedCount: 2, scope: .bookmarks, folders: [folder])
        #expect(multi.first { $0.id == "chrome.open" }?.title == "Open 2 Bookmarks in New Tabs")
    }
}
