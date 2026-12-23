import Testing
import Foundation
@testable import LensCore

/// A disk whose stat blocks until released (a hung sshfs), counting what started.
final class HungFS: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var started: [String] = []
    private let gate = DispatchSemaphore(value: 0)
    var fs: RealPathFS {
        RealPathFS(stat: { [self] p in
            lock.lock(); started.append(p); lock.unlock()
            gate.wait()
            return RealPathStat(isDirectory: false)
        }, children: { _ in nil })
    }
    func release(_ n: Int) { for _ in 0..<n { gate.signal() } }
    var startedPaths: [String] { lock.lock(); defer { lock.unlock() }; return started }
}

func waitUntil(_ timeout: Double = 3, _ cond: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end { if cond() { return true }; Thread.sleep(forTimeInterval: 0.005) }
    return cond()
}

@Suite struct RealPathQueueTests {
    @Test func capsLookupsInFlightAndNewestWins() {
        let hung = HungFS()
        let q = RealPathQueue(fs: hung.fs, home: "/h", maxInFlight: 2)
        let answers = Box()
        for i in 0..<10 { q.submit("/p\(i)") { query, _ in answers.add(query) } }
        #expect(waitUntil { hung.startedPaths.count == 2 })
        Thread.sleep(forTimeInterval: 0.05)
        #expect(hung.startedPaths.count == 2)      // never more than the cap, however many keystrokes
        #expect(q.running == 2)
        #expect(q.skipped == 7)                     // /p2 … /p8 replaced by /p9 before they started
        hung.release(1)                             // one finishes: the newest waiting one starts, not an old one
        #expect(waitUntil { hung.startedPaths.count == 3 })
        #expect(hung.startedPaths.last == "/p9")
        hung.release(2)
        #expect(waitUntil { answers.all.count == 3 })
        #expect(Set(answers.all) == ["/p0", "/p1", "/p9"])
        #expect(waitUntil { q.running == 0 })
        Thread.sleep(forTimeInterval: 0.05)
        #expect(hung.startedPaths.count == 3)
    }

    @Test func cancelDropsTheWaitingOne() {
        let hung = HungFS()
        let q = RealPathQueue(fs: hung.fs, home: "/h", maxInFlight: 1)
        let answers = Box()
        q.submit("/a") { a, _ in answers.add(a) }
        #expect(waitUntil { hung.startedPaths == ["/a"] })
        q.submit("/b") { a, _ in answers.add(a) }
        q.cancelPending()
        hung.release(1)
        #expect(waitUntil { answers.all == ["/a"] })
        #expect(waitUntil { q.running == 0 })
        #expect(hung.startedPaths == ["/a"])
    }

    @Test func freeSlotRunsAtOnce() {
        let fs = RealPathFS(stat: { _ in RealPathStat(isDirectory: false) }, children: { _ in nil })
        let q = RealPathQueue(fs: fs, home: "/h", maxInFlight: 1)
        let answers = Box()
        q.submit("/a") { a, _ in answers.add(a) }
        #expect(waitUntil { answers.all == ["/a"] })
        q.submit("/b") { a, _ in answers.add(a) }
        #expect(waitUntil { answers.all == ["/a", "/b"] })
    }
}

final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.lock(); items.append(s); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return items }
}

@Suite struct RealPathListingTests {
    /// `~` has one child on a dead mount: stat of it hangs / fails, but listing never stats a child.
    func fs() -> RealPathFS {
        RealPathFS(stat: { p in
            if p == "/Volumes" { return RealPathStat(isDirectory: true, modified: Date(), readable: true) }
            if p == "/Volumes/mac" { return nil }   // the typed, half-finished name
            fatalError("a child was statted: \(p)")
        }, children: { _ in fatalError("children() used although entries is set") },
        entries: { dir in
            dir == "/Volumes" ? [RealPathEntry(name: "dead", isDirectory: true), RealPathEntry(name: "Macintosh HD", isDirectory: true),
                                 RealPathEntry(name: "x.txt", isDirectory: false)] : nil
        })
    }

    @Test func folderListingNeedsNoChildStat() {
        guard case .found(let h, let kids) = RealPath.lookup("/Volumes", home: "/h", fs: fs()) else { Issue.record("no hit"); return }
        #expect(h.isDirectory)
        #expect(kids.map(\.path) == ["/Volumes/dead", "/Volumes/Macintosh HD", "/Volumes/x.txt"])
        #expect(kids.map(\.isDirectory) == [true, true, false])
        #expect(kids.allSatisfy { $0.modified == nil && $0.readable })
    }

    @Test func partialNeedsNoChildStat() {
        guard case .partial(let hits) = RealPath.lookup("/Volumes/mac", home: "/h", fs: fs()) else { Issue.record("not partial"); return }
        #expect(hits.map(\.path) == ["/Volumes/Macintosh HD"])
    }

    @Test func slowAndJumpRules() {
        #expect(RealPath.stillLookingNote == "Still looking: that drive isn't answering")
        #expect(RecentList.realNote(.slow) == RealPath.stillLookingNote)
        #expect(RecentList.realNote(.missing) == RealPath.missingNote)
        #expect(RecentList.realNote(nil) == nil)
        let hit = RealPath.Hit(path: "/a", isDirectory: false, modified: nil, readable: true)
        #expect(RealPath.shouldOpenInRecentFiles(query: "/a", lookup: .found(hit, children: [])))
        #expect(RealPath.shouldOpenInRecentFiles(query: " '~/a b' ", lookup: .partial([hit])))
        for q in ["/", "~", " / "] { #expect(!RealPath.shouldOpenInRecentFiles(query: q, lookup: .found(hit, children: []))) }
        #expect(!RealPath.shouldOpenInRecentFiles(query: "report", lookup: .found(hit, children: [])))
        #expect(!RealPath.shouldOpenInRecentFiles(query: "/a", lookup: .missing))
        #expect(!RealPath.shouldOpenInRecentFiles(query: "/a", lookup: .slow))
        let rows = RecentList.rows([], query: "/a", now: Date(), real: .found(hit, children: []))
        #expect(rows.first?.fromDisk == true)
        #expect(RecentList.rows([], query: "/a", now: Date(), real: .slow).isEmpty)
    }
}
