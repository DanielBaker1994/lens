import Testing
import Foundation
import CoreServices
@testable import LensCore

/// The Recent ledger: every rule without events, xattrs or a disk (the env closures stand in for them).
@Suite struct RecentLedgerTests {
    let home = "/Users/t"
    typealias Ev = RecentLedger.Event

    final class Disk: @unchecked Sendable {
        var present: Set<String> = []
        var origins: [String: String] = [:]
        var env: RecentEnv { RecentEnv(present: { [self] in present.contains($0) }, origin: { [self] in origins[$0] }) }
    }

    func ledger(screenshotDirs: [String] = []) -> RecentLedger { RecentLedger(home: home, screenshotDirs: screenshotDirs) }
    static let file: RecentFlags = [.isFile]

    @Test func flagValuesMatchCoreServices() {
        #expect(RecentFlags.created.rawValue == UInt32(kFSEventStreamEventFlagItemCreated))
        #expect(RecentFlags.removed.rawValue == UInt32(kFSEventStreamEventFlagItemRemoved))
        #expect(RecentFlags.renamed.rawValue == UInt32(kFSEventStreamEventFlagItemRenamed))
        #expect(RecentFlags.modified.rawValue == UInt32(kFSEventStreamEventFlagItemModified))
        #expect(RecentFlags.isFile.rawValue == UInt32(kFSEventStreamEventFlagItemIsFile))
        #expect(RecentFlags.isDir.rawValue == UInt32(kFSEventStreamEventFlagItemIsDir))
    }

    @Test func aNewFileIsCreatedAndNoiseIsNot() {
        let d = Disk(); var l = ledger()
        let names = ["a.txt", ".hidden", "x.crdownload", "notes.txt~", "mod.pyc", "build/out.bin", "node_modules/p/i.js", "Z.app/Contents/x", "b.swp"]
        for n in names { d.present.insert("\(home)/\(n)") }
        l.handle(names.map { Ev(path: "\(home)/\($0)", flags: [.created, .isFile]) }, now: 1000, env: d.env)
        #expect(l.all.map(\.path) == ["\(home)/a.txt"])
        #expect(l.all.first?.why == .created)
    }

    @Test func scope() {
        let l = ledger()
        #expect(l.inScope("\(home)/Downloads/a"))
        #expect(!l.inScope("\(home)/Library/Preferences/a"))
        #expect(!l.inScope("\(home)/Files/server/a"))   // the NFS mount
        #expect(!l.inScope("/Applications/a"))
        #expect(l.inScope("/private/tmp/x"))
        let d = Disk(); var m = ledger()
        d.present.insert("/private/tmp/r.txt")
        m.handle([Ev(path: "/tmp/r.txt", flags: [.created, .isFile])], now: 5, env: d.env)   // FSEvents' short form
        #expect(m.all.map(\.path) == ["/private/tmp/r.txt"])
    }

    @Test func downloadsKeepTheirOriginAndWhy() {
        let d = Disk(); var l = ledger()
        let p = "\(home)/Downloads/r.pdf"
        d.present.insert(p); d.origins[p] = "Safari · example.com"
        l.handle([Ev(path: p, flags: [.created, .isFile])], now: 100, env: d.env)
        #expect(l.all.first?.why == .downloaded && l.all.first?.source == "Safari · example.com")
        l.handle([Ev(path: p, flags: [.modified, .isFile])], now: 100 + 4000, env: d.env)   // edited much later
        #expect(l.all.first?.why == .downloaded)
    }

    @Test func screenshotsByNameAndByFolder() {
        let d = Disk(); var l = ledger(screenshotDirs: ["\(home)/Shots"])
        let a = "\(home)/Desktop/Screenshot 2026-12-11 at 10.00.00.png", b = "\(home)/Shots/x.png"
        d.present.formUnion([a, b])
        l.handle([Ev(path: a, flags: [.created, .isFile]), Ev(path: b, flags: [.created, .isFile])], now: 10, env: d.env)
        #expect(Set(l.all.map(\.why)) == [.screenshot])
    }

