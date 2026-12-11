import Foundation
import LensCore
import Darwin

/// Lens → Bansho's quick agent over `$TMPDIR/ks-quick.sock`. Blocking IO with a 1 s limit: call it off the main thread.
/// Usage: `let r = BanshoQuickClient.send(.open("filefast"))`; `nil` = nobody answered (Bansho not running).
enum BanshoQuickClient {
    static let timeout: Int = 1   // seconds, connect + write + read

    static func path() -> String { ProcessInfo.processInfo.environment["LENS_BANSHO_SOCK"] ?? BanshoQuick.socketPath() }

    /// The agent's reply, or nil when it could not be reached.
    static func send(_ request: BanshoQuick.Request, path: String = path()) -> BanshoQuick.Reply? {
        exchange(BanshoQuick.line(request), path: path).map(BanshoQuick.parse)
    }

    /// Connects to the unix socket at `path`, writes `line` and reads until the peer closes or sends a newline
    /// (`seconds` limit per step). nil = could not connect or write. Shared with `ShotHelperClient`.
    static func exchange(_ line: String, path: String, seconds: Int = timeout) -> String? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var tv = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            for (i, b) in bytes.enumerated() { buf[i] = b }
            buf[bytes.count] = 0
        }
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return nil }
        let out = Array(line.utf8)
        guard write(fd, out, out.count) == out.count else { return nil }
        var reply = Data()
        var buf = [UInt8](repeating: 0, count: 512)
        while true {   // until the agent closes (ping and screenshot close with no reply)
            let n = read(fd, &buf, buf.count)
            if n <= 0 { break }
            reply.append(contentsOf: buf[0..<n])
            if reply.count > 16384 || reply.last == 10 { break }
        }
        return String(decoding: reply, as: UTF8.self)
    }

    /// Does the quick agent answer `ping`? (off the main thread)
    static func ping() async -> Bool {
        await Task.detached { send(.ping) != nil }.value
    }
}
