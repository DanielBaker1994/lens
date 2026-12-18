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
}
