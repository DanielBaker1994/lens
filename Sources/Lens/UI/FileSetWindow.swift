import AppKit
import LensCore
import QuartzCore

/// The File Sets window: the sets down the side, the chosen set's files as one folder (name, folder they live in,
/// size). Drag rows out (the real files: Outlook attaches the originals), ⌘A / ⌘-click to pick, ⌫ removes from the
/// set (the file stays), ⌘Z puts it back, files dropped in are added. A file that disappears gets struck through
/// with a ✕, animated, and stays listed; it is left out of drags and zips, and comes back if the file does.
/// Usage: `FileSetWindow.shared.show(set: "q4-review")`
@MainActor
final class FileSetWindow: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSTextFieldDelegate {
    static let shared = FileSetWindow()

    private var window: NSWindow?
    private let setsTable = FileSetTableView()
    private let itemsTable = FileSetTableView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let revealButton = NSButton(title: "Reveal", target: nil, action: nil)
    private let undoButton = NSButton(title: "Undo", target: nil, action: nil)
    private var selectedName: String?
    /// id → false when a local file is gone (server files are never checked).
    private var present: [String: Bool] = [:]
    private var timer: Timer?
    private var observer: UUID?
    private var lastZip: URL?
    /// The set whose name is being edited in the sidebar (New Set…, Rename…).
    private var renaming: String?
    private let home = NSHomeDirectory()

    var isVisible: Bool { window?.isVisible ?? false }
    /// "Upload … to Server…": the palette takes it from here (server pick, folder, background scp).
    var onUpload: (([FileSetItem], String) -> Void)?
    /// Download Server Files…: the app downloads the set's host:path items to ~/Downloads.
    var onDownload: (([FileSetItem]) -> Void)?
    private var library: FileSetLibrary { .shared }
    private var items: [FileSetItem] { selectedName.flatMap { library.set(named: $0)?.items } ?? [] }

