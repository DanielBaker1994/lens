import Foundation
import CoreServices

/// A stretch of time the file watcher did not see (Lens was off, the journal was reset, FSEvents dropped events).
public struct RecentGap: Codable, Equatable, Sendable {
    public var from: Double
    public var to: Double
    public init(from: Double, to: Double) { self.from = from; self.to = to }
}

/// What to do with the FSEvents journal at start-up, and which stream flags mean "events were lost, ask Spotlight".
/// Usage: `RecentReplay.start(stored: 812, savedAt: t, currentID: 900, volumeChanged: false)` → `.since(812)`
public enum RecentReplay {
    public enum Start: Equatable, Sendable {
        /// the very first run: nothing to replay
        case sinceNow
        /// replay what happened after this id (files made while Lens was off / updating / crashed)
        case since(UInt64)
        /// the journal cannot be trusted (reset, other volume): start from now and fill `from` → now from Spotlight
        case sinceNowFill(from: Double)
    }

    public static func start(stored: UInt64?, savedAt: Double?, currentID: UInt64, volumeChanged: Bool, now: Double) -> Start {
        guard let stored else { return .sinceNow }
        if volumeChanged || stored > currentID { return .sinceNowFill(from: savedAt ?? now - 86400) }
        return .since(stored)
    }

    // FSEvents.h: MustScanSubDirs, UserDropped, KernelDropped, EventIdsWrapped, HistoryDone, RootChanged
    public static let mustScanSubDirs: UInt32 = 0x1, userDropped: UInt32 = 0x2, kernelDropped: UInt32 = 0x4
    public static let eventIdsWrapped: UInt32 = 0x8, historyDone: UInt32 = 0x10, rootChanged: UInt32 = 0x20

    /// Events were lost (or the root moved): the gap is filled from Spotlight.
    public static func needsFill(_ flags: UInt32) -> Bool {
        flags & (mustScanSubDirs | userDropped | kernelDropped | eventIdsWrapped | rootChanged) != 0
    }
    public static func isHistoryDone(_ flags: UInt32) -> Bool { flags & historyDone != 0 }
}

/// The line under the Recent list: what is watched and whether there was a gap.
/// Usage: `RecentCoverage(watching: ["~", "/tmp"], since: t, gap: nil).text(now:)` → `("Watching ~, /tmp · no gap since 09:14", false)`
public struct RecentCoverage: Equatable, Sendable {
    public var watching: [String]
    public var since: Double
    public var gap: RecentGap?
    public init(watching: [String], since: Double, gap: RecentGap? = nil) { self.watching = watching; self.since = since; self.gap = gap }

    /// What the watcher never sees.
    public static let notCovered = "sshfs (~/Files) and external drives are not covered"

    /// A gap shows (orange) for a day, then the line is green again.
    public func text(now: Date, calendar: Calendar = .current) -> (line: String, isGap: Bool) {
        if let g = gap, now.timeIntervalSince1970 - g.to < 86400 {
            return ("Gap \(Self.clock(g.from, calendar))–\(Self.clock(g.to, calendar)), filled from Spotlight", true)
        }
        return ("Watching \(watching.joined(separator: ", ")) · no gap since \(Self.clock(since, calendar))", false)
    }

    static func clock(_ t: Double, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: t))
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// `~`, `/tmp`, one name per cloud provider folder (`OneDrive-Test` → OneDrive, `GoogleDrive-me@x.com` → Google Drive, `Dropbox`); never iCloud Drive.
    public static func labels(cloudFolders: [String], includes: [String]) -> [String] {
        var out = ["~", "/tmp"]
        for f in cloudFolders.sorted() where !f.hasPrefix(".") {
            let base = f.split(separator: "-", maxSplits: 1).first.map(String.init) ?? f
            let name = base == "GoogleDrive" ? "Google Drive" : base
            if !out.contains(name) { out.append(name) }
        }
        for i in includes { out.append((i as NSString).lastPathComponent) }
        return out
    }
}

/// Spotlight as the second opinion: `mdfind` for files whose content or creation date is after a time, in the watched folders.
/// Usage: `RecentSpotlight.find(since: t, roots: ["/Users/me"])` → paths
public enum RecentSpotlight {
    public static func isoTime(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    public static func query(since: Date) -> String {
        let t = "$time.iso(\(isoTime(since)))"
        return "kMDItemFSContentChangeDate >= \(t) || kMDItemFSCreationDate >= \(t)"
    }

    public static func arguments(since: Date, roots: [String]) -> [String] {
        roots.flatMap { ["-onlyin", $0] } + [query(since: since)]
    }

    /// Runs mdfind (off the main thread: the caller's queue blocks); a hung search is killed after `timeout`. Failure = [].
    public static func find(since: Date, roots: [String], timeout: TimeInterval = 25) -> [String] {
        run(arguments(since: since, roots: roots.filter { FileManager.default.fileExists(atPath: $0) }), timeout: timeout)
    }

    static func run(_ arguments: [String], timeout: TimeInterval) -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        p.arguments = arguments
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    /// ⌘F: `kMDItemFSName` for what the filter says about the NAME (any date): its first plain word as `*word*`, else its first
    /// name glob (`*.png`; `**` counts as `*`). nil = the filter names no file name (empty, only `!words`, only path globs).
    public static func nameQuery(_ f: FileFilter) -> String? {
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        for t in f.include { if case .contains(let w) = t { return "kMDItemFSName == \"*\(esc(w))*\"cd" } }
        for t in f.include {
            if case .glob(let p, let whole, let foldersOnly) = t, !whole, !foldersOnly {
                return "kMDItemFSName == \"\(esc(p.replacingOccurrences(of: "**", with: "*")))\"cd"
            }
        }
        return nil
    }

    /// Runs mdfind for `nameQuery(f)` in `roots` (the caller's queue blocks; killed after `timeout`; failure = []).
    public static func byName(_ f: FileFilter, roots: [String], timeout: TimeInterval = 20) -> [String] {
        guard let q = nameQuery(f) else { return [] }
        return run(roots.flatMap { ["-onlyin", $0] } + [q], timeout: timeout)
    }

    public static func startOfDay(_ now: Date, calendar: Calendar = .current) -> Date { calendar.startOfDay(for: now) }
}
