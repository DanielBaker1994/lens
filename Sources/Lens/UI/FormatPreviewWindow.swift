import AppKit
import LensCore
import SwiftUI

// Format Text's rendered preview, shared by the palette step (`PasteToolsView`) and the expanded demo window below:
// the result with browser-style Find highlights (⌘F / ⌃F), the inline Save bar (⌘S) and `FormatPreviewWindow` (Expand).
// The pure rules are `LensCore/PreviewFind.swift` (matches, counter, keys, default file name).

/// What the preview shows, frozen: the palette step takes one from its `ToolSession`, the window keeps its own.
struct FormatSnapshot: Equatable {
    var mode: FormatTextMode
    var rawText = ""
    var formatted: String?
    var error: String?
    var grepOut = ""
    var sqlOut = ""
    var tsOut = ""
    var table = TextTable.Table.empty
    var saveDir = FileFast.datedDir(root: FileFast.downloadsRoot)

    /// what copies and saves
    var output: String {
        switch mode {
        case .prettyPrint: formatted ?? rawText
        case .table: TextTable.markdown(table)
        case .toGrep: grepOut
        case .toSQL: sqlOut
        case .timestamp: tsOut
        }
    }
    var isEmpty: Bool { rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || output.isEmpty }

    /// the table cells as drawn (header, then the first 60 rows): the table's find text is these joined by newlines
    var cells: [String] { table.header + table.rows.prefix(60).flatMap { $0 } }
    /// the text Find searches: exactly what the pane shows
    var searchText: String {
        switch mode {
        case .prettyPrint: error == nil ? (formatted ?? "").replacingOccurrences(of: "\r\n", with: "\n") : ""
        case .table: cells.joined(separator: "\n")
        case .toGrep: grepOut
        case .toSQL: sqlOut
        case .timestamp: tsOut
        }
    }
}

/// Find + Save state of one preview (the palette step's, or the expanded window's own).
@MainActor
@Observable
final class FormatPreviewState {
    struct SaveBar: Equatable { var defaultName: String; var text: String; var error: String? }

    var snapshot: FormatSnapshot
    var findOpen = false
    var findQuery = "" { didSet { if findQuery != oldValue { findCurrent = 0 } } }
    var findCurrent = 0
    /// bumped to (re)focus and select the Find box (⌘F again)
    var findFocusTick = 0
    var saveBar: SaveBar?
    var note: String?
    var noteIsError = false

    init(snapshot: FormatSnapshot = FormatSnapshot(mode: .prettyPrint)) { self.snapshot = snapshot }

    func find(in snap: FormatSnapshot) -> PreviewFind {
        var f = PreviewFind(text: snap.searchText, query: findOpen ? findQuery : "")
        f.select(findCurrent)
        return f
    }

    /// A bar of this preview has the keyboard (so the result box does not).
    var barOpen: Bool { findOpen || saveBar != nil }

    // MARK: find

    func openFind() {
        saveBar = nil
        findOpen = true
        findFocusTick += 1
    }
    func closeFind() { findOpen = false }
    func step(_ delta: Int) {
        var f = find(in: snapshot)
        if delta > 0 { f.next() } else { f.previous() }
        findCurrent = f.current
    }

    // MARK: save

    func openSave() {
        guard !snapshot.isEmpty else { note = "Nothing to save: the box is empty"; noteIsError = true; return }
        findOpen = false
        let name = FormatSaveName.defaultName(mode: snapshot.mode, contents: snapshot.output)
        saveBar = SaveBar(defaultName: name, text: name, error: nil)
        note = nil
    }
    func cancelSave() { saveBar = nil }

