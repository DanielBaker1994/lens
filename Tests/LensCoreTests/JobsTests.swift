import Foundation
import Testing
@testable import LensCore

@Suite struct JobStoreTests {
    func job(_ title: String, state: JobState = .running, host: String? = nil, key: String? = nil,
             kind: JobKind = .transfer, started: Date = Date()) -> JobRecord {
        JobRecord(actionID: "path-scp-up", title: title, kind: kind, state: state, started: started, key: key, host: host)
    }

    @Test func insertKeepsNewestFirstAndUpdateFinish() {
        var s = JobStore()
        let a = job("a"), b = job("b")
        s.insert(a)
        s.insert(b)
        #expect(s.records.map(\.title) == ["b", "a"])
        s.update(a.id) { $0.progress = JobProgress(fraction: 0.5) }
        s.finish(a.id, state: .done, message: "Sent")
        let done = try! #require(s.record(a.id))
        #expect(done.state == .done)
        #expect(done.message == "Sent")
        #expect(done.ended != nil)
        #expect(done.progress?.fraction == 1)          // a finished transfer reads 100%
        #expect(s.active.map(\.title) == ["b"])
    }

    @Test func finishWithoutProgressKeepsNone() {
        var s = JobStore()
        let a = job("a")
        s.insert(a)
        s.finish(a.id, state: .done, message: nil)
        #expect(s.record(a.id)?.progress == nil)
    }

    @Test func perHostSlotsAndQueueOrder() {
        var s = JobStore()
        s.insert(job("1", host: "box"))
        s.insert(job("2", host: "box"))
        #expect(!s.hasSlot(host: "box"))
        #expect(s.hasSlot(host: "other"))
        #expect(s.hasSlot(host: nil))
        let q1 = job("q1", state: .queued, host: "box")
        let q2 = job("q2", state: .queued, host: "box")
        s.insert(q1)
        s.insert(q2)
        #expect(s.nextQueued() == nil)                 // box is full
        s.finish(s.records.first { $0.title == "1" }!.id, state: .done, message: nil)
        #expect(s.nextQueued()?.title == "q1")         // the oldest queued one first
    }

    @Test func activeJobByKey() {
        var s = JobStore()
        let a = job("a", key: "scp-up:box:~:/x")
        s.insert(a)
        #expect(s.activeJob(key: "scp-up:box:~:/x")?.id == a.id)
        s.finish(a.id, state: .failed, message: "no")
        #expect(s.activeJob(key: "scp-up:box:~:/x") == nil)
    }

    @Test func pruneKeepsActiveDropsOldAndCapsCount() {
        let now = Date()
        var s = JobStore()
        var old = job("old", state: .done, started: now.addingTimeInterval(-8 * 86400))
        old.ended = now.addingTimeInterval(-8 * 86400)
        s.insert(old)
        let ancientRunning = job("running", state: .running, started: now.addingTimeInterval(-9 * 86400))
        s.insert(ancientRunning)
        for i in 0..<60 {
            var r = job("d\(i)", state: .done, started: now.addingTimeInterval(Double(-i)))
            r.ended = now
            s.insert(r)
        }
        s.prune(now: now)
        #expect(s.record(ancientRunning.id) != nil)
        #expect(!s.records.contains { $0.title == "old" })
        #expect(s.records.filter { $0.state.isFinished }.count == JobStore.maxCount)
    }

    @Test func restartMarksActiveInterruptedAndReadyDone() {
        var s = JobStore()
        let r = job("r")
        var q = job("q", state: .queued)
        q.foreground = true
        var ready = job("ready", state: .ready, kind: .command)
        ready.seen = true
        var edit = job("edit", state: .done, kind: .edit)
        edit.canUndo = true
        for x in [r, q, ready, edit] { s.insert(x) }
        s.markInterrupted()
        #expect(s.record(r.id)?.state == .interrupted)
        #expect(s.record(q.id)?.state == .interrupted)
        #expect(s.record(q.id)?.foreground == false)
        #expect(s.record(r.id)?.seen == false)
        #expect(s.record(ready.id)?.state == .done)        // the preview lived in memory only
        #expect(s.record(edit.id)?.canUndo == false)
    }