    func show(set name: String? = nil) {
        library.reload()
        if window == nil { build() }
        selectedName = name ?? selectedName ?? library.sets.first?.name   // most recently used first
        if let n = selectedName, library.set(named: n) == nil { selectedName = library.sets.first?.name }
        if observer == nil { observer = library.observe { [weak self] in self?.reloadAll() } }
        checkPresence(animated: false)
        reloadAll()
        if let w = window, !w.isVisible { place(w) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(itemsTable)
        startTimer()
        Log.info("sets", "window: \(selectedName ?? "no set"), \(items.count) files, \(items.filter { !isPresent($0) }.count) missing")
    }

    func close() { window?.close() }

    /// Floating only while Lens or a drop target is in front (`FileSetWindowLevel`); a normal window over other apps.
    private func updateLevel(front bundleID: String?) {
        guard let w = window else { return }
        let level: NSWindow.Level = FileSetWindowLevel.floats(front: bundleID, lens: Bundle.main.bundleIdentifier) ? .floating : .normal
        if w.level != level {
            w.level = level
            Log.info("sets", "window level: \(level == .floating ? "floating" : "normal") (\(bundleID ?? "?") in front)")
        }
    }

    static let defaultSize = NSSize(width: 560, height: 360)
    static let maxSize = NSSize(width: 900, height: 700)

    /// Opens beside the mouse, at its saved size when that is a sensible one (a zoomed / oversized frame from before
    /// goes back to 560 × 360), always inside the screen, so the app you drag into stays visible.
    private func place(_ w: NSWindow) {
        var size = w.frame.size
        let mouse = NSEvent.mouseLocation
        let vis = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
        // anything over 60 % of the screen's width or 70 % of its height (a zoom) would hide the app you drag into
        if size.width > min(Self.maxSize.width, vis.width * 0.6) || size.height > min(Self.maxSize.height, vis.height * 0.7)
            || size.width < 300 { size = Self.defaultSize }
        var origin = NSPoint(x: mouse.x + 24, y: mouse.y - size.height / 2)
        if origin.x + size.width > vis.maxX - 8 { origin.x = mouse.x - size.width - 24 }
        origin.x = max(vis.minX + 8, min(origin.x, vis.maxX - size.width - 8))
        origin.y = max(vis.minY + 8, min(origin.y, vis.maxY - size.height - 8))
        w.setFrame(NSRect(origin: origin, size: size), display: false)
        w.contentView?.layoutSubtreeIfNeeded()
        itemsTable.sizeToFit()   // Name · Folder · Size inside the visible width, Size never cut off (UI audit F17)
    }

    // MARK: building

    private func build() {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: Self.defaultSize),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "File Sets"
        w.titlebarAppearsTransparent = true
        w.appearance = NSAppearance(named: .darkAqua)   // Bansho card: dark on any page
        w.backgroundColor = LensInk.nsColor(ThemeStore.current.background)
        w.isReleasedWhenClosed = false
        w.level = .floating   // over Outlook while you drag into it; normal over other apps (`updateLevel`, UI audit F17)
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.minSize = NSSize(width: 460, height: 260)
        w.maxSize = Self.maxSize   // zoom (green button) stops here: never a full-screen window over the app you drag into
        w.delegate = self
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.updateLevel(front: app?.bundleIdentifier) }
        }
        w.setFrameAutosaveName("LensFileSets")
        _ = w.setFrameUsingName("LensFileSets")

        // sidebar: the sets
        let sideCol = NSTableColumn(identifier: .init("set"))
        setsTable.addTableColumn(sideCol)
        setsTable.headerView = nil
        setsTable.style = .sourceList
        setsTable.rowHeight = 28
        setsTable.dataSource = self
        setsTable.delegate = self
        setsTable.setAccessibilityLabel("File sets")
        setsTable.target = self
        setsTable.doubleAction = #selector(renameClickedSet)   // double-click a set: rename it in place
        setsTable.keys = { [weak self] k in self?.handleSidebar(k) ?? false }
        let sideScroll = NSScrollView()
        sideScroll.documentView = setsTable
        sideScroll.drawsBackground = false
        sideScroll.hasVerticalScroller = true
        let newButton = NSButton(title: "New Set…", target: self, action: #selector(newSet))
        newButton.bezelStyle = .accessoryBarAction
        let side = NSView()   // opaque header-colour sidebar (no vibrancy)
        side.wantsLayer = true
        side.layer?.backgroundColor = LensInk.nsColor(ThemeStore.current.header).cgColor
        setsTable.backgroundColor = .clear
        itemsTable.backgroundColor = .clear
        let sideHeader = NSTextField(labelWithString: "FILE SETS")
        sideHeader.font = .systemFont(ofSize: 10.5, weight: .semibold)
        sideHeader.textColor = .secondaryLabelColor
        for v in [sideHeader, sideScroll, newButton] { v.translatesAutoresizingMaskIntoConstraints = false; side.addSubview(v) }

        // main: the files
        // Name · Folder · Size fit the 560 pt default (380 pt beside the sidebar) and share any extra width (UI audit F17)
        for (id, title, width, minW) in [("name", "Name", 160.0, 110.0), ("folder", "Folder", 130.0, 70.0), ("size", "Size", 60.0, 52.0)] {
            let c = NSTableColumn(identifier: .init(id))
            c.title = title
            c.width = width
            c.minWidth = minW
            if id == "size" { c.width = 70; c.minWidth = 70; c.maxWidth = 70; c.resizingMask = [] }   // "999 bytes", "12.3 MB" in full
            itemsTable.addTableColumn(c)
        }
        itemsTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        itemsTable.rowHeight = 28
        itemsTable.allowsMultipleSelection = true
        itemsTable.usesAlternatingRowBackgroundColors = false
        itemsTable.style = .inset
        itemsTable.dataSource = self
        itemsTable.delegate = self
        itemsTable.doubleAction = #selector(openSelected)
        itemsTable.target = self
        itemsTable.setDraggingSourceOperationMask(.copy, forLocal: false)   // copy only: never .move / .generic (Finder would move the originals) or .link
        itemsTable.setDraggingSourceOperationMask([], forLocal: true)
        itemsTable.registerForDraggedTypes([.fileURL])
        itemsTable.setAccessibilityLabel("Files in this set")
        itemsTable.keys = { [weak self] k in self?.handle(k) ?? false }
        let scroll = NSScrollView()
        scroll.documentView = itemsTable
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        countLabel.textColor = .secondaryLabelColor
        countLabel.font = .systemFont(ofSize: 12)
        // everything else is on right-click: the one FileSetMenu (sets and rows alike)
        let itemsMenu = NSMenu()
        itemsMenu.delegate = self
        itemsTable.menu = itemsMenu
        let setsMenu = NSMenu()
        setsMenu.delegate = self
        setsTable.menu = setsMenu
        let header = NSStackView(views: [titleLabel, countLabel, NSView()])
        header.spacing = 10
        header.alignment = .centerY

        undoButton.target = self; undoButton.action = #selector(undo)
        revealButton.target = self; revealButton.action = #selector(revealZip)
        for b in [undoButton, revealButton] { b.bezelStyle = .rounded; b.controlSize = .small }
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 11.5)
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [undoButton, statusLabel, revealButton, NSView()])
        footer.spacing = 8
        footer.alignment = .centerY

        let main = NSView()
        for v in [header, scroll, footer] { v.translatesAutoresizingMaskIntoConstraints = false; main.addSubview(v) }
        let root = NSView()
        for v in [side, main] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        w.contentView = root
        NSLayoutConstraint.activate([
            side.leadingAnchor.constraint(equalTo: root.leadingAnchor), side.topAnchor.constraint(equalTo: root.topAnchor),
            side.bottomAnchor.constraint(equalTo: root.bottomAnchor), side.widthAnchor.constraint(equalToConstant: 180),
            sideHeader.topAnchor.constraint(equalTo: side.topAnchor, constant: 40),
            sideHeader.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 16),
            sideScroll.topAnchor.constraint(equalTo: sideHeader.bottomAnchor, constant: 6),
            sideScroll.leadingAnchor.constraint(equalTo: side.leadingAnchor), sideScroll.trailingAnchor.constraint(equalTo: side.trailingAnchor),
            sideScroll.bottomAnchor.constraint(equalTo: newButton.topAnchor, constant: -8),
            newButton.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 12),
            newButton.bottomAnchor.constraint(equalTo: side.bottomAnchor, constant: -12),
            main.leadingAnchor.constraint(equalTo: side.trailingAnchor), main.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            main.topAnchor.constraint(equalTo: root.topAnchor), main.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            header.topAnchor.constraint(equalTo: main.topAnchor, constant: 34),
            header.leadingAnchor.constraint(equalTo: main.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: main.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: main.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            footer.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            footer.leadingAnchor.constraint(equalTo: main.leadingAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: main.trailingAnchor, constant: -16),
            footer.bottomAnchor.constraint(equalTo: main.bottomAnchor, constant: -10),
        ])
        window = w
    }

    // MARK: data

    private func reloadAll() {
        guard window != nil else { return }
        if let n = selectedName, library.set(named: n) == nil { selectedName = library.sets.first?.name }
        setsTable.reloadData()
        if let n = selectedName, let i = library.sets.firstIndex(where: { $0.name == n }) {
            setsTable.selectRowIndexes([i], byExtendingSelection: false)
        }
        let kept = Set(itemsTable.selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0].id : nil })
        itemsTable.reloadData()
        let again = IndexSet(items.enumerated().filter { kept.contains($0.element.id) }.map(\.offset))
        itemsTable.selectRowIndexes(again, byExtendingSelection: false)
        updateLabels()
    }

    private func updateLabels() {
        let all = items
        let missing = all.filter { !isPresent($0) }.count
        let remote = all.filter { $0.host != nil }.count
        titleLabel.stringValue = selectedName ?? "No sets yet"
        var parts = ["\(all.count) \(FileSetMenu.noun(all, plural: all.count != 1).lowercased())"]   // folders are items
        if missing > 0 { parts.append("\(missing) missing") }
        if remote > 0 { parts.append("\(remote) on a server") }
        countLabel.stringValue = selectedName == nil ? "" : parts.joined(separator: " · ")
        window?.title = selectedName.map { "File Sets — \($0)" } ?? "File Sets"
        undoButton.isHidden = !library.canUndo   // the store the palette's ⌘Z uses too
        revealButton.isHidden = lastZip == nil
        if selectedName == nil {
            statusLabel.stringValue = "Mark files in a terminal (⇪ space › Mark files on screen…) or drop files here."
        } else if statusLabel.stringValue.isEmpty {
            statusLabel.stringValue = FileSetWindowLevel.idleStatus
        }
    }

    private func isPresent(_ item: FileSetItem) -> Bool { present[item.id] ?? true }

    /// Re-checks every local file of the shown set; rows whose state changed animate (struck through, or back).
    private func checkPresence(animated: Bool) {
        var changed: [Int] = []
        for (i, item) in items.enumerated() {
            let now = FileSetLibrary.exists(item)
            if present[item.id] != now {
                if present[item.id] != nil { changed.append(i) }
                present[item.id] = now
                if !now { Log.info("sets", "missing now: \(item.path)") }
            }
        }
        guard animated, !changed.isEmpty, window != nil else { return }
        for i in changed {
            if let cell = itemsTable.view(atColumn: 0, row: i, makeIfNecessary: false) as? FileNameCell {
                cell.setMissing(!isPresent(items[i]), animated: true)
            }
            for col in 1..<itemsTable.numberOfColumns {
                (itemsTable.view(atColumn: col, row: i, makeIfNecessary: false) as? NSTableCellView)?.animator().alphaValue = isPresent(items[i]) ? 1 : 0.5
            }
        }
        updateLabels()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPresence(animated: true) }
        }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        if let o = observer { library.stopObserving(o); observer = nil }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        tableView === setsTable ? library.sets.count : items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableView === setsTable {
            let s = library.sets[row]
            let cell = Self.textCell(tableView, id: "set")
            cell.textField?.stringValue = s.name
            cell.imageView?.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            cell.imageView?.contentTintColor = .secondaryLabelColor
            cell.toolTip = "\(s.items.count) \(FileSetMenu.noun(s.items, plural: s.items.count != 1).lowercased()) · double-click to rename"
            return cell
        }
        guard items.indices.contains(row) else { return nil }
        let item = items[row]
        let ok = isPresent(item)
        switch tableColumn?.identifier.rawValue {
        case "name":
            let cell = (tableView.makeView(withIdentifier: .init("name"), owner: self) as? FileNameCell) ?? FileNameCell()
            cell.identifier = .init("name")
            cell.configure(item, missing: !ok)
            return cell
        case "folder":
            let cell = Self.textCell(tableView, id: "folder", image: false)
            cell.textField?.stringValue = item.folder(home: home)
            cell.textField?.lineBreakMode = .byTruncatingHead
            cell.textField?.textColor = .secondaryLabelColor
            cell.alphaValue = ok ? 1 : 0.5
            return cell
        default:
            let cell = Self.textCell(tableView, id: "size", image: false)
            cell.textField?.stringValue = ok ? Self.size(item) : "—"
            cell.textField?.textColor = .secondaryLabelColor
            cell.textField?.alignment = .right
            cell.alphaValue = ok ? 1 : 0.5
            return cell
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let t = notification.object as? NSTableView else { return }
        if t === setsTable {
            let r = setsTable.selectedRow
            guard library.sets.indices.contains(r), library.sets[r].name != selectedName else { return }
            selectedName = library.sets[r].name
            statusLabel.stringValue = ""
            checkPresence(animated: false)
            itemsTable.reloadData()
        }
        updateLabels()
    }

    // MARK: drag out (the real files) and drop in (adds them)

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard tableView === itemsTable, items.indices.contains(row) else { return nil }
        let item = items[row]
        guard item.host == nil, isPresent(item) else { return nil }   // missing or server files never drag
        return NSURL(fileURLWithPath: item.path)
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
        let n = rowIndexes.filter { items.indices.contains($0) && items[$0].host == nil && isPresent(items[$0]) }.count
        Log.info("sets", "drag out: \(n) file(s) from \(selectedName ?? "?")")
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard tableView === itemsTable, (info.draggingSource as? NSTableView) !== itemsTable else { return [] }
        tableView.setDropRow(-1, dropOperation: .on)
        return .copy
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        let name = selectedName ?? "files"
        let added = library.add(urls.map { u in
            var d: ObjCBool = false
            FileManager.default.fileExists(atPath: u.path, isDirectory: &d)
            return FileSetItem(path: u.path, isFolder: d.boolValue)
        }, to: name)
        selectedName = FileSetStore.clean(name)
        status("Added \(added) file\(added == 1 ? "" : "s") to \(selectedName!)")
        return true
    }

    // MARK: keys

    /// ⌃N / ⌃P / ↑↓ move, ⏎ reveals in Finder, ⌫ removes from the set, ⌘Z undoes, Esc closes (⌘A, ⌘-click: native).
    private func handle(_ k: KeyStroke) -> Bool {
        if k.noModifiers && (k.keyCode == NavigationKey.Code.delete || k.keyCode == NavigationKey.Code.forwardDelete) {
            removeSelected(); return true
        }
        if k.cmdOnly && k.characters.lowercased() == "z" { undo(); return true }
        // a table, not a text field: the Edit menu's Copy / Select All would not reach it, so ⌘A / ⌘C are handled here
        if (k.cmdOnly && NavigationKey.key(k, "a", 0)) || (k.ctrlOnly && NavigationKey.key(k, "a", 0, control: "\u{01}")) {   // ⌃A as in the palette
            itemsTable.selectAll(nil); updateLabels(); return true
        }
        if k.cmdOnly && NavigationKey.key(k, "c", 8) { copyPaths(); return true }
        switch NavigationKey.classify(k) {
        case .escape: close(); return true
        case .accept: openSelected(); return true
        case .moveDown, .moveUp, .pageDown, .pageUp, .jumpFirst, .jumpLast:
            guard k.ctrl || k.keyCode == NavigationKey.Code.pageDown || k.keyCode == NavigationKey.Code.pageUp else { return false }   // arrows: native
            let intent = NavigationKey.classify(k)!
            let cur = itemsTable.selectedRowIndexes.last ?? -1
            if let i = ListCursor.index(for: intent, from: cur, count: items.count) {
                itemsTable.selectRowIndexes([i], byExtendingSelection: false)
                itemsTable.scrollRowToVisible(i)
            }
            return true
        default: return false
        }
    }

    /// Sidebar keys: ⏎ renames the set in place, Esc closes; arrows are the table's own.
    private func handleSidebar(_ k: KeyStroke) -> Bool {
        switch NavigationKey.classify(k) {
        case .accept: if let n = selectedName { beginRename(n) }; return true
        case .escape: close(); return true
        default: return false
        }
    }

    @objc private func renameClickedSet() {
        let r = setsTable.clickedRow
        guard library.sets.indices.contains(r) else { return }
        beginRename(library.sets[r].name)
    }

    // MARK: actions

    private var selectedItems: [FileSetItem] {
        itemsTable.selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0] : nil }
    }

    private func status(_ text: String) {
        statusLabel.stringValue = text
        updateLabels()
    }

    /// ⌘C: the selected files' full paths, one per line (`host:path` for server files).
    private func copyPaths() {
        let lines = selectedItems.map { $0.host.map { h in "\(h):" } ?? "" }.enumerated().map { "\($0.element)\(selectedItems[$0.offset].path)" }
        guard !lines.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        status("Copied \(lines.count) path\(lines.count == 1 ? "" : "s")")
    }

    @objc private func removeSelected() {
        guard let name = selectedName else { return }
        let chosen = selectedItems
        guard !chosen.isEmpty else { return }
        let first = itemsTable.selectedRowIndexes.first ?? 0
        let r = library.remove(Set(chosen.map(\.id)), from: name)   // ⌘Z here or in the palette puts them back
        let n = r.items.count
        status("Removed \(n) from \(name) · files stay on disk · ⌘Z")
        let next = min(first, items.count - 1)
        if next >= 0 { itemsTable.selectRowIndexes([next], byExtendingSelection: false) }
    }

    /// ⌘Z / Undo: the shared store (`FileSetLibrary.undoLast`), so a remove made in the palette undoes here too.
    @objc private func undo() {
        guard let r = library.undoLast() else { return }
        if selectedName != r.set { selectedName = r.set }
        reloadAll()
        status(r.line)
    }

    @objc private func openSelected() {
        let urls = selectedItems.filter { $0.host == nil && isPresent($0) }.map { URL(fileURLWithPath: $0.path) }
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// New Set…: an "Untitled set" in the sidebar with its name in edit mode (type, ⏎ keeps it, Esc keeps "Untitled set").
    @objc private func newSet() {
        let name = library.store.untitledName()
        library.add([], to: name)
        selectedName = name
        reloadAll()
        status("Drop files here, or add them from Finder or a terminal")
        beginRename(name)
        Log.info("sets", "window: new set \(name)")
    }

    /// Edits a set's name in place in the sidebar; ⏎ or clicking away renames, Esc keeps the old name.
    func beginRename(_ name: String) {
        guard let r = library.sets.firstIndex(where: { $0.name == name }) else { return }
        setsTable.selectRowIndexes([r], byExtendingSelection: false)
        setsTable.scrollRowToVisible(r)
        guard let cell = setsTable.view(atColumn: 0, row: r, makeIfNecessary: true) as? NSTableCellView, let tf = cell.textField else { return }
        renaming = name
        tf.isEditable = true
        tf.isSelectable = true
        tf.delegate = self
        window?.makeFirstResponder(tf)
        tf.currentEditor()?.selectAll(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        guard sel == #selector(NSResponder.cancelOperation(_:)), let old = renaming else { return false }
        (control as? NSTextField)?.stringValue = old   // Esc: the old name stays
        window?.makeFirstResponder(itemsTable)
        return true
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let tf = obj.object as? NSTextField, let old = renaming else { return }
        renaming = nil
        tf.isEditable = false
        tf.isSelectable = false
        let new = FileSetStore.clean(tf.stringValue)
        if new != old {
            if library.rename(old, to: new) {
                selectedName = new
                status("Renamed “\(old)” to “\(new)”")
                Log.info("sets", "renamed \(old) → \(new)")
            } else {
                status("A set named “\(new)” already exists: kept “\(old)”")
            }
        }
        reloadAll()
        window?.makeFirstResponder(itemsTable)
    }

    @objc private func deleteSet() {
        guard let w = window, let name = selectedName, let s = library.set(named: name) else { return }
        let alert = NSAlert()
        alert.messageText = "Delete the set “\(name)”?"
        alert.informativeText = "The list goes away. Its \(s.items.count) file\(s.items.count == 1 ? " stays in its folder" : "s stay in their folders"). Undo is here and in the menu bar for 30 seconds."
        alert.addButton(withTitle: "Delete Set").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: w) { [weak self] resp in
            MainActor.assumeIsolated {
                guard resp == .alertFirstButtonReturn, let self else { return }
                self.library.delete(name)
                self.selectedName = self.library.sets.first?.name
                self.reloadAll()
                self.status("Deleted set \(name) · files stay on disk")
            }
        }
    }

    @objc private func trashSelected() {
        guard let name = selectedName else { return }
        let n = FileSetActions.confirmTrash(selectedItems, from: name)
        guard n > 0 else { return }
        status("Moved \(n) to the Trash")
    }

    /// Right-click: the one set / items menu the palette shows too (`FileSetMenu`). On a set in the sidebar: the whole
    /// set; on rows: the chosen items (the clicked row joins the selection), or the whole set when all or none are chosen.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let name: String, all: [FileSetItem], chosen: [FileSetItem]
        if menu === setsTable.menu {
            let r = setsTable.clickedRow
            guard library.sets.indices.contains(r) else { return }
            name = library.sets[r].name
            all = library.sets[r].items
            chosen = []
        } else {
            guard let n = selectedName else { return }
            let r = itemsTable.clickedRow
            if r >= 0, !itemsTable.selectedRowIndexes.contains(r) { itemsTable.selectRowIndexes([r], byExtendingSelection: false) }
            name = n
            all = items
            chosen = selectedItems
        }
        let target = FileSetMenu.isWholeSet(all: all, chosen: chosen) ? all : chosen
        let built = FileSetActions.menu(set: name, all: all, chosen: chosen) { [weak self] cmd in
            guard let self else { return }
            switch cmd {
            case .copy:
                let c = FileSetActions.copyFiles(target)
                self.status("Copied \(c) \(FileSetMenu.noun(target, plural: c != 1).lowercased()): ⌘V where files are accepted")
            case .copyPaths:
                let c = FileSetActions.copyPaths(target); self.status("Copied \(c) path\(c == 1 ? "" : "s")")
            case .showInFinder: FileSetActions.reveal(target)
            case .upload: self.onUpload?(target, name)
            case .download: self.onDownload?(target)
            case .zipFlat, .zipFolders: self.selectedName = name; self.zip(target, layout: cmd == .zipFolders ? .folders : .flat)
            case .rename: self.beginRename(name)
            case .remove: self.removeSelected()
            case .trash: self.trashSelected()
            case .deleteSet: self.selectedName = name; self.deleteSet()
            }
        }
        for item in built.items { built.removeItem(item); menu.addItem(item) }
    }


    private func zip(_ chosen: [FileSetItem], layout: FileSetZip.Layout) {
        guard let name = selectedName, !chosen.isEmpty else { return }
        let dest = FileSetLibrary.zipDestination(for: name)
        status("Zipping \(chosen.count) \(FileSetMenu.noun(chosen, plural: chosen.count != 1).lowercased())…")
        Task { [weak self] in
            do {
                let skipped = try await FileSetLibrary.zip(chosen, layout: layout, to: dest)
                guard let self else { return }
                self.lastZip = dest
                let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
                let skip = skipped.isEmpty ? "" : " · left out \(skipped.count) (\(skipped.prefix(3).map(\.name).joined(separator: ", ")))"
                self.status("\(dest.lastPathComponent) \(size) in Downloads\(skip)")
                Log.info("sets", "zipped \(chosen.count - skipped.count) of \(chosen.count) from \(name) → \(dest.path) (\(layout.rawValue))")
            } catch {
                self?.status("Zip failed: \(error.localizedDescription)")
                Log.error("sets", "zip \(name): \(error.localizedDescription)")
            }
        }
    }

    @objc private func revealZip() {
        guard let z = lastZip else { return }
        NSWorkspace.shared.activateFileViewerSelecting([z])
    }

    // MARK: helpers

    private static func textCell(_ t: NSTableView, id: String, image: Bool = true) -> NSTableCellView {
        if let c = t.makeView(withIdentifier: .init(id), owner: nil) as? NSTableCellView { return c }
        let c = NSTableCellView()
        c.identifier = .init(id)
        let tf = NSTextField(labelWithString: "")
        tf.lineBreakMode = .byTruncatingMiddle
        tf.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(tf)
        c.textField = tf
        var cs = [tf.centerYAnchor.constraint(equalTo: c.centerYAnchor), tf.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -4)]
        if image {
            let iv = NSImageView()
            iv.translatesAutoresizingMaskIntoConstraints = false
            c.addSubview(iv)
            c.imageView = iv
            cs += [iv.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 4), iv.centerYAnchor.constraint(equalTo: c.centerYAnchor),
                   iv.widthAnchor.constraint(equalToConstant: 16), iv.heightAnchor.constraint(equalToConstant: 16),
                   tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 6)]
        } else {
            cs.append(tf.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 4))
        }
        NSLayoutConstraint.activate(cs)
        return c
    }

    private static func size(_ item: FileSetItem) -> String {
        guard item.host == nil else { return "server" }
        if item.isFolder { return "Folder" }
        guard let n = (try? FileManager.default.attributesOfItem(atPath: item.path)[.size]) as? NSNumber else { return "" }
        return ByteCountFormatter.string(fromByteCount: n.int64Value, countStyle: .file)
    }
}

