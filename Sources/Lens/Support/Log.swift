import Foundation

/// ~/Library/Logs/lens/lens.log: `2026-12-03T21:14:02 INFO component: message`, moved to lens.log.1 past 1 MB.
/// Usage: `Log.info("hotkey", "registered hyper+space")`. Best effort: a log failure never reaches the user.
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/lens/lens.log")

    static func info(_ component: String, _ message: String) { write("INFO", component, message) }
    static func error(_ component: String, _ message: String) { write("ERROR", component, message) }

    /// The older file (`lens.log.1`) when there is one, then the current one.
    static func paths() -> [URL] {
        let old = url.appendingPathExtension("1")
        return (FileManager.default.fileExists(atPath: old.path) ? [old] : []) + [url]
    }

    /// The last `lines` lines of the log (across `lens.log.1` when the current file is short).
    static func tail(lines n: Int) -> String {
        let text = paths().compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
        return text.split(separator: "\n", omittingEmptySubsequences: false).suffix(max(1, n) + 1).joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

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
