import Foundation

/// The Recent pill's pure half (BANSHO-MERGE-PLAN §4.1, §4.3): rows from the ledger, the filter, what ⏎ does in the app in
/// front, the keys, the row menu. No AppKit, no disk (the image check reads bytes handed to it).
/// Usage: `RecentList.rows(entries, query: "*.png", now: t)` → the rows shown; `RecentEnter.resolve(bundleID:url:)` → `.reveal`.
public enum RecentList {
    public struct Row: Equatable, Sendable {
        public let entry: RecentEntry
        public let name: String
        /// the folder, `~`-abbreviated and shortened on whole components (`PathDisplay`)
        public let folder: String
        /// "downloaded · Safari · example.com", "screenshot", "created"
        public let why: String
        public let age: String
        public var path: String { entry.path }
        /// Stable id for marks: the path.
        public var id: String { entry.path }
    }

    /// Newest first, the Lens filter on the path as shown (`~/Downloads/a.png`): words, globs (`*.png`, `**.pdf`), `!reject`.
    public static func rows(_ entries: [RecentEntry], query: String, now: Date, home: String = NSHomeDirectory()) -> [Row] {
        let f = FileFilter.parse(query)
        return entries.compactMap { e in
            let d = PathDisplay(e.path, home: home)
            if !f.isEmpty, !f.matches(d.full) { return nil }
            return Row(entry: e, name: d.name, folder: d.directory, why: whyLabel(e), age: RecentFiles.age(e.date, now: now))
        }
    }

    /// "downloaded · Safari · example.com": the why, then where a download came from.
    public static func whyLabel(_ e: RecentEntry) -> String {
        guard let s = e.source, !s.isEmpty, e.why == .downloaded else { return e.why.rawValue }
        return "\(e.why.rawValue) · \(s)"
    }

    /// The files an action takes: the marked rows (in list order), else the row under the cursor.
    public static func targets(_ shown: [Row], marked: Set<String>, cursor: Int) -> [Row] {
        let m = shown.filter { marked.contains($0.id) }
        if !m.isEmpty { return m }
        return shown.indices.contains(cursor) ? [shown[cursor]] : []
    }

    /// ⌃A: mark every row shown, or (all already marked) unmark them. Marks outside the filter stay.
    public static func toggleAll(_ shown: [Row], marked: Set<String>) -> Set<String> {
        let all = Set(shown.map(\.id))
        return marked.isSuperset(of: all) ? marked.subtracting(all) : marked.union(all)
    }

    /// Space / Tab: flips the mark of row `i`.
    public static func toggle(_ id: String, in marked: Set<String>) -> Set<String> {
        var m = marked
        if m.contains(id) { m.remove(id) } else { m.insert(id) }
        return m
    }

    /// `![](/abs/path)` per file, one per line (Copy as Markdown).
    public static func markdown(_ paths: [String]) -> String {
        paths.map { "![](\(($0).replacingOccurrences(of: " ", with: "%20").replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")))" }
            .joined(separator: "\n")
    }

    /// A picture by its first bytes (never the name): PNG, JPEG, GIF, TIFF, BMP, WebP, HEIC.
    public static func isImage(header b: [UInt8]) -> Bool {
        func has(_ p: [UInt8], at o: Int = 0) -> Bool { b.count >= o + p.count && Array(b[o..<(o + p.count)]) == p }
        if has([0x89, 0x50, 0x4E, 0x47]) || has([0xFF, 0xD8, 0xFF]) || has(Array("GIF8".utf8)) || has([0x42, 0x4D]) { return true }
        if has([0x49, 0x49, 0x2A, 0x00]) || has([0x4D, 0x4D, 0x00, 0x2A]) { return true }
        if has(Array("RIFF".utf8)) && has(Array("WEBP".utf8), at: 8) { return true }
        if has(Array("ftyp".utf8), at: 4), b.count >= 12 {
            let brand = String(decoding: b[8..<12], as: UTF8.self)
            return ["heic", "heix", "mif1", "msf1", "heim", "heis"].contains(brand)
        }
        return false
    }
}

