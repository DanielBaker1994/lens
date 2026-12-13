import Foundation

/// The right-hand preview pane's pure half (Recent Files, Recent Screenshots): what kind of thing a row is, the text snippet shown, the
/// metadata line. No AppKit, no disk (the loader hands in the first bytes). The async loader is `FilePreviewLoader` in the app.
/// Usage: `FilePreview.classify(path: p, isDirectory: false, exists: true, headerBytes: h)` → `.image`;
/// `FilePreview.metaSummary(size: 253_952, dimensions: (1920, 1080), …)` → `1920 × 1080 · 254 KB`.
public enum FilePreview {
    public enum Kind: Equatable, Sendable { case image, pdf, text, folder, binary, missing }

    /// How many leading bytes `classify` looks at.
    public static let headerSize = 4096

    public static func classify(path: String, isDirectory: Bool, exists: Bool, headerBytes: Data) -> Kind {
        if !exists { return .missing }
        if isDirectory { return .folder }
        let head = Array(headerBytes.prefix(headerSize))
        let ext = (path as NSString).pathExtension.lowercased()
        if RecentList.isImage(header: head) { return .image }
        if head.starts(with: Array("%PDF-".utf8)) { return .pdf }
        // a picture / PDF by name only, without its magic bytes (empty, truncated, renamed): not drawable, so text if it reads as text (SVG), else binary
        if head.isEmpty { return ShotList.imageExtensions.contains(ext) || ext == "pdf" ? .binary : .text }
        return isText(head) ? .text : .binary
    }

    /// Valid UTF-8 with no NUL; a multi-byte character cut by the end of the window does not count against it.
    public static func isText(_ head: [UInt8]) -> Bool {
        if head.contains(0) { return false }
        return validPrefix(Data(head)) != nil
    }

    /// The data without a multi-byte character cut by its end, decoded; nil when it is not UTF-8.
    static func validPrefix(_ d: Data) -> String? {
        let b = Array(d)
        var end = b.count
        for back in 1...max(1, min(3, b.count)) where !b.isEmpty {
            let byte = b[b.count - back]
            if byte & 0xC0 == 0x80 { continue }                       // a continuation byte: keep looking for its lead
            let need = byte >= 0xF0 ? 4 : byte >= 0xE0 ? 3 : byte >= 0xC0 ? 2 : 1
            if need > back { end = b.count - back }                    // the character is not complete: leave it out
            break
        }
        return String(data: Data(b[..<end]), encoding: .utf8)
    }

    /// The first `maxBytes` bytes as text (never splitting a multi-byte character), `\r` removed, at most `maxLines` lines.
    public static func textSnippet(from data: Data, maxBytes: Int = 16_384, maxLines: Int = 120) -> (text: String, truncated: Bool) {
        var truncated = data.count > maxBytes
        let head = data.prefix(maxBytes)
        var s = validPrefix(Data(head)) ?? String(decoding: head, as: UTF8.self)
        s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "")
        var lines = s.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.count > 1, lines.last == "" { lines.removeLast() }
        if lines.count > maxLines { lines = Array(lines.prefix(maxLines)); truncated = true }
        return (lines.joined(separator: "\n"), truncated)
    }

    /// `248 KB`, `1.2 MB`, `2.4 KB`, `512 B` (decimal units, like `ShotList.sizeLabel`).
    public static func sizeText(_ bytes: Int64) -> String {
        let b = Double(max(0, bytes))
        if b < 1000 { return "\(Int(b)) B" }
        if b < 1_000_000 { let k = b / 1000; return k < 10 ? String(format: "%.1f KB", k) : String(format: "%.0f KB", k) }
        if b < 1_000_000_000 { return String(format: "%.1f MB", b / 1_000_000) }
        return String(format: "%.1f GB", b / 1_000_000_000)
    }

    /// The header's subtitle: `1920 × 1080 · 248 KB`, `4 pages · 1.2 MB`, `14 items`, `2.4 KB · UTF-8`. Only what is known; nothing known = "".
    public static func metaSummary(size: Int64?, dimensions: (Int, Int)?, pages: Int?, itemCount: Int?, modified: Date?, now: Date,
                                   encoding: String? = nil) -> String {
        var parts: [String] = []
        if let d = dimensions { parts.append("\(d.0) × \(d.1)") }
        if let p = pages { parts.append("\(p) \(p == 1 ? "page" : "pages")") }
        if let n = itemCount { parts.append("\(n) \(n == 1 ? "item" : "items")") }
        if let s = size { parts.append(sizeText(s)) }
        if let e = encoding { parts.append(e) }
        if let m = modified { parts.append(RecentFiles.age(m, now: now)) }
        return parts.joined(separator: " · ")
    }

    /// A folder's entries: folders first, then by name (case-insensitive); `.DS_Store` never; at most `limit`.
    public static func folderOrder(_ names: [(name: String, isDir: Bool)], limit: Int = 40) -> [(name: String, isDir: Bool)] {
        Array(names.filter { $0.name != ".DS_Store" }
            .sorted { $0.isDir != $1.isDir ? $0.isDir : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .prefix(limit))
    }

    /// The cache key: a changed file (same path, new mtime) is a new preview.
    public static func cacheKey(path: String, modified: Date?) -> String {
        "\(path)@\(Int((modified?.timeIntervalSince1970 ?? 0) * 1000))"
    }
}