/// The items table: its key presses go to the window first (⌫, ⌘Z, ⌃N/⌃P, Esc, ⏎), the rest are the table's own.
final class FileSetTableView: NSTableView {
    var keys: ((KeyStroke) -> Bool)?
    /// The first click on the window (while Outlook is in front) already selects or starts a drag.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func keyDown(with event: NSEvent) {
        if keys?(KeyStroke(event)) == true { return }
        super.keyDown(with: event)
    }
}

/// Name cell: the file's icon and name; a missing file is struck through with a ✕, animated in, and dimmed.
final class FileNameCell: NSTableCellView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let cross = NSImageView()
    private let strike = CAShapeLayer()
    private var missing = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for v in [icon, label, cross] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        label.lineBreakMode = .byTruncatingMiddle
        cross.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Missing")
        cross.contentTintColor = .systemRed
        cross.symbolConfiguration = .init(pointSize: 11, weight: .bold)
        cross.alphaValue = 0
        imageView = icon
        textField = label
        strike.strokeColor = NSColor.secondaryLabelColor.cgColor
        strike.lineWidth = 1.5
        strike.strokeEnd = 0
        layer?.addSublayer(strike)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18), icon.heightAnchor.constraint(equalToConstant: 18),
            cross.centerXAnchor.constraint(equalTo: icon.centerXAnchor), cross.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6), label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ item: FileSetItem, missing: Bool) {
        label.stringValue = item.name + (item.isFolder ? "/" : "")
        if item.host != nil {
            icon.image = NSImage(systemSymbolName: "server.rack", accessibilityDescription: "On a server")
            toolTip = "\(item.host!):\(item.path) · on a server: it can't be dragged from this Mac"
        } else {
            icon.image = missing ? NSWorkspace.shared.icon(for: .data) : NSWorkspace.shared.icon(forFile: item.path)
            toolTip = missing ? "\(item.path) · no longer there (moved or deleted); kept in the set in case it comes back" : item.path
        }
        setMissing(missing, animated: false)
    }

    /// Struck through + ✕ + dimmed when missing; animated when it changes while you look.
    func setMissing(_ m: Bool, animated: Bool) {
        missing = m
        setAccessibilityValue(m ? "missing" : nil)
        needsLayout = true
        layoutSubtreeIfNeeded()
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let a = CABasicAnimation(keyPath: "strokeEnd")
            a.fromValue = m ? 0 : 1
            a.toValue = m ? 1 : 0
            a.duration = 0.45
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            strike.add(a, forKey: "strike")
        }
        strike.strokeEnd = m ? 1 : 0
        CATransaction.commit()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = animated ? 0.45 : 0
            label.animator().alphaValue = m ? 0.5 : 1
            icon.animator().alphaValue = m ? 0.35 : 1
            cross.animator().alphaValue = m ? 1 : 0
        }
        label.textColor = m ? .secondaryLabelColor : .labelColor
    }

    override func layout() {
        super.layout()
        let f = label.frame
        let w = min(f.width, label.attributedStringValue.size().width)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: f.minX - 1, y: f.midY))
        p.addLine(to: CGPoint(x: f.minX + w + 1, y: f.midY))
        strike.path = p
        strike.frame = bounds
    }
}
