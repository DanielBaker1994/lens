import AppKit
import Foundation
import LensCore

/// The file sets on this Mac (~/Library/Application Support/lens/sets.json): one shared copy for the palette, the Set
/// window and the menu bar. Every change saves at once and tells the listeners. Removing files or deleting a set only
/// changes the list; Move to Trash is the one action that touches a file, and the window asks first.
/// Usage: `FileSetLibrary.shared.add(files, to: "q4-review")`
@MainActor
final class FileSetLibrary {
    static let shared = FileSetLibrary()
    /// $LENS_SETS overrides the file (tests, the VM).
    static let url = ProcessInfo.processInfo.environment["LENS_SETS"].map { URL(fileURLWithPath: $0) } ?? FileSetStore.url

    private(set) var store: FileSetStore
    private var lastLoadedMtime: Date?
    private var listeners: [UUID: () -> Void] = [:]
    /// The last deleted set, for Undo (menu bar and the window), kept 30 s.
    private(set) var lastDeleted: (set: FileSet, index: Int, at: Date)?
    /// The last items taken out of a set (⌫ or Remove from Set, in the window or the palette): the one undo store
    /// both surfaces' ⌘Z use (UI audit F5). Trash never lands here: those files left their folders.
    private(set) var lastRemoved: (set: String, items: [FileSetItem], positions: [Int], at: Date)?

    private init() {
        store = FileSetStore.load(from: Self.url)
        lastLoadedMtime = Self.fileMtime()
    }

