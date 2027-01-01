import Foundation

/// File Sets (Tools row 4): the rows of its one list. First the files of the app in front, then the saved sets.
/// Usage: `FileDoor.finderRows(selected: sel, entries: folder)` → Finder's part; `FileDoor.setRows(names)` → the sets' part
public enum FileDoor {
    public static let selectedSource = "selected in Finder", folderSource = "this folder", setsSource = "file sets"
    /// A folder with more entries than this is cut (the rows are drawn at once).
    public static let maxEntries = 500

    /// Finder: the selection first (the caller marks it), then the folder's other files by name as Finder sorts them; no dotfiles.
    public static func finderRows(selected: [ScreenFile], entries: [ScreenFile]) -> [ScreenFile] {
        let have = Set(selected.map(\.id))
        let rest = entries.filter { !have.contains($0.id) && !$0.display.hasPrefix(".") }
            .sorted { $0.display.localizedStandardCompare($1.display) == .orderedAscending }
        return selected + rest.prefix(maxEntries)
    }

    /// Finder's selection without the open folder or its parents: column view reports the folder you are in as selected.
    public static func selection(_ paths: [String], folder: String?) -> [String] {
        guard let folder else { return paths }
        return paths.filter { $0 != folder && !folder.hasPrefix($0 + "/") }
    }

    /// The folder a Finder window shows, from the paths of its first items: the first one's folder when the others are in
    /// it or below it (an expanded row); nil for a search or Recents, whose files come from many folders.
    public static func folder(ofShown paths: [String]) -> String? {
        guard let first = paths.first else { return nil }
        let dir = (first as NSString).deletingLastPathComponent
        let prefix = dir == "/" ? "/" : dir + "/"
        return paths.allSatisfy { $0.hasPrefix(prefix) } ? dir : nil
    }

    public static func setRows(_ names: [String]) -> [ScreenFile] {
        names.map { ScreenFile(display: $0, path: "", source: setsSource, fileSet: $0) }
    }

    /// What the list says when no file of the app in front can be marked ("" when there are some).
    public static func emptyNote(bundleID: String, appName: String, files: Int, sets: Int) -> String {
        guard files == 0 else { return "" }
        let here = DefaultActions.terminalIDs.contains(bundleID) ? "No files on this screen (run ls to list some)"
            : bundleID == "com.apple.finder" ? "No files in this Finder window"
            : "No files to mark in \(appName.isEmpty ? "this app" : appName)"
        return sets > 0 ? here : here + ". No sets yet: open File Sets over a terminal or Finder to make one."
    }
}
