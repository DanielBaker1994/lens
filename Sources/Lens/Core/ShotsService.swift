import AppKit
import ImageIO
import LensCore

/// The Shots pill's data: the history folder's listing (re-read only when the folder changes) and its thumbnails.
/// Usage: `ShotsService.shared.files(config:)` → newest first; `ShotThumbs.shared.cached(file)`, `.load(file)` (off the main thread).
@MainActor
final class ShotsService {
    static let shared = ShotsService()
    private var dir = ""
    private var stamp: Date?
    private var cached: [ShotList.File] = []

    /// `[screenshot] history-dir` (tilde expanded), else Lens's own folder.
    static func historyDir(config: Config) -> String {
        let d = config.shotSections["screenshot"]?["history-dir"]?.string ?? ShotHelper.defaultHistoryDir
        return (d as NSString).expandingTildeInPath
    }

    func files(config: Config) -> [ShotList.File] {
        let d = Self.historyDir(config: config)
        let m = (try? FileManager.default.attributesOfItem(atPath: d))?[.modificationDate] as? Date
        if d != dir || m != stamp || m == nil {
            dir = d; stamp = m
            cached = ShotList.scan(dir: d)
        }
        return cached
    }

    /// The listing as last read; never touches the disk (the Tools row's "today" count).
    var lastFiles: [ShotList.File] { cached }

    /// Re-reads the folder off the main thread; `done` runs on the main thread when the listing changed.
    func warm(config: Config, done: @escaping @MainActor @Sendable () -> Void) {
        let d = Self.historyDir(config: config)
        DispatchQueue.global(qos: .userInitiated).async {
            let list = ShotList.scan(dir: d)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard self.dir != d || self.cached != list else { return }
                    self.dir = d; self.cached = list; self.stamp = (try? FileManager.default.attributesOfItem(atPath: d))?[.modificationDate] as? Date
                    done()
                }
            }
        }
    }

    /// Palette opens: forget the stamp (a file edited in place does not move the folder's mtime) and warm the first thumbnails.
    func refresh(config: Config) {
        stamp = nil
        ShotThumbs.shared.prewarm(files(config: config).prefix(12))
    }
}

/// Thumbnails by path + mtime: `CGImageSourceCreateThumbnailAtIndex` on a background queue, kept in an `NSCache`.
final class ShotThumbs: @unchecked Sendable {
    static let shared = ShotThumbs()
    static let maxPixels = 240
    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "lens.shot-thumbs", qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()
    private var inFlight: [String: [(NSImage?) -> Void]] = [:]

    init() { cache.countLimit = 300 }

    func cached(_ f: ShotList.File) -> NSImage? { cache.object(forKey: ShotList.thumbKey(f) as NSString) }

    func prewarm<S: Sequence>(_ files: S) where S.Element == ShotList.File { for f in files { load(f) { _ in } } }

    func load(_ f: ShotList.File, done: @escaping (NSImage?) -> Void) {
        let key = ShotList.thumbKey(f)
        if let img = cache.object(forKey: key as NSString) { done(img); return }
        lock.lock()
        if inFlight[key] != nil { inFlight[key]!.append(done); lock.unlock(); return }
        inFlight[key] = [done]
        lock.unlock()
        queue.async { [self] in
            let img = Self.render(path: f.path)
            if let img { cache.setObject(img, forKey: key as NSString) }
            lock.lock(); let waiting = inFlight.removeValue(forKey: key) ?? []; lock.unlock()
            DispatchQueue.main.async { for w in waiting { w(img) } }
        }
    }

    static func render(path: String) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixels, kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
    }
}
