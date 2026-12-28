import Testing
import Foundation
@testable import LensCore

@Suite struct RealPathTests {
    @Test func enterOpensARealPathAndClosesOnAWrongOne() {
        let hit = RealPath.Hit(path: "/a", isDirectory: false, modified: nil, readable: true)
        func e(_ q: String, _ l: RealPath.Lookup?, moved: Bool = false) -> RealPath.Enter { RealPath.enter(query: q, lookup: l, movedInList: moved) }
        #expect(e("/a", .found(hit, children: [])) == .open)
        #expect(e("/nope", .missing) == .close)
        #expect(e("/a", .partial([hit])) == .close)
        #expect(e("/a", .partial([hit]), moved: true) == .normal)
        #expect(e("/a", nil) == .wait)
        #expect(e("/a", .slow) == .wait)
        #expect(e("report", nil) == .normal)
    }

    let home = "/Users/t"
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let old = Date(timeIntervalSince1970: 1_700_000_000 - 2 * 365 * 86400)

    /// A fake disk: path → (isDir, readable); children derived from the paths.
    func fs(_ files: [String: Bool] = [:], dirs: Set<String> = [], unreadable: Set<String> = []) -> RealPathFS {
        let all = Set(files.keys).union(dirs)
        let d = old
        return RealPathFS(
            stat: { p in
                if p == "/" || dirs.contains(p) { return RealPathStat(isDirectory: true, modified: d, readable: !unreadable.contains(p)) }
                return all.contains(p) ? RealPathStat(isDirectory: false, modified: d, readable: !unreadable.contains(p)) : nil
            },
            children: { dir in
                guard dir == "/" || dirs.contains(dir) else { return nil }
                let pre = dir == "/" ? "/" : dir + "/"
                return all.filter { $0.hasPrefix(pre) && !$0.dropFirst(pre.count).contains("/") && $0 != dir }.map { String($0.dropFirst(pre.count)) }
            })
    }
    func look(_ q: String, _ f: RealPathFS) -> RealPath.Lookup { RealPath.lookup(q, home: home, fs: f) }
    func path(_ l: RealPath.Lookup) -> String? { if case .found(let h, _) = l { return h.path }; return nil }

