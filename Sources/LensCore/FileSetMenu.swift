import Foundation

/// The one right-click menu for a file set or some of its items, used by the palette (set rows, the set view) and the
/// File Sets window (sidebar, item rows), so the surfaces can't drift apart. One order for both scopes:
/// Copy · Copy Paths · Show in Finder · Upload… · Download Server Files… (server items only) · Zip ▸ (Flat / Keep Folders) · Rename… · Remove from Set ·
/// Move to Trash… · Delete Set…; a whole set gets Rename / Delete, some of its items get Remove / Trash.
/// Folders are "folders" or "items", never "files". Usage: `FileSetMenu.entries(set: "q4", all: items, chosen: [], present: 3)`
public enum FileSetMenu {
    public enum Command: String, Sendable, CaseIterable {
        case copy, copyPaths, showInFinder, upload, download, zipFlat, zipFolders, rename, remove, trash, deleteSet
    }

    public struct Entry: Equatable, Sendable {
        /// nil = a separator.
        public var command: Command?
        public var title: String
        public var symbol: String
        public var enabled: Bool
        /// Zip ▸ Flat / Keep Folders.
        public var submenu: [Entry]

        static let separator = Entry(command: nil, title: "", symbol: "", enabled: false, submenu: [])
        public var isSeparator: Bool { command == nil && submenu.isEmpty }
    }

    /// "File", "Folder" or "Item" (a mix): what the menu calls these.
    public static func noun(_ items: [FileSetItem], plural: Bool) -> String {
        let folders = items.filter(\.isFolder).count
        let word = folders == 0 ? "File" : folders == items.count ? "Folder" : "Item"
        return plural ? word + "s" : word
    }

    /// True when the menu acts on the whole set (nothing chosen, or every item chosen).
    public static func isWholeSet(all: [FileSetItem], chosen: [FileSetItem]) -> Bool {
        chosen.isEmpty || Set(chosen.map(\.id)).isSuperset(of: all.map(\.id))
    }

    /// `present`: how many of the targeted items are local files that still exist (copy, reveal, upload, zip, trash need one).
    public static func entries(set name: String, all: [FileSetItem], chosen: [FileSetItem], present: Int) -> [Entry] {
        let whole = isWholeSet(all: all, chosen: chosen)
        let target = whole ? all : chosen
        let n = target.count
        let what = whole ? "All \(n) \(noun(target, plural: n != 1))"
            : n == 1 ? "“\(target[0].name)\(target[0].isFolder ? "/" : "")”" : "\(n) \(noun(target, plural: true))"
        let has = present > 0
        func e(_ c: Command, _ t: String, _ s: String, _ on: Bool = true) -> Entry {
            Entry(command: c, title: t, symbol: s, enabled: on, submenu: [])
        }
        var out: [Entry] = [
            e(.copy, "Copy \(what)", "doc.on.doc", has),
            e(.copyPaths, n == 1 ? "Copy Path" : "Copy Paths", "text.page", n > 0),
            e(.showInFinder, "Show in Finder", "folder", has),
            e(.upload, whole ? "Upload Set to Server…" : "Upload \(what) to Server…", "arrow.up.doc", has),
        ]
        // server items (host:path) can't be copied, zipped or dragged from this Mac: they download to ~/Downloads (UI audit F14)
        let remote = target.filter { $0.host != nil }.count
        if remote > 0 { out.append(e(.download, remote == 1 ? "Download Server File…" : "Download \(remote) Server Files…", "arrow.down.doc")) }
        out += [
            .separator,
            Entry(command: nil, title: whole ? "Zip Set" : "Zip \(what)", symbol: "doc.zipper", enabled: has,
                  submenu: [e(.zipFlat, "Flat", "doc.zipper", has), e(.zipFolders, "Keep Folders", "folder.badge.gearshape", has)]),
            .separator,
        ]
        if whole {
            out.append(e(.rename, "Rename “\(name)”…", "pencil"))
            out.append(.separator)
            out.append(e(.deleteSet, "Delete Set “\(name)”…", "trash"))
        } else {
            out.append(e(.remove, "Remove \(what) from Set", "minus.circle"))
            out.append(e(.trash, "Move \(what) to Trash…", "trash", has))
        }
        return out
    }
}

/// The File Sets window's level (UI audit F17): it floats only while a drag out of it is possible, that is while Lens
/// or an app that takes dropped files is in front (mail, browsers for webmail, Webex, Finder, terminals); over any other
/// app it is a normal window and never covers it.
public enum FileSetWindowLevel {
    public static let dropTargets: Set<String> = Set(DefaultActions.mailAppIDs + DefaultActions.browserIDs + DefaultActions.terminalIDs
                                                      + ["Cisco-Systems.Spark", "com.apple.finder"])

    public static func floats(front bundleID: String?, lens: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleID == lens || dropTargets.contains(bundleID)
    }

    /// The status line when nothing just happened: fits the 560 pt default window.
    public static let idleStatus = "⌫ removes from the set · files stay on disk"
}
