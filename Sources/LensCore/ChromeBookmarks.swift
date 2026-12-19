import Foundation

/// Reads Google Chrome's local `Bookmarks` / `AccountBookmarks` JSON across profiles (`Default`, `Profile *`)
/// and parses open Chrome tabs (from AppleScript) for the dedicated Chrome Tabs & Bookmarks view.
/// Usage: `ChromeBookmarks.sections(query: q, scope: .all, tabs: tabs, bookmarks: bms, bookmarksPermissionDenied: denied)`.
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

/// A Chrome bookmark folder with all unique bookmarks directly inside it or any nested subfolder.
public struct ChromeBookmarkFolder: Equatable, Sendable {
    public let path: String
    public let name: String
    public let bookmarks: [ChromeBookmark]

    public init(path: String, bookmarks: [ChromeBookmark]) {
        self.path = path
        self.name = path.components(separatedBy: " / ").last?.trimmingCharacters(in: .whitespaces) ?? path
        self.bookmarks = bookmarks
    }

    public var urls: [String] { bookmarks.map(\.url) }
}

public struct ChromeTab: Equatable, Sendable {
    public let windowIndex: Int
    public let tabIndex: Int
    public let title: String
    public let url: String
    public let active: Bool

    public init(windowIndex: Int, tabIndex: Int, title: String, url: String, active: Bool = false) {
        self.windowIndex = windowIndex
        self.tabIndex = tabIndex
        self.title = title
        self.url = url
        self.active = active
    }
}

/// Scope strip of the Chrome view (`All · Open Tabs · Bookmarks`), switched via `Tab` / `⇧Tab`.
public enum ChromeScope: String, CaseIterable, Sendable {
    case all, tabs, bookmarks

    public var title: String {
        switch self {
        case .all: "All"
        case .tabs: "Open Tabs"
        case .bookmarks: "Bookmarks"
        }
    }

    public var next: ChromeScope {
        let a = Self.allCases
        return a[(a.firstIndex(of: self)! + 1) % a.count]
    }

    public var previous: ChromeScope {
        let a = Self.allCases
        return a[(a.firstIndex(of: self)! + a.count - 1) % a.count]
    }
}

/// A selectable row in the Chrome Tabs & Bookmarks view.
public struct ChromeItem: Equatable, Sendable, Identifiable {
    public struct TabRef: Equatable, Sendable {
        public let window: Int
        public let index: Int
        public init(window: Int, index: Int) { self.window = window; self.index = index }
    }

    public enum Kind: Equatable, Sendable {
        case tab(window: Int, index: Int, active: Bool)
        case bookmark(folder: String, openTab: TabRef?)
        case bookmarkFolder(path: String, bookmarks: [ChromeBookmark])
        case moreTabs(hiddenCount: Int)
        case allowFullDiskAccess
    }

    public let id: String
    public let title: String
    public let url: String
    public let host: String
    public let kind: Kind

    public init(id: String, title: String, url: String, host: String, kind: Kind) {
        self.id = id
        self.title = title
        self.url = url
        self.host = host
        self.kind = kind
    }

    public var isTab: Bool {
        if case .tab = kind { return true }
        return false
    }

    public var isBookmark: Bool {
        if case .bookmark = kind { return true }
        return false
    }

    public var isBookmarkFolder: Bool {
        if case .bookmarkFolder = kind { return true }
        return false
    }

    public var isMarkable: Bool { isTab || isBookmark || isBookmarkFolder }

    public var tabRef: TabRef? {
        if case .tab(let w, let i, _) = kind { return TabRef(window: w, index: i) }
        return nil
    }

    public var folderPath: String? {
        switch kind {
        case .bookmarkFolder(let path, _): path
        case .bookmark(let folder, _) where !folder.isEmpty: folder
        default: nil
        }
    }

    public var openableURLs: [String] {
        switch kind {
        case .bookmarkFolder(_, let bms): bms.map(\.url).filter { !$0.isEmpty }
        case .tab, .bookmark: url.isEmpty ? [] : [url]
        case .moreTabs, .allowFullDiskAccess: []
        }
    }

    public var markdownLink: String {
        "[\(title)](\(url))"
    }

