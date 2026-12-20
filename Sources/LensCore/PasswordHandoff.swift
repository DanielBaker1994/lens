import Darwin
import Foundation

/// Passwords typed into Lens, held in memory for the few seconds it takes `Lens ssh HOST --handoff ID` (or a
/// transfer's connection) to fetch them: each ID works for exactly `uses` fetches and for `ttl` seconds, then its
/// bytes are zeroed. Never written anywhere, never on a command line or in an environment Lens doesn't own.
/// Usage: `let id = store.issue(bytes, uses: 3)`; `store.take(id)` → the bytes (a copy), nil once used up / expired.
public final class HandoffStore: @unchecked Sendable {
    public static let ttl: TimeInterval = 60

    private struct Ticket {
        var secret: [UInt8]
        var uses: Int
        var expires: Date
    }

    private let lock = NSLock()
    private var tickets: [String: Ticket] = [:]
    /// Prefix of every ID: picks the socket that serves it (`<tag>.sock`). The app and a CLI run each have their own.
    public let tag: String

    public init(tag: String = String(getpid())) { self.tag = tag }

    /// Keeps a copy of `secret` (the caller zeroes its own) for `uses` fetches; returns the ID to hand out.
    public func issue(_ secret: [UInt8], uses: Int, ttl: TimeInterval = HandoffStore.ttl, now: Date = Date()) -> String {
        var raw = [UInt8](repeating: 0, count: 16)
        arc4random_buf(&raw, raw.count)
        let id = tag + "-" + raw.map { String(format: "%02x", $0) }.joined()
        lock.lock(); defer { lock.unlock() }
        sweepLocked(now)
        tickets[id] = Ticket(secret: secret, uses: max(1, uses), expires: now.addingTimeInterval(ttl))
        return id
    }

    /// One fetch: a copy of the bytes, or nil (unknown, used up or expired). The last fetch zeroes them.
    public func take(_ id: String, now: Date = Date()) -> [UInt8]? {
        lock.lock(); defer { lock.unlock() }
        sweepLocked(now)
        guard var t = tickets[id] else { return nil }
        let copy = t.secret
        t.uses -= 1
        if t.uses <= 0 {
            Self.zero(&t.secret)
            tickets[id] = nil
        } else {
            tickets[id] = t
        }
        return copy
    }

    /// Drops (and zeroes) every expired ticket.
    public func sweep(now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        sweepLocked(now)
    }

    /// Fetches left for `id` (0 = gone).
    public func remaining(_ id: String, now: Date = Date()) -> Int {
        lock.lock(); defer { lock.unlock() }
        sweepLocked(now)
        return tickets[id]?.uses ?? 0
    }

    public var isEmpty: Bool {
        lock.lock(); defer { lock.unlock() }
        sweepLocked(Date())
        return tickets.isEmpty
    }

    private func sweepLocked(_ now: Date) {
        for (id, var t) in tickets where t.expires <= now {
            Self.zero(&t.secret)
            tickets[id] = nil
        }
    }

    /// Overwrites the bytes in place.
    public static func zero(_ bytes: inout [UInt8]) {
        bytes.withUnsafeMutableBytes { p in
            guard let base = p.baseAddress else { return }
            memset_s(base, p.count, 0, p.count)
        }
    }
}

/// Serves a HandoffStore over a unix socket in a 0700 folder (`~/Library/Caches/lens/handoff/<tag>.sock`, 0600),
/// to processes of the same user only. Protocol: the client writes `ID\n`; the server answers `1` + the bytes, or
/// `0`, and closes. Usage: `let s = try HandoffServer(store: store, folder: dir); s.start()` …
/// `HandoffServer.fetch(id, folder: dir)` in `Lens ssh`.
public final class HandoffServer: @unchecked Sendable {
    public enum Failure: Error, CustomStringConvertible {
        case socket(String)
        public var description: String { if case .socket(let m) = self { return m }; return "" }
    }

    public let store: HandoffStore
    public let path: String
    private var fd: Int32 = -1
    private var sweeper: DispatchSourceTimer?