    @Test func indicatorRunningAveragesKnownFractionsAndSkipsForeground() {
        var s = JobStore()
        #expect(s.indicator == .idle)
        var a = job("a"); a.progress = JobProgress(fraction: 0.2)
        var b = job("b"); b.progress = JobProgress(fraction: 0.6)
        let c = job("c")
        var fg = job("fg", kind: .command); fg.foreground = true
        for x in [a, b, c, fg] { s.insert(x) }
        guard case .running(let n, let f?) = s.indicator else { Issue.record("not running"); return }
        #expect(n == 3)
        #expect(abs(f - 0.4) < 0.0001)
        var only = JobStore()
        only.insert(fg)
        #expect(only.indicator == .idle)                   // the popup shows that one itself
    }

    @Test func indicatorFinishedPriorityAndSeen() {
        var s = JobStore()
        var done = job("d", state: .done); done.ended = Date()
        var ready = job("r", state: .ready, kind: .command); ready.ended = Date()
        var failed = job("f", state: .failed); failed.ended = Date()
        var edit = job("e", state: .done, kind: .edit)
        edit.ended = Date()
        s.insert(edit)
        #expect(s.indicator == .idle)                      // edits never light the orb
        s.insert(done)
        #expect(s.indicator == .finished(.done))
        s.insert(ready)
        #expect(s.indicator == .finished(.ready))
        s.insert(failed)
        #expect(s.indicator == .finished(.failed))
        s.markSeen(failed.id)
        #expect(s.indicator == .finished(.ready))
        s.markAllSeen()
        #expect(s.indicator == .idle)
    }

    @Test func latestEditKeepsUndoOnly() {
        var s = JobStore()
        let e1 = job("e1", state: .done, kind: .edit), e2 = job("e2", state: .done, kind: .edit)
        s.insert(e1); s.markLatestEdit(e1.id)
        s.insert(e2); s.markLatestEdit(e2.id)
        #expect(s.record(e1.id)?.canUndo == false)
        #expect(s.record(e2.id)?.canUndo == true)
    }

    @Test func removeAndClearNeverTouchActive() {
        var s = JobStore()
        let a = job("a"), d = job("d", state: .done)
        s.insert(a); s.insert(d)
        s.remove(a.id)
        #expect(s.record(a.id) != nil)
        s.clearFinished()
        #expect(s.records.map(\.title) == ["a"])
        var fg = job("fg"); fg.foreground = true
        s.insert(fg)
        #expect(s.withoutForeground.records.map(\.title) == ["a"])
        s.discardForeground(fg.id)
        s.discardForeground(a.id)                          // not foreground: stays
        #expect(s.records.map(\.title) == ["a"])
    }

    @Test func codableRoundTrip() throws {
        var s = JobStore()
        var r = job("↑ a.pdf → box:~", host: "box", key: "k")
        r.retry = .scpUp(host: "box", sources: ["/a.pdf"], dest: "~")
        r.progress = JobProgress(fraction: 0.43, amount: "4.3GB", rate: "41.2MB/s", eta: "02:10")
        s.insert(r)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let back = try dec.decode(JobStore.self, from: enc.encode(s))
        #expect(back.records.first?.retry == r.retry)
        #expect(back.records.first?.progress == r.progress)
        #expect(back.records.first?.title == r.title)
    }

    @Test func decodesOlderOrNewerHistoryLeniently() throws {
        let json = #"{"records":[{"id":"5C4F2A53-19BC-4D49-A12D-7F4F6C570723","title":"↑ a → b","started":"2026-12-06T10:00:00Z","state":"someday","extra":1}]}"#
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let s = try dec.decode(JobStore.self, from: Data(json.utf8))
        #expect(s.records.count == 1)
        #expect(s.records[0].state == .interrupted)      // unknown state: shown as interrupted, never lost
        #expect(s.records[0].kind == .command)
        #expect(s.records[0].seen)
    }

    @Test func elapsedWording() {
        #expect(JobRecord.elapsed(8) == "8 s")
        #expect(JobRecord.elapsed(125) == "2 min 05 s")
        #expect(JobRecord.elapsed(3720) == "1 h 02 min")
        #expect(JobProgress(fraction: 0.437, amount: "4.3GB", rate: "41.2MB/s", eta: "02:10").summary == "43% · 4.3GB · 41.2MB/s · 02:10 left")
    }
}