    @Test func aFreshFileEditedLaterIsModified() {
        let d = Disk(); var l = ledger()
        let p = "\(home)/n.txt"; d.present.insert(p)
        l.handle([Ev(path: p, flags: [.created, .isFile])], now: 100, env: d.env)
        l.handle([Ev(path: p, flags: [.modified, .isFile])], now: 160, env: d.env)
        #expect(l.all.first?.why == .created)       // still the same minute
        l.handle([Ev(path: p, flags: [.modified, .isFile])], now: 2000, env: d.env)
        #expect(l.all.first?.why == .modified)
    }

    @Test func aRenameIsPairedByInodeAndKeepsTheEntry() {
        let d = Disk(); var l = ledger()
        let old = "\(home)/Downloads/x.pdf", new = "\(home)/Docs/y.pdf"
        d.present.insert(old); d.origins[old] = "Safari"
        l.handle([Ev(path: old, flags: [.created, .isFile])], now: 100, env: d.env)
        d.present = [new]; d.origins = [:]                       // the move: old is gone, new is there
        l.handle([Ev(path: old, flags: [.renamed, .isFile], id: 9), Ev(path: new, flags: [.renamed, .isFile], id: 9)], now: 110, env: d.env)
        #expect(l.all.map(\.path) == [new])
        #expect(l.all.first?.why == .downloaded, "a moved download is still a download")
    }

    @Test func movedInFromAnUntrackedFolderIsCopied() {
        let d = Disk(); var l = ledger()
        let old = "\(home)/Other/x.txt", new = "\(home)/Dest/x.txt"
        d.present = [new]
        l.handle([Ev(path: old, flags: [.renamed, .isFile], id: 4), Ev(path: new, flags: [.renamed, .isFile], id: 4)], now: 50, env: d.env)
        #expect(l.all.first?.why == .copied)
    }

    @Test func aFolderRenameTakesWhatIsInsideIt() {
        let d = Disk(); var l = ledger()
        let a = "\(home)/proj/a.txt"; d.present.insert(a)
        l.handle([Ev(path: a, flags: [.created, .isFile])], now: 10, env: d.env)
        d.present = ["\(home)/proj2/a.txt", "\(home)/proj2"]
        l.handle([Ev(path: "\(home)/proj", flags: [.renamed, .isDir], id: 2), Ev(path: "\(home)/proj2", flags: [.renamed, .isDir], id: 2)], now: 20, env: d.env)
        #expect(l.all.map(\.path).contains("\(home)/proj2/a.txt"))
        #expect(!l.all.map(\.path).contains(a))
    }

    @Test func aCaseOnlyRenameDoesNotKeepTheOldName() {
        let d = Disk(); var l = ledger()
        d.present = ["\(home)/readme.md"]
        l.handle([Ev(path: "\(home)/readme.md", flags: [.created, .isFile])], now: 1, env: d.env)
        d.present = ["\(home)/README.md"]                        // `present` is exact-case: the old spelling is gone
        l.handle([Ev(path: "\(home)/readme.md", flags: [.renamed, .isFile], id: 3), Ev(path: "\(home)/README.md", flags: [.renamed, .isFile], id: 3)], now: 2, env: d.env)
        #expect(l.all.map(\.path) == ["\(home)/README.md"])
    }

    @Test func removedFilesLeave() {
        let d = Disk(); var l = ledger()
        let p = "\(home)/a.txt"; d.present.insert(p)
        l.handle([Ev(path: p, flags: [.created, .isFile])], now: 1, env: d.env)
        d.present = []
        l.handle([Ev(path: p, flags: [.removed, .isFile])], now: 2, env: d.env)
        #expect(l.all.isEmpty)
    }

    @Test func ownChangesAreRecordedAndRenamesCarry() {
        let d = Disk(); var l = ledger()
        let p = "\(home)/Documents/n.md", q = "\(home)/Documents/m.md"
        d.present = [p]
        l.ownChange(old: nil, new: p, why: .filefast, now: 5, env: d.env)
        #expect(l.all.first?.why == .filefast)
        d.present = [q]
        l.ownChange(old: p, new: q, now: 9, env: d.env)
        #expect(l.all.map(\.path) == [q] && l.all.first?.why == .filefast)
    }

