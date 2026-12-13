import Testing
import Foundation
@testable import LensCore

@Suite struct ShotListTests {
    func file(_ n: String, _ t: Double, size: Int = 2048) -> ShotList.File {
        ShotList.File(path: "/h/\(n)", modified: Date(timeIntervalSince1970: t), size: size)
    }

    @Test func scanKeepsPicturesNewestFirst() throws {
        let d = NSTemporaryDirectory() + "shotlist-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: d) }
        for (n, t) in [("a.png", 100.0), ("b.JPG", 300), ("c.txt", 400), (".hid.png", 500), ("d.png", 200)] {
            FileManager.default.createFile(atPath: d + "/" + n, contents: Data([1, 2, 3]))
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: t)], ofItemAtPath: d + "/" + n)
        }
        try FileManager.default.createDirectory(atPath: d + "/sub.png", withIntermediateDirectories: true)
        #expect(ShotList.scan(dir: d).map { ($0.path as NSString).lastPathComponent } == ["b.JPG", "d.png", "a.png"])
        #expect(ShotList.scan(dir: d, limit: 2).count == 2)
        #expect(ShotList.scan(dir: d + "/missing").isEmpty)
    }

    @Test func rowsFilterAndLabel() {
        let fs = [file("shot-1.png", 3, size: 340_000), file("shot-2.png", 2, size: 2_500_000), file("note.jpg", 1, size: 10)]
        let all = ShotList.rows(fs, query: "", now: Date(timeIntervalSince1970: 100), home: "/nohome")
        #expect(all.map(\.name) == ["shot-1.png", "shot-2.png", "note.jpg"])
        #expect(all.map(\.why) == ["340 KB", "2.5 MB", "1 KB"])
        #expect(all[0].entry.why == .screenshot)
        #expect(ShotList.rows(fs, query: "*.jpg", now: Date(), home: "/nohome").map(\.name) == ["note.jpg"])
        #expect(ShotList.rows(fs, query: "!shot-1", now: Date(), home: "/nohome").map(\.name) == ["shot-2.png", "note.jpg"])
        #expect(ShotList.rows([], query: "", now: Date()).isEmpty)
    }

    @Test func thumbKeyChangesWithMtime() {
        #expect(ShotList.thumbKey(file("a.png", 1)) == ShotList.thumbKey(file("a.png", 1)))
        #expect(ShotList.thumbKey(file("a.png", 1)) != ShotList.thumbKey(file("a.png", 2)))
        #expect(ShotList.thumbKey(file("a.png", 1)) != ShotList.thumbKey(file("b.png", 1)))
    }

    @Test func emptyStatesAndFooter() {
        #expect(ShotList.emptyMessage(query: "x", folder: "~/s", folderExists: true) == "Nothing matches “x”.")
        #expect(ShotList.emptyMessage(query: "", folder: "~/s", folderExists: true).hasPrefix("No screenshots yet"))
        #expect(ShotList.emptyMessage(query: "", folder: "~/s", folderExists: false).hasPrefix("No screenshot folder yet"))
        #expect(!ShotList.footer(marked: 1, verb: "Copy", esc: "Esc Close").contains("⌘M"))
        #expect(ShotList.footer(marked: 2, verb: "Copy", esc: "Esc Close").contains("⌘M Merge") && ShotList.footer(marked: 2, verb: "Copy", esc: "x").hasPrefix("⏎ Copy 2"))
        #expect(ShotList.markedLine(3, verb: "Copy").contains("⌘M"))
        #expect(ShotList.footer(marked: 0, verb: "Preview", esc: "Esc", filterTyped: true).contains("↓ Space Mark"), "filter typed: ↓ first")
        #expect(ShotList.footer(marked: 0, verb: "Preview", esc: "Esc").contains("⇧Space Look"))
    }

    @Test func keysAndMenu() {
        func k(_ code: UInt16, _ ch: String, shift: Bool = false) -> KeyStroke { KeyStroke(keyCode: code, characters: ch, cmd: true, shift: shift) }
        #expect(RecentKey.classify(k(14, "e"), queryEmpty: false) == .edit)
        #expect(RecentKey.classify(k(46, "m"), queryEmpty: false) == .merge)
        #expect(RecentKey.classify(k(17, "t"), queryEmpty: true) == .copyText)
        #expect(RecentKey.classify(k(46, "m", shift: true), queryEmpty: false) == .copyMarkdown)
        #expect(RecentKey.classify(k(5, "g"), queryEmpty: false) == nil, "the overlay's grid has no key any more")
        #expect(RecentKey.classify(k(NavigationKey.Code.delete, ""), queryEmpty: true) == .forget)
        #expect(RecentKey.classify(k(NavigationKey.Code.delete, ""), queryEmpty: true, shots: true) == nil, "no Forget on Recent Screenshots")
        let one = RecentCommand.menu(count: 1, allImages: true, helper: true, shots: true)
        #expect(one.contains(.editScreenshot) && one.contains(.copyText) && !one.contains(.mergeScreenshots))
        #expect(one.contains(.preview) && one.contains(.useHere), "one picture: the preview, and ⏎'s old action kept in the menu")
        let two = RecentCommand.menu(count: 2, allImages: true, helper: true, shots: true)
        #expect(two.contains(.mergeScreenshots) && !two.contains(.rename) && !two.contains(.preview) && !two.contains(.useHere))
        #expect(!RecentCommand.menu(count: 2, allImages: false, helper: true, shots: true).contains(.mergeScreenshots))
        #expect(!RecentCommand.menu(count: 1, allImages: false, helper: true).contains(.preview), "not a picture: no preview")
        #expect(!one.contains(.forget) && !two.contains(.forget), "Forget does nothing on Recent Screenshots: the list is the folder")
        #expect(RecentCommand.menu(count: 1, allImages: false, helper: true).contains(.forget), "Recent Files keeps Forget")
        #expect(RecentCommand.mergeScreenshots.shotRequest(paths: ["/a", "/b"]) == .merge(["/a", "/b"]))
        #expect(RecentCommand.mergeScreenshots.shotRequest(paths: ["/a"]) == nil)
        #expect(ShotHelper.line(.merge(["/a", "/b"])) == "merge\t/a\t/b\n")
        #expect(ShotHelper.line(.preview("/a b.png")) == "preview\t/a b.png\n")
    }

    @Test func previewRule() {
        #expect(RecentList.opensPreview(targets: 1, isImage: true))
        #expect(!RecentList.opensPreview(targets: 1, isImage: false), "a non-picture keeps ⏎'s old action")
        #expect(!RecentList.opensPreview(targets: 2, isImage: true), "several marked rows keep ⏎'s old action")
        #expect(!RecentList.opensPreview(targets: 0, isImage: true))
        #expect(ShotList.footer(marked: 0, verb: "Preview", esc: "Esc Close").hasPrefix("⏎ Preview"))
        #expect(RecentCommand.useHere.title(verb: "Attach") == "Attach" && RecentCommand.open.title(verb: "Attach") == "Open")
    }

    @Test func doctorLine() {
        #expect(ShotHistoryStatus(folder: "~/s", exists: false, count: 0).doctorLine.mark == "--")
        let ok = ShotHistoryStatus(folder: "~/s", exists: true, count: 3).doctorLine
        #expect(ok.mark == "ok" && ok.text.contains("3 pictures in ~/s"))
    }
}