    private static func fileMtime() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
    }

    var sets: [FileSet] { store.sets }
    var current: FileSet? { store.currentSet }
    func set(named name: String) -> FileSet? { store.set(named: name) }

    /// Re-reads the file only when its mtime changed (another Lens process, or a hand edit); avoids disk I/O on every Hyper+S.
    func reload() {
        let mtime = Self.fileMtime()
        if mtime == lastLoadedMtime { return }
        lastLoadedMtime = mtime
        let fresh = FileSetStore.load(from: Self.url)
        guard fresh != store else { return }
        store = fresh
        notify()
    }

    @discardableResult
    func observe(_ f: @escaping () -> Void) -> UUID {
        let id = UUID()
        listeners[id] = f
        return id
    }

    func stopObserving(_ id: UUID) { listeners[id] = nil }

    private func notify() { for f in listeners.values { f() } }

    private func mutate(_ change: (inout FileSetStore) -> Void) {
        let before = store
        change(&store)
        guard store != before else { return }
        do { try store.save(to: Self.url); lastLoadedMtime = Self.fileMtime() } catch { Log.error("sets", "could not save \(Self.url.path): \(error.localizedDescription)") }
        notify()
    }

    @discardableResult
    func add(_ items: [FileSetItem], to name: String) -> Int {
        var added = 0
        mutate { added = $0.add(items, to: name) }
        Log.info("sets", "added \(added) of \(items.count) to \(FileSetStore.clean(name))")
        return added
    }

    /// Takes items out of a set (the files stay). `undoable` (⌫, Remove from Set) keeps them for ⌘Z in the window
    /// and the palette; Move to Trash passes false.
    @discardableResult
    func remove(_ ids: Set<String>, from name: String, undoable: Bool = true) -> (items: [FileSetItem], positions: [Int]) {
        let positions = (set(named: name)?.items ?? []).enumerated().filter { ids.contains($0.element.id) }.map(\.offset)
        var gone: [FileSetItem] = []
        mutate { gone = $0.remove(ids, from: name) }
        if undoable, !gone.isEmpty { lastRemoved = (name, gone, positions, Date()) }
        else if !undoable, lastRemoved?.set == name { lastRemoved = nil }
        Log.info("sets", "removed \(gone.count) from \(name) (files untouched)\(undoable ? "" : ", trashed")")
        return (gone, positions)
    }

    /// Something ⌘Z can put back: the last removed items, or a set deleted under 30 s ago.
    var canUndo: Bool { lastRemoved != nil || canUndoDelete }

    /// ⌘Z in the window or the palette: puts back whichever came last, removed items or a deleted set. Returns what
    /// came back (`set` = the set to show), or nil when there was nothing to undo.
    @discardableResult
    func undoLast() -> (set: String, line: String)? {
        let delAt = canUndoDelete ? lastDeleted?.at : nil
        if let r = lastRemoved, delAt.map({ r.at >= $0 }) ?? true {
            lastRemoved = nil
            mutate { $0.restore(r.items, to: r.set, at: r.positions) }
            Log.info("sets", "undo: put back \(r.items.count) in \(r.set)")
            return (r.set, "Put back \(r.items.count) \(FileSetMenu.noun(r.items, plural: r.items.count != 1).lowercased()) in \(r.set)")
        }
        guard let name = lastDeleted?.set.name, canUndoDelete else { return nil }
        undoDelete()
        Log.info("sets", "undo: set \(name) is back")
        return (name, "Set \(name) is back")
    }

    func restore(_ items: [FileSetItem], to name: String, at positions: [Int]) {
        mutate { $0.restore(items, to: name, at: positions) }
    }

    func delete(_ name: String) {
        var d: (set: FileSet, index: Int)?
        mutate { d = $0.delete(name) }
        if let d { lastDeleted = (d.set, d.index, Date()) }
        Log.info("sets", "deleted set \(name) (files untouched)")
    }

    /// Undo of the last delete, when it was under 30 s ago.
    var canUndoDelete: Bool { lastDeleted.map { Date().timeIntervalSince($0.at) < 30 } ?? false }

    func undoDelete() {
        guard let d = lastDeleted, canUndoDelete else { return }
        lastDeleted = nil
        mutate { $0.undelete(d.set, at: d.index) }
    }

    @discardableResult
    func rename(_ name: String, to new: String) -> Bool {
        var ok = false
        mutate { ok = $0.rename(name, to: new) }
        return ok
    }

    func use(_ name: String) { mutate { $0.use(name) } }

    /// True when a server file, or a local one that is still there. Server files are never checked from this Mac.
    nonisolated static func exists(_ item: FileSetItem) -> Bool {
        item.host != nil || FileManager.default.fileExists(atPath: item.path)
    }

    /// Zips the set's local files that still exist into `dest` (flat, or one folder per parent), following links so
    /// the archive holds the files themselves. Returns the files left out (missing or on a server).
    nonisolated static func zip(_ items: [FileSetItem], layout: FileSetZip.Layout, to dest: URL) async throws -> [FileSetItem] {
        let keep = items.filter { $0.host == nil && FileManager.default.fileExists(atPath: $0.path) }
        let skipped = items.filter { item in !keep.contains { $0.id == item.id } }
        guard !keep.isEmpty else { throw ZipError.nothing }
        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("lens-zip-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: stage) }
        for (item, name) in Swift.zip(keep, FileSetZip.names(keep, layout: layout)) {
            let link = stage.appendingPathComponent(name)
            try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: link.path, withDestinationPath: item.path)
        }
        try? fm.removeItem(at: dest)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        p.currentDirectoryURL = stage
        p.arguments = ["-r", "-q", dest.path, "."]
        let err = Pipe()
        p.standardError = err
        try p.run()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            p.terminationHandler = { _ in c.resume() }
        }
        guard p.terminationStatus == 0 else {
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw ZipError.failed("zip exit \(p.terminationStatus): \(msg.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return skipped
    }

    enum ZipError: LocalizedError {
        case nothing
        case failed(String)
        var errorDescription: String? {
            switch self {
            case .nothing: "No files to zip: every file in the set is missing or on a server."
            case .failed(let m): m
            }
        }
    }

    /// `~/Downloads/<name>.zip`, or `<name> 2.zip` … when that is taken.
    static func zipDestination(for name: String) -> URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        let file = UniquePath.next(in: dir.path, name: UniquePath.sanitize(name, fallback: "files") + ".zip") {
            FileManager.default.fileExists(atPath: $0)
        }
        return URL(fileURLWithPath: file)
    }
}

/// What both the palette's file set view and the File Sets window do with some files of a set.
/// Usage: `FileSetActions.urls(items)` (the local files that still exist, for a drag)
@MainActor
enum FileSetActions {
    /// Local files that still exist: what a drag, a copy or a reveal takes (missing and server files stay behind).
    static func urls(_ items: [FileSetItem]) -> [URL] {
        items.filter { $0.host == nil && FileSetLibrary.exists($0) }.map { URL(fileURLWithPath: $0.path) }
    }

    /// The files themselves on the clipboard (⌘V in Finder, or any app that takes pasted files), plus their paths as text.
    @discardableResult
    static func copyFiles(_ items: [FileSetItem]) -> Int {
        let u = urls(items)
        guard !u.isEmpty else { return 0 }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(u as [NSURL])
        return u.count
    }

