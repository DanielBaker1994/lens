import Foundation

/// Lens's activity history: every action that runs as a job (transfers, commands, in-place edits), what state it is in,
/// its progress, and what can be done with it afterwards. Pure model, saved by the app as
/// ~/Library/Application Support/lens/activity.json. Usage: `var s = JobStore(); s.insert(rec); s.update(id) { $0.state = .done }`
public enum JobState: String, Sendable, Codable, CaseIterable {
    /// waiting for a free slot (at most `JobStore.perKeyLimit` transfers per host)
    case queued
    case running
    /// finished with a result waiting for you (a preview to review and apply)
    case ready
    case done, failed, cancelled
    /// was running when Lens quit
    case interrupted

    public var isActive: Bool { self == .queued || self == .running }
    public var isFinished: Bool { !isActive }
    public var label: String {
        switch self {
        case .queued: "Waiting"
        case .running: "Running"
        case .ready: "Ready to review"
        case .done: "Done"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        case .interrupted: "Interrupted"
        }
    }
}

public enum JobKind: String, Sendable, Codable {
    /// scp up/down
    case transfer
    /// a shell command or agent (mdgen, your own `run` actions)
    case command
    /// an edit applied in place in an app (grammar fixes, strip formatting): recorded, Undo while it is the latest
    case edit
}

/// How far a job is: `fraction` when known (0…1), plus the transfer's own words.
public struct JobProgress: Sendable, Codable, Equatable {
    public var fraction: Double?
    public var amount: String?
    public var rate: String?
    public var eta: String?
    public init(fraction: Double? = nil, amount: String? = nil, rate: String? = nil, eta: String? = nil) {
        self.fraction = fraction; self.amount = amount; self.rate = rate; self.eta = eta
    }

    /// "43% · 4.3GB · 41.2MB/s · 02:10 left"
    public var summary: String {
        var parts: [String] = []
        if let f = fraction { parts.append("\(Int((f * 100).rounded(.down)))%") }
        if let amount { parts.append(amount) }
        if let rate { parts.append(rate) }
        if let eta { parts.append("\(eta) left") }
        return parts.joined(separator: " · ")
    }
}

/// What "Retry" runs again for a job from an earlier session (in-session jobs keep their own closure).
public enum RetrySpec: Sendable, Codable, Equatable {
    case scpUp(host: String, sources: [String], dest: String)
    /// `to`: the folder it was saved in (nil = ~/Downloads, records from before SCP lines)
    case scpDown(host: String, remote: String, to: String? = nil)
}

public struct JobRecord: Sendable, Codable, Equatable, Identifiable {
    public var id: UUID
    public var actionID: String
    public var title: String
    public var kind: JobKind
    /// the app it was started from (name, bundle id)
    public var appName: String
    public var bundleID: String
    public var state: JobState
    public var started: Date
    public var ended: Date?
    public var progress: JobProgress?
    /// the newest output line (what the Activity row shows under the title)
    public var lastLine: String?
    /// the outcome in words ("Sent a.pdf to box:~", the error)
    public var message: String?
    /// file to reveal in Finder when done
    public var reveal: String?
    /// same key = same job (starting it again opens the running one); transfers: "scp:host:…"
    public var key: String?
    /// transfers queue per host
    public var host: String?
    public var retry: RetrySpec?
    /// output log under ~/Library/Caches/lens/activity/
    public var logPath: String?
    /// a finished job stays highlighted (orb segment, menu bar) until you have seen it
    public var seen: Bool
    /// in-place edits: Undo is offered while this is the latest edit
    public var canUndo: Bool
    /// the file or path it works on (to label "Uploading… 43%" on the popup row for the same file)
    public var subject: String?
    /// still on screen in the popup (not shown by the orb segment; dropped when it finishes there)
    public var foreground: Bool

    public init(id: UUID = UUID(), actionID: String, title: String, kind: JobKind, appName: String = "", bundleID: String = "",
                state: JobState = .running, started: Date = Date(), key: String? = nil, host: String? = nil,
                retry: RetrySpec? = nil, reveal: String? = nil) {
        self.id = id; self.actionID = actionID; self.title = title; self.kind = kind
        self.appName = appName; self.bundleID = bundleID; self.state = state; self.started = started
        self.key = key; self.host = host; self.retry = retry; self.reveal = reveal
        self.seen = false; self.canUndo = false; self.foreground = false
    }

