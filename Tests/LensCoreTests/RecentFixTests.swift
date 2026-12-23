import Testing
import Foundation
@testable import LensCore

/// The Recent Files flood, bulk drops as one row, the "more than 10 files" question, ⌘F by name, and every listed key having a handler.
@Suite struct RecentFixTests {
    let home = "/Users/t"
    typealias Ev = RecentLedger.Event

    final class Disk: @unchecked Sendable {
        var present: Set<String> = []
        var env: RecentEnv { RecentEnv(present: { [self] in present.contains($0) }, origin: { _ in nil }) }
    }

    // MARK: the cross-check never re-adds what the cap evicted

    @Test func crossCheckDoesNotReAddEvictedOrOlderFiles() {
        var l = RecentLedger(home: home, limit: 20)   // the cap is max(20, limit)
        let mine = (0..<30).map { RecentEntry(path: "\(home)/Documents/f\($0).txt", at: 1000 + Double($0) * 60, why: .created) }
        l.merge(found: mine)
        // 30 files, cap 20 but items keep 2 × limit: nothing evicted yet. Fill past the cap so the oldest are dropped.
        let more = (0..<30).map { RecentEntry(path: "\(home)/Documents/g\($0).txt", at: 5000 + Double($0) * 60, why: .created) }
        l.merge(found: more)
        #expect(l.items.count == 40)
        let again = l.addFound(mine + more)
        #expect(again.isEmpty, "known files are not new")
        // evicted ones (the 20 oldest) are not added again either
        let old = RecentEntry(path: "\(home)/Documents/f0.txt", at: 1000, why: .created)
        #expect(l.addFound([old]).isEmpty)
        // a file older than the oldest kept entry of a full list is never added
        let ancient = RecentEntry(path: "\(home)/Documents/ancient.txt", at: 10, why: .modified)
        #expect(l.addFound([ancient]).isEmpty)
        // a genuinely newer file still is
        let fresh = RecentEntry(path: "\(home)/Documents/fresh.txt", at: 9000, why: .created)
        #expect(l.addFound([fresh]).map(\.path) == [fresh.path])
    }

    @Test func aListWithRoomStillTakesOldMissedFiles() {
        var l = RecentLedger(home: home, limit: 200)
        #expect(l.addFound([RecentEntry(path: "\(home)/a.txt", at: 5, why: .created)]).count == 1)
    }

    @Test func missSummaryNamesTheFolders() {
        let f = RecentFilesWatch.folders(of: ["\(home)/a/1", "\(home)/a/2", "\(home)/b/1", "\(home)/c/1", "\(home)/d/1"], home: home)
        #expect(f == ["~/a", "~/b", "~/c"], "most files first, three at most")
    }

    // MARK: bulk drops

    func events(_ paths: [String]) -> [Ev] { paths.map { Ev(path: $0, flags: [.created, .isFile]) } }

    @Test func aBulkDropIsOneRowAndKeepsTheOwnersFiles() {
        let d = Disk(); var l = RecentLedger(home: home, limit: 20)
        let mine = (0..<5).map { "\(home)/Documents/mine\($0).txt" }
        d.present.formUnion(mine)
        for (i, p) in mine.enumerated() { l.handle(events([p]), now: 1000 + Double(i) * 60, env: d.env) }
        let drop = (0..<2100).map { "\(home)/Downloads/big/sub\($0 % 9)/f\($0).txt" }
        d.present.formUnion(drop)
        for chunk in stride(from: 0, to: drop.count, by: 300) {
            l.handle(events(Array(drop[chunk..<min(chunk + 300, drop.count)])), now: 5000, env: d.env)
        }
        let es = l.entries(now: 5001, exists: { _ in true })
        #expect(es.count == 6, "5 own files + ONE row for the drop: \(es.count)")
        let row = es.first { $0.count != nil }
        #expect(row?.path == "\(home)/Downloads/big" && row?.count == 2100)
        #expect(mine.allSatisfy { p in es.contains { $0.path == p } }, "the owner's files stay")
        let title = RecentList.rows(es, query: "", now: Date(timeIntervalSince1970: 5001), home: home).first { $0.entry.count != nil }
        #expect(title?.name == "2,100 files in …/big" && title?.isDirectory == true)
        // the cross-check finding the same files again adds nothing
        let found = drop.map { RecentEntry(path: $0, at: 5000, why: .created) }
        #expect(l.addFound(found).isEmpty)
        // …also after a restart (the burst is saved, the files are not)
        var r = RecentLedger(home: home, limit: 20)
        r.load(l.encoded()!, now: 5002)
        #expect(r.addFound(found).isEmpty)
        #expect(r.entries(now: 5002, exists: { _ in true }).contains { $0.count == 2100 })
    }

