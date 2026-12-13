import Foundation

/// A path split for display: `name` (file or last folder) + `directory` (its parent, `~`-abbreviated), shortened
/// only on whole path components (`~/…/Lens.app/Contents/Resources`), never mid-word.
/// Usage: `let d = PathDisplay("/Users/me/Library/LaunchAgents/x.plist")` → `d.name == "x.plist"`, `d.directory == "~/Library/LaunchAgents"`
public struct PathDisplay: Sendable, Equatable {
    /// primary: `setup.sh`, `LaunchAgents` for a folder, `~` or `/` for the roots
    public let name: String
    /// secondary: the parent folder, shortened to the budget; "" for a bare name or a root
    public let directory: String
    /// the whole path with the home folder as `~` and no trailing separator (tooltips)
    public let full: String

    public init(_ path: String, home: String = NSHomeDirectory(), budget: Int = 44) {
        let unc = path.hasPrefix("\\\\")
        let sep: Character = unc ? "\\" : "/"
        var p = unc ? path : Self.abbreviateHome(path, home: home)
        while p.count > 1, p.last == sep, !(unc && p.count <= 2) { p.removeLast() }
        full = p
        guard let cut = p.lastIndex(of: sep), !(unc && p.distance(from: p.startIndex, to: cut) < 2) else {
            name = p; directory = ""; return
        }
        let tail = String(p[p.index(after: cut)...])
        if tail.isEmpty { name = p; directory = ""; return }      // "/" itself
        name = tail
        let parent = cut == p.startIndex ? String(sep) : String(p[..<cut])
        directory = Self.shorten(parent, budget: budget, separator: sep)
    }

    /// `/Users/me/x` → `~/x` (and `/Users/me` → `~`); anything else as given.
    public static func abbreviateHome(_ path: String, home: String = NSHomeDirectory()) -> String {
        var h = home
        while h.count > 1, h.hasSuffix("/") { h.removeLast() }
        guard h.count > 1 else { return path }
        if path == h || path == h + "/" { return "~" }
        if path.hasPrefix(h + "/") { return "~" + path.dropFirst(h.count) }
        return path
    }

    /// Fits `dir` in `budget` characters by replacing middle components with `…`: keeps the anchor (`~`, `/var`,
    /// `\\server`) and as many trailing components as fit; drops the anchor (`…/Contents/Resources`) if it must.
    /// The last component is always kept whole, even when it alone is over budget (the UI truncates that).
    public static func shorten(_ dir: String, budget: Int, separator sep: Character = "/") -> String {
        guard dir.count > budget else { return dir }
        let s = String(sep)
        let leadingSep = dir.hasPrefix(s) && !dir.hasPrefix(s + s)
        let prefix = dir.hasPrefix(s + s) ? s + s : leadingSep ? s : ""
        var parts = dir.dropFirst(prefix.count).split(separator: sep).map(String.init)
        guard parts.count > 1 else { return dir }
        let anchor = prefix + parts.removeFirst()
        let last = parts.removeLast()
        /// `head/…/` + as many trailing middle folders as fit + the last folder
        func fit(_ head: String?) -> (text: String, all: Bool) {
            var middle = parts, kept = [last]
            let lead = (head.map { $0 + s } ?? "") + "…" + s
            while let next = middle.last, lead.count + kept.joined(separator: s).count + next.count + 1 <= budget {
                kept.insert(middle.removeLast(), at: 0)
            }
            return (lead + kept.joined(separator: s), middle.isEmpty)
        }
        let anchored = fit(anchor)
        if anchored.all { return anchor + s + (parts + [last]).joined(separator: s) }
        if anchored.text.count <= budget { return anchored.text }
        return fit(nil).text
    }

    /// One string of at most `budget` characters (titles, logs): the path whole if it fits, else the shortened
    /// folder + name (`…/Contents/Resources/setup.sh`), else `…` + the end of a very long name.
    public func compact(_ budget: Int) -> String {
        if full.count <= budget { return full }
        let sep = full.hasPrefix("\\\\") ? "\\" : "/"
        let room = budget - name.count - 1
        if !directory.isEmpty, room >= 3 {
            let dir = Self.shorten(directory, budget: room, separator: Character(sep))
            if dir.count <= room { return (dir == sep ? "" : dir) + sep + name }
            return "…" + sep + name
        }
        return AppContext.short(name, budget)
    }
}

/// Runs of palette rows shown under one quiet header: path rows of the same `{entity}` action
/// ("UPLOAD TO SERVER") gather into one section, so the verb isn't repeated on every row.
/// Usage: `let sections = PaletteSections.build(items)`; show `sections.flatMap(\.items)` in that order.
public struct PaletteSection: Sendable, Equatable, Identifiable {
    /// "Upload to server"; nil = plain rows (no header)
    public let header: String?
    public let items: [PaletteItem]
    /// The Tools tab's "IN TERMINAL" line over the first section of the front app's own rows; nil everywhere else.
    public var divider: String? = nil
    public var id: String { (divider ?? "") + "|" + (header ?? "") + "|" + (items.first?.id ?? "") }
}