    private enum CodingKeys: String, CodingKey {
        case id, actionID, title, kind, appName, bundleID, state, started, ended, progress, lastLine, message, reveal, key
        case host, retry, logPath, seen, canUndo, subject, foreground
    }

    /// Tolerant: a history written by another Lens version keeps every job (missing fields get their defaults).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        started = try c.decode(Date.self, forKey: .started)
        actionID = try c.decodeIfPresent(String.self, forKey: .actionID) ?? ""
        kind = (try? c.decodeIfPresent(JobKind.self, forKey: .kind)) ?? .command
        state = (try? c.decodeIfPresent(JobState.self, forKey: .state)) ?? .interrupted
        appName = try c.decodeIfPresent(String.self, forKey: .appName) ?? ""
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID) ?? ""
        ended = try c.decodeIfPresent(Date.self, forKey: .ended)
        progress = try? c.decodeIfPresent(JobProgress.self, forKey: .progress)
        lastLine = try c.decodeIfPresent(String.self, forKey: .lastLine)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        reveal = try c.decodeIfPresent(String.self, forKey: .reveal)
        key = try c.decodeIfPresent(String.self, forKey: .key)
        host = try c.decodeIfPresent(String.self, forKey: .host)
        retry = try? c.decodeIfPresent(RetrySpec.self, forKey: .retry)
        logPath = try c.decodeIfPresent(String.self, forKey: .logPath)
        seen = try c.decodeIfPresent(Bool.self, forKey: .seen) ?? true
        canUndo = try c.decodeIfPresent(Bool.self, forKey: .canUndo) ?? false
        subject = try c.decodeIfPresent(String.self, forKey: .subject)
        foreground = try c.decodeIfPresent(Bool.self, forKey: .foreground) ?? false
    }

    public func duration(now: Date = Date()) -> TimeInterval { (ended ?? now).timeIntervalSince(started) }

    /// "8 s", "2 min 05 s", "1 h 02 min"
    public static func elapsed(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        if s < 60 { return "\(s) s" }
        if s < 3600 { return String(format: "%d min %02d s", s / 60, s % 60) }
        return String(format: "%d h %02d min", s / 3600, (s % 3600) / 60)
    }
}

/// What the orb segment and the menu bar icon show.
public enum ActivityIndicator: Sendable, Equatable {
    case idle
    /// `fraction`: the average of the running jobs that report one (nil = busy, no percentage)
    case running(count: Int, fraction: Double?)
    /// the most important unseen outcome: failed > ready > done
    case finished(JobState)
}

public struct JobStore: Sendable, Codable, Equatable {
    /// newest first
    public private(set) var records: [JobRecord] = []
    public static let maxCount = 50
    public static let maxAge: TimeInterval = 7 * 86400
    public static let perKeyLimit = 2

    public init(records: [JobRecord] = []) { self.records = records }

    public mutating func insert(_ r: JobRecord) {
        records.removeAll { $0.id == r.id }
        records.insert(r, at: 0)
    }

