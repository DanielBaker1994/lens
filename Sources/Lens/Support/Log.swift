import Foundation

/// ~/Library/Logs/lens/lens.log: `2026-12-03T21:14:02 INFO component: message`, moved to lens.log.1 past 1 MB.
/// Usage: `Log.info("hotkey", "registered hyper+space")`. Best effort: a log failure never reaches the user.
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/lens/lens.log")

    static func info(_ component: String, _ message: String) { write("INFO", component, message) }
    static func error(_ component: String, _ message: String) { write("ERROR", component, message) }

    private static let lock = NSLock()

    private static func write(_ level: String, _ component: String, _ message: String) {
        lock.lock()
        defer { lock.unlock() }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000 {
            let old = url.appendingPathExtension("1")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: url, to: old)
        }
        var t = time(nil)
        var tmv = tm()
        localtime_r(&t, &tmv)
        var buf = [CChar](repeating: 0, count: 32)
        strftime(&buf, buf.count, "%Y-%m-%dT%H:%M:%S", &tmv)
        let stamp = String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let text = message.split(separator: "\n", omittingEmptySubsequences: false)
            .map { "\(stamp) \(level) \(component): \($0)\n" }.joined()
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: Data(text.utf8))
    }
}