    @Test func forgetDropsAFileAndEntriesAreNewestFirstWithinDays() {
        var l = ledger()
        l.merge(found: [RecentEntry(path: "\(home)/old.txt", at: 100, why: .modified),
                        RecentEntry(path: "\(home)/b.txt", at: 90_000, why: .created),
                        RecentEntry(path: "\(home)/c.txt", at: 100_000, why: .created)])
        let now = 100_000.0
        #expect(l.entries(now: now, days: 14, exists: { _ in true }).map(\.path) == ["\(home)/c.txt", "\(home)/b.txt", "\(home)/old.txt"])
        #expect(l.entries(now: now + 14 * 86400 - 50, days: 14, exists: { _ in true }).map(\.path) == ["\(home)/c.txt"])
        #expect(l.entries(now: now, days: 14, exists: { $0 != "\(home)/b.txt" }).count == 2)   // gone from disk
        l.forget("\(home)/c.txt")
        #expect(!l.all.map(\.path).contains("\(home)/c.txt"))
    }

    @Test func saveAndLoadRoundTrip() {
        var l = ledger()
        l.merge(found: [RecentEntry(path: "\(home)/a.txt", at: 500, why: .downloaded, source: "AirDrop"),
                        RecentEntry(path: "\(home)/ancient.txt", at: 1, why: .modified)])
        let data = l.encoded()!
        var m = ledger(); m.load(data, now: 600, days: 14)
        #expect(m.all.map(\.path).sorted() == ["\(home)/a.txt", "\(home)/ancient.txt"].sorted() || m.all.map(\.path) == ["\(home)/a.txt"])
        #expect(m.all.first { $0.path == "\(home)/a.txt" }?.source == "AirDrop")
        var n = ledger(); n.load(data, now: 600 + 20 * 86400, days: 14)
        #expect(n.all.isEmpty)
        var o = RecentLedger(home: home, ignore: RecentIgnore(patterns: ["*.txt"])); o.load(data, now: 600, days: 14)
        #expect(o.all.isEmpty, "a new ignore rule also hides what was saved")
        // iCloud Drive rows saved by an older Lens are dropped on load
        var old = ledger()
        old.items["\(home)/Library/Mobile Documents/com~apple~CloudDocs/n.md"] = .init(at: 500, why: .modified, source: nil)
        old.items["\(home)/Library/CloudStorage/OneDrive-X/b.docx"] = .init(at: 500, why: .modified, source: nil)
        var q = ledger(); q.load(old.encoded()!, now: 600, days: 14)
        #expect(q.all.map(\.path) == ["\(home)/Library/CloudStorage/OneDrive-X/b.docx"], "no iCloud rows, OneDrive stays")
        var bad = ledger(); bad.load(Data("nope".utf8), now: 1)
        #expect(bad.all.isEmpty)
    }

    @Test func originText() {
        #expect(RecentFilesWatch.describeOrigin(quarantine: "0083;5f3c;Safari;ABC", whereFromHost: "example.com") == "Safari · example.com")
        #expect(RecentFilesWatch.describeOrigin(quarantine: "0081;5f3c;sharingd;ABC", whereFromHost: "x.com") == "AirDrop")
        #expect(RecentFilesWatch.describeOrigin(quarantine: "0081;5f3c;;ABC", whereFromHost: nil) == "downloaded")
        #expect(RecentFilesWatch.describeOrigin(quarantine: "0083;1;Google Chrome;U", whereFromHost: nil) == "Google Chrome")
    }

    @Test func presentIsExactCaseOnDisk() throws {
        let dir = NSTemporaryDirectory() + "recent-present-\(getpid())"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try "x".write(toFile: dir + "/Readme.md", atomically: true, encoding: .utf8)
        #expect(RecentFilesWatch.present(dir + "/Readme.md"))
        #expect(!RecentFilesWatch.present(dir + "/nope.md"))
        #expect(!RecentFilesWatch.present(dir + "/README.MD"), "same file, other spelling: not present")
    }
}

@Suite struct RecentIgnoreTests {
    @Test func defaultsAndCustomRules() {
        let r = RecentIgnore(patterns: RecentIgnore.defaults + ["*.psd", "~/Music/Music", "scratch/"])
        let home = NSHomeDirectory()
        #expect(r.ignores("/Users/me/a.pyc"))
        #expect(r.ignores("/Users/me/proj/build/out.bin"))
        #expect(r.ignores("/Users/me/x.psd"))
        #expect(r.ignores(home + "/Music/Music/lib.db"))
        #expect(r.ignores("/Users/me/scratch/a.txt"))
        #expect(!r.ignores("/Users/me/report.pdf"))
        #expect(!r.ignores("/Users/me/buildings.txt"), "a folder rule needs the whole folder name")
    }
}

