import AppKit
import ImageIO
import PDFKit
import SwiftUI
import LensCore

/// What the preview pane shows for one file; built off the main thread, immutable afterwards.
final class FilePreviewData: @unchecked Sendable {
    struct Entry: Identifiable { let name: String; let path: String; let isDir: Bool; let size: Int64?; var id: String { path } }
    let path: String
    var kind: FilePreview.Kind = .missing
    var image: NSImage?
    var text: AttributedString?
    var truncated = false
    var entries: [Entry] = []
    var meta = ""
    var typeDescription = ""
    init(path: String) { self.path = path }
    var name: String { (path as NSString).lastPathComponent }
}

/// The preview pane's loader: every read (header bytes, ImageIO thumbnail, PDFKit page, text, folder listing) runs on a background task, keyed by
/// path + mtime in an `NSCache` so a revisited row is instant; a selection that moved on cancels its load (the view's `.task(id:)`).
/// Usage: `let d = await FilePreviewLoader.shared.load(path)`; `FilePreviewLoader.shared.cachedLatest(path)` (no disk).
final class FilePreviewLoader: @unchecked Sendable {
    static let shared = FilePreviewLoader()
    static let maxImagePixels = 720
    static let pdfWidth: CGFloat = 640

    private let cache = NSCache<NSString, FilePreviewData>()
    private let lock = NSLock()
    private var latestKey: [String: String] = [:]
    init() { cache.countLimit = 120 }

    /// The last preview built for this path (maybe an older mtime: `load` revalidates), without touching the disk.
    func cachedLatest(_ path: String) -> FilePreviewData? {
        lock.lock(); let k = latestKey[path]; lock.unlock()
        return k.flatMap { cache.object(forKey: $0 as NSString) }
    }

    func load(_ path: String) async -> FilePreviewData? {
        let task = Task.detached(priority: .userInitiated) { [self] in build(path) }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private func build(_ path: String) -> FilePreviewData? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &isDir)
        let attrs = exists ? try? fm.attributesOfItem(atPath: path) : nil
        let modified = attrs?[.modificationDate] as? Date
        let key = FilePreview.cacheKey(path: path, modified: modified) + (exists ? "" : "!")
        if let hit = cache.object(forKey: key as NSString) { note(path, key); return hit }
        if Task.isCancelled { return nil }

        let d = FilePreviewData(path: path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value
        let head = exists && !isDir.boolValue ? Self.readHead(path, FilePreview.headerSize) : Data()
        d.kind = FilePreview.classify(path: path, isDirectory: isDir.boolValue, exists: exists, headerBytes: head)
        d.typeDescription = (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription ?? ""
        let now = Date()
        switch d.kind {
        case .image:
            let (img, dims) = Self.image(path)
            d.image = img
            d.meta = FilePreview.metaSummary(size: size, dimensions: dims, pages: nil, itemCount: nil, modified: nil, now: now)
            if img == nil { d.kind = .binary }
        case .pdf:
            let (img, pages) = Self.pdf(path)
            d.image = img
            d.meta = FilePreview.metaSummary(size: size, dimensions: nil, pages: pages, itemCount: nil, modified: nil, now: now)
            if img == nil { d.kind = .binary; d.meta = FilePreview.metaSummary(size: size, dimensions: nil, pages: nil, itemCount: nil, modified: modified, now: now) }
        case .text:
            let raw = Self.readHead(path, 16_384 + 4)
            let snip = FilePreview.textSnippet(from: raw, maxBytes: 16_384)
            d.truncated = snip.truncated || (size ?? 0) > 16_384
            d.text = Self.highlighted(snip.text)
            d.meta = FilePreview.metaSummary(size: size, dimensions: nil, pages: nil, itemCount: nil, modified: nil, now: now, encoding: "UTF-8")
        case .folder:
            let names = (try? fm.contentsOfDirectory(atPath: path)) ?? []
            let listed = names.map { n -> (name: String, isDir: Bool) in
                var sub: ObjCBool = false
                _ = fm.fileExists(atPath: path + "/" + n, isDirectory: &sub)
                return (n, sub.boolValue)
            }
            d.entries = FilePreview.folderOrder(listed).map { e in
                let p = path + "/" + e.name
                let s = e.isDir ? nil : ((try? fm.attributesOfItem(atPath: p))?[.size] as? NSNumber)?.int64Value
                return .init(name: e.name, path: p, isDir: e.isDir, size: s)
            }
            d.meta = FilePreview.metaSummary(size: nil, dimensions: nil, pages: nil, itemCount: names.filter { $0 != ".DS_Store" }.count, modified: nil, now: now)
        case .binary:
            d.meta = FilePreview.metaSummary(size: size, dimensions: nil, pages: nil, itemCount: nil, modified: modified, now: now)
        case .missing:
            d.meta = "File moved or deleted"
        }
        if Task.isCancelled { return nil }
        cache.setObject(d, forKey: key as NSString)
        note(path, key)
        Log.info("recent", "preview: \(d.kind) \(d.name) \(d.meta)")
        return d
    }

    private func note(_ path: String, _ key: String) { lock.lock(); latestKey[path] = key; lock.unlock() }

    static func readHead(_ path: String, _ n: Int) -> Data {
        guard let h = FileHandle(forReadingAtPath: path) else { return Data() }
        defer { try? h.close() }
        return (try? h.read(upToCount: n)) ?? Data()
    }

    /// ImageIO thumbnail (≤ 720 px, EXIF orientation applied) and the pixel size as the picture is shown.
    static func image(_ path: String) -> (NSImage?, (Int, Int)?) {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return (nil, nil) }
        var dims: (Int, Int)?
        if let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           var w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, var h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue {
            if let o = (p[kCGImagePropertyOrientation] as? NSNumber)?.intValue, (5...8).contains(o) { swap(&w, &h) }
            dims = (w, h)
        }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxImagePixels, kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return (nil, dims) }
        return (NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)), dims)
    }

    /// First page of a PDF, ~640 px wide, and the page count.
    static func pdf(_ path: String) -> (NSImage?, Int?) {
        guard let doc = PDFDocument(url: URL(fileURLWithPath: path)), let page = doc.page(at: 0) else { return (nil, nil) }
        let b = page.bounds(for: .mediaBox)
        guard b.width > 0, b.height > 0 else { return (nil, doc.pageCount) }
        let size = NSSize(width: pdfWidth, height: (pdfWidth * b.height / b.width).rounded())
        return (page.thumbnail(of: size, for: .mediaBox), doc.pageCount)
    }

    static func color(_ t: PrettyPrint.Token) -> Color {
        switch t {
        case .key, .tag: Color(red: 0.12, green: 0.40, blue: 0.80)
        case .string: Color(red: 0.12, green: 0.55, blue: 0.30)
        case .number, .attribute: Color(red: 0.78, green: 0.38, blue: 0.05)
        case .literal: Color(red: 0.62, green: 0.22, blue: 0.70)
        case .punct: .secondary
        case .comment: Color.secondary.opacity(0.7)
        }
    }

    /// JSON / XML get `PrettyPrint` colours; anything else stays plain.
    static func highlighted(_ s: String) -> AttributedString {
        var out = AttributedString(s)
        for span in PrettyPrint.highlight(s) {
            guard let r = Range(span.range, in: s), let lo = AttributedString.Index(r.lowerBound, within: out),
                  let hi = AttributedString.Index(r.upperBound, within: out) else { continue }
            out[lo..<hi].foregroundColor = color(span.token)
        }
        return out
    }
}
