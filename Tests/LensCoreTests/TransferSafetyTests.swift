import Foundation
import Testing
@testable import LensCore

@Suite struct ProgressLineSafetyTests {
    @Test func stalled() throws {
        let p = try #require(ProgressLine.parse("a.bin   12%   120MB   - stalled -"))
        #expect(p.fraction == 0.12)
        #expect(p.rate == "stalled")
        #expect(p.eta == nil)
    }

    @Test func zeroPercent() throws {
        let p = try #require(ProgressLine.parse("a.bin    0%    0     0.0KB/s   --:-- ETA"))
        #expect(p.fraction == 0)
    }

    @Test func finishedWithoutETAHasNoEta() throws {
        let p = try #require(ProgressLine.parse("a.bin  100%  4096MB  41.2MB/s  01:39"))
        #expect(p.fraction == 1)
        #expect(p.eta == nil)
        #expect(p.amount == "4096MB")
    }

    @Test func runningWithETA() throws {
        let p = try #require(ProgressLine.parse("a.bin   43%  430MB  41.2MB/s  00:10 ETA"))
        #expect(p.fraction == 0.43)
        #expect(p.eta == "00:10")
        #expect(p.rate == "41.2MB/s")
        #expect(p.summary == "43% · 430MB · 41.2MB/s · 00:10 left")
    }

    @Test(arguments: [("KB", "KB/s"), ("MB", "MB/s"), ("GB", "GB/s"), ("TB", "TB/s")])
    func units(amount: String, rate: String) throws {
        let p = try #require(ProgressLine.parse("f  50%  1.5\(amount)  2.5\(rate)  00:05 ETA"))
        #expect(p.amount == "1.5\(amount)")
        #expect(p.rate == "2.5\(rate)")
        #expect(p.fraction == 0.5)
    }

    @Test func filenamesWithSpacesAndParens() throws {
        let p = try #require(ProgressLine.parse("my report (final copy).pdf   75%  3MB  1.0MB/s  00:01 ETA"))
        #expect(p.fraction == 0.75)
        #expect(p.amount == "3MB")
    }

    @Test func bareFallback() throws {
        let p = try #require(ProgressLine.parse("Processing... 62% done"))
        #expect(p.fraction == 0.62)
        #expect(p.amount == nil)
        #expect(p.rate == nil)
    }

    @Test func bareFallbackUsesLastPercent() throws {
        #expect(try #require(ProgressLine.parse("10% of 20 files, 55%")).fraction == 0.55)
    }

    @Test func outOfRangeIgnored() {
        #expect(ProgressLine.parse("150%") == nil)
        #expect(ProgressLine.parse("a.bin  150%  1MB  1.0MB/s  00:01 ETA") == nil)
    }

    @Test func noProgress() {
        #expect(ProgressLine.parse("") == nil)
        #expect(ProgressLine.parse("Using the open connection to box") == nil)
    }
}

@Suite struct UniquePathSafetyTests {
    func next(_ name: String, existing: Set<String>, dir: String = "/dl") -> String {
        UniquePath.next(in: dir, name: name) { existing.contains($0) }
    }

    @Test func noCollision() {
        #expect(next("a.txt", existing: []) == "/dl/a.txt")
    }

    @Test func collisionChain() {
        var taken: Set<String> = []
        var got: [String] = []
        for _ in 0..<4 {
            let p = next("a.txt", existing: taken)
            got.append(p)
            taken.insert(p)
        }
        #expect(got == ["/dl/a.txt", "/dl/a (2).txt", "/dl/a (3).txt", "/dl/a (4).txt"])
    }

    @Test func gapIsReusedLowestFirst() {
        #expect(next("a.txt", existing: ["/dl/a.txt", "/dl/a (3).txt"]) == "/dl/a (2).txt")
    }

    @Test func trailingSlashOnDirectory() {
        #expect(next("a.txt", existing: ["/dl/a.txt"], dir: "/dl/") == "/dl/a (2).txt")
    }

    @Test func dotfileKeepsLeadingDot() {
        #expect(next(".bashrc", existing: ["/dl/.bashrc"]) == "/dl/.bashrc (2)")
    }

    @Test func noExtension() {
        #expect(next("Makefile", existing: ["/dl/Makefile"]) == "/dl/Makefile (2)")
    }

    @Test func doubleExtension() {
        // only the last extension is split off
        #expect(next("a.tar.gz", existing: ["/dl/a.tar.gz"]) == "/dl/a.tar (2).gz")
    }

    @Test func traversalStaysInside() {
        #expect(next("../../etc/passwd", existing: []) == "/dl/passwd")
        #expect(next("../../etc/passwd", existing: ["/dl/passwd"]) == "/dl/passwd (2)")
    }

    @Test func degenerateNamesFallBack() {
        #expect(next("", existing: []) == "/dl/download")
        #expect(next("..", existing: []) == "/dl/download")
        #expect(next("/", existing: []) == "/dl/download")
    }

    @Test func scpDownloadName() {
        #expect(UniquePath.scpDownloadName(for: "/var/log/syslog") == "syslog")
        #expect(UniquePath.scpDownloadName(for: "~/dir/") == "dir")
        #expect(UniquePath.scpDownloadName(for: "/srv/data///") == "data")
        #expect(UniquePath.scpDownloadName(for: "../../etc/passwd") == "passwd")
        #expect(UniquePath.scpDownloadName(for: "backup.tar.gz") == "backup.tar.gz")
        #expect(UniquePath.scpDownloadName(for: ".bashrc") == ".bashrc")
        for bad in [".", "..", "~", "/", "", "   ", "dir/.."] {
            #expect(UniquePath.scpDownloadName(for: bad) == "download", "\(bad)")
        }
    }

