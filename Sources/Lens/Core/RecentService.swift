import Foundation
import LensCore

/// Owns the file watcher behind the Recent pill: starts it at launch (idempotent: Reload only re-reads `[recent]`),
/// saves `~/Library/Application Support/lens/recent.json`, and tells the palette when the list changed.
/// Usage: `RecentService.shared.start(config:)`; `.entries` = the list, newest first; `.onChange` runs on the main queue.
@MainActor
final class RecentService {
    static let shared = RecentService()

    /// `$LENS_RECENT` points tests at another file (never `~/Library/Application Support/lens/recent.json`).
    static var storeURL: URL {
        ProcessInfo.processInfo.environment["LENS_RECENT"].map { URL(fileURLWithPath: $0) } ?? RecentFilesWatch.defaultStore
    }

    private(set) var watch: RecentFilesWatch?
    var onChange: (() -> Void)?
    private var addObserver: NSObjectProtocol?

    var entries: [RecentEntry] { watch?.entries() ?? [] }
    var running: Bool { watch?.isRunning ?? false }

    /// The folders whose new files are screenshots: Lens's history folder (`[screenshot] history-dir`) and macOS's own.
    private static func screenshotDirs(_ config: Config) -> [String] {
        let hist = config.shotSections["screenshot"]?["history-dir"]?.string ?? ShotHelper.defaultHistoryDir
        var dirs = [(hist as NSString).expandingTildeInPath]
        if let loc = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            dirs.append((loc as NSString).expandingTildeInPath)
        }
        return dirs
    }

    func start(config: Config) {
        let s = config.recent
        let dirs = Self.screenshotDirs(config)
        if let w = watch {
            w.configure(ignore: s.ignoreRules, screenshotDirs: dirs, days: s.days, limit: s.limit, include: s.include)
            return
        }
        let w = RecentFilesWatch(store: Self.storeURL, ignore: s.ignoreRules, screenshotDirs: dirs, days: s.days, limit: s.limit, include: s.include)
        w.onChange = { [weak self] in MainActor.assumeIsolated { self?.onChange?() } }
        // a file Spotlight knew and the watcher did not: logged as a miss (`Lens doctor` counts them)
        w.onMiss = { path in Log.info("recent", "MISS: the Spotlight cross-check found \(path), the watcher had not: added") }
        w.onLog = { line in Log.info("recent", line) }
        w.start()
        watch = w
        // Create File / Pretty Print / Text to Table ⌘S post `lens.recent.add` (path, why): the file shows in Recent at once
        addObserver = NotificationCenter.default.addObserver(forName: .lensRecentAdd, object: nil, queue: .main) { [weak self] n in
            guard let path = n.userInfo?["path"] as? String else { return }
            let why = (n.userInfo?["why"] as? String).flatMap(RecentWhy.init(rawValue:)) ?? .created
            MainActor.assumeIsolated { self?.watch?.ownChange(old: nil, new: path, why: why) }
        }
        Log.info("recent", "watching ~ (with OneDrive / Dropbox / Google Drive; not iCloud Drive), /private/tmp and $TMPDIR documents (\(Self.storeURL.path)), \(s.ignore.count) own ignore rule(s), \(s.include.count) include, \(s.days) days")
    }

    func stop() { watch?.stop() }
}