    /// ⏎ / ⌘S on the Save bar: write the file, copy its path, tell Recent. An error stays on the bar, with the typed name.
    @discardableResult
    func confirmSave() -> String? {
        guard let bar = saveBar else { return nil }
        guard case .ok(let name) = FormatSaveName.resolve(typed: bar.text, default: bar.defaultName) else {
            if case .invalid(let why) = FormatSaveName.resolve(typed: bar.text, default: bar.defaultName) { saveBar?.error = why }
            return nil
        }
        let dir = (snapshot.saveDir as NSString).expandingTildeInPath
        let path = (dir == "/" ? "" : dir) + "/" + name
        if FileManager.default.fileExists(atPath: path) { saveBar?.error = "“\(name)” already exists: type another name"; return nil }
        do {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try Data(snapshot.output.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch { saveBar?.error = "Couldn't save: \(error.localizedDescription)"; return nil }
        TextIO.setClipboard(path)
        NotificationCenter.default.post(name: .lensRecentAdd, object: nil, userInfo: ["path": path, "why": "filefast"])
        Log.info("tool", "format-text: saved \(path)")
        saveBar = nil
        note = "Saved \(name) · path copied"
        noteIsError = false
        return path
    }

    /// one key of `FormatPreviewKey`
    func run(_ key: FormatPreviewKey) {
        switch key {
        case .openFind: openFind()
        case .closeFind: closeFind()
        case .findNext: step(1)
        case .findPrevious: step(-1)
        case .openSave: openSave()
        case .cancelSave: cancelSave()
        case .confirmSave: confirmSave()
        }
    }
}

// MARK: the rendered result

/// The preview pane: the result (JSON / XML, grep, SQL, table) with every Find match highlighted and the current one scrolled into view.
/// Without Find it is the plain selectable text it always was. `onExpand` (the palette's) adds the Expand chip at the top right.
struct FormatResultView: View {
    let snapshot: FormatSnapshot
    let state: FormatPreviewState
    var fontSize: CGFloat = 12
    var onExpand: (() -> Void)?

    var body: some View {
        let find = state.find(in: snapshot)
        VStack(spacing: 0) {
            if state.findOpen { FormatFindBar(state: state, find: find, onExpand: onExpand) }
            content(find)
        }
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.08)))
        .overlay(alignment: .topTrailing) {
            if !state.findOpen, let onExpand { ExpandChip(action: onExpand).padding(6) }
        }
    }

    @ViewBuilder private func content(_ find: PreviewFind) -> some View {
        switch snapshot.mode {
        case .prettyPrint:
            if let err = snapshot.error {
                Text(err).font(.system(size: fontSize)).foregroundStyle(.orange).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if let f = snapshot.formatted {
                if state.findOpen {
                    FormatFindLines(text: snapshot.searchText, base: PasteToolsView.highlighted(snapshot.searchText), find: find, fontSize: fontSize, wrap: false)
                } else {
                    TopLeadingScroll(axes: [.vertical, .horizontal]) {
                        Text(PasteToolsView.highlighted(f)).font(.system(size: fontSize, design: .monospaced)).textSelection(.enabled)
                            .padding(8).padding(.trailing, onExpand == nil ? 0 : 26)
                    }
                }
            } else { placeholder("Formatted preview") }
        case .toGrep: list(snapshot.grepOut, empty: "grep -E pattern", find)
        case .toSQL: list(snapshot.sqlOut, empty: "IN (…) list", find)
        case .timestamp: list(snapshot.tsOut, empty: "BETWEEN TO_TIMESTAMP(…) ± INTERVAL", find)
        case .table: FormatFindTable(snapshot: snapshot, find: find, fontSize: fontSize, onExpand: onExpand)
        }
    }

    @ViewBuilder private func list(_ out: String, empty: String, _ find: PreviewFind) -> some View {
        if out.isEmpty { placeholder(empty) }
        else if state.findOpen { FormatFindLines(text: out, base: nil, find: find, fontSize: fontSize, wrap: true) }
        else {
            TopLeadingScroll(axes: .vertical) {
                Text(out).font(.system(size: fontSize, design: .monospaced)).textSelection(.enabled)
                    .padding(8).padding(.trailing, onExpand == nil ? 0 : 26)
            }
        }
    }

    private func placeholder(_ s: String) -> some View {
        Text(s).foregroundStyle(LensInk.dim).font(.system(size: 13)).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Subtle accent on every match, the current one bright.
enum FindPaint {
    static func apply(_ base: AttributedString, _ matches: [(index: Int, range: Range<Int>)], active: Int) -> AttributedString {
        guard !matches.isEmpty else { return base }
        var out = base
        for (i, r) in matches {
            guard r.upperBound <= out.characters.count else { continue }
            let lo = out.characters.index(out.startIndex, offsetBy: r.lowerBound), hi = out.characters.index(lo, offsetBy: r.count)
            out[lo..<hi].backgroundColor = i == active ? LensInk.warning : LensInk.accent.opacity(0.32)
            if i == active { out[lo..<hi].foregroundColor = LensInk.header }
        }
        return out
    }
}

/// A scroll view whose content starts top-left when it is smaller than the pane (a 2-D ScrollView would centre it).
struct TopLeadingScroll<Content: View>: View {
    let axes: Axis.Set
    @ViewBuilder let content: () -> Content
    var body: some View {
        GeometryReader { g in
            ScrollView(axes) {
                content().frame(minWidth: g.size.width, minHeight: g.size.height, alignment: .topLeading)
            }
        }
    }
}

/// JSON / XML / grep / SQL as lines, so the current match's line can be scrolled to.
private struct FormatFindLines: View {
    let text: String
    let base: AttributedString?
    let find: PreviewFind
    let fontSize: CGFloat
    let wrap: Bool

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let lens = lines.map(\.count)
        let buckets = find.buckets(segmentLengths: lens)
        let slices = Self.slices(base, lens)
        ScrollViewReader { proxy in
            TopLeadingScroll(axes: wrap ? [.vertical] : [.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines.indices, id: \.self) { i in
                        let attr = FindPaint.apply(slices?[i] ?? AttributedString(String(lines[i])), buckets[i], active: find.current)
                        Text(attr.characters.isEmpty ? AttributedString(" ") : attr)
                            .font(.system(size: fontSize, design: .monospaced))
                            .lineLimit(wrap ? nil : 1).fixedSize(horizontal: !wrap, vertical: true)
                            .frame(maxWidth: wrap ? .infinity : nil, alignment: .leading)
                            .id(i)
                    }
                }
                .padding(8)
            }
            .task(id: "\(find.current)|\(find.query)|\(find.count)") {
                if let line = find.currentLine { proxy.scrollTo(line, anchor: .center) }
            }
        }
    }

    /// the syntax-coloured text cut into its lines
    static func slices(_ attr: AttributedString?, _ lens: [Int]) -> [AttributedString]? {
        guard let attr else { return nil }
        var out: [AttributedString] = [], idx = attr.startIndex
        for n in lens {
            let end = attr.characters.index(idx, offsetBy: n, limitedBy: attr.endIndex) ?? attr.endIndex
            out.append(AttributedString(attr[idx..<end]))
            idx = attr.characters.index(end, offsetBy: 1, limitedBy: attr.endIndex) ?? attr.endIndex
        }
        return out
    }
}