    @Test func filesSavedOneByOneDownloadsAndScreenshotsAreNeverCollapsed() {
        let d = Disk(); var l = RecentLedger(home: home, screenshotDirs: ["\(home)/Shots"], limit: 200)
        // 40 saves, one a minute
        let saves = (0..<40).map { "\(home)/Documents/n\($0).md" }
        d.present.formUnion(saves)
        for (i, p) in saves.enumerated() { l.handle(events([p]), now: 1000 + Double(i) * 60, env: d.env) }
        // 40 screenshots in one second
        let shots = (0..<40).map { "\(home)/Shots/s\($0).png" }
        d.present.formUnion(shots)
        l.handle(events(shots), now: 9000, env: d.env)
        #expect(l.bursts.isEmpty, "saved one by one, or screenshots: no burst")
        #expect(l.all.count == 80)
        // 40 downloads at once
        let dl = RecentEnv(present: { _ in true }, origin: { _ in "Safari · x.com" })
        var m = RecentLedger(home: home, limit: 200)
        m.handle(events((0..<40).map { "\(home)/Downloads/d\($0).zip" }), now: 9000, env: dl)
        #expect(m.bursts.isEmpty && m.all.count == 40)
    }

    /// An unzip also creates its folders: the folder holding the drop must not be listed twice (same path = same row id = a blank row).
    @Test func theDropFolderIsOneRowNotTwo() {
        let d = Disk(); var l = RecentLedger(home: home, limit: 200)
        let folder = "\(home)/Downloads/gp/pkg/sub"
        let files = (0..<40).map { "\(folder)/f\($0).txt" }
        d.present.formUnion(files); d.present.insert(folder)
        l.handle([Ev(path: folder, flags: [.created, .isDir])] + files.map { Ev(path: $0, flags: [.created, .isFile]) }, now: 100, env: d.env)
        let es = l.entries(now: 101, exists: { _ in true })
        #expect(es.filter { $0.path == folder }.count == 1, "one entry for the folder: \(es.map(\.path))")
        #expect(es.first { $0.path == folder }?.count == 40, "…and it is the drop row")
        #expect(Set(RecentList.rows(es, query: "", now: Date(timeIntervalSince1970: 101), home: home).map(\.id)).count == es.count, "no two rows share an id")
        // the same folder dropped into again later: still one row, the newest drop
        let again = (0..<30).map { "\(folder)/g\($0).txt" }
        d.present.formUnion(again)
        l.handle(again.map { Ev(path: $0, flags: [.created, .isFile]) }, now: 100_000, env: d.env)
        let es2 = l.entries(now: 100_001, exists: { _ in true })
        #expect(es2.filter { $0.path == folder }.count == 1 && es2.first { $0.path == folder }?.count == 30, "\(es2.map { "\($0.path) \($0.count ?? 0)" })")
    }

    @Test func burstThresholdAndFolder() {
        let d = Disk(); var l = RecentLedger(home: home, limit: 200)
        let few = (0..<RecentBurst.minFiles - 1).map { "\(home)/p/f\($0)" }
        d.present.formUnion(few)
        l.handle(events(few), now: 100, env: d.env)
        #expect(l.bursts.isEmpty, "one short of the threshold")
        let one = "\(home)/p/last"
        d.present.insert(one)
        l.handle(events([one]), now: 100, env: d.env)
        #expect(l.bursts.map(\.folder) == ["\(home)/p"] && l.bursts.first?.count == RecentBurst.minFiles && l.all.isEmpty)
        // the deepest folder holding (nearly) all of them, never `~` itself
        #expect(RecentBurst.folder(of: (0..<30).map { "\(home)/a/b/f\($0)" } + ["\(home)/a/x"], home: home) == "\(home)/a/b")
        #expect(RecentBurst.folder(of: (0..<30).map { "\(home)/f\($0)" }, home: home) == nil)
        // a later batch of the same drop joins it; forgetting the row removes it
        let late = (0..<10).map { "\(home)/p/late\($0)" }
        d.present.formUnion(late)
        l.handle(events(late), now: 110, env: d.env)
        #expect(l.bursts.first?.count == RecentBurst.minFiles + 10 && l.all.isEmpty)
        l.forget("\(home)/p")
        #expect(l.bursts.isEmpty)
    }

    // MARK: the question before many files

