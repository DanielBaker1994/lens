import Foundation

/// Runs `RealPath.lookup` for the typed-path filter on its own dispatch queue (never Swift's shared task pool: a hung sshfs / network
/// mount blocks a thread in stat / readdir, and Lens's other tasks must not starve behind it). At most `maxInFlight` lookups run at once;
/// while they are all busy only the newest query waits (an older waiting one is dropped, never run), so a hung drive costs at most
/// `maxInFlight` threads however fast you type. `done` is called for every lookup that ran, stale or not: the caller drops answers for a
/// filter that has moved on.
/// Usage: `let q = RealPathQueue(fs: .disk); q.submit("~/Downloads") { query, lookup in … }`
public final class RealPathQueue: @unchecked Sendable {
    public typealias Done = @Sendable (String, RealPath.Lookup) -> Void
    public static let shared = RealPathQueue(fs: .disk)

    public let maxInFlight: Int
    private let fs: RealPathFS
    private let home: String
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var inFlight = 0
    private var pending: (query: String, done: Done)?
    private var skippedCount = 0

    public init(fs: RealPathFS, home: String = NSHomeDirectory(), maxInFlight: Int = 4,
                queue: DispatchQueue = DispatchQueue(label: "lens.realpath", qos: .userInitiated, attributes: .concurrent)) {
        self.fs = fs; self.home = home; self.maxInFlight = max(1, maxInFlight); self.queue = queue
    }

    /// Lookups that are running now.
    public var running: Int { lock.lock(); defer { lock.unlock() }; return inFlight }
    /// Queued lookups that were replaced by a newer one before they could start.
    public var skipped: Int { lock.lock(); defer { lock.unlock() }; return skippedCount }

    public func submit(_ query: String, done: @escaping Done) {
        lock.lock()
        if inFlight >= maxInFlight {
            if pending != nil { skippedCount += 1 }
            pending = (query, done)
            lock.unlock()
            return
        }
        inFlight += 1
        lock.unlock()
        start(query, done)
    }

    /// The filter stopped being a path: a waiting lookup is no longer wanted (running ones finish on their own).
    public func cancelPending() {
        lock.lock()
        if pending != nil { skippedCount += 1 }
        pending = nil
        lock.unlock()
    }

    private func start(_ query: String, _ done: @escaping Done) {
        let fs = fs, home = home
        queue.async { [self] in
            let r = RealPath.lookup(query, home: home, fs: fs)
            done(query, r)
            finished()
        }
    }

    private func finished() {
        lock.lock()
        guard let next = pending else { inFlight -= 1; lock.unlock(); return }
        pending = nil
        lock.unlock()
        start(next.query, next.done)   // this slot stays taken
    }
}
