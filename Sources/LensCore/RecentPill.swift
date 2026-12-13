import Foundation

/// The two Recent tabs' pure half (Recent Files, Recent Screenshots) (BANSHO-MERGE-PLAN §4.1, §4.3): rows from the ledger, the filter, what ⏎ does in the app in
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
        /// the last row of a filtered list: `Not here? Search all files changed today (⌘F)`
        public var isSearch = false
        public var path: String { entry.path }
        /// Stable id for marks: the path.
        public var id: String { isSearch ? RecentList.searchRowID : entry.path }
    }

    public static let searchRowID = "lens:search-all"
    public static let searchTitle = "Not here? Search all files changed today (⌘F)"

    /// Newest first, the Lens filter on the path as shown (`~/Downloads/a.png`): words, globs (`*.png`, `**.pdf`), `!reject`.
    /// - found: what the Spotlight search of today found (merged in by date, rows of the ledger win); nil = not searched yet.
    /// - A filtered list ends with the search row until a search has run (`found != nil`).
    public static func rows(_ entries: [RecentEntry], query: String, now: Date, home: String = NSHomeDirectory(),
                            found: [RecentEntry]? = nil, offerSearch: Bool = false) -> [Row] {
        let f = FileFilter.parse(query)
        var all = entries
        if let found {
            let have = Set(entries.map(\.path))
            all = (entries + found.filter { !have.contains($0.path) }).sorted { $0.at != $1.at ? $0.at > $1.at : $0.path < $1.path }
        }
        var out: [Row] = all.compactMap { e in
            let d = PathDisplay(e.path, home: home)
            if !f.isEmpty, !f.matches(d.full) { return nil }
            return Row(entry: e, name: d.name, folder: d.directory, why: whyLabel(e), age: RecentFiles.age(e.date, now: now))
        }
        if offerSearch, found == nil, !f.isEmpty {
            var r = Row(entry: RecentEntry(path: "", at: now.timeIntervalSince1970, why: .modified), name: searchTitle, folder: "", why: "", age: "")
            r.isSearch = true
            out.append(r)
        }
        return out
    }

    /// "downloaded · Safari · example.com": the why, then where a download came from.
    public static func whyLabel(_ e: RecentEntry) -> String {
        guard let s = e.source, !s.isEmpty, e.why == .downloaded else { return e.why.rawValue }
        return "\(e.why.rawValue) · \(s)"
    }

    /// The files an action takes: the marked rows (in list order), else the row under the cursor.
    public static func targets(_ shown: [Row], marked: Set<String>, cursor: Int) -> [Row] {
        let m = shown.filter { !$0.isSearch && marked.contains($0.id) }
        if !m.isEmpty { return m }
        return shown.indices.contains(cursor) && !shown[cursor].isSearch ? [shown[cursor]] : []
    }

    /// ⌃A: mark every row shown, or (all already marked) unmark them. Marks outside the filter stay.
    public static func toggleAll(_ shown: [Row], marked: Set<String>) -> Set<String> {
        let all = Set(shown.filter { !$0.isSearch }.map(\.id))
        return marked.isSuperset(of: all) ? marked.subtracting(all) : marked.union(all)
    }

    /// Space: flips the mark of a row.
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

    /// ⏎, ⌘O and a double click open the floating preview (never the Preview app) when exactly one row is the target and it is a
    /// picture; non-pictures and several marked rows keep what ⏎ did before (`RecentEnter`).
    public static func opensPreview(targets: Int, isImage: Bool) -> Bool { targets == 1 && isImage }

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

extension RecentList {
    /// The footer's mark hint: with a filter typed and the filter focused, Space types a space; ↓ first.
    public static func markLabel(filterTyped: Bool) -> String { filterTyped ? "↓ Space Mark" : "Space Mark" }

    /// The footer of Recent Files. `onePicture`: the row is a single picture and lens-shot runs, so ⌘E / ⌘T work as on Recent Screenshots.
    public static func filesFooter(marked: Int, verb: String, filterTyped: Bool, onePicture: Bool, esc: String) -> String {
        var parts = ["⏎ \(verb)\(marked > 1 ? " \(marked)" : "")", markLabel(filterTyped: filterTyped), "⇧Space Look"]
        if onePicture { parts += ["⌘E Edit", "⌘T Text"] }
        parts += ["⌘K Actions", "⌘F Search today"]
        parts.append("⌃U SCP")
        parts += ["Tab Next tab", esc]
        return parts.joined(separator: "   ")
    }
}

/// The keys of the two Recent tabs (D7, D8, K2–K5). Tab is not here: it is the next control (`TabKey`), never a mark. Typing into the filter is never taken: bare keys need an empty filter.
public enum RecentKey: Equatable, Sendable {
    case mark, markAll, quickLook, menu, copyFile, copyPath, open, reveal, rename, forget
    /// Pictures (§4.2): ⌘E editor, ⌘M merge (2+ marked), ⌘T Copy Text, ⌘⇧M Copy as Markdown
    case edit, merge, copyText, copyMarkdown
    /// ⌘F: Spotlight for every file changed today, with the filter typed
    case searchAll
    /// ⌘⇧P: show / hide the right-hand preview pane
    case togglePreview
    /// bare 1–9 on an empty filter, ⌘1–⌘9 always: row 0–8
    case row(Int)