    @Test func notPathsAreFilters() {
        for q in ["", "  ", "report", "*.png", "a/b", "!x", "~user", "http://x"] {
            #expect(look(q, fs()) == .notAPath, "\(q)")
            #expect(!RealPath.looksLikePath(q))
        }
        for q in ["/", "~", "~/x", "'/a'", "file:///a", " /a\n"] { #expect(RealPath.looksLikePath(q), "\(q)") }
    }

    @Test func plainAndTilde() {
        let f = fs(["/Users/t/a b.txt": true, "/Users/t/.hid": true], dirs: ["/Users/t"])
        #expect(path(look("/Users/t/a b.txt", f)) == "/Users/t/a b.txt")
        #expect(path(look("~/a b.txt", f)) == "/Users/t/a b.txt")
        #expect(path(look("~/.hid", f)) == "/Users/t/.hid")
        #expect(path(look("~", f)) == "/Users/t")
    }

    @Test func pastedForms() {
        let f = fs(["/Users/t/a b.txt": true, "/Users/t/é ü.md": true], dirs: ["/Users/t", "/Users/t/dir"])
        let want = "/Users/t/a b.txt"
        for q in ["  /Users/t/a b.txt\n", "'/Users/t/a b.txt'", "\"/Users/t/a b.txt\"", "/Users/t/a\\ b.txt", "file:///Users/t/a%20b.txt",
                  "file://localhost/Users/t/a%20b.txt", "/Users/t/a b.txt:12", "/Users/t/a b.txt:12:3", "'/Users/t/a b.txt':7", "~/a\\ b.txt:1"] {
            #expect(path(look(q, f)) == want, "\(q)")
        }
        #expect(path(look("/Users/t/é ü.md", f)) == "/Users/t/é ü.md")
        #expect(path(look("file:///Users/t/%C3%A9%20%C3%BC.md", f)) == "/Users/t/é ü.md")
        #expect(path(look("/Users/t/dir/", f)) == "/Users/t/dir")
        if case .found(let h, _) = look("/Users/t/a b.txt:12:3", f) { #expect(h.line == 12 && h.column == 3) } else { Issue.record("no hit") }
    }

    @Test func literalNameWins() {
        let f = fs(["/Users/t/a:12": true, "/Users/t/a": true, "/Users/t/it's": true, "/Users/t/'q'": true])
        if case .found(let h, _) = look("/Users/t/a:12", f) { #expect(h.path == "/Users/t/a:12" && h.line == nil) } else { Issue.record("no hit") }
        if case .found(let h, _) = look("/Users/t/a:13", f) { #expect(h.path == "/Users/t/a" && h.line == 13) } else { Issue.record("no hit") }
        #expect(path(look("/Users/t/it's", f)) == "/Users/t/it's")
        #expect(path(look("/Users/t/'q'", f)) == "/Users/t/'q'", "a real name with quotes in it, tried literally")
    }

    @Test func folderListsChildrenCapped() {
        var files: [String: Bool] = [:]
        for i in 0..<80 { files["/d/f\(i)"] = true }
        files["/d/.dot"] = true
        let l = look("/d", fs(files, dirs: ["/d"]))
        guard case .found(let h, let kids) = l else { Issue.record("no folder"); return }
        #expect(h.isDirectory)
        #expect(kids.count == 50)
        #expect(kids.first?.path == "/d/.dot" || kids.first?.path == "/d/f0")
        let names = kids.map { ($0.path as NSString).lastPathComponent }
        #expect(names == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    @Test func partialNarrowsParent() {
        let f = fs(["/d/report.pdf": true, "/d/Readme": true, "/d/zzz": true, "/d/old-report": true], dirs: ["/d"])
        guard case .partial(let p) = look("/d/re", f) else { Issue.record("not partial"); return }
        #expect(p.map(\.path) == ["/d/Readme", "/d/report.pdf"], "prefix, case-insensitive, by name")
        guard case .partial(let c) = look("/d/port", f) else { Issue.record("not partial"); return }
        #expect(c.map(\.path) == ["/d/old-report", "/d/report.pdf"], "no prefix match: contains")
        #expect(look("/d/qqq", f) == .missing)
        #expect(look("/nodir/x", f) == .missing)
        #expect(look("/", fs()) != .missing)
    }

    @Test func unreadable() {
        let f = fs(["/d/secret": true], dirs: ["/d"], unreadable: ["/d/secret"])
        guard case .found(let h, _) = look("/d/secret", f) else { Issue.record("no hit"); return }
        #expect(!h.readable)
        let rows = RecentList.rows([], query: "/d/secret", now: now, home: home, real: look("/d/secret", f))
        #expect(rows.first?.problem != nil)
        #expect(rows.first?.why == "can't open: no read permission")
    }

    // MARK: merge into the Recent rows

    func e(_ p: String, _ at: Double, _ why: RecentWhy = .created) -> RecentEntry { RecentEntry(path: p, at: at, why: why) }

    @Test func realRowComesFirstOnceWithItsDate() {
        let f = fs(["/Users/t/old.txt": true, "/Users/t/new.txt": true], dirs: ["/Users/t"])
        let ents = [e("/Users/t/new.txt", now.timeIntervalSince1970 - 5), e("/Users/t/old.txt", now.timeIntervalSince1970 - 60)]
        let q = "/Users/t/old.txt"
        let rows = RecentList.rows(ents, query: q, now: now, home: home, real: look(q, f), timeZone: TimeZone(identifier: "UTC")!)
        #expect(rows.first?.path == q)
        #expect(rows.filter { $0.path == q }.count == 1, "shown once")
        #expect(rows.first?.why == "created", "a recent entry keeps its why")
        let age = RecentList.dateLabel(old, now: now, timeZone: TimeZone(identifier: "UTC")!)
        #expect(rows.first?.age == age)
        #expect(age.count == 10 && age.hasPrefix("20"))
    }

    @Test func notRecentAndIgnoredStillShows() {
        let f = fs(["/Users/t/.cache/build/x.pyc": true])
        let q = "/Users/t/.cache/build/x.pyc"
        let rows = RecentList.rows([], query: q, now: now, home: home, real: look(q, f))
        #expect(rows.map(\.path) == [q])
        #expect(rows[0].why == "file")
    }

    @Test func folderRowAndChildrenThenRecents() {
        let f = fs(["/d/a": true, "/d/b": true], dirs: ["/d", "/d/sub"])
        let ents = [e("/d/b", 100), e("/d/other", 90)]
        let rows = RecentList.rows(ents, query: "/d", now: now, home: home, real: look("/d", f))
        #expect(rows.map(\.path) == ["/d", "/d/a", "/d/b", "/d/sub", "/d/other"])
        #expect(rows[0].isDirectory && rows[0].why == "folder")
        #expect(rows[3].isDirectory)
    }

    @Test func missingSaysSo() {
        #expect(RecentList.realNote(look("/nope/x", fs())) == "No file at that path")
        #expect(RecentList.realNote(look("/", fs())) == nil)
        #expect(RecentList.realNote(nil) == nil)
        #expect(RecentList.rows([e("/a", 1)], query: "zzz", now: now, home: home, real: .notAPath).isEmpty)
    }

    @Test func slashAndTildeAreNotShortcuts() {
        func k(_ code: UInt16, _ c: String, shift: Bool = false) -> KeyStroke {
            KeyStroke(keyCode: code, characters: c, shift: shift)
        }
        #expect(RecentKey.classify(k(44, "/"), queryEmpty: true) == nil)
        #expect(RecentKey.classify(k(50, "~", shift: true), queryEmpty: true) == nil)
        #expect(RecentKey.classify(k(44, "/"), queryEmpty: false) == nil)
    }
}
