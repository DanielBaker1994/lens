import Testing
import Foundation
@testable import LensCore

/// Recent must be complete: scope (cloud folders, dot repos, `include`, screenshot folder, `$TMPDIR` documents), the saved
/// event id, the gap rules, Spotlight's part, the coverage line, the Tools rows, Tab.
@Suite struct RecentCoverageTests {
    let home = "/Users/t"
    let tmp = "/private/var/folders/ab/xyz/T"
    typealias Ev = RecentLedger.Event
    final class Disk: @unchecked Sendable {
        var present: Set<String> = []
        var env: RecentEnv { RecentEnv(present: { [self] in present.contains($0) }, origin: { _ in nil }, stamp: { [self] in stamps[$0] }) }
        var stamps: [String: Double] = [:]
    }
    func ledger(repos: Set<String> = [], include: [String] = [], shots: [String] = []) -> RecentLedger {
        var l = RecentLedger(home: home, screenshotDirs: shots, tmpDir: tmp)
        l.repoCheck = { repos.contains($0) }
        l.includeDirs = include
        return l
    }

    // MARK: scope

    @Test func cloudFoldersAreInTheRestOfLibraryIsNot() {
        let l = ledger()
        #expect(l.keep("\(home)/Library/CloudStorage/OneDrive-Test/Budget.docx"))
        #expect(l.keep("\(home)/Library/CloudStorage/Dropbox/a/b.pdf"))
        #expect(l.keep("\(home)/Library/Mobile Documents/com~apple~CloudDocs/Notes/x.md"))
        #expect(!l.keep("\(home)/Library/Application Support/Foo/x.pdf"))
        #expect(!l.keep("\(home)/Library/Caches/x.pdf"))
        #expect(!l.keep("\(home)/Files/server/x.pdf"), "the sshfs mount stays out")
    }

    @Test func providerScratchAndConflictFilesAreIgnored() {
        let l = ledger()
        for n in ["Report (conflicted copy 2026-12-12).docx", "a.docx.tmp.driveupload", "desktop.ini", "~$Budget.xlsx", "x.odtmp", "Budget (Case Conflict).xlsx", ".Budget.docx.icloud"] {
            #expect(!l.keep("\(home)/Library/CloudStorage/OneDrive-Test/\(n)"), Comment(rawValue: n))
        }
        #expect(l.keep("\(home)/Library/CloudStorage/OneDrive-Test/Budget.docx"))
        #expect(l.keep("\(home)/Documents/Report (conflicted copy).docx"), "the rule is for the provider folders only")
    }

    @Test func dotFolderIsKeptWhenItIsAGitRepo() {
        let l = ledger(repos: ["\(home)/.dotfiles"])
        #expect(l.keep("\(home)/.dotfiles/zsh/zshrc"))
        #expect(l.keep("\(home)/.dotfiles/CONVENTIONS.md"))
        #expect(!l.keep("\(home)/.dotfiles/.git/index"), ".git stays out")
        #expect(!l.keep("\(home)/.dotfiles/.git/objects/ab/cd"))
        #expect(!l.keep("\(home)/.config/foo/a.toml"), "a dot folder that is not a repo stays out")
        #expect(!l.keep("\(home)/.zshrc"), "a dotfile itself never shows")
        #expect(!l.keep("\(home)/.dotfiles/.cache/x.txt"), "caches stay out even inside a repo")
        #expect(l.keep("\(home)/.dotfiles/.github/workflows/ci.yml"), "a hidden folder inside a kept dot folder is kept")
    }

    @Test func includeListNamesDotFolders() {
        let l = ledger(include: ["\(home)/.config/nvim"])
        #expect(l.keep("\(home)/.config/nvim/init.lua"))
        #expect(l.keep("\(home)/.config/nvim/lua/a/b.lua"))
        #expect(!l.keep("\(home)/.config/fish/config.fish"))
        #expect(!l.keep("\(home)/.config/nvim/.git/HEAD"))
        #expect(RecentFilesWatch.expand(["~/.config/nvim/"]) == [NSHomeDirectory() + "/.config/nvim"])
    }

    @Test func lensScreenshotHistoryFolderShowsAsScreenshot() {
        let hist = "\(home)/Library/Application Support/Lens/screenshots"
        var l = ledger(shots: [hist])
        let d = Disk(); d.present = ["\(hist)/lens-1.png"]
        #expect(l.keep("\(hist)/lens-1.png"))
        #expect(!ledger().keep("\(hist)/lens-1.png"), "without the folder named, ~/Library stays out")
        l.handle([Ev(path: "\(hist)/lens-1.png", flags: [.created, .isFile])], now: 100, env: d.env)
        #expect(l.all.first?.why == .screenshot)
    }

