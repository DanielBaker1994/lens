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

    @Test func pickOptionsFuzzyMatchNameFolderAndHost() {
        let options = ChromeBookmarks.pickOptions(ChromeBookmarks.parse(Data(Self.sampleJSON.utf8)))
        #expect(PickOption.filter(options, query: "grf").first?.value == "https://grafana.internal.example.com/d/prod")
        #expect(PickOption.filter(options, query: "work oracle").first?.value == "https://wiki.example.com/oracle/runbook")
        #expect(PickOption.filter(options, query: "github lens").first?.value == "https://github.com/DanielBaker1994/lens")
    }

    @Test func loadsAcrossDefaultAndProfileDirectories() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("lens-chrome-bm-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let def = tmp.appendingPathComponent("Default", isDirectory: true)
        let p1 = tmp.appendingPathComponent("Profile 1", isDirectory: true)
        try FileManager.default.createDirectory(at: def, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: p1, withIntermediateDirectories: true)
        let j1 = #"{"roots":{"bookmark_bar":{"type":"folder","name":"Bar","children":[{"type":"url","name":"A","url":"https://a.example.com"}]}}}"#
        let j2 = #"{"roots":{"bookmark_bar":{"type":"folder","name":"Bar","children":[{"type":"url","name":"A dup","url":"https://a.example.com"},{"type":"url","name":"B","url":"https://b.example.com"}]}}}"#
        try Data(j1.utf8).write(to: def.appendingPathComponent("Bookmarks"))
        try Data(j2.utf8).write(to: p1.appendingPathComponent("Bookmarks"))

        let all = ChromeBookmarks.loadAll(chromeDir: tmp)
        #expect(all.map(\.name) == ["A", "B"])
    }
}