/// What ⏎ on a Recent row does for the app in front, and the footer verb that says so (§4.3).
public enum RecentEnter: Equatable, Sendable {
    /// Outlook desktop / Outlook Web / Gmail: attach to the open mail
    case attach
    /// Webex: attach to the open chat (never sends)
    case attachWebex
    /// Ghostty / Terminal / iTerm2: the quoted paths at the prompt
    case pastePath
    /// Finder: reveal
    case reveal
    /// anywhere else: copy the file, with a toast
    case copy

    public var verb: String {
        switch self {
        case .attach: "Attach"
        case .attachWebex: "Attach to this chat"
        case .pastePath: "Paste path"
        case .reveal: "Reveal"
        case .copy: "Copy"
        }
    }

    public static func resolve(bundleID: String, url: String?) -> RecentEnter {
        if bundleID == "Cisco-Systems.Spark" { return .attachWebex }
        if DefaultActions.isEmailContext(bundleID: bundleID, url: url) { return .attach }
        if DefaultActions.terminalIDs.contains(bundleID) { return .pastePath }
        if bundleID == "com.apple.finder" { return .reveal }
        return .copy
    }

    /// The text typed at a prompt: each path shell-quoted, a space after (so the command line can go on).
    public static func promptLine(_ paths: [String]) -> String {
        paths.map { Template.quote($0) }.joined(separator: " ") + " "
    }
}

/// The keys of the Recent pill (D7, D8, K2–K5). Typing into the filter is never taken: bare keys need an empty filter.
public enum RecentKey: Equatable, Sendable {
    case mark, markAndStep, markAll, quickLook, menu, copyFile, copyPath, open, reveal, rename, forget
    /// Shots (§4.2): ⌘E editor, ⌘M merge (2+ marked), ⌘T Copy Text, ⌘⇧M Copy as Markdown, ⌘G the overlay's Recents grid
    case edit, merge, copyText, copyMarkdown, recentsGrid
    /// bare 1–9 on an empty filter: row 0–8
    case row(Int)

    public static func classify(_ k: KeyStroke, queryEmpty: Bool, shots: Bool = false) -> RecentKey? {
        let c = k.characters.lowercased()
        switch k.keyCode {
        case 49 where queryEmpty:                                   // Space
            if k.noModifiers { return .mark }
            if k.shift && !k.cmd && !k.ctrl && !k.opt { return .quickLook }
            return nil
        case NavigationKey.Code.tab:
            return k.noModifiers ? .markAndStep : nil
        case NavigationKey.Code.delete:
            return k.cmdOnly && !shots ? .forget : nil
        default: break
        }
        if k.ctrlOnly, NavigationKey.key(k, "a", 0, control: "\u{01}") { return .markAll }
        if k.ctrlOnly, NavigationKey.key(k, "c", 8, control: "\u{03}") { return .copyPath }
        if k.cmdOnly {
            if NavigationKey.key(k, "k", NavigationKey.Code.k) { return .menu }
            if NavigationKey.key(k, "o", 31) { return .open }
            if NavigationKey.key(k, "r", 15) { return .rename }
            if NavigationKey.key(k, "e", 14) { return .edit }
            if NavigationKey.key(k, "m", 46) { return .merge }
            if NavigationKey.key(k, "t", 17) { return .copyText }
            if NavigationKey.key(k, "g", 5) { return .recentsGrid }
            if queryEmpty, NavigationKey.key(k, "a", 0) { return .markAll }
            if queryEmpty, NavigationKey.key(k, "c", 8) { return .copyPath }
        }
        if k.cmd && k.shift && !k.ctrl && !k.opt {
            if c == "c" || k.keyCode == 8 { return .copyFile }
            if c == "r" || k.keyCode == 15 { return .reveal }
            if c == "m" || k.keyCode == 46 { return .copyMarkdown }
        }
        if queryEmpty, k.noModifiers, let i = NavigationKey.Code.digits.firstIndex(of: k.keyCode) { return .row(i) }
        return nil
    }
}

/// One entry of the row menu (⌘K and right-click): the same list in both, with its key.
public enum RecentCommand: String, CaseIterable, Sendable {
    case open, reveal, copyPath, copyFile, quickLook, addToSet, upload, copyMarkdown, editScreenshot, mergeScreenshots, copyText, recentsGrid, rename, forget