    public var markdownLinks: [String] {
        switch kind {
        case .bookmarkFolder(_, let bms): bms.filter { !$0.url.isEmpty }.map { "[\($0.name)](\($0.url))" }
        case .tab, .bookmark: url.isEmpty ? [] : [markdownLink]
        case .moreTabs, .allowFullDiskAccess: []
        }
    }
}

/// A non-selectable section header + its rows (`OPEN TABS · 4`, `BOOKMARKS · 28`).
public struct ChromeSection: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let items: [ChromeItem]

    public init(id: String, title: String, items: [ChromeItem]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

public enum ChromeBookmarks {
    public static let tabValuePrefix = "tab:"
    public static let urlValuePrefix = "url:"
    public static let folderValuePrefix = "folder:"
    public static let openFDASettingsValue = "lens:open-fda-settings"
    public static let defaultAllTabCap = 6

    /// Default Chrome user data directory on macOS.
    public static var defaultChromeDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome", isDirectory: true)
    }

    /// AppleScript that lists all open Google Chrome tabs as `winIdx<TAB>tabIdx<TAB>isActive<TAB>title<TAB>url` lines.
    public static let listTabsAppleScript = """
    tell application "Google Chrome"
        if not running then return ""
        set out to ""
        set wIdx to 0
        repeat with w in windows
            set wIdx to wIdx + 1
            set actIdx to active tab index of w
            set tIdx to 0
            repeat with t in tabs of w
                set tIdx to tIdx + 1
                set tTitle to title of t
                set tURL to URL of t
                set isAct to "0"
                if tIdx is actIdx then set isAct to "1"
                set out to out & wIdx & "\t" & tIdx & "\t" & isAct & "\t" & tTitle & "\t" & tURL & linefeed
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

    /// AppleScript to close a specific Chrome tab (1-based indices).
    public static func closeTabAppleScript(windowIndex: Int, tabIndex: Int) -> String {
        """
        tell application "Google Chrome"
            if (count of windows) >= \(windowIndex) then
                set w to window \(windowIndex)
                if (count of tabs of w) >= \(tabIndex) then
                    close tab \(tabIndex) of w
                end if
            end if
        end tell
        """
    }

    /// AppleScript to close every other tab in the given Chrome window (1-based indices).
    public static func closeOtherTabsAppleScript(windowIndex: Int, keepTabIndex: Int) -> String {
        """
        tell application "Google Chrome"
            if (count of windows) >= \(windowIndex) then
                set w to window \(windowIndex)
                set n to count of tabs of w
                repeat with i from n to 1 by -1
                    if i is not \(keepTabIndex) then close tab i of w
                end repeat
            end if
        end tell
        """
    }

    /// AppleScript to close one or more Chrome tabs safely in descending `(window, index)` order so 1-based tab indices never shift.
    public static func closeTabsAppleScript(_ refs: [ChromeItem.TabRef]) -> String {
        let sorted = refs.sorted { a, b in
            if a.window != b.window { return a.window > b.window }
            return a.index > b.index
        }
        guard !sorted.isEmpty else { return "" }
        let lines = sorted.map { r in
            "    if (count of windows) >= \(r.window) and (count of tabs of window \(r.window)) >= \(r.index) then close tab \(r.index) of window \(r.window)"
        }.joined(separator: "\n")
        return "tell application \"Google Chrome\"\n\(lines)\nend tell"
    }

    /// AppleScript to open one or more URLs in a new Google Chrome window.
    public static func openInNewWindowAppleScript(urls: [String]) -> String {
        guard let first = urls.first else { return "" }
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        var lines = [
            "tell application \"Google Chrome\"",
            "    set w to make new window",
            "    set URL of active tab of w to \"\(esc(first))\"",
        ]
        for u in urls.dropFirst() {
            lines.append("    make new tab at end of tabs of w with properties {URL:\"\(esc(u))\"}")
        }
        lines.append("    activate")
        lines.append("end tell")
        return lines.joined(separator: "\n")
    }

    public static func openInNewWindowAppleScript(url: String) -> String {
        openInNewWindowAppleScript(urls: [url])
    }

    /// Items an action operates on: all marked rows (in display order), else the row under the cursor.
    public static func targets(_ shown: [ChromeItem], marked: Set<String>, cursor: Int) -> [ChromeItem] {
        let m = shown.filter { $0.isMarkable && marked.contains($0.id) }
        if !m.isEmpty { return m }
        return shown.indices.contains(cursor) ? [shown[cursor]] : []
    }

    /// `⌃A`: marks every markable row shown, or unmarks them if all shown are already marked.
    /// Leaves bookmark folder rows out when individual tabs/bookmarks are shown too so rows inside folders aren't doubled;
    /// `Space` still marks a folder row explicitly.
    public static func toggleAll(_ shown: [ChromeItem], marked: Set<String>) -> Set<String> {
        let leafIDs = Set(shown.filter { $0.isTab || $0.isBookmark }.map(\.id))
        let all = leafIDs.isEmpty ? Set(shown.filter(\.isMarkable).map(\.id)) : leafIDs
        guard !all.isEmpty else { return marked }
        return marked.isSuperset(of: all) ? marked.subtracting(all) : marked.union(all)
    }

    /// Deduplicated URLs across targets in display order (expanding bookmark folders into all their bookmark URLs).
    public static func resolvedURLs(for items: [ChromeItem]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items {
            for u in item.openableURLs where seen.insert(u).inserted {
                out.append(u)
            }
        }
        return out
    }

    /// Deduplicated bookmark URLs across `.bookmark` and `.bookmarkFolder` targets in display order.
    public static func bookmarkURLs(for items: [ChromeItem]) -> [String] {
        resolvedURLs(for: items.filter { $0.isBookmark || $0.isBookmarkFolder })
    }

    /// Deduplicated Markdown links across targets in display order (expanding bookmark folders).
    public static func resolvedMarkdownLinks(for items: [ChromeItem]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items {
            switch item.kind {
            case .bookmarkFolder(_, let bms):
                for b in bms where !b.url.isEmpty && seen.insert(b.url).inserted {
                    out.append("[\(b.name)](\(b.url))")
                }
            case .tab, .bookmark:
                if !item.url.isEmpty && seen.insert(item.url).inserted {
                    out.append(item.markdownLink)
                }
            case .moreTabs, .allowFullDiskAccess:
                break
            }
        }
        return out
    }

    /// Groups bookmarks into every ancestor folder path (`A / B` contributes to `A` and `A / B`),
    /// preserving order and deduplicating URLs within each folder. Keeps folders with at least `minCount` bookmarks.
    public static func folders(from bookmarks: [ChromeBookmark], minCount: Int = 2) -> [ChromeBookmarkFolder] {
        var order: [String] = []
        var byPath: [String: [ChromeBookmark]] = [:]
        var seenURLs: [String: Set<String>] = [:]
        for bm in bookmarks where !bm.folder.isEmpty {
            let parts = bm.folder.components(separatedBy: " / ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            for i in 0..<parts.count {
                let path = parts[0...i].joined(separator: " / ")
                if byPath[path] == nil {
                    order.append(path)
                    byPath[path] = []
                    seenURLs[path] = []
                }
                if seenURLs[path]!.insert(bm.url).inserted {
                    byPath[path]!.append(bm)
                }
            }
        }
        return order.compactMap { path in
            guard let bms = byPath[path], bms.count >= minCount else { return nil }
            return ChromeBookmarkFolder(path: path, bookmarks: bms)
        }
    }

    /// Resolves all bookmarks belonging to `path` (including nested subfolders), checking `folders` first and falling back to `bookmarks`.
    public static func folderBookmarks(path: String, folders: [ChromeBookmarkFolder], bookmarks: [ChromeBookmark]) -> [ChromeBookmark] {
        guard !path.isEmpty else { return [] }
        if let found = folders.first(where: { $0.path == path }) {
            return found.bookmarks
        }
        let prefix = path + " / "
        var seen = Set<String>()
        return bookmarks.filter { ($0.folder == path || $0.folder.hasPrefix(prefix)) && seen.insert($0.url).inserted }
    }

    /// Compact second-line summary of a folder's bookmarks: `Name 1 · Name 2 · Name 3 · +N more`.
    public static func folderSummary(_ bookmarks: [ChromeBookmark], maxNames: Int = 3) -> String {
        let shown = bookmarks.prefix(maxNames).map(\.name)
        let extra = bookmarks.count - shown.count
        if extra > 0 {
            return (shown + ["+\(extra) more"]).joined(separator: " · ")
        }
        return shown.joined(separator: " · ")
    }

    /// Parses `winIdx<TAB>tabIdx<TAB>[isActive<TAB>]title<TAB>url` lines returned by `listTabsAppleScript`.
    public static func parseTabs(_ raw: String) -> [ChromeTab] {
        raw.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            if parts.count == 5, let w = Int(parts[0]), let t = Int(parts[1]), w > 0, t > 0 {
                let active = parts[2] == "1"
                let title = parts[3].trimmingCharacters(in: .whitespacesAndNewlines)
                let url = parts[4].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !url.isEmpty || !title.isEmpty else { return nil }
                return ChromeTab(windowIndex: w, tabIndex: t, title: title.isEmpty ? shortURL(url) : title, url: url, active: active)
            }
            if parts.count == 4, let w = Int(parts[0]), let t = Int(parts[1]), w > 0, t > 0 {
                let title = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
                let url = parts[3].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !url.isEmpty || !title.isEmpty else { return nil }
                return ChromeTab(windowIndex: w, tabIndex: t, title: title.isEmpty ? shortURL(url) : title, url: url, active: false)
            }
            return nil
        }
    }

    /// Parses a `tab:W:T` pick option value into `(windowIndex, tabIndex)`.
    public static func parseTabValue(_ value: String) -> (windowIndex: Int, tabIndex: Int)? {
        guard value.hasPrefix(tabValuePrefix) else { return nil }
        let parts = value.dropFirst(tabValuePrefix.count).split(separator: ":")
        guard parts.count == 2, let w = Int(parts[0]), let t = Int(parts[1]), w > 0, t > 0 else { return nil }
        return (w, t)
    }

    /// Builds sectioned Open Tabs, Bookmark Folders, & Bookmarks for the dedicated Chrome view.
    /// - In `.all`: Open Tabs come first (active tabs first on empty query, capped at `tabCapInAll` with a `+ N more tabs` row),
    ///   followed by Bookmark Folders (`Open all`) and Bookmarks (or the inline Full Disk Access row if TCC blocked Chrome's folder).
    /// - In `.tabs` / `.bookmarks`: shows the full uncapped list of that scope only.
    public static func sections(
        query: String,
        scope: ChromeScope,
        tabs: [ChromeTab],
        bookmarks: [ChromeBookmark],
        folders: [ChromeBookmarkFolder]? = nil,
        bookmarksPermissionDenied: Bool = false,
        tabCapInAll: Int = defaultAllTabCap
    ) -> [ChromeSection] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var openByURL: [String: ChromeItem.TabRef] = [:]
        for t in tabs where !t.url.isEmpty {
            let key = normalizedURL(t.url)
            if openByURL[key] == nil || t.active {
                openByURL[key] = ChromeItem.TabRef(window: t.windowIndex, index: t.tabIndex)
            }
        }

        // Open Tabs: active tab of window 1 first when query is empty; fuzzy-ranked when typing
        let orderedTabs = q.isEmpty
            ? tabs.sorted { a, b in
                if a.active != b.active { return a.active }
                if a.windowIndex != b.windowIndex { return a.windowIndex < b.windowIndex }
                return a.tabIndex < b.tabIndex
            }
            : tabs
        let filteredTabs = q.isEmpty
            ? orderedTabs
            : FuzzyMatch.filter(orderedTabs, query: q) { "\($0.title) \(shortURL($0.url))" }

        // Bookmark folders: fuzzy-ranked across folder name, path, and "open all folder" (never individual bookmark titles)
        let allFolders = folders ?? Self.folders(from: bookmarks)
        let filteredFolders = q.isEmpty
            ? allFolders
            : FuzzyMatch.filter(allFolders, query: q) { "\($0.name) \(displayFolder($0.path)) open all folder" }

        // Bookmarks: fuzzy-ranked across name, folder path, and host/path
        let filteredBookmarks = q.isEmpty
            ? bookmarks
            : FuzzyMatch.filter(bookmarks, query: q) { "\($0.name) \($0.folder) \(shortURL($0.url))" }

        var out: [ChromeSection] = []

        if scope == .all || scope == .tabs {
            let cap = scope == .all ? tabCapInAll : Int.max
            var tabItems: [ChromeItem] = filteredTabs.prefix(cap).map { t in
                ChromeItem(
                    id: "tab:\(t.windowIndex):\(t.tabIndex)",
                    title: t.title,
                    url: t.url,
                    host: shortURL(t.url),
                    kind: .tab(window: t.windowIndex, index: t.tabIndex, active: t.active)
                )
            }
            if scope == .all, filteredTabs.count > cap {
                let hidden = filteredTabs.count - cap
                tabItems.append(ChromeItem(
                    id: "more-tabs",
                    title: "+ \(hidden) more open tab\(hidden == 1 ? "" : "s")",
                    url: "",
                    host: "",
                    kind: .moreTabs(hiddenCount: hidden)
                ))
            }
            if !tabItems.isEmpty {
                out.append(ChromeSection(id: "tabs", title: "OPEN TABS · \(filteredTabs.count)", items: tabItems))
            }
        }

        if scope == .all || scope == .bookmarks {
            if bookmarksPermissionDenied && bookmarks.isEmpty {
                out.append(ChromeSection(
                    id: "bookmarks",
                    title: "BOOKMARKS",
                    items: [ChromeItem(
                        id: "allow-fda",
                        title: "Bookmarks need Full Disk Access",
                        url: "",
                        host: "",
                        kind: .allowFullDiskAccess
                    )]
                ))
            } else {
                if !filteredFolders.isEmpty {
                    let folderItems: [ChromeItem] = filteredFolders.map { f in
                        ChromeItem(
                            id: "folder:\(f.path)",
                            title: displayFolder(f.path),
                            url: "",
                            host: folderSummary(f.bookmarks),
                            kind: .bookmarkFolder(path: f.path, bookmarks: f.bookmarks)
                        )
                    }
                    out.append(ChromeSection(id: "folders", title: "BOOKMARK FOLDERS · \(filteredFolders.count)", items: folderItems))
                }
                if !filteredBookmarks.isEmpty {
                    let bmItems: [ChromeItem] = filteredBookmarks.enumerated().map { i, b in
                        ChromeItem(
                            id: "bm:\(i):\(b.url)",
                            title: b.name,
                            url: b.url,
                            host: shortURL(b.url),
                            kind: .bookmark(folder: b.folder, openTab: openByURL[normalizedURL(b.url)])
                        )
                    }
                    out.append(ChromeSection(id: "bookmarks", title: "BOOKMARKS · \(filteredBookmarks.count)", items: bmItems))
                }
            }
        }

        return out
    }

    private static func normalizedURL(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasSuffix("/") && t.count > 1 ? String(t.dropLast()) : t
    }

    /// Loads and deduplicates bookmarks across `Default` and `Profile *` under `chromeDir` (`Bookmarks` + `AccountBookmarks`).
    public static func loadAll(chromeDir: URL? = nil) -> [ChromeBookmark] {
        loadAllResult(chromeDir: chromeDir).bookmarks
    }

    /// Loads bookmarks and reports whether macOS TCC blocked reading Chrome's Application Support folder.
    public static func loadAllResult(chromeDir: URL? = nil) -> (bookmarks: [ChromeBookmark], permissionDenied: Bool) {
        let res = loadAllData(chromeDir: chromeDir)
        return (res.bookmarks, res.permissionDenied)
    }

    /// Loads deduplicated bookmarks AND per-folder bookmark lists (deduplicated within each folder so a URL bookmarked
    /// both on the Bookmarks Bar and inside a folder is still opened when opening that folder).
    public static func loadAllData(chromeDir: URL? = nil, minFolderCount: Int = 2) -> (bookmarks: [ChromeBookmark], folders: [ChromeBookmarkFolder], permissionDenied: Bool) {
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
            let fallbackNames = ["Default"] + (1...8).map { "Profile \($0)" }
            profileDirs = fallbackNames.map { base.appendingPathComponent($0, isDirectory: true) }
        }

        var seen = Set<String>()
        var all: [ChromeBookmark] = []
        var allWithDupes: [ChromeBookmark] = []
        for dir in profileDirs {
            for fileName in ["Bookmarks", "AccountBookmarks"] {
                let file = dir.appendingPathComponent(fileName)
                do {
                    let data = try Data(contentsOf: file)
                    let parsed = parseTree(data)
                    for bm in parsed.bookmarks where seen.insert(bm.url).inserted {
                        all.append(bm)
                    }
                    allWithDupes.append(contentsOf: parsed.allInFolders)
                } catch {
                    if isPermissionError(error) { sawPermissionError = true }
                }
            }
        }
        let folders = Self.folders(from: allWithDupes, minCount: minFolderCount)
        return (all, folders, all.isEmpty && sawPermissionError)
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
        parseTree(data).bookmarks
    }

    /// Parses one Chrome `Bookmarks` / `AccountBookmarks` JSON file into globally-deduped bookmarks plus folder entries
    /// (preserving URLs that appear in a folder even if also bookmarked elsewhere).
    public static func parseFolders(_ data: Data, minCount: Int = 2) -> [ChromeBookmarkFolder] {
        folders(from: parseTree(data).allInFolders, minCount: minCount)
    }

    private static func parseTree(_ data: Data) -> (bookmarks: [ChromeBookmark], allInFolders: [ChromeBookmark]) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = root["roots"] as? [String: Any] else {
            return ([], [])
        }
        var out: [ChromeBookmark] = []
        var allInFolders: [ChromeBookmark] = []
        var seen = Set<String>()
        let orderedKeys = ["bookmark_bar", "other", "synced"]
        let extraKeys = roots.keys.filter { !orderedKeys.contains($0) }.sorted()
        for key in orderedKeys + extraKeys {
            guard let node = roots[key] as? [String: Any] else { continue }
            walk(node, path: [], isRoot: true, seen: &seen, out: &out, allInFolders: &allInFolders)
        }
        return (out, allInFolders)
    }

    private static func walk(_ node: [String: Any], path: [String], isRoot: Bool, seen: inout Set<String>, out: inout [ChromeBookmark], allInFolders: inout [ChromeBookmark]) {
        let type = (node["type"] as? String) ?? ""
        let rawName = ((node["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if type == "url", let rawURL = node["url"] as? String {
            let url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = url.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return }
            let title = rawName.isEmpty ? shortURL(url) : rawName
            let folder = path.joined(separator: " / ")
            let bm = ChromeBookmark(name: title, url: url, folder: folder)
            if !folder.isEmpty {
                allInFolders.append(bm)
            }
            if seen.insert(url).inserted {
                out.append(bm)
            }
            return
        }
        if let children = node["children"] as? [[String: Any]] {
            let nextPath = (isRoot || rawName.isEmpty) ? path : path + [rawName]
            for child in children {
                walk(child, path: nextPath, isRoot: false, seen: &seen, out: &out, allInFolders: &allInFolders)
            }
        }
    }

    /// Formats open Chrome tabs, bookmark folders (`Open all`), and bookmarks as `.pick` options (kept for CLI/pick compatibility).
    public static func pickOptions(tabs: [ChromeTab] = [], bookmarks: [ChromeBookmark], folders: [ChromeBookmarkFolder]? = nil, bookmarksPermissionDenied: Bool = false) -> [PickOption] {
        var out: [PickOption] = []
        for t in tabs {
            let host = shortURL(t.url)
            let label = host.isEmpty ? "[Tab] \(t.title)" : "[Tab] \(t.title)  ·  \(host)"
            out.append(PickOption(title: label, value: "\(tabValuePrefix)\(t.windowIndex):\(t.tabIndex)"))
        }
        for f in (folders ?? Self.folders(from: bookmarks)) {
            out.append(PickOption(title: "[Folder] \(displayFolder(f.path))  ·  Open all \(f.bookmarks.count) bookmarks", value: "\(folderValuePrefix)\(f.path)"))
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

    public static func shortURL(_ raw: String) -> String {
        guard let u = URL(string: raw), let host = u.host else { return raw }
        let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let path = u.path
        if path.isEmpty || path == "/" { return cleanHost }
        let clipped = path.count > 36 ? String(path.prefix(36)) + "…" : path
        return cleanHost + clipped
    }

    /// Second-line URL of a Chrome row: host + path, no scheme / `www.` / query / fragment, trailing `/` dropped, never clipped
    /// (the view truncates in the middle). `https://www.github.com/a/b/?x=1#y` → `github.com/a/b`; a root URL → the host only.
    public static func displayURL(_ raw: String) -> String {
        guard let u = URL(string: raw), let host = u.host else { return raw }
        let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        var path = u.path
        while path.hasSuffix("/") { path.removeLast() }
        return cleanHost + path
    }

    /// Bookmark folder path for display: `A / B` (as stored) → `A › B`.
    public static func displayFolder(_ folder: String) -> String {
        folder.components(separatedBy: " / ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " › ")
    }
}