    /// `shots`: Recent Screenshots (⌘⌫ is not Forget there: the list is the screenshot folder).
    public static func classify(_ k: KeyStroke, queryEmpty: Bool, shots: Bool = false, listFocus: Bool = false) -> RecentKey? {
        let c = k.characters.lowercased()
        switch k.keyCode {
        case 49 where queryEmpty || listFocus:                      // Space (with a filter typed: only when the list has the focus)
            if k.noModifiers { return .mark }
            if k.shift && !k.cmd && !k.ctrl && !k.opt { return .quickLook }
            return nil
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
            if NavigationKey.key(k, "f", 3) { return .searchAll }
            if let d = NavigationKey.digit(k) { return .row(d) }
            if queryEmpty, NavigationKey.key(k, "a", 0) { return .markAll }
            if queryEmpty, NavigationKey.key(k, "c", 8) { return .copyPath }
        }
        if k.cmd && k.shift && !k.ctrl && !k.opt {
            if c == "c" || k.keyCode == 8 { return .copyFile }
            if c == "r" || k.keyCode == 15 { return .reveal }
            if c == "m" || k.keyCode == 46 { return .copyMarkdown }
            if c == "p" || k.keyCode == 35 { return .togglePreview }
        }
        if queryEmpty, k.noModifiers, let i = NavigationKey.Code.digits.firstIndex(of: k.keyCode) { return .row(i) }
        return nil
    }
}

/// One entry of the row menu (⌘K and right-click): the same list in both, with its key.
public enum RecentCommand: String, CaseIterable, Sendable {
    case preview, open, useHere, reveal, copyPath, copyFile, quickLook, addToSet, upload, copyMarkdown, editScreenshot, mergeScreenshots, copyText, rename, forget

    /// `verb` = what ⏎ does in the app in front (`RecentEnter.verb`): the menu keeps that reachable for a picture, whose ⏎ is Preview.
    public func title(verb: String) -> String { self == .useHere ? verb : title }

    public var title: String {
        switch self {
        case .preview: "Preview"
        case .useHere: "Use in App in Front"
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
        case .rename: "Rename…"
        case .forget: "Forget"
        }
    }

    /// The key shown beside it (nil = menu only).
    public var hint: String? {
        switch self {
        case .preview: "⏎"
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
        default: nil
        }
    }

    public var symbol: String {
        switch self {
        case .preview: "eye.circle"
        case .useHere: "arrow.turn.down.right"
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
        case .rename: "pencil"
        case .forget: "xmark.circle"
        }
    }

    public var imageOnly: Bool { self == .editScreenshot || self == .copyText || self == .mergeScreenshots }
    /// Only for one picture (the preview, and ⏎'s old action that the preview took over).
    public var onePictureOnly: Bool { self == .preview || self == .useHere }
    /// Not on Recent Screenshots: that list is the screenshot folder, so "forget" would do nothing there.
    public var notOnShots: Bool { self == .forget }
    /// Works on one file only (the viewer, the rename box).
    public var singleOnly: Bool { self == .rename }

    /// The menu for `count` targets: image rows only when every target is a picture and the screenshot helper can take them.
    public static func menu(count: Int, allImages: Bool, helper: Bool, shots: Bool = false) -> [RecentCommand] {
        allCases.filter { c in
            if c.onePictureOnly && !(count == 1 && allImages && helper) { return false }
            if c.notOnShots && shots { return false }
            if c.imageOnly && !(allImages && helper) { return false }
            if c == .mergeScreenshots && count < 2 { return false }
            if c.singleOnly && count != 1 { return false }
            return true
        }
    }

    /// The helper request for an image command: 1 picture edits directly; 2+ open stacked & numbered in the screenshot editor (same as Hyper+X Recents).
    public func shotRequest(paths: [String]) -> ShotHelper.Request? {
        switch self {
        case .editScreenshot: paths.count >= 2 ? .merge(paths) : paths.first.map { .edit($0) }
        case .mergeScreenshots: paths.count >= 2 ? .merge(paths) : nil
        case .copyText: .copyText(paths)
        default: nil
        }
    }
}

/// `settings.toml [recent]`: `ignore = [...]` (added to the defaults), `include = [...]` (dot folders to watch), `days`, `limit`.
public struct RecentSettings: Equatable, Sendable {
    public var ignore: [String] = []
    public var days = 14
    public var limit = 200

    public init() {}

    public static func parse(_ table: [String: TOMLValue]) -> RecentSettings {
        var s = RecentSettings()
        s.ignore = (table["ignore"]?.strings ?? []).filter { !$0.isEmpty }
        s.include = (table["include"]?.strings ?? []).filter { !$0.isEmpty }
        if let d = table["days"]?.int, d > 0 { s.days = min(d, 365) }
        if let l = table["limit"]?.int, l > 0 { s.limit = min(max(l, 20), 2000) }
        return s
    }

    /// `include = ["~/.config/nvim", …]`: dot folders (or any other folders) that show in Recent even when they are not git repos.
    public var include: [String] = []

    public var ignoreRules: RecentIgnore { RecentIgnore(patterns: RecentIgnore.defaults + ignore) }
}