    public var title: String {
        switch self {
        case .open: "Open"
        case .reveal: "Reveal in Finder"
        case .copyPath: "Copy Path"
        case .copyFile: "Copy File"
        case .quickLook: "Quick Look"
        case .addToSet: "Add to a Set…"
        case .upload: "Upload to Server…"
        case .copyMarkdown: "Copy as Markdown"
        case .editScreenshot: "Open in Screenshot Editor"
        case .mergeScreenshots: "Merge into One Screenshot"
        case .copyText: "Copy Text from Picture"
        case .recentsGrid: "Screenshot Recents Grid"
        case .rename: "Rename…"
        case .forget: "Forget"
        }
    }

    /// The key shown beside it (nil = menu only).
    public var hint: String? {
        switch self {
        case .open: "⌘O"
        case .reveal: "⌘⇧R"
        case .copyPath: "⌃C"
        case .copyFile: "⌘⇧C"
        case .quickLook: "⇧Space"
        case .rename: "⌘R"
        case .forget: "⌘⌫"
        case .editScreenshot: "⌘E"
        case .mergeScreenshots: "⌘M"
        case .copyText: "⌘T"
        case .copyMarkdown: "⌘⇧M"
        case .recentsGrid: "⌘G"
        default: nil
        }
    }

    public var symbol: String {
        switch self {
        case .open: "arrow.up.forward.app"
        case .reveal: "folder"
        case .copyPath: "link"
        case .copyFile: "doc.on.doc"
        case .quickLook: "eye"
        case .addToSet: "folder.badge.plus"
        case .upload: "arrow.up.doc"
        case .copyMarkdown: "number"
        case .editScreenshot: "pencil.and.outline"
        case .mergeScreenshots: "square.on.square"
        case .copyText: "text.viewfinder"
        case .recentsGrid: "square.grid.2x2"
        case .rename: "pencil"
        case .forget: "xmark.circle"
        }
    }

    public var imageOnly: Bool { self == .editScreenshot || self == .copyText || self == .mergeScreenshots }
    /// Only on the Shots pill (it opens the overlay's grid, a view of the same folder).
    public var shotsOnly: Bool { self == .recentsGrid }
    /// Works on one file only (the viewer, the rename box).
    public var singleOnly: Bool { self == .rename }
    /// Not on Shots: that list is the screenshot folder, so "forget" would do nothing there.
    public var notOnShots: Bool { self == .forget }

    /// The menu for `count` targets: image rows only when every target is a picture and the screenshot helper can take them.
    public static func menu(count: Int, allImages: Bool, helper: Bool, shots: Bool = false) -> [RecentCommand] {
        allCases.filter { c in
            if c.imageOnly && !(allImages && helper) { return false }
            if c == .mergeScreenshots && count < 2 { return false }
            if c.shotsOnly && !(shots && helper) { return false }
            if c.singleOnly && count != 1 { return false }
            if c.notOnShots && shots { return false }
            return true
        }
    }

    /// The helper request for an image command (`edit` takes one file, `copy-text` any number).
    public func shotRequest(paths: [String]) -> ShotHelper.Request? {
        switch self {
        case .editScreenshot: paths.first.map { .edit($0) }
        case .mergeScreenshots: paths.count >= 2 ? .merge(paths) : nil
        case .recentsGrid: .screenshot(["--recents"])
        case .copyText: .copyText(paths)
        default: nil
        }
    }
}

/// `settings.toml [recent]`: `ignore = [...]` (added to the defaults), `days`, `limit`.
public struct RecentSettings: Equatable, Sendable {
    public var ignore: [String] = []
    public var days = 14
    public var limit = 200

    public init() {}

    public static func parse(_ table: [String: TOMLValue]) -> RecentSettings {
        var s = RecentSettings()
        s.ignore = (table["ignore"]?.strings ?? []).filter { !$0.isEmpty }
        if let d = table["days"]?.int, d > 0 { s.days = min(d, 365) }
        if let l = table["limit"]?.int, l > 0 { s.limit = min(max(l, 20), 2000) }
        return s
    }

    public var ignoreRules: RecentIgnore { RecentIgnore(patterns: RecentIgnore.defaults + ignore) }
}