    @discardableResult
    public mutating func update(_ id: UUID, _ change: (inout JobRecord) -> Void) -> JobRecord? {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return nil }
        change(&records[i])
        return records[i]
    }

    public func record(_ id: UUID) -> JobRecord? { records.first { $0.id == id } }

    public var active: [JobRecord] { records.filter { $0.state.isActive } }

    /// A running/queued job with this key (to open instead of starting the same transfer twice).
    public func activeJob(key: String) -> JobRecord? { records.first { $0.key == key && $0.state.isActive } }

    /// True when a new job for `host` may start now (fewer than `perKeyLimit` running there).
    public func hasSlot(host: String?) -> Bool {
        guard let host else { return true }
        return records.filter { $0.host == host && $0.state == .running }.count < Self.perKeyLimit
    }

    /// The oldest queued job whose host has a free slot.
    public func nextQueued() -> JobRecord? {
        records.reversed().first { $0.state == .queued && hasSlot(host: $0.host) }
    }

    /// Finished `id`: state, end time, message.
    public mutating func finish(_ id: UUID, state: JobState, message: String?, at now: Date = Date()) {
        update(id) {
            $0.state = state
            $0.ended = now
            $0.message = message
            if state == .done, $0.progress?.fraction != nil { $0.progress?.fraction = 1 }
        }
    }

    /// Only the newest in-place edit keeps Undo.
    public mutating func markLatestEdit(_ id: UUID) {
        for i in records.indices where records[i].kind == .edit { records[i].canUndo = records[i].id == id }
    }

    public mutating func markAllSeen() { for i in records.indices where records[i].state.isFinished { records[i].seen = true } }
    public mutating func markSeen(_ id: UUID) { update(id) { $0.seen = true } }

    public mutating func remove(_ id: UUID) { records.removeAll { $0.id == id && !$0.state.isActive } }
    /// Removes a foreground job (shown in the popup, never history) whatever its state.
    public mutating func discardForeground(_ id: UUID) { records.removeAll { $0.id == id && $0.foreground } }
    /// The history without jobs still showing in the popup (what gets saved).
    public var withoutForeground: JobStore { JobStore(records: records.filter { !$0.foreground }) }
    public mutating func clearFinished() { records.removeAll { $0.state.isFinished } }

    /// Keeps the newest `maxCount`, drops finished ones older than `maxAge`; never drops an active job.
    public mutating func prune(now: Date = Date()) {
        var kept: [JobRecord] = []
        for r in records {
            if r.state.isActive { kept.append(r); continue }
            if now.timeIntervalSince(r.ended ?? r.started) > Self.maxAge { continue }
            if kept.count >= Self.maxCount { continue }
            kept.append(r)
        }
        records = kept
    }

    /// After a restart: what was running or queued is interrupted (its process is gone), and Undo is stale.
    public mutating func markInterrupted(now: Date = Date()) {
        for i in records.indices {
            records[i].canUndo = false
            records[i].foreground = false
            if records[i].state.isActive {
                records[i].state = .interrupted
                records[i].ended = now
                records[i].message = records[i].message ?? "Lens quit while this was running."
                records[i].seen = false
            }
            // a ready preview lived in memory only: it can't be reopened after a restart
            if records[i].state == .ready {
                records[i].state = .done
                records[i].message = "Result was waiting for review when Lens quit (not applied)."
            }
        }
    }

    public var indicator: ActivityIndicator {
        let act = active.filter { !$0.foreground }
        if !act.isEmpty {
            let fractions = act.compactMap { $0.progress?.fraction }
            let f = fractions.isEmpty ? nil : fractions.reduce(0, +) / Double(fractions.count)
            return .running(count: act.count, fraction: f)
        }
        let unseen = records.filter { $0.state.isFinished && !$0.seen && $0.kind != .edit }
        for s in [JobState.failed, .interrupted, .ready, .done] where unseen.contains(where: { $0.state == s }) {
            return .finished(s == .interrupted ? .failed : s)
        }
        return .idle
    }

    /// What the pip and the menu bar icon say about unseen finished jobs, as a glyph rather than colour alone
    /// (UI audit F15): ↑✓ upload done, ↓✓ download done, ✓ other work done, ✕ failed, ◉ ready to review. nil otherwise.
    public var unseenGlyph: String? {
        guard case .finished(let s) = indicator else { return nil }
        switch s {
        case .failed, .interrupted: return "✕"
        case .ready: return "◉"
        default:
            guard let r = records.first(where: { $0.state == .done && !$0.seen && $0.kind != .edit }), r.kind == .transfer else { return "✓" }
            return r.actionID == "path-scp-down" ? "↓✓" : "↑✓"
        }
    }
}

/// Turns a terminal output stream into lines the way a terminal shows them: `\r` rewrites the current line (scp's
/// progress meter), `\r\n` and `\n` end it. Feed chunks as they arrive (a `\r\n` split across chunks is handled).
/// Usage: `var acc = LineAccumulator(); let done = acc.feed(chunk); acc.current`
public struct LineAccumulator: Sendable {
    public private(set) var current = ""
    private var pendingCR = false
    public init() {}

    /// Lines finished by this chunk (without line endings).
    public mutating func feed(_ chunk: String) -> [String] {
        var done: [String] = []
        for ch in chunk {
            // Swift folds "\r\n" into one Character
            if ch == "\r\n" || ch == "\n" {
                pendingCR = false
                done.append(current)
                current = ""
                continue
            }
            if pendingCR { current = ""; pendingCR = false }
            if ch == "\r" { pendingCR = true; continue }
            current.append(ch)
        }
        return done
    }

    /// What is left at the end of the stream.
    public mutating func flush() -> String? {
        defer { current = ""; pendingCR = false }
        return current.isEmpty ? nil : current
    }
}