/// Table mode: the grid, matches highlighted per cell, the current one's row scrolled into view.
private struct FormatFindTable: View {
    let snapshot: FormatSnapshot
    let find: PreviewFind
    let fontSize: CGFloat
    let onExpand: (() -> Void)?

    var body: some View {
        let t = snapshot.table
        if t.isEmpty {
            Text("Table preview").foregroundStyle(LensInk.dim).font(.system(size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let num = t.numericColumns
            let cells = snapshot.cells
            let buckets = find.buckets(segmentLengths: cells.map(\.count))
            let rows = Array(t.rows.prefix(60))
            let rowOf = Self.rowOfCell(header: t.header.count, rows: rows)
            ScrollViewReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                        GridRow { ForEach(Array(t.header.enumerated()), id: \.offset) { i, h in cell(h, buckets[i], bold: true, right: num[i], id: i == 0 ? "row-0" : "cell-0-\(i)") } }
                        ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                            let first = t.header.count + rows[..<r].reduce(0) { $0 + $1.count }
                            GridRow { ForEach(Array(row.enumerated()), id: \.offset) { i, c in
                                cell(c, buckets[first + i], bold: false, right: i < num.count && num[i], id: i == 0 ? "row-\(r + 1)" : "cell-\(r + 1)-\(i)")
                            } }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.trailing, onExpand == nil ? 0 : 26)
                }
                .task(id: "\(find.current)|\(find.query)|\(find.count)") {
                    // the current match's cell → its row
                    if let r = find.currentRange {
                        let off = find.text.distance(from: find.text.startIndex, to: r.lowerBound)
                        var start = 0
                        for (c, s) in cells.enumerated() {
                            if off <= start + s.count { proxy.scrollTo("row-\(rowOf[c])", anchor: .center); break }
                            start += s.count + 1
                        }
                    }
                }
            }
        }
    }

    /// row number (0 = header) of every flat cell
    static func rowOfCell(header: Int, rows: [[String]]) -> [Int] {
        Array(repeating: 0, count: header) + rows.enumerated().flatMap { r, row in Array(repeating: r + 1, count: row.count) }
    }

    private func cell(_ s: String, _ matches: [(index: Int, range: Range<Int>)], bold: Bool, right: Bool, id: String) -> some View {
        Text(FindPaint.apply(AttributedString(s), matches, active: find.current))
            .font(.system(size: fontSize, weight: bold ? .semibold : .regular)).lineLimit(2)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .frame(minWidth: 70, alignment: right ? .trailing : .leading)
            .background(bold ? Color.primary.opacity(0.07) : .clear)
            .overlay(Rectangle().stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
            .id(id)
    }
}