    /// Full paths, one per line (`host:path` for server files).
    @discardableResult
    static func copyPaths(_ items: [FileSetItem]) -> Int {
        let lines = items.map { ($0.host.map { "\($0):" } ?? "") + $0.path }
        guard !lines.isEmpty else { return 0 }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        return lines.count
    }

    static func reveal(_ items: [FileSetItem]) {
        let u = urls(items)
        if !u.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(u) }
    }

    /// Zips into ~/Downloads/<set>.zip; `done` gets a one-line result (what was left out, or the error).
    static func zip(_ items: [FileSetItem], set name: String, layout: FileSetZip.Layout = .flat, done: @escaping (String, URL?) -> Void) {
        let dest = FileSetLibrary.zipDestination(for: name)
        Task {
            do {
                let skipped = try await FileSetLibrary.zip(items, layout: layout, to: dest)
                let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
                let skip = skipped.isEmpty ? "" : " · left out \(skipped.count) missing or server file\(skipped.count == 1 ? "" : "s")"
                Log.info("sets", "zipped \(items.count - skipped.count) of \(items.count) from \(name) → \(dest.path) (\(layout.rawValue))")
                done("\(dest.lastPathComponent) \(size) in Downloads\(skip)", dest)
            } catch {
                Log.error("sets", "zip \(name): \(error.localizedDescription)")
                done("Zip failed: \(error.localizedDescription)", nil)
            }
        }
    }

    /// The shared right-click menu (`FileSetMenu.entries`) as an NSMenu; `perform` gets the chosen command.
    static func menu(set name: String, all: [FileSetItem], chosen: [FileSetItem], perform: @escaping (FileSetMenu.Command) -> Void) -> NSMenu {
        let whole = FileSetMenu.isWholeSet(all: all, chosen: chosen)
        let entries = FileSetMenu.entries(set: name, all: all, chosen: chosen, present: urls(whole ? all : chosen).count)
        func items(_ list: [FileSetMenu.Entry]) -> [NSMenuItem] {
            list.map { e in
                if e.isSeparator { return NSMenuItem.separator() }
                if let c = e.command { return ClosureMenuItem(e.title, symbol: e.symbol, enabled: e.enabled) { perform(c) } }
                let parent = NSMenuItem(title: e.title, action: nil, keyEquivalent: "")
                parent.image = NSImage(systemSymbolName: e.symbol, accessibilityDescription: nil)
                let sub = NSMenu()
                for i in items(e.submenu) { sub.addItem(i) }
                parent.submenu = sub
                parent.isEnabled = e.enabled
                return parent
            }
        }
        let m = NSMenu()
        m.autoenablesItems = false
        for i in items(entries) { m.addItem(i) }
        return m
    }

    /// Asks, then moves the local files that still exist to the Trash and takes them out of the set. Returns how many moved.
    static func confirmTrash(_ chosen: [FileSetItem], from name: String) -> Int {
        let local = chosen.filter { $0.host == nil && FileSetLibrary.exists($0) }
        guard !local.isEmpty else { return 0 }
        let alert = NSAlert()
        alert.messageText = local.count == 1 ? "Move “\(local[0].name)” to the Trash?" : "Move \(local.count) \(FileSetMenu.noun(local, plural: true).lowercased()) to the Trash?"
        alert.informativeText = "This moves the files themselves, from their folders, to the Trash. They leave the set too."
        alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return 0 }
        var moved: [FileSetItem] = []
        for it in local {
            do { try FileManager.default.trashItem(at: URL(fileURLWithPath: it.path), resultingItemURL: nil); moved.append(it) }
            catch { Log.error("sets", "trash \(it.path): \(error.localizedDescription)") }
        }
        FileSetLibrary.shared.remove(Set(moved.map(\.id)), from: name, undoable: false)
        Log.info("sets", "moved \(moved.count) item(s) of \(name) to the Trash")
        return moved.count
    }

    /// Asks before deleting a set (the list only; files stay). True when deleted.
    static func confirmDelete(_ name: String) -> Bool {
        let n = FileSetLibrary.shared.set(named: name)?.items.count ?? 0
        let alert = NSAlert()
        alert.messageText = "Delete the set “\(name)”?"
        alert.informativeText = "The list goes away. Its \(n) file\(n == 1 ? " stays in its folder" : "s stay in their folders"). Undo is in the menu bar (File Sets ▸) for 30 seconds."
        alert.addButton(withTitle: "Delete Set").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        FileSetLibrary.shared.delete(name)
        return true
    }
}