    public init(store: HandoffStore, folder: URL) throws {
        self.store = store
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(folder.path, 0o700)   // an older folder keeps its mode otherwise
        path = folder.appendingPathComponent("\(store.tag).sock").path
        unlink(path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.socket("socket: \(String(cString: strerror(errno)))") }
        var addr = Self.address(path)
        guard addr != nil else { close(fd); throw Failure.socket("socket path too long: \(path)") }
        let ok = withUnsafePointer(to: &addr!) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { let e = String(cString: strerror(errno)); close(fd); throw Failure.socket("bind \(path): \(e)") }
        chmod(path, 0o600)
        guard listen(fd, 16) == 0 else { let e = String(cString: strerror(errno)); close(fd); throw Failure.socket("listen: \(e)") }
    }

    deinit { stop() }

    /// Accepts on a background thread until `stop()`; expired tickets are zeroed every few seconds.
    public func start() {
        let listener = fd
        let store = self.store
        Thread.detachNewThread {
            while true {
                let c = accept(listener, nil, nil)
                if c < 0 { if errno == EINTR { continue }; return }
                Self.serve(c, store: store)
            }
        }
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now() + 5, repeating: 5)
        t.setEventHandler { store.sweep() }
        t.resume()
        sweeper = t
    }

    public func stop() {
        sweeper?.cancel()
        sweeper = nil
        if fd >= 0 {
            shutdown(fd, SHUT_RDWR)
            close(fd)
            fd = -1
            unlink(path)
        }
    }

    private static func serve(_ c: Int32, store: HandoffStore) {
        defer { close(c) }
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { return }
        var line = [UInt8]()
        var byte: UInt8 = 0
        while line.count < 128, read(c, &byte, 1) == 1, byte != 10 { line.append(byte) }
        let id = String(decoding: line, as: UTF8.self)
        guard var secret = store.take(id) else { _ = write(c, [UInt8(ascii: "0")], 1); return }
        defer { HandoffStore.zero(&secret) }
        let reply = [UInt8(ascii: "1")] + secret
        var out = reply
        defer { HandoffStore.zero(&out) }
        _ = out.withUnsafeBytes { write(c, $0.baseAddress, $0.count) }
    }

    /// The client side: the bytes for `id`, or nil (unknown, used up, expired, no server).
    public static func fetch(_ id: String, folder: URL) -> [UInt8]? {
        guard let tag = id.split(separator: "-").first, !tag.isEmpty, tag.allSatisfy(\.isNumber) else { return nil }
        let path = folder.appendingPathComponent("\(tag).sock").path
        let c = socket(AF_UNIX, SOCK_STREAM, 0)
        guard c >= 0 else { return nil }
        defer { close(c) }
        guard var addr = address(path) else { return nil }
        let ok = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(c, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { return nil }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        let req = Array((id + "\n").utf8)
        guard req.withUnsafeBytes({ write(c, $0.baseAddress, $0.count) }) == req.count else { return nil }
        var reply = [UInt8]()
        var buf = [UInt8](repeating: 0, count: 512)
        defer { HandoffStore.zero(&buf) }
        while true {
            let n = read(c, &buf, buf.count)
            if n <= 0 { break }
            reply.append(contentsOf: buf[0..<n])
        }
        guard reply.first == UInt8(ascii: "1") else { HandoffStore.zero(&reply); return nil }
        let secret = Array(reply.dropFirst())
        HandoffStore.zero(&reply)
        return secret
    }

    private static func address(_ path: String) -> sockaddr_un? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard bytes.count < capacity else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { p in
            for (i, b) in bytes.enumerated() { p[i] = b }
            p[bytes.count] = 0
        }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return addr
    }
}

/// What a pasted password becomes before it is issued: ONE trailing line break (`\r\n`, `\n` or `\r`) comes off,
/// nothing else (a password may contain, start or end with spaces and tabs).
/// Usage: `PasswordPaste.clean("pa ss \n")` → `"pa ss "`.
public enum PasswordPaste {
    public static func clean(_ s: String) -> String {
        // "\r\n" is one Character in Swift, so work on the unicode scalars
        var u = Array(s.unicodeScalars)
        if u.last == "\n" { u.removeLast(); if u.last == "\r" { u.removeLast() } }
        else if u.last == "\r" { u.removeLast() }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: u)
        return String(out)
    }
}