@Suite struct LineAccumulatorTests {
    @Test func carriageReturnRewritesTheLine() {
        var acc = LineAccumulator()
        #expect(acc.feed("a.bin   1%  1MB\r").isEmpty)
        #expect(acc.feed("a.bin  50%  50MB\r").isEmpty)
        #expect(acc.current == "a.bin  50%  50MB")         // still shown until the next update replaces it
        #expect(acc.feed("a.bin 100% 100MB\r\n") == ["a.bin 100% 100MB"])
        #expect(acc.feed("done\n") == ["done"])
    }

    @Test func crlfSplitAcrossChunks() {
        var acc = LineAccumulator()
        #expect(acc.feed("one\r").isEmpty)
        #expect(acc.feed("\ntwo") == ["one"])
        #expect(acc.current == "two")
        #expect(acc.flush() == "two")
        #expect(acc.flush() == nil)
    }

    @Test func loneCRThenText() {
        var acc = LineAccumulator()
        _ = acc.feed("10%\r20%")
        #expect(acc.current == "20%")
    }
}

@Suite struct ProgressLineTests {
    @Test func scpMeterWithETA() {
        let p = ProgressLine.parse("big.iso                                        43%  430MB  41.2MB/s   00:10 ETA")
        #expect(p == JobProgress(fraction: 0.43, amount: "430MB", rate: "41.2MB/s", eta: "00:10"))
    }

    @Test func scpMeterFinishedHasNoETA() {
        let p = ProgressLine.parse("big.iso                                       100% 1024MB  50.0MB/s   00:20    ")
        #expect(p?.fraction == 1)
        #expect(p?.eta == nil)
        #expect(p?.rate == "50.0MB/s")
    }

    @Test func scpSmallFileBytesWithoutUnitAndStalled() {
        #expect(ProgressLine.parse("hostname                                      100%   12     0.1KB/s   00:00")?.amount == "12")
        let stalled = ProgressLine.parse("x.bin   7%   70MB - stalled -")
        #expect(stalled?.fraction == 0.07)
        #expect(stalled?.rate == "stalled")
        #expect(ProgressLine.parse("x.bin  12% 1234KB   1.2MB/s 1:02:03 ETA")?.eta == "1:02:03")
    }

    @Test func barePercentAndNoise() {
        #expect(ProgressLine.parse("Downloading… 37%")?.fraction == 0.37)
        #expect(ProgressLine.parse("progress 12.5 %")?.fraction == 0.125)
        #expect(ProgressLine.parse("Sent report.pdf to box:~") == nil)
        #expect(ProgressLine.parse("disk at 250%") == nil)
    }
}

@Suite struct SensitivePathTests {
    @Test func secretsAreNotSuggested() {
        for p in ["/Users/me/.ssh/config", "/Users/me/.ssh/id_ed25519", "/x/server.pem", "/x/tls.key", "/x/.env",
                  "/x/.env.production", "/Users/me/.netrc", "/Users/me/.aws/credentials", "/x/id_rsa.pub"] {
            #expect(TerminalText.isSensitive(p), "\(p)")
        }
        for p in ["/Users/me/src/lens/CLAUDE.md", "/x/keynote.md", "/x/environment.txt", "/x/monkey.png"] {
            #expect(!TerminalText.isSensitive(p), "\(p)")
        }
    }

    @Test func recentOutputSkipsSecretsButHoverKeepsThem() {
        let exists: Set<String> = ["/Users/me/.ssh/config", "/Users/me/notes.md"]
        let got = TerminalText.recentPaths("vim /Users/me/.ssh/config\ncat /Users/me/notes.md\n", cwd: nil, home: "/Users/me",
                                           fileExists: exists.contains)
        #expect(got == ["/Users/me/notes.md"])
        var c = AppContext()
        c.bundleID = "com.mitchellh.ghostty"
        c.underMouse = "/Users/me/.ssh/config"
        c.refreshEntities(home: "/Users/me", fileExists: exists.contains, isFolder: { _ in false })
        #expect(c.entities.first == Entity(.path, "/Users/me/.ssh/config"))   // pointed at on purpose: offered
    }
}

@Suite struct BackgroundActionTests {
    @Test func backgroundFlagParses() throws {
        let l = ActionConfig.load(user: """
        [[action]]
        id = "slow"
        title = "Slow thing"
        apps = ["com.mitchellh.ghostty"]
        input = "none"
        run = "sleep 5"
        output = "show"
        background = true
        """)
        #expect(l.errors.isEmpty)
        #expect(try #require(l.actions.first { $0.id == "slow" }).background)
        #expect(SSHRows.actions.first { $0.id == "terminal-scp-down" }?.background == false)
    }
}