    @Test func downloadNameNeverEscapes() {
        for remote in ["/a/../../x", "~/../../etc/passwd", "a/b/../..", "/x/y\0z"] {
            let n = UniquePath.scpDownloadName(for: remote)
            #expect(!n.contains("/") && n != ".." && n != "." && !n.isEmpty, "\(remote) → \(n)")
        }
    }
}

@Suite struct JobStoreTransferSafetyTests {
    func job(_ title: String, state: JobState = .running, host: String? = nil, key: String? = nil,
             kind: JobKind = .transfer, started: Date = Date()) -> JobRecord {
        JobRecord(actionID: "path-scp-up", title: title, kind: kind, state: state, started: started, key: key, host: host)
    }

    @Test func twoPerHostCapAndFIFOAcrossHosts() {
        var s = JobStore()
        let t0 = Date(timeIntervalSince1970: 1_000)
        // insertion order = age: a1, a2 running on A; b1 running on B; queued: qa1(A), qb1(B), qa2(A)
        s.insert(job("a1", host: "A", started: t0))
        s.insert(job("a2", host: "A", started: t0))
        s.insert(job("b1", host: "B", started: t0))
        s.insert(job("qa1", state: .queued, host: "A"))
        s.insert(job("qb1", state: .queued, host: "B"))
        s.insert(job("qa2", state: .queued, host: "A"))
        #expect(!s.hasSlot(host: "A"))
        #expect(s.hasSlot(host: "B"))
        #expect(s.hasSlot(host: nil))
        // A is full, so the oldest queued job that can run is qb1, not qa1
        #expect(s.nextQueued()?.title == "qb1")
        let qb1 = s.nextQueued()!
        s.update(qb1.id) { $0.state = .running }
        #expect(!s.hasSlot(host: "B"))
        #expect(s.nextQueued() == nil)          // A and B both full
        // free one A slot: FIFO says qa1 before qa2
        let a1 = s.records.first { $0.title == "a1" }!
        s.finish(a1.id, state: .done, message: nil)
        #expect(s.nextQueued()?.title == "qa1")
        s.update(s.nextQueued()!.id) { $0.state = .running }
        #expect(s.nextQueued() == nil)
        s.finish(s.records.first { $0.title == "a2" }!.id, state: .failed, message: "x")
        #expect(s.nextQueued()?.title == "qa2")
    }

    @Test func queuedWithoutHostAlwaysHasSlot() {
        var s = JobStore()
        s.insert(job("q", state: .queued, host: nil))
        #expect(s.nextQueued()?.title == "q")
    }

    @Test func duplicateActiveKey() {
        var s = JobStore()
        let a = job("up", key: "scp:box:/a")
        s.insert(a)
        #expect(s.activeJob(key: "scp:box:/a")?.id == a.id)
        #expect(s.activeJob(key: "scp:box:/b") == nil)
        s.insert(job("q", state: .queued, key: "scp:box:/q"))
        #expect(s.activeJob(key: "scp:box:/q") != nil)          // queued counts as active
        s.finish(a.id, state: .done, message: nil)
        #expect(s.activeJob(key: "scp:box:/a") == nil)          // finished: may be started again
    }

    @Test func pruneKeepsActiveBeyondMaxCount() {
        var s = JobStore()
        let now = Date()
        let oldActive = job("old-running", started: now.addingTimeInterval(-30 * 86400))
        let oldQueued = job("old-queued", state: .queued, started: now.addingTimeInterval(-30 * 86400))
        s.insert(oldActive)
        s.insert(oldQueued)
        for i in 0..<(JobStore.maxCount + 20) {
            var f = job("done-\(i)", state: .done, started: now.addingTimeInterval(-Double(i)))
            f.ended = f.started
            s.insert(f)
        }
        s.prune(now: now)
        #expect(s.record(oldActive.id) != nil)
        #expect(s.record(oldQueued.id) != nil)
        #expect(s.records.filter { $0.state == .done }.count == JobStore.maxCount - 0 || s.records.count <= JobStore.maxCount + 2)
        #expect(s.records.filter { $0.state.isFinished }.count <= JobStore.maxCount)
    }

    @Test func pruneDropsOldFinished() {
        var s = JobStore()
        let now = Date()
        var old = job("old", state: .done, started: now.addingTimeInterval(-10 * 86400))
        old.ended = old.started
        s.insert(old)
        s.prune(now: now)
        #expect(s.records.isEmpty)
    }

    @Test func markInterrupted() {
        var s = JobStore()
        var edit = job("edit", state: .done, kind: .edit)
        edit.canUndo = true
        s.insert(edit)
        s.insert(job("run", state: .running))
        s.insert(job("wait", state: .queued))
        s.insert(job("ready", state: .ready))
        var fin = job("failed", state: .failed)
        fin.canUndo = true
        s.insert(fin)
        s.markInterrupted()
        func st(_ t: String) -> JobState { s.records.first { $0.title == t }!.state }
        #expect(st("run") == .interrupted)
        #expect(st("wait") == .interrupted)
        #expect(st("ready") == .done)
        #expect(st("failed") == .failed)
        #expect(st("edit") == .done)
        #expect(s.records.allSatisfy { !$0.canUndo })
        #expect(s.active.isEmpty)
        let run = s.records.first { $0.title == "run" }!
        #expect(run.ended != nil)
        #expect(run.message != nil)
        #expect(s.records.first { $0.title == "ready" }!.message?.contains("not applied") == true)
    }
}