@Suite struct RecentPillLogicTests {
    func e(_ p: String, _ at: Double, _ why: RecentWhy = .created, _ src: String? = nil) -> RecentEntry { RecentEntry(path: p, at: at, why: why, source: src) }

    @Test func rowsShowNameFolderWhyAge() {
        let now = Date(timeIntervalSince1970: 10_000)
        let rows = RecentList.rows([e("/Users/me/Downloads/r.pdf", 9_700, .downloaded, "Safari · example.com")], query: "", now: now, home: "/Users/me")
        #expect(rows.count == 1)
        #expect(rows[0].name == "r.pdf" && rows[0].folder == "~/Downloads")
        #expect(rows[0].why == "downloaded · Safari · example.com" && rows[0].age == "5 min ago")
    }

    @Test func lensGlobsFilterTheList() {
        let list = [e("/Users/me/a.png", 3), e("/Users/me/Docs/b.pdf", 2), e("/Users/me/Docs/draft.pdf", 1)]
        let now = Date(timeIntervalSince1970: 5)
        func names(_ q: String) -> [String] { RecentList.rows(list, query: q, now: now, home: "/Users/me").map(\.name) }
        #expect(names("") == ["a.png", "b.pdf", "draft.pdf"])
        #expect(names("*.png") == ["a.png"])
        #expect(names("**.pdf !draft") == ["b.pdf"])
        #expect(names("docs") == ["b.pdf", "draft.pdf"])
    }

    @Test func targetsAreMarksElseCursor() {
        let rows = RecentList.rows([e("/Users/me/a", 3), e("/Users/me/b", 2), e("/Users/me/c", 1)], query: "", now: Date(), home: "/Users/me")
        #expect(RecentList.targets(rows, marked: [], cursor: 1).map(\.name) == ["b"])
        #expect(RecentList.targets(rows, marked: ["/Users/me/c", "/Users/me/a"], cursor: 1).map(\.name) == ["a", "c"])
        #expect(RecentList.targets(rows, marked: [], cursor: 7).isEmpty)
        let all = RecentList.toggleAll(rows, marked: [])
        #expect(all.count == 3 && RecentList.toggleAll(rows, marked: all).isEmpty)
        #expect(RecentList.toggle("x", in: ["x"]).isEmpty && RecentList.toggle("x", in: []) == ["x"])
    }

    @Test func enterDependsOnTheAppInFront() {
        #expect(RecentEnter.resolve(bundleID: "com.microsoft.Outlook", url: nil) == .attach)
        #expect(RecentEnter.resolve(bundleID: "com.google.Chrome", url: "https://outlook.office.com/mail/") == .attach)
        #expect(RecentEnter.resolve(bundleID: "com.google.Chrome", url: "https://mail.google.com/mail/u/0/") == .attach)
        #expect(RecentEnter.resolve(bundleID: "com.google.Chrome", url: "https://example.com") == .open)
        #expect(RecentEnter.resolve(bundleID: "Cisco-Systems.Spark", url: nil) == .attachWebex)
        #expect(RecentEnter.resolve(bundleID: "com.mitchellh.ghostty", url: nil) == .pastePath)
        #expect(RecentEnter.resolve(bundleID: "com.apple.finder", url: nil) == .open, "Finder in front: ⏎ opens (Reveal in Finder is a row)")
        #expect(RecentEnter.resolve(bundleID: "com.apple.TextEdit", url: nil) == .open)
        #expect([RecentEnter.attach, .attachWebex, .pastePath, .open].map(\.verb) == ["Attach", "Attach to this chat", "Paste path", "Open"])
        #expect(RecentEnter.promptLine(["/a b/c.txt", "/d.txt"]) == "'/a b/c.txt' '/d.txt' ")
    }

