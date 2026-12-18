import Foundation

/// Reads Google Chrome's local `Bookmarks` / `AccountBookmarks` JSON across profiles (`Default`, `Profile *`)
/// and parses open Chrome tabs (from AppleScript) for unified fuzzy search in the palette.
/// Usage: `ChromeBookmarks.pickOptions(tabs: tabs, bookmarks: res.bookmarks, bookmarksPermissionDenied: res.permissionDenied)`.
public struct ChromeBookmark: Equatable, Sendable {
    public let name: String
    public let url: String
    public let folder: String

    public init(name: String, url: String, folder: String = "") {
        self.name = name
        self.url = url
        self.folder = folder
    }
}

public struct ChromeTab: Equatable, Sendable {
    public let windowIndex: Int
    public let tabIndex: Int
    public let title: String
    public let url: String

    public init(windowIndex: Int, tabIndex: Int, title: String, url: String) {
        self.windowIndex = windowIndex
        self.tabIndex = tabIndex
        self.title = title
        self.url = url
    }
}

public enum ChromeBookmarks {
    public static let tabValuePrefix = "tab:"
    public static let urlValuePrefix = "url:"
    public static let openFDASettingsValue = "lens:open-fda-settings"

    /// Default Chrome user data directory on macOS.
    public static var defaultChromeDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome", isDirectory: true)
    }

    /// AppleScript that lists all open Google Chrome tabs as `winIdx<TAB>tabIdx<TAB>title<TAB>url` lines.
    public static let listTabsAppleScript = """
    tell application "Google Chrome"
        set out to ""
        set wIdx to 0
        repeat with w in windows
            set wIdx to wIdx + 1
            set tIdx to 0
            repeat with t in tabs of w
                set tIdx to tIdx + 1
                set tTitle to title of t
                set tURL to URL of t
                set out to out & wIdx & "\t" & tIdx & "\t" & tTitle & "\t" & tURL & linefeed
            end repeat
        end repeat
        return out
    end tell
    """

    /// AppleScript to focus a specific Chrome window and tab (1-based indices).
    public static func switchTabAppleScript(windowIndex: Int, tabIndex: Int) -> String {
        """
        tell application "Google Chrome"
            if (count of windows) >= \(windowIndex) then
                set w to window \(windowIndex)
                if (count of tabs of w) >= \(tabIndex) then
                    set active tab index of w to \(tabIndex)
                end if
                set index of w to 1
            end if
            activate
        end tell
        """
    }

    /// Parses `winIdx<TAB>tabIdx<TAB>title<TAB>url` lines returned by `listTabsAppleScript`.
    public static func parseTabs(_ raw: String) -> [ChromeTab] {
        raw.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, let w = Int(parts[0]), let t = Int(parts[1]), w > 0, t > 0 else { return nil }
            let url = parts[3].trimmingCharacters(in: .whitespacesAndNewlines)
            let title = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty || !title.isEmpty else { return nil }
            return ChromeTab(windowIndex: w, tabIndex: t, title: title.isEmpty ? shortURL(url) : title, url: url)
        }
    }

    /// Parses a `tab:W:T` pick option value into `(windowIndex, tabIndex)`.
    public static func parseTabValue(_ value: String) -> (windowIndex: Int, tabIndex: Int)? {
        guard value.hasPrefix(tabValuePrefix) else { return nil }
        let parts = value.dropFirst(tabValuePrefix.count).split(separator: ":")
        guard parts.count == 2, let w = Int(parts[0]), let t = Int(parts[1]), w > 0, t > 0 else { return nil }
        return (w, t)
    }

    /// Loads and deduplicates bookmarks across `Default` and `Profile *` under `chromeDir` (`Bookmarks` + `AccountBookmarks`).
    public static func loadAll(chromeDir: URL? = nil) -> [ChromeBookmark] {
        loadAllResult(chromeDir: chromeDir).bookmarks
    }

    /// Loads bookmarks and reports whether macOS TCC blocked reading Chrome's Application Support folder.
    public static func loadAllResult(chromeDir: URL? = nil) -> (bookmarks: [ChromeBookmark], permissionDenied: Bool) {
        let base = chromeDir ?? defaultChromeDir
        let fm = FileManager.default
        var profileDirs: [URL] = []
        var sawPermissionError = false

        do {
            let entries = try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            profileDirs = entries
                .filter { url in
                    let name = url.lastPathComponent
                    return name == "Default" || name.hasPrefix("Profile ")
                }
                .sorted { a, b in
                    if a.lastPathComponent == "Default" { return true }
                    if b.lastPathComponent == "Default" { return false }
                    return a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
                }
        } catch {
            if isPermissionError(error) { sawPermissionError = true }
            // Fallback: probe standard profile names directly in case parent directory enumeration was denied
            let fallbackNames = ["Default"] + (1...8).map { "Profile \($0)" }
            profileDirs = fallbackNames.map { base.appendingPathComponent($0, isDirectory: true) }
        }

        var seen = Set<String>()
        var all: [ChromeBookmark] = []
        for dir in profileDirs {
            for fileName in ["Bookmarks", "AccountBookmarks"] {
                let file = dir.appendingPathComponent(fileName)
                do {
                    let data = try Data(contentsOf: file)
                    for bm in parse(data) where seen.insert(bm.url).inserted {
                        all.append(bm)
                    }
                } catch {
                    if isPermissionError(error) { sawPermissionError = true }
                }
            }
        }
        return (all, all.isEmpty && sawPermissionError)
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileReadNoPermissionError { return true }
        if ns.domain == NSPOSIXErrorDomain && (ns.code == Int(EPERM) || ns.code == Int(EACCES)) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isPermissionError(underlying)
        }
        return false
    }

    /// Parses one Chrome `Bookmarks` / `AccountBookmarks` JSON file (`roots.bookmark_bar`, `roots.other`, `roots.synced`).
    public static func parse(_ data: Data) -> [ChromeBookmark] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = root["roots"] as? [String: Any] else {
            return []
        }
        var out: [ChromeBookmark] = []
        var seen = Set<String>()
        let orderedKeys = ["bookmark_bar", "other", "synced"]
        let extraKeys = roots.keys.filter { !orderedKeys.contains($0) }.sorted()
        for key in orderedKeys + extraKeys {
            guard let node = roots[key] as? [String: Any] else { continue }
            walk(node, path: [], isRoot: true, seen: &seen, out: &out)
        }
        return out
    }

    private static func walk(_ node: [String: Any], path: [String], isRoot: Bool, seen: inout Set<String>, out: inout [ChromeBookmark]) {
        let type = (node["type"] as? String) ?? ""
        let rawName = ((node["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if type == "url", let rawURL = node["url"] as? String {
            let url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = url.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://"), seen.insert(url).inserted else { return }
            let title = rawName.isEmpty ? shortURL(url) : rawName
            out.append(ChromeBookmark(name: title, url: url, folder: path.joined(separator: " / ")))
            return
        }
        if let children = node["children"] as? [[String: Any]] {
            let nextPath = (isRoot || rawName.isEmpty) ? path : path + [rawName]
            for child in children {
                walk(child, path: nextPath, isRoot: false, seen: &seen, out: &out)
            }
        }
    }

    /// Formats open Chrome tabs and bookmarks as `.pick` options so `PickOption.filter` fuzzy-matches both.
    public static func pickOptions(tabs: [ChromeTab] = [], bookmarks: [ChromeBookmark], bookmarksPermissionDenied: Bool = false) -> [PickOption] {
        var out: [PickOption] = []
        for t in tabs {
            let host = shortURL(t.url)
            let label = host.isEmpty ? "[Tab] \(t.title)" : "[Tab] \(t.title)  ·  \(host)"
            out.append(PickOption(title: label, value: "\(tabValuePrefix)\(t.windowIndex):\(t.tabIndex)"))
        }
        for b in bookmarks {
            let host = shortURL(b.url)
            let detail = b.folder.isEmpty ? host : "\(b.folder)  ·  \(host)"
            out.append(PickOption(title: "\(b.name)  ·  \(detail)", value: "\(urlValuePrefix)\(b.url)"))
        }
        if bookmarksPermissionDenied {
            out.append(PickOption(title: "Allow Lens to read Chrome Bookmarks (grant Full Disk Access…)", value: openFDASettingsValue))
        }
        return out
    }

    static func shortURL(_ raw: String) -> String {
        guard let u = URL(string: raw), let host = u.host else { return raw }
        let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let path = u.path
        if path.isEmpty || path == "/" { return cleanHost }
        let clipped = path.count > 36 ? String(path.prefix(36)) + "…" : path
        return cleanHost + clipped
    }
}