    @Test func tmpdirIsDocumentTypesOnly() {
        let l = ledger()
        for e in ["pdf", "docx", "xlsx", "pptx", "png", "jpg", "jpeg", "heic", "csv", "zip", "md", "txt"] { #expect(l.keep("\(tmp)/export.\(e)"), Comment(rawValue: e)) }
        for e in ["json", "plist", "db", "sh", "swift", "bin"] { #expect(!l.keep("\(tmp)/scratch.\(e)"), Comment(rawValue: e)) }
        #expect(!l.keep("\(tmp)/com.apple.foo/x.pdf"))
        #expect(l.keep("/private/tmp/anything.json"), "/tmp keeps every type")
    }

    // MARK: event id, gap

    @Test func eventIdAndCoverageSurviveTheSave() {
        var l = ledger()
        l.lastEventId = 123_456; l.aliveAt = 5000; l.lastCheck = 4000; l.misses = 3; l.coverageSince = 100; l.gap = RecentGap(from: 10, to: 20); l.volume = "U-1"
        l.forget("\(home)/gone.txt")
        let data = l.encoded()!
        var r = ledger()
        r.load(data, now: 6000, days: 14)
        #expect(r.lastEventId == 123_456 && r.aliveAt == 5000 && r.lastCheck == 4000 && r.misses == 3)
        #expect(r.coverageSince == 100 && r.gap == RecentGap(from: 10, to: 20) && r.volume == "U-1")
        #expect(r.forgotten == ["\(home)/gone.txt"])
    }

    @Test func anOldRecentJsonWithoutTheNewFieldsStillLoads() {
        let old = #"{"version":1,"entries":[{"path":"/Users/t/a.txt","at":1000,"why":"created"}]}"#
        var l = ledger()
        l.load(Data(old.utf8), now: 1100, days: 14)
        #expect(l.all.map(\.path) == ["/Users/t/a.txt"] && l.lastEventId == nil && l.misses == 0)
    }

    @Test func startDecision() {
        #expect(RecentReplay.start(stored: nil, savedAt: nil, currentID: 900, volumeChanged: false, now: 10) == .sinceNow, "SinceNow only on the very first run")
        #expect(RecentReplay.start(stored: 812, savedAt: 5, currentID: 900, volumeChanged: false, now: 10) == .since(812))
        #expect(RecentReplay.start(stored: 812, savedAt: 5, currentID: 900, volumeChanged: true, now: 10) == .sinceNowFill(from: 5))   // another disk: its ids mean nothing
        #expect(RecentReplay.start(stored: 5000, savedAt: 5, currentID: 900, volumeChanged: false, now: 10) == .sinceNowFill(from: 5))   // journal reset: the stored id is ahead of the disk's
        #expect(RecentReplay.start(stored: 5000, savedAt: nil, currentID: 900, volumeChanged: false, now: 90_000) == .sinceNowFill(from: 90_000 - 86400))
    }

    @Test func lostEventFlagsAskSpotlight() {
        #expect(RecentReplay.needsFill(0x1) && RecentReplay.needsFill(0x2) && RecentReplay.needsFill(0x4) && RecentReplay.needsFill(0x8) && RecentReplay.needsFill(0x20))
        #expect(!RecentReplay.needsFill(0x100 | 0x10000 | 0x10), "an item event or HistoryDone alone is not a loss")
        #expect(RecentReplay.isHistoryDone(0x10) && !RecentReplay.isHistoryDone(0x100))
        #expect(RecentReplay.mustScanSubDirs == UInt32(kFSEventStreamEventFlagMustScanSubDirs) && RecentReplay.historyDone == UInt32(kFSEventStreamEventFlagHistoryDone)
                && RecentReplay.rootChanged == UInt32(kFSEventStreamEventFlagRootChanged) && RecentReplay.eventIdsWrapped == UInt32(kFSEventStreamEventFlagEventIdsWrapped))
    }

    @Test func replayedEventsCarryTheFilesOwnDate() {
        var l = ledger(); let d = Disk()
        let p = "\(home)/Downloads/made-while-off.pdf"
        d.present = [p]; d.stamps[p] = 5_000
        l.handle([Ev(path: p, flags: [.created, .isFile], replay: true)], now: 90_000, env: d.env)
        #expect(l.all.first?.at == 5_000, "replayed = when the file was made, not when Lens started")
        l.handle([Ev(path: p, flags: [.modified, .isFile])], now: 90_000, env: d.env)
        #expect(l.all.first?.at == 90_000, "a live event is now")
    }

    @Test func spotlightFindsAreAddedAndCountedOnlyWhenNew() {
        var l = ledger()
        let known = RecentEntry(path: "\(home)/Documents/known.pdf", at: 100, why: .created)
        l.merge(found: [known])
        l.forget("\(home)/Documents/forgotten.pdf")
        let found = [
            known,
            RecentEntry(path: "\(home)/Documents/missed.pdf", at: 200, why: .created),
            RecentEntry(path: "\(home)/Documents/forgotten.pdf", at: 210, why: .created),
            RecentEntry(path: "\(home)/Library/Caches/x.pdf", at: 220, why: .modified),
            RecentEntry(path: "\(home)/Documents/b.pyc", at: 230, why: .modified),
        ]
        let added = l.addFound(found)
        #expect(added.map(\.path) == ["\(home)/Documents/missed.pdf"], "only what is new, kept by the rules and not forgotten")
        #expect(l.addFound(found).isEmpty, "the second pass finds nothing new: no double count")
    }

    // MARK: Spotlight and the coverage line

    @Test func spotlightQuery() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15T08:00:00Z
        #expect(RecentSpotlight.isoTime(t) == "2027-01-15T08:00:00Z")
        #expect(RecentSpotlight.query(since: t) == "kMDItemFSContentChangeDate >= $time.iso(2027-01-15T08:00:00Z) || kMDItemFSCreationDate >= $time.iso(2027-01-15T08:00:00Z)")
        #expect(RecentSpotlight.arguments(since: t, roots: ["/a", "/b"]).prefix(4) == ["-onlyin", "/a", "-onlyin", "/b"])
        #expect(RecentSpotlight.arguments(since: t, roots: []).count == 1)
    }