    @Test func keys() {
        func k(_ code: UInt16, _ ch: String = "", cmd: Bool = false, ctrl: Bool = false, shift: Bool = false) -> KeyStroke {
            KeyStroke(keyCode: code, characters: ch, cmd: cmd, ctrl: ctrl, shift: shift)
        }
        #expect(RecentKey.classify(k(49, " "), queryEmpty: true) == .mark)
        #expect(RecentKey.classify(k(49, " "), queryEmpty: false) == nil, "a space in the filter is typing")
        #expect(RecentKey.classify(k(49, " ", shift: true), queryEmpty: true) == nil, "⇧Space (Quick Look) is gone: ⏎ opens the viewer")
        #expect(RecentKey.classify(k(48, "\t"), queryEmpty: true) == nil, "Tab is the next control, never a mark")
        #expect(RecentKey.classify(k(48, "\t"), queryEmpty: false) == nil)
        #expect(RecentKey.classify(k(48, "\t", shift: true), queryEmpty: true) == nil)
        #expect(RecentKey.classify(k(49, " "), queryEmpty: false, listFocus: true) == .mark, "Space marks while the list has the keyboard")
        #expect(RecentKey.classify(k(3, "f", cmd: true), queryEmpty: false) == .searchAll)
        #expect(RecentKey.classify(k(18, "1", cmd: true), queryEmpty: false) == .row(0), "⌘1 runs row 1 mid-filter")
        #expect(RecentKey.classify(k(25, "9", cmd: true), queryEmpty: true) == .row(8))
        #expect(RecentKey.classify(k(0, "\u{01}", ctrl: true), queryEmpty: false) == .markAll)
        #expect(RecentKey.classify(k(40, "k", cmd: true), queryEmpty: false) == .menu)
        #expect(RecentKey.classify(k(8, "c", cmd: true, shift: true), queryEmpty: false) == .copyFile)
        #expect(RecentKey.classify(k(31, "o", cmd: true), queryEmpty: false) == .open)
        #expect(RecentKey.classify(k(15, "r", cmd: true, shift: true), queryEmpty: false) == .reveal)
        #expect(RecentKey.classify(k(15, "r", cmd: true), queryEmpty: false) == .rename)
        #expect(RecentKey.classify(k(51, "\u{7f}", cmd: true), queryEmpty: false) == .forget)
        #expect(RecentKey.classify(k(18, "1"), queryEmpty: true) == .row(0))
        #expect(RecentKey.classify(k(25, "9"), queryEmpty: true) == .row(8))
        #expect(RecentKey.classify(k(18, "1"), queryEmpty: false) == nil, "digits typed into a filter filter")
        #expect(RecentKey.classify(k(8, "c", cmd: true), queryEmpty: false) == nil, "⌘C with text in the filter copies the text")
        #expect(RecentKey.classify(k(8, "c", cmd: true), queryEmpty: true) == .copyPath)
    }

    @Test func menuAndImageRows() {
        let one = RecentCommand.menu(count: 1, allImages: false, helper: true)
        #expect(one.map(\.title) == ["Open", "Open With…", "Reveal in Finder", "Copy Path", "Copy File", "Upload to Server…", "Add to a Set…", "Rename…", "Forget"])
        let img = RecentCommand.menu(count: 1, allImages: true, helper: true)
        #expect(img.contains(.editScreenshot) && img.contains(.copyText))
        #expect(!RecentCommand.menu(count: 1, allImages: true, helper: false).contains(.copyText))
        #expect(!RecentCommand.menu(count: 3, allImages: true, helper: true).contains(.rename))
        #expect(RecentCommand.editScreenshot.shotRequest(paths: ["/a.png"]) == .edit("/a.png"))
        #expect(RecentCommand.editScreenshot.shotRequest(paths: ["/a.png", "/b.png"]) == .merge(["/a.png", "/b.png"]))
        #expect(RecentCommand.copyText.shotRequest(paths: ["/a.png"]) == .copyText(["/a.png"]))
        #expect(RecentCommand.open.shotRequest(paths: ["/a"]) == nil)
    }

    @Test func imageBytesAndMarkdown() {
        #expect(RecentList.isImage(header: [0x89, 0x50, 0x4E, 0x47, 0x0D]))
        #expect(RecentList.isImage(header: [0xFF, 0xD8, 0xFF, 0xE0]))
        #expect(RecentList.isImage(header: Array("RIFF1234WEBPVP8 ".utf8)))
        #expect(RecentList.isImage(header: [0, 0, 0, 0x18] + Array("ftypheic".utf8)))
        #expect(!RecentList.isImage(header: Array("%PDF-1.7".utf8)))
        #expect(!RecentList.isImage(header: []))
        #expect(RecentList.markdown(["/a/b c.png", "/d.png"]) == "![](/a/b%20c.png)\n![](/d.png)")
    }

