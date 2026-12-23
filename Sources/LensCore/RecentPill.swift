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
        /// the last row of a filtered list: `Search all files (⌘F)`
        public var isSearch = false
        /// a folder found by typing its path (⏎ opens it in Finder)
        public var isDirectory = false
        /// why ⏎ can't open it (a file found by its path that can't be read), else nil
        public var problem: String?
        /// found on disk by the typed-path lookup a moment ago: ⏎ / preview need no blocking `fileExists` on the main thread
        public var fromDisk = false
        public var path: String { entry.path }
        /// Stable id for marks: the path.
        public var id: String { isSearch ? RecentList.searchRowID : entry.path }
    }

    /// "2,100 files in …/folder": the one row of a bulk drop (unzip, checkout, build output).
    public static func burstTitle(count: Int, folder: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); f.groupingSeparator = ","; f.usesGroupingSeparator = true
        return "\(f.string(from: NSNumber(value: count)) ?? String(count)) files in …/\(folder)"
    }

    /// The line while ⌘F runs, and when it is over (`found` = nil: not asked). Honest about what it did: by name, any date, newest first, at most 200.
    public static func searchLine(query: String, searching: Bool, found: [RecentEntry]?, total: Int) -> String? {
        if searching { return "Searching all files for “\(query)” by name, any date… keep typing, the list stays usable" }
        guard let found else { return nil }
        if found.isEmpty { return "No file with “\(query)” in its name found (all dates searched; system, hidden and build folders are skipped)" }
        let n = found.count
        return total > n ? "Search: the newest \(n) of \(total) files matching “\(query)”, any date"
                         : "Search: \(n) file\(n == 1 ? "" : "s") matching “\(query)”, any date, newest first"
    }

    public static let searchRowID = "lens:search-all"
    public static let searchTitle = "Search all files (⌘F)"

    /// Newest first, the Lens filter on the path as shown (`~/Downloads/a.png`): words, globs (`*.png`, `**.pdf`), `!reject`.
    /// - found: what the Spotlight search of today found (merged in by date, rows of the ledger win); nil = not searched yet.
    /// - A filtered list ends with the search row until a search has run (`found != nil`).
    public static func rows(_ entries: [RecentEntry], query: String, now: Date, home: String = NSHomeDirectory(),
                            found: [RecentEntry]? = nil, offerSearch: Bool = false,
                            real: RealPath.Lookup? = nil, timeZone: TimeZone = .current) -> [Row] {
        let f = FileFilter.parse(query)
        let top = realRows(real, entries: entries, now: now, home: home, timeZone: timeZone)
        let shownPaths = Set(top.map { $0.path.lowercased() })
        var all = entries
        if let found {
            let have = Set(entries.map(\.path))
            all = (entries + found.filter { !have.contains($0.path) }).sorted { $0.at != $1.at ? $0.at > $1.at : $0.path < $1.path }
        }
        var out: [Row] = top
        out += all.compactMap { e in
            if shownPaths.contains(e.path.lowercased()) { return nil }   // already shown once, as the real path
            let d = PathDisplay(e.path, home: home)
            if !f.isEmpty, !f.matches(d.full) { return nil }
            var r = Row(entry: e, name: e.count.map { burstTitle(count: $0, folder: d.name) } ?? d.name, folder: d.directory, why: whyLabel(e),
                        age: RecentFiles.age(e.date, now: now))
            r.isDirectory = e.count != nil   // a bulk drop is one row for its folder: ⏎ opens the folder
            return r
        }
        if offerSearch, found == nil, !f.isEmpty {
            var r = Row(entry: RecentEntry(path: "", at: now.timeIntervalSince1970, why: .modified), name: searchTitle, folder: "", why: "", age: "")
            r.isSearch = true
            out.append(r)
        }
        return out
    }

    /// The rows a typed absolute path puts first (the file, then a folder's children, or the matches in the parent): never filtered
    /// by age, ignore rules or the list limit. A file that is also a recent entry keeps that entry's why.
    static func realRows(_ real: RealPath.Lookup?, entries: [RecentEntry], now: Date, home: String, timeZone: TimeZone) -> [Row] {
        guard let real else { return [] }
        func row(_ h: RealPath.Hit, note: String? = nil) -> Row {
            let d = PathDisplay(h.path, home: home)
            let recent = entries.first { $0.path.lowercased() == h.path.lowercased() }
            var why = h.isDirectory ? "folder" : "file"
            if let e = recent { why = whyLabel(e) }
            if let l = h.line { why += " · line \(l)" + (h.column.map { ":\($0)" } ?? "") }
            var problem: String?
            if !h.readable {
                problem = h.isDirectory ? "Can't open this folder: no permission to read it" : "Can't open this file: no permission to read it"
                why = "can't open: no read permission"
            }
            let at = h.modified ?? recent?.date ?? Date(timeIntervalSince1970: 0)
            var r = Row(entry: RecentEntry(path: h.path, at: at.timeIntervalSince1970, why: recent?.why ?? .modified, source: recent?.source),
                        name: d.name, folder: d.directory, why: why, age: h.modified.map { dateLabel($0, now: now, timeZone: timeZone) } ?? "")
            r.isDirectory = h.isDirectory
            r.fromDisk = true
            r.problem = problem
            return r
        }
        switch real {
        case .notAPath, .missing, .slow: return []
        case .found(let h, let kids): return [row(h)] + kids.map { row($0) }
        case .partial(let hits): return hits.map { row($0) }
        }
    }

    /// The modified date of a file found by its path: "just now" … "yesterday" for the last two days, else `2024-12-22`.
    public static func dateLabel(_ d: Date, now: Date, timeZone: TimeZone = .current) -> String {
        if now.timeIntervalSince(d) < 172_800 { return RecentFiles.age(d, now: now) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = timeZone; f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// What the list says when a typed path has nothing at it, else nil.
    public static func realNote(_ real: RealPath.Lookup?) -> String? {
        switch real {
        case .missing: RealPath.missingNote
        case .slow: RealPath.stillLookingNote
        default: nil
        }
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

    /// What Open does with a file in Lens's own viewer (never TextEdit, Xcode or Preview for a picture).
    public enum Viewer: Equatable, Sendable {
        /// lens-shot's floating picture preview (exactly one file marked, a picture)
        case picture
        /// the Screenshot Editor (⌘E): the pictures of a selection of 2+, or the one picture next to other files
        case editor
        /// `TextPreviewWindow`
        case text
        /// the default macOS app (folders, PDFs, binaries, several non-pictures): never a picture
        case system
    }

    /// Where each target of one Open goes: `kinds[i]` is the kind of target i. Pictures: alone → the popup, with anything else marked → the editor
    /// (2+ stacked and numbered); the others: one text file → the text viewer, the rest → their default app. A picture never lands in `system`.
    public struct OpenPlan: Equatable, Sendable {
        public var pictures: [Int] = []
        public var picturesIn: Viewer = .picture
        public var text: Int?
        public var system: [Int] = []
    }

    public static func openPlan(kinds: [FilePreview.Kind]) -> OpenPlan {
        var plan = OpenPlan()
        let others = kinds.indices.filter { kinds[$0] != .image }
        plan.pictures = kinds.indices.filter { kinds[$0] == .image }
        plan.picturesIn = kinds.count == 1 ? .picture : .editor
        if others.count == 1, kinds[others[0]] == .text { plan.text = others[0] } else { plan.system = others }
        return plan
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

/// Opening, attaching, pasting the paths of or forgetting MORE THAN `limit` files asks first, inline in the list (no system dialog):
/// "Open 181 files? ⏎ again to open, Esc to cancel". The question belongs to one state of the list: changing the marks, the filter or
/// the tab drops it (`signature`).
/// Usage: `RecentConfirm.needsAsk(181)` → true; `RecentConfirm.Action.open.question(count: 181)`.
public enum RecentConfirm {
    public static let limit = 10
    public static func needsAsk(_ count: Int) -> Bool { count > limit }

    public enum Action: String, Equatable, Sendable {
        case open, attach, paste, forget
        public func question(count: Int) -> String {
            let (ask, again): (String, String) = switch self {
            case .open: ("Open \(count) files", "open")
            case .attach: ("Attach \(count) files", "attach")
            case .paste: ("Paste the paths of \(count) files", "paste")
            case .forget: ("Forget \(count) files", "forget")
            }
            return "\(ask)? ⏎ again to \(again), Esc to cancel"
        }
    }

    /// What the question is about: the tab, the filter and the files an action would take. A different value = the question is gone.
    public static func signature(pill: String, query: String, paths: [String]) -> String {
        ([pill, query] + paths).joined(separator: "\u{1F}")
    }
}

/// What ⏎ on a Recent row does for the app in front, and the footer verb that says so (§4.3). Only the apps that take a file
/// (mail, a chat, a terminal prompt) keep their own verb; everywhere else ⏎ is Open (Lens's viewer).
public enum RecentEnter: Equatable, Sendable {
    /// Outlook desktop / Outlook Web / Gmail: attach to the open mail
    case attach
    /// Webex: attach to the open chat (never sends)
    case attachWebex
    /// Ghostty / Terminal / iTerm2: the quoted paths at the prompt
    case pastePath
    /// anywhere else: Open
    case open

    public var verb: String {
        switch self {
        case .attach: "Attach"
        case .attachWebex: "Attach to this chat"
        case .pastePath: "Paste path"
        case .open: "Open"
        }
    }

    public static func resolve(bundleID: String, url: String?) -> RecentEnter {
        if bundleID == "Cisco-Systems.Spark" { return .attachWebex }
        if DefaultActions.isEmailContext(bundleID: bundleID, url: url) { return .attach }
        if DefaultActions.terminalIDs.contains(bundleID) { return .pastePath }
        return .open
    }

    /// The footer / menu verb of Open for a selection: 2+ pictures marked open in the Screenshot Editor.
    public static let editorVerb = "Open in Editor"
    public func verb(targets: Int, allImages: Bool) -> String { self == .open && targets >= 2 && allImages ? Self.editorVerb : verb }

    /// The text typed at a prompt: each path shell-quoted, a space after (so the command line can go on).
    public static func promptLine(_ paths: [String]) -> String {
        paths.map { Template.quote($0) }.joined(separator: " ") + " "
    }
}

extension RecentList {
    /// The footer's mark hint: with a filter typed and the filter focused, Space types a space; ↓ first.
    public static func markLabel(filterTyped: Bool) -> String { filterTyped ? "↓ Space Mark" : "Space Mark" }

    /// The footer of Recent Files and Recent Screenshots: three anchors (`⌘K Actions` is the palette's own right-hand cue).
    public static func filesFooter(marked: Int, verb: String, filterTyped: Bool) -> String {
        ["⏎ \(verb)\(marked > 1 ? " \(marked)" : "")", markLabel(filterTyped: filterTyped), "Tab Next tab"].joined(separator: "   ")
    }
}

/// The keys of the two Recent tabs (D7, D8, K2–K5). Tab is not here: it is the next control (`TabKey`), never a mark. Typing into the filter is never taken: bare keys need an empty filter.
public enum RecentKey: Equatable, Sendable {
    case mark, markAll, menu, copyFile, copyPath, open, reveal, rename, forget
    /// Pictures (§4.2): ⌘E editor (also ⌘M, kept silently for muscle memory: the editor stacks 2+ pictures), ⌘T Copy Text, ⌘⇧M Copy as Markdown
    case edit, copyText, copyMarkdown
    /// ⌘F: Spotlight for files of any date whose NAME matches the filter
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
            return k.noModifiers ? .mark : nil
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
            if NavigationKey.key(k, "m", 46) { return .edit }
            if NavigationKey.key(k, "t", 17) { return .copyText }
            if NavigationKey.key(k, "f", 3) { return .searchAll }
            if let d = NavigationKey.digit(k) { return .row(d) }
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

/// One entry of the row menu (⌘K and right-click): the same list in both, grouped Open · Copy · Pictures · Organize.
public enum RecentCommand: String, CaseIterable, Sendable {
    case open, openWith, reveal
    case copyPath, copyFile, copyMarkdown
    case editScreenshot, copyText
    case upload, addToSet, rename, forget

    public enum Group: String, CaseIterable, Sendable { case open = "Open", copy = "Copy", pictures = "Pictures", organize = "Organize" }

    public var group: Group {
        switch self {
        case .open, .openWith, .reveal: .open
        case .copyPath, .copyFile, .copyMarkdown: .copy
        case .editScreenshot, .copyText: .pictures
        case .upload, .addToSet, .rename, .forget: .organize
        }
    }

    /// `verb` = what ⏎ does in the app in front (`RecentEnter.verb`): "Open", or Attach / Paste path where the app takes the file.
    public func title(verb: String) -> String { self == .open ? verb : title }

    public var title: String {
        switch self {
        case .open: "Open"
        case .openWith: "Open With…"
        case .reveal: "Reveal in Finder"
        case .copyPath: "Copy Path"
        case .copyFile: "Copy File"
        case .copyMarkdown: "Copy as Markdown"
        case .editScreenshot: "Open in Screenshot Editor"
        case .copyText: "Copy Text from Picture"
        case .upload: "Upload to Server…"
        case .addToSet: "Add to a Set…"
        case .rename: "Rename…"
        case .forget: "Forget"
        }
    }

    /// The key shown beside it (nil = menu only). ⌘O is shown only where ⏎ is not Open (`hint(verb:)`).
    public var hint: String? {
        switch self {
        case .open: "⏎"
        case .reveal: "⌘⇧R"
        case .copyPath: "⌃C"
        case .copyFile: "⌘⇧C"
        case .copyMarkdown: "⌘⇧M"
        case .editScreenshot: "⌘E"
        case .copyText: "⌘T"
        case .upload: "⌃U"
        case .rename: "⌘R"
        case .forget: "⌘⌫"
        default: nil
        }
    }

    /// Where ⏎ attaches or pastes, Open (the viewer) is still ⌘O.
    public func hint(verb: String) -> String? { self == .open && verb != RecentEnter.open.verb && verb != RecentEnter.editorVerb ? "⌘O" : hint }

    public var symbol: String {
        switch self {
        case .open: "arrow.up.forward.app"
        case .openWith: "square.and.arrow.up.on.square"
        case .reveal: "folder"
        case .copyPath: "link"
        case .copyFile: "doc.on.doc"
        case .copyMarkdown: "number"
        case .editScreenshot: "pencil.and.outline"
        case .copyText: "text.viewfinder"
        case .upload: "arrow.up.doc"
        case .addToSet: "folder.badge.plus"
        case .rename: "pencil"
        case .forget: "xmark.circle"
        }
    }

    /// Needs every target to be a picture and lens-shot running.
    public var needsShotHelper: Bool { self == .editScreenshot || self == .copyText }
    /// Not on Recent Screenshots: that list is the screenshot folder, so "forget" would do nothing there.
    public var notOnShots: Bool { self == .forget }
    /// Works on one file only (the rename box).
    public var singleOnly: Bool { self == .rename }

    /// The menu for `count` targets: picture rows only when every target is a picture (the editor and Copy Text also need lens-shot).
    public static func menu(count: Int, allImages: Bool, helper: Bool, shots: Bool = false) -> [RecentCommand] {
        allCases.filter { c in
            if c.notOnShots && shots { return false }
            if c.needsShotHelper && !(allImages && helper) { return false }
            if c == .copyMarkdown && !allImages { return false }
            if c.singleOnly && count != 1 { return false }
            return true
        }
    }

    /// `menu` cut into its groups, in order, empty groups left out (section dividers in ⌘K and right-click).
    public static func groups(count: Int, allImages: Bool, helper: Bool, shots: Bool = false) -> [(group: Group, commands: [RecentCommand])] {
        let m = menu(count: count, allImages: allImages, helper: helper, shots: shots)
        return Group.allCases.compactMap { g in
            let c = m.filter { $0.group == g }
            return c.isEmpty ? nil : (g, c)
        }
    }

    /// The helper request for a picture command: 1 picture edits directly; 2+ open stacked & numbered in the screenshot editor (same as Hyper+X Recents).
    public func shotRequest(paths: [String]) -> ShotHelper.Request? {
        switch self {
        case .editScreenshot: paths.count >= 2 ? .merge(paths) : paths.first.map { .edit($0) }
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
