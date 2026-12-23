import AppKit
import LensCore
import UserNotifications

/// Where a running job's output goes: Runner streams into it when no `onOutput` is given (set per job with `withValue`).
enum JobOutput {
    @TaskLocal static var sink: (@Sendable (String) -> Void)?
}

/// A result that waits for you: the preview a background job produced, reopened from Activity (memory only).
struct ReadyResult {
    let ctx: AppContext
    let item: PaletteItem
    let outcome: Executor.Outcome
}

/// Every action that outlives the popup runs here as a job: transfers, background commands, previews sent to the
/// background with Esc. Keeps the history (~/Library/Application Support/lens/activity.json, newest 50 / 7 days), each
/// job's output (~/Library/Caches/lens/activity/<id>.log, last ~1 MB), progress, Cancel and Retry; notifies when a long
/// job ends or one fails. Usage: `JobCenter.shared.start(record) { ctx in await work() }`
@MainActor
@Observable
final class JobCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = JobCenter()
    nonisolated static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/lens/activity.json")
    nonisolated static let logDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/lens/activity")
    static let logCap = 1_000_000
    /// jobs shorter than this end quietly (no notification) unless they fail
    static let notifyAfter: TimeInterval = 20

    typealias Work = @MainActor () async -> Executor.Outcome

    private(set) var store: JobStore
    /// live output per job: the last lines plus the line being rewritten (scp's meter)
    private(set) var tails: [UUID: [String]] = [:]

    @ObservationIgnored private var runtimes: [UUID: Runtime] = [:]
    @ObservationIgnored private var listeners: [() -> Void] = []
    @ObservationIgnored private var saveScheduled = false
    @ObservationIgnored private var asked = false
    /// set by the app: open a ready preview / undo the latest edit / retry a job from an earlier session
    @ObservationIgnored var openReady: ((UUID, ReadyResult) -> Void)?
    @ObservationIgnored var undoLatestEdit: (() -> Void)?
    /// open a Grammar fast entry in its window (Activity's "Open in Grammar fast")
    @ObservationIgnored var openGrammar: ((String) -> Void)?
    /// A scp upload / download ended in failure (true = upload, the message the job kept): the app shows a warning toast.
    @ObservationIgnored var transferFailed: ((Bool, String?) -> Void)?
    @ObservationIgnored var retrySpec: ((RetrySpec, JobRecord) -> Void)?
    /// true while the Activity panel is on screen (no notifications then)
    @ObservationIgnored var activityVisible: () -> Bool = { false }

    private final class Runtime {
        var task: Task<Void, Never>?
        var work: Work?
        var retry: Work?
        var acc = LineAccumulator()
        var log: FileHandle?
        var logBytes = 0
        var ready: ReadyResult?
        var dirty = false
        /// True for email/writing replace actions: never write output chunks or lastLine to disk.
        var redactOutput = false
    }
    @ObservationIgnored private var quitting = false

    private override init() {
        var s = JobStore()
        if let data = try? Data(contentsOf: Self.file) {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            if let decoded = try? dec.decode(JobStore.self, from: data) { s = decoded } else { Log.error("jobs", "unreadable \(Self.file.path): starting a new history") }
        }
        s.markInterrupted()
        s.prune()
        store = s
        super.init()
        try? FileManager.default.createDirectory(at: Self.logDir, withIntermediateDirectories: true)
        removeOrphanLogs()
        save()
    }

    // MARK: observing

    /// `change` runs after every change to the history (state, progress at most 5×/s).
    func observe(_ change: @escaping () -> Void) { listeners.append(change) }
    private func changed() { for l in listeners { l() } }

    var indicator: ActivityIndicator { store.indicator }
    var backgroundActive: [JobRecord] { store.active.filter { !$0.foreground } }

    // MARK: starting

    /// Runs `work` as a background job. Same `key` as a running job: nothing starts, that job's id comes back
    /// (`started == false`). `retry`: what Retry runs (defaults to `work`).
    @discardableResult
    func start(_ record: JobRecord, redactOutput: Bool = false, retry: Work? = nil, work: @escaping Work) -> (id: UUID, started: Bool) {
        if let key = record.key, let running = store.activeJob(key: key) {
            Log.info("jobs", "already running: \(running.title)")
            return (running.id, false)
        }
        askForNotifications()
        var r = record
        r.foreground = false
        let rt = Runtime()
        rt.work = work
        rt.retry = retry ?? work
        rt.redactOutput = redactOutput
        runtimes[r.id] = rt
        if !redactOutput {
            openLog(r.id, rt)
            r.logPath = Self.logURL(r.id).path
        }
        let slot = store.hasSlot(host: r.host)
        r.state = slot ? .running : .queued
        store.insert(r)
        Log.info("jobs", "\(slot ? "start" : "queued (\(JobStore.perKeyLimit) running on \(r.host ?? "?"))"): \(r.title)")
        if slot { launch(r.id) }
        scheduleSave()
        changed()
        return (r.id, true)
    }

    /// A Grammar fast run: one row in Activity that points at its history entry (`GrammarFast.subjectPrefix + entry id`). The run itself
    /// lives in the app; `task` lets Activity's Cancel stop it.
    func beginGrammar(entryID: String, title: String, ctx: AppContext) -> UUID {
        var r = JobRecord(actionID: GrammarFast.actionID, title: title, kind: .command, appName: ctx.displayAppName, bundleID: ctx.bundleID)
        r.subject = GrammarFast.subjectPrefix + entryID
        let rt = Runtime()
        rt.redactOutput = true
        runtimes[r.id] = rt
        store.insert(r)
        scheduleSave()
        changed()
        return r.id
    }

    /// The run ended: `message` is the result summary or the reason it failed (never the text).
    func endGrammar(_ id: UUID, state: JobState, message: String) {
        guard !quitting, store.record(id) != nil else { return }
        runtimes[id]?.task = nil
        store.finish(id, state: state, message: message)
        scheduleSave()
        changed()
    }

    /// A job the popup runs while you watch (Esc sends it to the background with `detach`). Its Task is the caller's.
    func beginForeground(_ record: JobRecord, redactOutput: Bool = false) -> UUID {
        var r = record
        r.foreground = true
        r.state = .running
        let rt = Runtime()
        rt.redactOutput = redactOutput
        runtimes[r.id] = rt
        store.insert(r)
        changed()
        return r.id
    }

    func attach(_ id: UUID, task: Task<Void, Never>?) { runtimes[id]?.task = task }
    func isForeground(_ id: UUID) -> Bool { store.record(id)?.foreground ?? false }

    /// The popup closed on a running job: it goes on in the background (history, orb, notification).
    func detach(_ id: UUID) {
        guard let rt = runtimes[id], store.record(id)?.state == .running else { return }
        if !rt.redactOutput, rt.log == nil {
            openLog(id, rt)
            let earlier = (tails[id] ?? []).filter { !$0.hasPrefix(Self.livePrefix) }
            if !earlier.isEmpty { try? rt.log?.write(contentsOf: Data((earlier.joined(separator: "\n") + "\n").utf8)) }
        }
        store.update(id) {
            $0.foreground = false
            if !rt.redactOutput { $0.logPath = Self.logURL(id).path }
        }
        Log.info("jobs", "to the background: \(store.record(id)?.title ?? "?")")
        askForNotifications()
        scheduleSave()
        changed()
    }

    /// A foreground job ended in the popup: you saw the outcome, so it leaves no history.
    func dropForeground(_ id: UUID) {
        runtimes[id] = nil
        store.discardForeground(id)
        changed()
    }

    /// The output sink for job `id` (thread-safe: hops to the main thread in order).
    nonisolated func sink(_ id: UUID) -> @Sendable (String) -> Void {
        { chunk in DispatchQueue.main.async { MainActor.assumeIsolated { JobCenter.shared.append(id, chunk) } } }
    }

    private func launch(_ id: UUID) {
        guard let rt = runtimes[id], let work = rt.work else { return }
        store.update(id) { $0.state = .running; $0.started = Date() }
        let sink = sink(id)
        rt.task = Task { @MainActor in
            let out = await JobOutput.$sink.withValue(sink) { await work() }
            self.complete(id, outcome: out, ready: nil)
        }
    }

    // MARK: output

    /// scp pads its meter to the terminal's width: runs of spaces squeezed so it fits the output view.
    static func compact(_ line: String) -> String {
        guard line.contains("   ") else { return line }
        return line.replacingOccurrences(of: #" {3,}"#, with: "  ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    func append(_ id: UUID, _ chunk: String) {
        guard let rt = runtimes[id] else { return }
        let lines = rt.acc.feed(chunk).map(Self.compact)
        if !rt.redactOutput {
            if !lines.isEmpty, let log = rt.log {
                let data = Data((lines.joined(separator: "\n") + "\n").utf8)
                try? log.write(contentsOf: data)
                rt.logBytes += data.count
                if rt.logBytes > Self.logCap { trimLog(id, rt) }
            }
            var tail = tails[id] ?? []
            if tail.last?.hasPrefix(Self.livePrefix) == true { tail.removeLast() }   // the line being rewritten: replaced
            tail += lines
            if !rt.acc.current.isEmpty { tail.append(Self.livePrefix + Self.compact(rt.acc.current)) }
            tails[id] = Array(tail.suffix(400))
        }
        let newest = rt.acc.current.isEmpty ? lines.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) : rt.acc.current
        if let newest {
            store.update(id) { r in
                if !rt.redactOutput {
                    r.lastLine = String(newest.trimmingCharacters(in: .whitespaces).prefix(200))
                }
                if let p = ProgressLine.parse(newest) { r.progress = p }
            }
        }
        if !rt.dirty {
            rt.dirty = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MainActor.assumeIsolated { rt.dirty = false; JobCenter.shared.changed() } }
            if store.record(id)?.foreground == false { scheduleSave() }   // `Lens jobs` sees the progress too
        }
    }

    /// Marks the line a terminal is still rewriting in `tails` (shown as the live line, replaced on the next update).
    static let livePrefix = "\u{1}"

    /// Everything the job printed (its log), for Copy output and the detail view of a finished job.
    func output(_ id: UUID) -> String {
        if let p = store.record(id)?.logPath, let data = try? Data(contentsOf: URL(fileURLWithPath: p)), !data.isEmpty {
            return String(decoding: data, as: UTF8.self)
        }
        return (tails[id] ?? []).map { $0.hasPrefix(Self.livePrefix) ? String($0.dropFirst()) : $0 }.joined(separator: "\n")
    }

    static func logURL(_ id: UUID) -> URL { logDir.appendingPathComponent("\(id.uuidString).log") }

    private func openLog(_ id: UUID, _ rt: Runtime) {
        let url = Self.logURL(id)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        rt.log = try? FileHandle(forWritingTo: url)
        _ = try? rt.log?.seekToEnd()
    }

    /// Keeps the last half of the cap when a log outgrows it (a chatty job never fills the disk),
    /// advancing past any leading UTF-8 continuation bytes so the file stays valid UTF-8.
    private func trimLog(_ id: UUID, _ rt: Runtime) {
        let url = Self.logURL(id)
        try? rt.log?.close()
        if let data = try? Data(contentsOf: url) {
            var keep = data.suffix(Self.logCap / 2)
            while let first = keep.first, (first & 0xC0) == 0x80 { keep = keep.dropFirst() }
            let trimmed = Data("… (earlier output trimmed)\n".utf8) + keep
            try? trimmed.write(to: url, options: .atomic)
            rt.logBytes = trimmed.count
        }
        rt.log = try? FileHandle(forWritingTo: url)
        _ = try? rt.log?.seekToEnd()
    }

    private func removeOrphanLogs() {
        let keep = Set(store.records.compactMap(\.logPath))
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.logDir, includingPropertiesForKeys: nil)) ?? []
        for f in files where !keep.contains(f.path) { try? FileManager.default.removeItem(at: f) }
    }

    // MARK: finishing

    /// The job's work returned: its outcome in words; a result to apply waits as `ready`.
    func complete(_ id: UUID, outcome: Executor.Outcome, ready: ReadyResult?) {
        guard !quitting, let rt = runtimes[id], let before = store.record(id) else { return }
        if !rt.redactOutput, let rest = rt.acc.flush() { try? rt.log?.write(contentsOf: Data((rest + "\n").utf8)) }
        try? rt.log?.close()
        rt.log = nil
        rt.task = nil
        rt.work = nil
        let (state, message): (JobState, String?) = {
            switch outcome {
            case .done(nil, _): return (.cancelled, "Cancelled")
            case .done(let m?, _): return (.done, m)
            case .failed(let m): return (.failed, m)
            case .result(let text, _, _, _, _, let replace):
                if replace != nil, ready != nil { return (.ready, "Result ready: open it to review and apply.") }
                if rt.redactOutput { return (.done, "Completed.") }
                // a command's output: its last lines say how it ended (all of it is in the log)
                let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                return (.done, lines.suffix(2).joined(separator: "\n"))
            }
        }()
        rt.ready = state == .ready ? ready : nil
        // a command's shown output lives in its log too (the Activity detail shows it), never for redacted writing jobs
        if !rt.redactOutput {
            let logSize = (try? FileManager.default.attributesOfItem(atPath: Self.logURL(id).path)[.size] as? Int) ?? 0
            if case .result(let text, _, _, _, _, nil) = outcome, logSize == 0 {
                try? text.write(to: Self.logURL(id), atomically: true, encoding: .utf8)
            }
        }
        let shortMessage = message.map { $0.components(separatedBy: "\n").filter { !$0.isEmpty }.prefix(4).joined(separator: "\n") }
        store.finish(id, state: state, message: shortMessage)
        if state == .ready { store.update(id) { if $0.progress?.fraction != nil { $0.progress?.fraction = 1 } } }
        let oneLine = (message ?? "").split(whereSeparator: \.isNewline).joined(separator: " · ")
        Log.info("jobs", "\(state.rawValue) after \(JobRecord.elapsed(before.duration())): \(before.title)\(state == .failed ? ": \(AppContext.short(oneLine, 200))" : "")")
        if state == .failed, let spec = before.retry {
            switch spec {
            case .scpUp: transferFailed?(true, message)
            case .scpDown: transferFailed?(false, message)
            }
        }
        let long = before.duration() >= Self.notifyAfter
        if state != .cancelled, state == .failed || long, !activityVisible() {
            notify(title: state == .failed ? "Lens: \(before.title) failed" : state == .ready ? "Lens: ready to review" : "Lens: done",
                   body: (state == .done ? message : shortMessage) ?? before.title, id: id, reveal: state == .done ? before.reveal : nil)
        }
        startQueued()
        scheduleSave()
        changed()
    }

    private func startQueued() {
        while let next = store.nextQueued() {
            Log.info("jobs", "start: \(next.title) (was waiting for a slot on \(next.host ?? "?"))")
            launch(next.id)
        }
    }

    func cancel(_ id: UUID) {
        guard let r = store.record(id), r.state.isActive else { return }
        Log.info("jobs", "cancel: \(r.title)")
        if r.state == .queued {
            store.finish(id, state: .cancelled, message: "Cancelled before it started")
            runtimes[id]?.work = nil
            if let rt = runtimes[id] { try? rt.log?.close(); rt.log = nil }
            scheduleSave()
            changed()
            return
        }
        runtimes[id]?.task?.cancel()   // Runner kills the process group; the work returns .done(nil)
    }

    /// Lens is quitting: mark active jobs interrupted and save before cancelling process groups so restart shows Interrupted.
    /// True when something was running.
    func cancelAllForQuit() -> Bool {
        quitting = true
        let act = store.active
        let now = Date()
        for r in act {
            Log.info("jobs", "quit: interrupting \(r.title)")
            if !r.foreground {
                store.update(r.id) {
                    $0.state = .interrupted
                    $0.ended = now
                    $0.message = "Lens quit while this was running."
                    $0.seen = false
                }
            }
            runtimes[r.id]?.task?.cancel()
        }
        save()
        return !act.isEmpty
    }

    func canRetry(_ id: UUID) -> Bool {
        guard let r = store.record(id), r.state.isFinished, r.state != .ready, r.kind != .edit else { return false }
        return runtimes[id]?.retry != nil || r.retry != nil
    }

    func retry(_ id: UUID) {
        guard let r = store.record(id), canRetry(id) else { return }
        Log.info("jobs", "retry: \(r.title)")
        // transfers start over from their spec: a download picks a new name, never writing over the last one
        if let spec = r.retry {
            retrySpec?(spec, r)
        } else if let work = runtimes[id]?.retry {
            var copy = JobRecord(actionID: r.actionID, title: r.title, kind: r.kind, appName: r.appName, bundleID: r.bundleID,
                                 key: r.key, host: r.host, retry: r.retry, reveal: r.reveal)
            copy.subject = r.subject
            start(copy, work: work)
        }
    }

    func readyResult(_ id: UUID) -> ReadyResult? { runtimes[id]?.ready }

    /// Opens a ready preview (the popup shows it as if it had just finished).
    func open(_ id: UUID) {
        guard let ready = runtimes[id]?.ready else { return }
        store.markSeen(id)
        openReady?(id, ready)
        changed()
    }

    /// The ready preview was applied, copied or dismissed.
    func resolveReady(_ id: UUID, message: String) {
        guard store.record(id)?.state == .ready else { return }
        runtimes[id]?.ready = nil
        store.update(id) { $0.state = .done; $0.message = message; $0.seen = true }
        scheduleSave()
        changed()
    }

    /// An edit applied in place (grammar fixes, strip formatting): recorded; Undo while it is the latest.
    func recordEdit(title: String, ctx: AppContext, canUndo: Bool) {
        var r = JobRecord(actionID: "edit", title: title, kind: .edit, appName: ctx.displayAppName, bundleID: ctx.bundleID, state: .done)
        r.ended = Date()
        r.seen = true
        store.insert(r)
        if canUndo { store.markLatestEdit(r.id) }
        store.prune()
        scheduleSave()
        changed()
    }

    func edited(undone: Bool) {
        guard undone, let latest = store.records.first(where: { $0.kind == .edit && $0.canUndo }) else { return }
        store.update(latest.id) { $0.canUndo = false; $0.message = "Undone" }
        scheduleSave()
        changed()
    }

    func markSeen(_ id: UUID) {
        guard store.record(id)?.seen == false else { return }
        store.markSeen(id)
        scheduleSave()
        changed()
    }

    func markAllSeen() {
        guard store.records.contains(where: { $0.state.isFinished && !$0.seen }) else { return }
        store.markAllSeen()
        scheduleSave()
        changed()
    }

    func remove(_ id: UUID) {
        guard let r = store.record(id), r.state.isFinished else { return }
        if let p = r.logPath { try? FileManager.default.removeItem(atPath: p) }
        runtimes[id] = nil
        tails[id] = nil
        store.remove(id)
        scheduleSave()
        changed()
    }

    func clearFinished() {
        for r in store.records where r.state.isFinished { if let p = r.logPath { try? FileManager.default.removeItem(atPath: p) }; runtimes[r.id] = nil; tails[r.id] = nil }
        store.clearFinished()
        scheduleSave()
        changed()
    }

    // MARK: saving

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { JobCenter.shared.saveScheduled = false; JobCenter.shared.save() } }
    }

    /// Writes the history now (also on quit). Foreground jobs are not history yet.
    func save() {
        let beforeCount = store.records.count
        store.prune()
        if store.records.count < beforeCount { removeOrphanLogs() }
        var s = store.withoutForeground
        s.prune()
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? enc.encode(s) { try? data.write(to: Self.file, options: .atomic) }
    }

    /// For the CLI (`Lens jobs`): the saved history, without starting the center.
    nonisolated static func savedStore() -> JobStore {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: file)).flatMap { try? dec.decode(JobStore.self, from: $0) } ?? JobStore()
    }

    // MARK: notifications

    private func askForNotifications() {
        guard !asked else { return }
        asked = true
        let c = UNUserNotificationCenter.current()
        c.delegate = self
        c.requestAuthorization(options: [.alert, .sound]) { granted, _ in Log.info("jobs", "notifications \(granted ? "allowed" : "not allowed")") }
    }

    private func notify(title: String, body: String, id: UUID, reveal: String?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(body.prefix(300))
        var info: [String: String] = ["job": id.uuidString]
        if let reveal { info["reveal"] = reveal }
        content.userInfo = info
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.uuidString, content: content, trigger: nil))
    }

    /// Clicking a notification: show the file (downloads), else open Activity on that job.
    @ObservationIgnored var showActivity: ((UUID?) -> Void)?

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let reveal = info["reveal"] as? String
        let id = (info["job"] as? String).flatMap(UUID.init(uuidString:))
        await MainActor.run {
            if let reveal { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: reveal)]) } else { JobCenter.shared.showActivity?(id) }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