// MARK: bars

/// The subtle top-right chip that opens the big window.
struct ExpandChip: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(LensInk.dim).frame(width: 22, height: 20)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).focusEffectDisabled()
        .help("Expand Preview: a bigger window to demo").accessibilityLabel("Expand Preview")
    }
}

/// Browser-style Find bar: live `1 / 5`, ‹ ›, ×. ⏎ / ⇧⏎ / ⌘G / ⌘⇧G / Esc come from `FormatPreviewKey`.
struct FormatFindBar: View {
    let state: FormatPreviewState
    let find: PreviewFind
    var onExpand: (() -> Void)?

    var body: some View {
        let none = !find.query.isEmpty && find.count == 0
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(LensInk.dim)
            FindField(text: Binding(get: { state.findQuery }, set: { state.findQuery = $0 }), focusTick: state.findFocusTick)
                .frame(height: 20)
            Text(find.counter).font(.system(size: 11, design: .monospaced)).foregroundStyle(none ? LensInk.danger : LensInk.dim).lineLimit(1).fixedSize()
            barButton("chevron.left", "Previous match (⇧⏎)") { state.step(-1) }.disabled(find.count == 0)
            barButton("chevron.right", "Next match (⏎)") { state.step(1) }.disabled(find.count == 0)
            barButton("xmark", "Close Find (Esc)") { state.closeFind() }
            if let onExpand { ExpandChip(action: onExpand) }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(LensInk.header.opacity(0.85))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }

    private func barButton(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).focusEffectDisabled().foregroundStyle(LensInk.dim)
        .help(help).accessibilityLabel(help)
    }
}