    @Test func coverageLine() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let at = { (h: Int, m: Int) in Double(h * 3600 + m * 60) + 1_800_000_000 - 8 * 3600 }   // 08:00 UTC is 1_800_000_000
        let labels = RecentCoverage.labels(cloudFolders: ["OneDrive-Test", "Dropbox", "GoogleDrive-me@x.com", ".hidden"], hasICloud: true, includes: [])
        #expect(labels == ["~", "/tmp", "Dropbox", "Google Drive", "OneDrive", "iCloud"])
        let ok = RecentCoverage(watching: ["~", "/tmp", "OneDrive", "iCloud"], since: at(9, 14))
        let t = ok.text(now: Date(timeIntervalSince1970: at(10, 0)), calendar: cal)
        #expect(t.line == "Watching ~, /tmp, OneDrive, iCloud · no gap since 09:14" && !t.isGap)
        let gap = RecentCoverage(watching: ["~"], since: at(9, 14), gap: RecentGap(from: at(8, 10), to: at(9, 14)))
        let g = gap.text(now: Date(timeIntervalSince1970: at(10, 0)), calendar: cal)
        #expect(g.line == "Gap 08:10–09:14, filled from Spotlight" && g.isGap)
        #expect(!gap.text(now: Date(timeIntervalSince1970: at(10, 0) + 2 * 86400), calendar: cal).isGap, "a gap shows for a day")
        #expect(RecentCoverage.notCovered.contains("~/Files") && RecentCoverage.notCovered.contains("external drives"))
    }

    // MARK: ⌘F search row

    @Test func filteredListEndsWithTheSearchRow() {
        let es = [RecentEntry(path: "\(home)/a.png", at: 100, why: .created), RecentEntry(path: "\(home)/b.pdf", at: 90, why: .created)]
        let now = Date(timeIntervalSince1970: 200)
        #expect(RecentList.rows(es, query: "", now: now, home: home, offerSearch: true).count == 2, "no filter, no search row")
        let r = RecentList.rows(es, query: "*.png", now: now, home: home, offerSearch: true)
        #expect(r.count == 2 && r.last?.isSearch == true && r.last?.name == "Not here? Search all files changed today (⌘F)")
        #expect(RecentList.rows(es, query: "zzz", now: now, home: home, offerSearch: true).map(\.isSearch) == [true], "even an empty result offers it")
        let found = [RecentEntry(path: "\(home)/deep/c.png", at: 150, why: .modified), es[0]]
        let after = RecentList.rows(es, query: "*.png", now: now, home: home, found: found, offerSearch: true)
        #expect(after.map(\.name) == ["c.png", "a.png"] && !after.contains { $0.isSearch }, "results merge by date into the same rows, no second search row")
        #expect(RecentList.targets(r, marked: [], cursor: 1).isEmpty, "the search row is no file")
        #expect(RecentList.toggleAll(r, marked: []) == [r[0].id])
    }

    // MARK: Tools home

    @Test func toolsRowsAreOneNumberedList() {
        let a = ToolRows.actions(for: .tools, herdr: true)
        #expect(a.prefix(9).map(\.title) == ["Recent Files", "Recent Screenshots", "Screenshot", "Create File", "Grammar fast…", "Pretty Print", "Text to Table", "Find Window", "Pane Shot"])
        #expect(a.count == 10 && a[9].title == "Screenshot Recents")
        #expect(ToolRows.actions(for: .tools, herdr: false).map(\.title).count == 9, "no herdr: Pane Shot is gone, nothing else moves")
        #expect(ToolRows.pill(ofRun: a[0].run) == .recent && ToolRows.pill(ofRun: a[1].run) == .shots && ToolRows.pill(ofRun: a[2].run) == nil)
        #expect(ToolRows.opens(id: a[0].id) == .recent && ToolRows.opens(id: a[3].id) == nil)
        #expect(a.allSatisfy { !ToolRows.detail(id: $0.id).isEmpty }, "every row has a one-line detail")
        #expect(ToolRows.hint(id: "shot-screenshot", screenshotKey: "Hyper+X") == "Hyper+X" && ToolRows.hint(id: "bansho-filefast", screenshotKey: "Hyper+X") == nil)
    }

    @Test func liveDetails() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let es = [RecentEntry(path: "/Users/t/Documents/report-q4.xlsx", at: now.timeIntervalSince1970 - 180, why: .created)] + (1..<48).map { RecentEntry(path: "/Users/t/f\($0)", at: 1, why: .created) }
        #expect(ToolRows.recentFilesDetail(es, days: 14, now: now) == "48 in 14 days · newest report-q4.xlsx, 3 m")
        #expect(ToolRows.recentFilesDetail([], days: 14, now: now) == "nothing yet in 14 days")
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let shots = [ShotList.File(path: "/s/b.png", modified: now.addingTimeInterval(-180), size: 1), ShotList.File(path: "/s/a.png", modified: now.addingTimeInterval(-3600), size: 1),
                     ShotList.File(path: "/s/old.png", modified: now.addingTimeInterval(-3 * 86400), size: 1)]
        #expect(ToolRows.recentShotsDetail(shots, now: now, calendar: cal) == "2 today · newest 3 m")
        #expect(ToolRows.recentShotsDetail(Array(shots.suffix(1)), now: now, calendar: cal) == "none today · newest 3 d")
        #expect(ToolRows.recentShotsDetail([], now: now) == "no screenshots yet")
        #expect(RecentFiles.shortAge(now, now: now) == "now" && RecentFiles.shortAge(now.addingTimeInterval(-7200), now: now) == "2 h" && RecentFiles.shortAge(now.addingTimeInterval(-86400 * 2), now: now) == "2 d")
    }

    // MARK: Tab

    @Test func tabIsTheNextControlOnly() {
        #expect(TabKey.resolve(focus: .filter, shift: false, pill: .recent, selectedOpens: nil) == .focus(.list))
        #expect(TabKey.resolve(focus: .list, shift: false, pill: .recent, selectedOpens: nil) == .focus(.filter))
        #expect(TabKey.resolve(focus: .list, shift: true, pill: .shots, selectedOpens: nil) == .focus(.filter))
        #expect(TabKey.resolve(focus: .filter, shift: false, pill: .tools, selectedOpens: .recent) == .focus(.list), "from the filter Tab goes into the list first")
        #expect(TabKey.resolve(focus: .list, shift: false, pill: .tools, selectedOpens: .recent) == .openPill(.recent))
        #expect(TabKey.resolve(focus: .list, shift: false, pill: .tools, selectedOpens: .shots) == .openPill(.shots))
        #expect(TabKey.resolve(focus: .list, shift: false, pill: .tools, selectedOpens: nil) == .focus(.filter), "row 3 and below: back to the filter")
        #expect(TabKey.resolve(focus: .list, shift: true, pill: .tools, selectedOpens: .recent) == .focus(.filter), "⇧Tab is previous control, never opens")
        #expect(TabKey.resolve(focus: .list, shift: false, pill: .here, selectedOpens: .recent) == .focus(.filter))
    }

    @Test func tabNoLongerCyclesRowsOrMarks() {
        let tab = KeyStroke(keyCode: NavigationKey.Code.tab, characters: "\t")
        #expect(NavigationKey.classify(tab, isQueryEmpty: true) == nil, "without allowTabCycle Tab is not a row step")
        #expect(RecentKey.classify(tab, queryEmpty: true) == nil)
    }

    @Test func keyTableDescribesTheNewRules() {
        let all = LensKeys.table.map { "\($0.scope) \($0.keys) \($0.does)" }.joined(separator: "\n")
        #expect(!LensKeys.rows(for: .recent).contains { $0.keys == "Tab" }, "Recent has no Tab mark row any more")
        #expect(LensKeys.rows(for: .recent).contains { $0.keys == "⌘F" })
        #expect(LensKeys.rows(for: .tools).count >= 3 && all.contains("control"))
        #expect(KeyScope.tools.sheet == [.tools, .palette, .global])
        let plan = HotkeyPlan.resolve(top: [:], table: [:])
        #expect(LensKeys.globalRows(plan: plan).first { $0.keys.lowercased().contains("s") && $0.does.hasPrefix("Open Lens on Tools") } != nil)
    }
}