    @Test func moreThanTenFilesAsk() {
        #expect(!RecentConfirm.needsAsk(10) && RecentConfirm.needsAsk(11))
        #expect(RecentConfirm.Action.open.question(count: 181) == "Open 181 files? ⏎ again to open, Esc to cancel")
        #expect(RecentConfirm.Action.attach.question(count: 12).hasPrefix("Attach 12 files?"))
        #expect(RecentConfirm.Action.paste.question(count: 12).hasPrefix("Paste the paths of 12 files?"))
        #expect(RecentConfirm.Action.forget.question(count: 12).hasPrefix("Forget 12 files?"))
        let a = RecentConfirm.signature(pill: "recent", query: "x", paths: ["/a"])
        #expect(a != RecentConfirm.signature(pill: "recent", query: "y", paths: ["/a"]), "the filter changed")
        #expect(a != RecentConfirm.signature(pill: "screenshots", query: "x", paths: ["/a"]), "the tab changed")
        #expect(a != RecentConfirm.signature(pill: "recent", query: "x", paths: ["/a", "/b"]), "the marks changed")
    }

    @Test func commandAOnlySelectsTheFilterText() {
        let cmdA = KeyStroke(keyCode: 0, characters: "a", cmd: true)
        #expect(RecentKey.classify(cmdA, queryEmpty: true) == nil && RecentKey.classify(cmdA, queryEmpty: false) == nil)
        #expect(RecentKey.classify(KeyStroke(keyCode: 0, characters: "\u{01}", ctrl: true), queryEmpty: false) == .markAll, "⌃A marks")
    }

    // MARK: ⌘F by name

    @Test func nameQuery() {
        #expect(RecentSpotlight.nameQuery(FileFilter.parse("Invoice 2024")) == "kMDItemFSName == \"*invoice*\"cd")
        #expect(RecentSpotlight.nameQuery(FileFilter.parse("*.png")) == "kMDItemFSName == \"*.png\"cd")
        #expect(RecentSpotlight.nameQuery(FileFilter.parse("**.pdf")) == "kMDItemFSName == \"*.pdf\"cd")
        #expect(RecentSpotlight.nameQuery(FileFilter.parse("a\"b")) == "kMDItemFSName == \"*a\\\"b*\"cd")
        #expect(RecentSpotlight.nameQuery(FileFilter.parse("")) == nil)
        #expect(RecentSpotlight.nameQuery(FileFilter.parse("!draft")) == nil)
    }

    @Test func searchRulesRankingAndCap() {
        let l = RecentLedger(home: home)
        #expect(l.searchKeep("\(home)/Documents/a.pdf"))
        #expect(!l.searchKeep("\(home)/Library/Mail/a.pdf") && !l.searchKeep("/System/Library/a.pdf") && !l.searchKeep("/usr/lib/a.pdf"), "system folders")
        #expect(!l.searchKeep("\(home)/.config/a.pdf") && !l.searchKeep("\(home)/Documents/.secret/a.pdf"), "hidden folders")
        #expect(!l.searchKeep("\(home)/proj/node_modules/x/a.pdf") && !l.searchKeep("\(home)/proj/build/a.pdf") && !l.searchKeep("\(home)/proj/dist/a.pdf"), "noise folders")
        #expect(l.searchKeep("\(home)/Documents/old.log"), "by name, a .log file is found (the ignore list is for the Recent list)")
        let paths = (0..<300).map { "\(home)/Documents/inv\($0).pdf" } + ["\(home)/Library/x/inv.pdf", "\(home)/.cache/inv.pdf", "\(home)/Documents/inv5.pdf"]
        let r = RecentSearch.rank(paths, filter: FileFilter.parse("inv"), ledger: l,
                                  entry: { p in RecentEntry(path: p, at: Double(Int(p.split(separator: "v").last!.dropLast(4))!), why: .modified) })
        #expect(r.total == 300 && r.top.count == RecentFilesWatch.searchCap, "capped at 200, the total says 300")
        #expect(r.top.first?.path == "\(home)/Documents/inv299.pdf" && r.top.last?.path == "\(home)/Documents/inv100.pdf", "newest first")
    }

    @Test func searchWordsAreHonest() {
        #expect(RecentList.searchTitle == "Search all files (⌘F)")
        #expect(RecentList.searchLine(query: "tax", searching: true, found: nil, total: 0)?.hasPrefix("Searching") == true)
        #expect(RecentList.searchLine(query: "tax", searching: false, found: nil, total: 0) == nil)
        #expect(RecentList.searchLine(query: "tax", searching: false, found: [], total: 0)?.hasPrefix("No file with “tax” in its name found") == true)
        let e = RecentEntry(path: "/a", at: 1, why: .modified)
        #expect(RecentList.searchLine(query: "tax", searching: false, found: [e], total: 1) == "Search: 1 file matching “tax”, any date, newest first")
        #expect(RecentList.searchLine(query: "tax", searching: false, found: [e, e], total: 900)?.contains("newest 2 of 900") == true)
    }