/// The Find box: an NSTextField that takes the keyboard when the bar opens (and again on ⌘F), with its text selected.
struct FindField: NSViewRepresentable {
    @Binding var text: String
    let focusTick: Int
    var placeholder = "Find in preview"

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(string: text)
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = .systemFont(ofSize: 12.5)
        f.placeholderString = placeholder
        f.textColor = NSColor(LensInk.text)
        f.delegate = context.coordinator
        f.setAccessibilityLabel(placeholder)
        context.coordinator.focus(f)
        return f
    }
    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.parent = self
        if f.stringValue != text, f.currentEditor() == nil { f.stringValue = text }
        if context.coordinator.tick != focusTick { context.coordinator.focus(f) }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: FindField
        var tick: Int
        init(_ p: FindField) { parent = p; tick = p.focusTick }
        func controlTextDidChange(_ n: Notification) { if let f = n.object as? NSTextField { parent.text = f.stringValue } }
        func focus(_ f: NSTextField) {
            tick = parent.focusTick
            for ms in [0, 80, 250] {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(ms)) { [weak f] in
                    guard let f, let w = f.window, w.firstResponder !== f.currentEditor() || ms == 0 else { return }
                    w.makeFirstResponder(f)
                    f.currentEditor()?.selectedRange = NSRange(location: 0, length: (f.stringValue as NSString).length)
                }
            }
        }
    }
}

/// The inline Save bar (like Recent's Rename bar): the default name with its stem selected, `Saves to ~/…` beside it;
/// ⏎ saves, a typed name overrides, Esc cancels (keys: `FormatPreviewKey`).
struct FormatSaveBar: View {
    let state: FormatPreviewState
    let bar: FormatPreviewState.SaveBar

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.down").font(.system(size: 12)).foregroundStyle(LensInk.accent)
                RenameField(initial: bar.text, stem: RecentRename.stemRange(bar.text), label: "File name") { state.saveBar?.text = $0; state.saveBar?.error = nil }
                    .frame(height: 24)
                Text("Saves to \(FormatSaveName.tilde((state.snapshot.saveDir as NSString).expandingTildeInPath))")
                    .font(.system(size: 12)).foregroundStyle(LensInk.dim).lineLimit(1).truncationMode(.middle).frame(maxWidth: 320, alignment: .trailing).help(state.snapshot.saveDir)
            }
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(bar.error == nil ? LensInk.accent.opacity(0.6) : Color.orange, lineWidth: 1))
            Text(bar.error ?? "⏎ Save with this name · type another to override · Esc Cancel")
                .font(.system(size: 11.5)).foregroundStyle(bar.error == nil ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(Color.orange)).lineLimit(1)
        }
    }
}

// MARK: the expanded window

/// Expand Preview: the rendered result in its own big dark window (1040 × 720, resizable) to demo to someone.
/// Find (⌘F / ⌃F, ⏎ ⇧⏎), Copy (⌃C), Save (⌘S, the same name bar), Esc closes. It keeps a snapshot: the palette may close.
/// Usage: `FormatPreviewWindow.shared.show(snapshot: session.snapshot, findQuery: "id")`
@MainActor
final class FormatPreviewWindow: NSObject, NSWindowDelegate {
    static let shared = FormatPreviewWindow()
    static let defaultSize = NSSize(width: 1040, height: 720)

    private(set) var state = FormatPreviewState()
    private var window: NSWindow?
    private var monitor: Any?
    private var copyTask: Task<Void, Never>?

    var isVisible: Bool { window?.isVisible ?? false }

    func show(snapshot: FormatSnapshot, findQuery: String = "", findOpen: Bool = false) {
        state = FormatPreviewState(snapshot: snapshot)
        state.findQuery = findQuery
        if findOpen { state.openFind() }
        let w = window ?? build()
        window = w
        w.contentView = NSHostingView(rootView: FormatPreviewRoot(state: state, copy: { [weak self] in self?.copyResult() }, close: { [weak self] in self?.close() }))
        if !w.isVisible { w.setContentSize(Self.defaultSize); w.center() }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        installMonitor()
        Log.info("tool", "format-preview: opened \(snapshot.mode.rawValue), \(snapshot.output.count) chars")
    }