    @Test func settings() {
        let s = RecentSettings.parse(["ignore": .array([.string("*.psd"), .string("")]), "days": .int(30), "limit": .int(5)])
        #expect(s.ignore == ["*.psd"] && s.days == 30 && s.limit == 20 && s.include.isEmpty)
        #expect(RecentSettings.parse(["include": .array([.string("~/.config/nvim"), .string("")])]).include == ["~/.config/nvim"])
        #expect(s.ignoreRules.ignores("/Users/x/a.psd") && s.ignoreRules.ignores("/Users/x/a.pyc"))
        #expect(RecentSettings.parse([:]) == RecentSettings())
    }
}

@Suite("Recent Files row menu (Open · Copy · Pictures · Organize)")
struct RecentMenuCleanupTests {
    @Test func noOverlappingOpenPreviewQuickLookMerge() {
        let raw = Set(RecentCommand.allCases.map(\.rawValue))
        for gone in ["quickLook", "preview", "useHere", "mergeScreenshots"] { #expect(!raw.contains(gone), "`\(gone)` was folded into Open / the editor") }
        #expect(raw.contains("openWith") && raw.contains("open"))
        #expect(RecentCommand.allCases.map(\.title).count == Set(RecentCommand.allCases.map(\.title)).count, "no two rows with one title")
    }

    @Test func groupsAreInOrderWithoutEmptyOnes() {
        let text = RecentCommand.groups(count: 1, allImages: false, helper: true)
        #expect(text.map(\.group.rawValue) == ["Open", "Copy", "Organize"])
        #expect(text[0].commands == [.open, .openWith, .reveal] && text[1].commands == [.copyPath, .copyFile] && text[2].commands == [.upload, .addToSet, .rename, .forget])
        let pics = RecentCommand.groups(count: 1, allImages: true, helper: true)
        #expect(pics.map(\.group.rawValue) == ["Open", "Copy", "Pictures", "Organize"])
        #expect(pics[1].commands == [.copyPath, .copyFile, .copyMarkdown] && pics[2].commands == [.editScreenshot, .copyText])
        let shots = RecentCommand.groups(count: 3, allImages: true, helper: true, shots: true)
        #expect(!shots.flatMap(\.commands).contains(.forget) && !shots.flatMap(\.commands).contains(.rename), "no Forget on Recent Screenshots, no Rename for several")
        #expect(shots.flatMap(\.commands).contains(.editScreenshot), "2+ pictures: the editor takes them")
        let noHelper = RecentCommand.groups(count: 1, allImages: true, helper: false).flatMap(\.commands)
        #expect(!noHelper.contains(.editScreenshot) && !noHelper.contains(.copyText) && noHelper.contains(.copyMarkdown))
        #expect(RecentCommand.menu(count: 1, allImages: false, helper: true) == RecentCommand.groups(count: 1, allImages: false, helper: true).flatMap(\.commands))
    }

    @Test func openWithIsInEveryMenu() {
        for (n, img) in [(1, false), (1, true), (4, true), (2, false)] { #expect(RecentCommand.menu(count: n, allImages: img, helper: true).contains(.openWith)) }
        #expect(RecentCommand.openWith.title == "Open With…" && RecentCommand.openWith.hint == nil)
    }

    @Test func mCommandStillWorksSilently() {
        let m = KeyStroke(keyCode: 46, characters: "m", cmd: true)
        #expect(RecentKey.classify(m, queryEmpty: false) == .edit, "⌘M muscle memory goes to the editor")
        #expect(RecentCommand.allCases.allSatisfy { $0.hint != "⌘M" }, "⌘M is no longer advertised")
    }

    @Test func fileKindsThatOpenInLens() {
        let enc = Data("hello\n".utf8)
        #expect(FilePreview.classify(path: "/a/b.md", isDirectory: false, exists: true, headerBytes: enc) == .text)
        #expect(RecentList.viewer(targets: 1, kind: .text, helper: true) == .text)
    }
}