/// Progress from one output line: scp's meter (`a.bin  43%  430MB  41.2MB/s  00:10 ETA`), else a bare percentage.
/// Usage: `ProgressLine.parse(line)?.fraction`
public enum ProgressLine {
    private static let scp = try! NSRegularExpression(
        pattern: #"(\d{1,3})%\s+(\d+(?:\.\d+)?\s*(?:[KMGTP]?B)?)\s+(\d+(?:\.\d+)?\s*[KMGTP]?B/s|- stalled -)(?:\s+(\d+:\d{2}(?::\d{2})?)(\s+ETA)?)?"#)
    private static let percent = try! NSRegularExpression(pattern: #"(?<![\d.])(\d{1,3}(?:\.\d+)?)\s?%"#)

    public static func parse(_ line: String) -> JobProgress? {
        let ns = line as NSString
        let all = NSRange(location: 0, length: ns.length)
        func g(_ m: NSTextCheckingResult, _ i: Int) -> String? {
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
        if let m = scp.firstMatch(in: line, range: all), let pct = g(m, 1).flatMap(Double.init), pct <= 100 {
            let eta = g(m, 5) != nil ? g(m, 4) : nil   // without "ETA" the time is the total (finished)
            let rate = g(m, 3).map { $0 == "- stalled -" ? "stalled" : $0.replacingOccurrences(of: " ", with: "") }
            return JobProgress(fraction: pct / 100, amount: g(m, 2)?.replacingOccurrences(of: " ", with: ""), rate: rate, eta: eta)
        }
        if let m = percent.matches(in: line, range: all).last, let pct = g(m, 1).flatMap(Double.init), pct <= 100 {
            return JobProgress(fraction: pct / 100)
        }
        return nil
    }
}

/// Job titles that name the payload (UI audit F11): "Upload proj (2 files) → selftest:/tmp/up", "Download a.png → ~/Downloads".
/// `clip` shortens one to fit by cutting the middle of the path, never the host or the start of the payload.
public enum JobTitles {
    /// One path: its name. Several: the folder they share and the count ("proj (2 files)"; "items" once a folder is among them).
    public static func payload(_ paths: [String], isFolder: (String) -> Bool = { _ in false }) -> String {
        guard paths.count > 1 else { return paths.first.map { ($0 as NSString).lastPathComponent } ?? "nothing" }
        let noun = paths.contains(where: isFolder) ? "items" : "files"
        let parents = Set(paths.map { ($0 as NSString).deletingLastPathComponent })
        let folder = parents.count == 1 ? (parents.first! as NSString).lastPathComponent : ""
        return folder.isEmpty || folder == "/" ? "\(paths.count) \(noun)" : "\(folder) (\(paths.count) \(noun))"
    }

    public static func upload(_ paths: [String], host: String, dest: String, isFolder: (String) -> Bool = { _ in false }) -> String {
        "Upload \(payload(paths, isFolder: isFolder)) → \(host):\(dest)"
    }

    public static func download(remotePath: String, host: String, to folder: String) -> String {
        "Download \((remotePath as NSString).lastPathComponent) from \(host) → \(folder)"
    }

    /// `title` in at most `max` characters: the path after the last `host:` (or after `→ `) loses its middle first,
    /// then the payload its end; the host stays whole.
    public static func clip(_ title: String, _ max: Int) -> String {
        guard title.count > max else { return title }
        guard let arrow = title.range(of: " → ", options: .backwards) else {
            return String(title.prefix(max - 1)) + "…"
        }
        let head = String(title[..<arrow.lowerBound])
        let tail = String(title[arrow.upperBound...])
        // the destination: "host:/path" keeps "host:"; a local folder is all path
        let colon = tail.firstIndex(of: ":")
        let host = colon.map { String(tail[...$0]) } ?? ""
        let path = colon.map { String(tail[tail.index(after: $0)...]) } ?? tail
        let fixed = head.count + 3 + host.count
        let room = max - fixed
        if room >= min(path.count, 9) {
            return head + " → " + host + middle(path, room)
        }
        // not even a short path fits: shorten the payload too, keep the host
        let shortPath = middle(path, 9)
        let headRoom = Swift.max(8, max - 3 - host.count - shortPath.count)
        let h = head.count > headRoom ? String(head.prefix(headRoom - 1)) + "…" : head
        return h + " → " + host + shortPath
    }

    private static func middle(_ s: String, _ n: Int) -> String {
        guard s.count > n, n >= 3 else { return s }
        let keepTail = (n - 1) / 2 + (n - 1) % 2
        let keepHead = n - 1 - keepTail
        return String(s.prefix(keepHead)) + "…" + String(s.suffix(keepTail))
    }
}