    func close() { window?.close() }

    private func build() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: Self.defaultSize),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "Format Preview"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.appearance = NSAppearance(named: .darkAqua)   // Bansho card: dark on any page, never glass
        w.backgroundColor = LensInk.nsColor(ThemeStore.current.background)
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 560, height: 360)
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.delegate = self
        return w
    }

    func windowWillClose(_ notification: Notification) {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        copyTask?.cancel()
        Log.info("tool", "format-preview: closed")
    }

    private func installMonitor() {
        if monitor != nil { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let key = KeyStroke(e)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, let w = self.window, w.isKeyWindow else { return false }
                return self.handle(key)
            }
            return consumed ? nil : e
        }
    }

    /// Esc closes the Find / Save bar first, the window next.
    private func handle(_ k: KeyStroke) -> Bool {
        if let intent = FormatPreviewKey.intent(k, findOpen: state.findOpen, saveOpen: state.saveBar != nil) {
            state.run(intent)
            if intent == .confirmSave, let note = state.note { Log.info("tool", "format-preview: \(note)") }
            return true
        }
        if NavigationKey.classify(k) == .escape || (k.cmdOnly && NavigationKey.key(k, "w", 13)) { close(); return true }
        if k.ctrlOnly && NavigationKey.key(k, "c", 8, control: "\u{03}") { copyResult(); return true }
        return false
    }

    func copyResult() {
        guard !state.snapshot.isEmpty else { state.note = "Nothing to copy: the box is empty"; state.noteIsError = true; return }
        TextIO.setClipboard(state.snapshot.output)
        state.note = "Copied ✓"
        state.noteIsError = false
        Log.info("tool", "format-preview: copied \(state.snapshot.output.count) chars")
        copyTask?.cancel()
        copyTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.state.note == "Copied ✓" else { return }
            self.state.note = nil
        }
    }
}

/// The window's content: header (mode badge, Copy, Save, Esc), the Save bar, then the result at demo size.
struct FormatPreviewRoot: View {
    let state: FormatPreviewState
    let copy: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            header
            if let bar = state.saveBar { FormatSaveBar(state: state, bar: bar) }
            FormatResultView(snapshot: state.snapshot, state: state, fontSize: 15)
        }
        .padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 34)   // the transparent title bar's height
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(LensInk.text)
        .tint(LensInk.accent)
        .environment(\.colorScheme, .dark)
        .background(LensInk.background)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(state.snapshot.mode.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(LensInk.onPill)
                .padding(.horizontal, 11).padding(.vertical, 4).lensPill(true)
            Text(state.snapshot.mode == .prettyPrint && state.snapshot.error == nil ? PrettyPrint.ext(state.snapshot.output).uppercased() : "")
                .font(.system(size: 11)).foregroundStyle(LensInk.dim)
            Spacer()
            if let n = state.note {
                Text(n).font(.system(size: 12)).foregroundStyle(state.noteIsError ? LensInk.warning : LensInk.success).lineLimit(1)
            }
            headerButton("Copy", "⌃C", symbol: "doc.on.doc", action: copy)
            headerButton("Save", "⌘S", symbol: "square.and.arrow.down") { state.openSave() }
            headerButton("Find", "⌘F", symbol: "magnifyingglass") { state.openFind() }
            Button(action: close) {
                HStack(spacing: 4) { Keycaps("Esc"); Text("Close").font(.system(size: 11)).foregroundStyle(LensInk.dim) }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false).focusEffectDisabled().accessibilityLabel("Close preview")
        }
    }

    private func headerButton(_ title: String, _ key: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11))
                Text(title).font(.system(size: 12, weight: .medium))
                Keycaps(key)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).focusEffectDisabled().accessibilityLabel("\(title) (\(key))")
    }
}
