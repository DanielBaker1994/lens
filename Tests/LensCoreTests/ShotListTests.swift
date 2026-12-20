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
        #expect(ShotList.footer(marked: 1, verb: "Open") == "⏎ Open   Space Mark   Tab Next tab", "three quiet anchors")
        #expect(ShotList.footer(marked: 2, verb: "Open").hasPrefix("⏎ Open 2") && !ShotList.footer(marked: 2, verb: "Open").contains("⌘M"))
        #expect(ShotList.markedLine(3, verb: "Open").contains("⌘E") && !ShotList.markedLine(3, verb: "Open").contains("⌘M"))
        #expect(ShotList.footer(marked: 0, verb: "Open", filterTyped: true).contains("↓ Space Mark"), "filter typed: ↓ first")
        #expect(!ShotList.footer(marked: 0, verb: "Open").contains("Space Look") && !ShotList.footer(marked: 0, verb: "Open").contains("⇧Space"))
    }

    @Test func keysAndMenu() {
        func k(_ code: UInt16, _ ch: String, shift: Bool = false) -> KeyStroke { KeyStroke(keyCode: code, characters: ch, cmd: true, shift: shift) }
        #expect(RecentKey.classify(k(14, "e"), queryEmpty: false) == .edit)
        #expect(RecentKey.classify(k(46, "m"), queryEmpty: false) == .edit)
        #expect(RecentKey.classify(k(17, "t"), queryEmpty: true) == .copyText)
        #expect(RecentKey.classify(k(46, "m", shift: true), queryEmpty: false) == .copyMarkdown)
        #expect(RecentKey.classify(k(5, "g"), queryEmpty: false) == nil, "the overlay's grid has no key any more")
        #expect(RecentKey.classify(k(NavigationKey.Code.delete, ""), queryEmpty: true) == .forget)
        #expect(RecentKey.classify(k(NavigationKey.Code.delete, ""), queryEmpty: true, shots: true) == nil, "no Forget on Recent Screenshots")
        let one = RecentCommand.menu(count: 1, allImages: true, helper: true, shots: true)
        #expect(one.contains(.editScreenshot) && one.contains(.copyText) && one.contains(.openWith))
        #expect(one.contains(.open) && one.contains(.openWith), "one picture: Open (the floating preview) and Open With…")
        let two = RecentCommand.menu(count: 2, allImages: true, helper: true, shots: true)
        #expect(two.contains(.editScreenshot) && !two.contains(.rename), "2+ pictures: the editor stacks them, no separate merge row")
        #expect(!RecentCommand.menu(count: 2, allImages: false, helper: true, shots: true).contains(.editScreenshot))
        #expect(!one.contains(.forget) && !two.contains(.forget), "Forget does nothing on Recent Screenshots: the list is the folder")
        #expect(RecentCommand.menu(count: 1, allImages: false, helper: true).contains(.forget), "Recent Files keeps Forget")
        #expect(RecentCommand.editScreenshot.shotRequest(paths: ["/a", "/b"]) == .merge(["/a", "/b"]))
        #expect(RecentCommand.editScreenshot.shotRequest(paths: ["/a"]) == .edit("/a"))
        #expect(ShotHelper.line(.merge(["/a", "/b"])) == "merge\t/a\t/b\n")
        #expect(ShotHelper.line(.preview("/a b.png")) == "preview\t/a b.png\n")
    }

    @Test func openRule() {
        func plan(_ k: [FilePreview.Kind]) -> RecentList.OpenPlan { RecentList.openPlan(kinds: k) }
        #expect(plan([.image]).pictures == [0] && plan([.image]).picturesIn == .picture, "one picture: lens-shot's popup")
        #expect(plan([.image, .image]).picturesIn == .editor && plan([.image, .image]).pictures == [0, 1] && plan([.image, .image]).system.isEmpty, "2+ pictures: the Screenshot Editor, never Preview")
        #expect(plan([.image, .text]).picturesIn == .editor && plan([.image, .text]).text == 1 && plan([.image, .text]).system.isEmpty, "picture + text: editor + text viewer")
        #expect(plan([.image, .pdf, .image]).pictures == [0, 2] && plan([.image, .pdf, .image]).system == [1], "the pictures never land in system")
        #expect(plan([.text]).text == 0 && plan([.text]).pictures.isEmpty)
        #expect(plan([.text, .text]).system == [0, 1] && plan([.text, .text]).text == nil)
        #expect(plan([.pdf]).system == [0] && plan([.binary]).system == [0] && plan([.folder]).system == [0])
        #expect(RecentEnter.open.verb(targets: 2, allImages: true) == "Open in Editor" && RecentEnter.open.verb(targets: 1, allImages: true) == "Open")
        #expect(RecentEnter.open.verb(targets: 2, allImages: false) == "Open" && RecentEnter.attach.verb(targets: 3, allImages: true) == "Attach")
        #expect(RecentCommand.open.hint(verb: "Open in Editor") == "⏎")
        #expect(ShotList.footer(marked: 0, verb: "Open").hasPrefix("⏎ Open"))
        #expect(RecentCommand.open.title(verb: "Attach") == "Attach" && RecentCommand.open.title(verb: "Open") == "Open")
        #expect(RecentCommand.open.hint(verb: "Open") == "⏎" && RecentCommand.open.hint(verb: "Attach") == "⌘O", "where ⏎ attaches, Open is ⌘O")
    }

    @Test func doctorLine() {
        #expect(ShotHistoryStatus(folder: "~/s", exists: false, count: 0).doctorLine.mark == "--")
        let ok = ShotHistoryStatus(folder: "~/s", exists: true, count: 3).doctorLine
        #expect(ok.mark == "ok" && ok.text.contains("3 pictures in ~/s"))
    }
}