public enum PaletteSections {
    /// header over plain rows that follow a group
    public static let more = "More"

    /// The header for a path row's action ("Upload {entity} to server…" → "Upload to server"), or nil if
    /// the row is shown with its full title (no path entity, or a title without `{entity}`). In an ssh pane
    /// (`sshHost`), downloads name the server they come from: "Download from mediaserver".
    public static func header(for item: PaletteItem, sshHost: String?) -> String? {
        guard var t = header(for: item) else { return nil }
        let host = (sshHost ?? "").trimmingCharacters(in: .whitespaces)
        if item.action.run == "lens:scp-down", !host.isEmpty, t.lowercased().hasSuffix(" server") {   // a user's per-path row
            t = String(t.dropLast("server".count)) + host
        }
        return t
    }

    public static func header(for item: PaletteItem) -> String? {
        guard item.entity?.kind == .path, item.action.title.contains("{entity}") else { return nil }
        var t = item.action.title.replacingOccurrences(of: "{entity}", with: " ")
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        t = t.trimmingCharacters(in: .whitespaces)
        while t.hasSuffix("…") || t.hasSuffix(".") || t.hasSuffix(":") { t.removeLast() }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? item.action.title : t
    }

    /// Stable grouping: rows of one path action gather at the place of their best row; other rows keep their order.
    /// Plain rows that follow a header get a `more` header so they don't read as part of the group above.
    public static func build(_ items: [PaletteItem], sshHost: String? = nil) -> [PaletteSection] {
        var order: [String] = []
        var groups: [String: (header: String?, items: [PaletteItem])] = [:]
        for (i, item) in items.enumerated() {
            let h = header(for: item, sshHost: sshHost)
            let key = h == nil ? "p:\(i)" : "a:" + item.action.id
            if groups[key] == nil { order.append(key); groups[key] = (h, []) }
            groups[key]!.items.append(item)
        }
        var out: [PaletteSection] = []
        var plain: [PaletteItem] = []
        func flushPlain() {
            guard !plain.isEmpty else { return }
            out.append(PaletteSection(header: out.isEmpty ? nil : more, items: plain))
            plain = []
        }
        for key in order {
            let g = groups[key]!
            if let h = g.header {
                flushPlain()
                out.append(PaletteSection(header: h, items: g.items))
            } else {
                plain += g.items
            }
        }
        flushPlain()
        return out
    }

    /// The Tools tab: its own rows first (no header), then the rows of the app in front under an "IN <APP>" divider, numbering
    /// carries on (7, 8, 9…). `grammar-fast` is Tools row 2 already, so the app's copy of it is never shown twice.
    /// The filter applies to both lists; no app rows (or none matching) → no divider.
    /// Usage: `PaletteSections.tools(toolItems, appItems: items, appName: "Terminal", query: "")`
    public static func tools(_ tools: [PaletteItem], appItems: [PaletteItem], appName: String, query: String, sshHost: String? = nil) -> [PaletteSection] {
        let own = ActionMatcher.filter(tools, query: query)
        let app = ActionMatcher.filter(appItems.filter { $0.action.id != GrammarFast.actionID }, query: query)
        var out: [PaletteSection] = own.isEmpty ? [] : [PaletteSection(header: nil, items: own)]
        guard !app.isEmpty else { return out }
        var sections = build(app, sshHost: sshHost)
        let name = appName.trimmingCharacters(in: .whitespaces)
        sections[0].divider = "IN " + (name.isEmpty ? "THIS APP" : name.uppercased())
        out += sections
        return out
    }

    /// Where the highlight goes when the list is rebuilt (a late context refresh): the same row id if it is still there,
    /// else the old index clamped to the new list. `previous` and `next` must be built by the same path (Tools: the
    /// own rows first), otherwise index 0 resolves to a different row than the one on screen.
    /// Usage: `selected = PaletteSections.reselect(selected, previous: oldRows, next: newRows)`
    public static func reselect(_ selected: Int, previous: [PaletteItem], next: [PaletteItem]) -> Int {
        if previous.indices.contains(selected), let idx = next.firstIndex(where: { $0.id == previous[selected].id }) { return idx }
        return min(selected, max(0, next.count - 1))
    }

    /// How many headers (and dividers) sit among the first `limit` rows (popup height).
    public static func headerCount(_ sections: [PaletteSection], within limit: Int) -> Int {
        var seen = 0, count = 0
        for s in sections where seen < limit {
            if s.header != nil { count += 1 }
            if s.divider != nil { count += 1 }
            seen += s.items.count
        }
        return count
    }
}