    // MARK: every listed key has a handler

    /// "⌘⇧R" → a key stroke (nil: not a key, e.g. "double-click").
    static func stroke(_ token: String) -> KeyStroke? {
        var t = Substring(token.split(separator: "–").first.map(String.init) ?? token)
        var cmd = false, ctrl = false, opt = false, shift = false
        while let c = t.first, "⌘⌃⌥⇧".contains(c) {
            switch c { case "⌘": cmd = true; case "⌃": ctrl = true; case "⌥": opt = true; default: shift = true }
            t = t.dropFirst()
        }
        let codes: [String: UInt16] = ["Space": 49, "Tab": 48, "Esc": 53, "⏎": 36, "⌫": 51, "↑": 126, "↓": 125, "←": 123, "→": 124, "Home": 115, "End": 119,
                                       "a": 0, "c": 8, "e": 14, "f": 3, "k": 40, "l": 37, "m": 46, "n": 45, "o": 31, "p": 35, "r": 15, "t": 17, "u": 32, "w": 13,
                                       "x": 7, "y": 16, "z": 6, "v": 9, "/": 44, ",": 43, "1": 18, "9": 25]
        let name = String(t).count == 1 ? String(t).lowercased() : String(t)
        guard let code = codes[name] else { return nil }
        let ch = name.count == 1 ? name : ""
        return KeyStroke(keyCode: code, characters: ch, cmd: cmd, ctrl: ctrl, opt: opt, shift: shift)
    }

    /// Keys whose handler is not a classifier: the source text that proves one exists.
    static let elsewhere: [String: (file: String, needle: String)] = [
        "⌘C": ("Sources/Lens/App/LensApp.swift", "hiddenMainMenu"), "⌘X": ("Sources/Lens/App/LensApp.swift", "hiddenMainMenu"),
        "⌘V": ("Sources/Lens/App/LensApp.swift", "hiddenMainMenu"), "⌘A": ("Sources/Lens/App/LensApp.swift", "hiddenMainMenu"),
        "⌘Z": ("Sources/Lens/App/LensApp.swift", "hiddenMainMenu"), "⇧⌘Z": ("Sources/Lens/App/LensApp.swift", "hiddenMainMenu"),
        "⌘Y": ("Sources/Lens/App/LensApp.swift", "showActivity(nil)"),
        "⌃U": ("Sources/Lens/App/LensApp+Recent.swift", "\"u\", 32"),
        "⌃C": ("Sources/LensCore/RecentPill.swift", "\"c\", 8, control"),
    ]

    @Test func everyListedPaletteAndRecentKeyHasAHandler() {
        var missing: [String] = []
        for scope in [KeyScope.palette, .tools, .recent, .screenshots] {
            for row in LensKeys.rows(for: scope) {
                for token in row.keys.split(separator: " ").map(String.init) {
                    guard let k = Self.stroke(token) else { continue }   // double-click, right-click, j k …: not this test's keys
                    let handled = NavigationKey.classify(k, allowTabCycle: true, isQueryEmpty: true, allowHorizontal: true, allowBareDigits: true) != nil
                        || RecentKey.classify(k, queryEmpty: true, listFocus: true) != nil
                        || RecentKey.classify(k, queryEmpty: false, listFocus: true) != nil
                        || PillKeys.move(keyCode: k.keyCode, ctrl: k.ctrl, shift: k.shift, otherModifiers: k.cmd || k.opt, queryEmpty: true, rightOpensRow: false) != nil
                        || NavigationKey.classify(k, isQueryEmpty: false) != nil
                        || (k.keyCode == 36 && k.noModifiers)
                        || Self.elsewhere[token].map({ Self.hasHandler(file: $0.file, needle: $0.needle) }) == true
                    if !handled { missing.append("\(scope.rawValue): \(token) (\(row.does.prefix(40)))") }
                }
            }
        }
        #expect(missing.isEmpty, "keys on the sheet that nothing handles: \(missing)")
    }

    static func hasHandler(file: String, needle: String) -> Bool { UIConsistencyGuardTests.read(file).contains(needle) }

    @Test func noSettingsRowIsListed() {
        #expect(!LensKeys.everything().contains { $0.keys.contains("⌘,") || $0.does.contains("settings.toml") })
    }
}
