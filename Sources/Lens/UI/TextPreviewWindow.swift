import AppKit
import LensCore
import SwiftUI

// The lightweight text viewer: Open (⏎, double-click) on a text / code / log / Markdown / JSON / config file in Recent Files.
// A dark floating window with line numbers, a Vim cursor line (j k gg G ⌃D ⌃U, h l for wide lines), browser-style Find (/ ⌘F ⌃F, n N)
// and a double-Esc close. The pure rules (keys, cursor, Find, Esc timing, the 1 MB read) are `LensCore/TextViewerState.swift`.

/// One open file: its text, `TextViewerState`, the Find buckets and the Esc hint.
@MainActor
@Observable
final class TextPreviewModel {
    let path: String
    let name: String
    let folder: String
    private(set) var lines: [String]
    let text: String
    let truncationNote: String?
    private(set) var state: TextViewerState
    /// the matches of every line (`PreviewFind.buckets`), rebuilt when the query changes
    private(set) var buckets: [[(index: Int, range: Range<Int>)]] = []
    private(set) var hint = false
    var note: String?
    private(set) var findFocusTick = 0
    /// the window asked to close (set by an effect; the window watches it)
    var onClose: () -> Void = {}
    private var hintGeneration = 0

    init(path: String, loaded: TextViewerLoad.Loaded) {
        self.path = path
        name = (path as NSString).lastPathComponent
        folder = PathDisplay((path as NSString).deletingLastPathComponent, home: NSHomeDirectory()).full
        text = loaded.text
        lines = TextViewerState.lines(of: loaded.text).map(String.init)
        truncationNote = loaded.note
        state = TextViewerState(text: loaded.text)
    }

    var lineCount: Int { state.lineCount }
    var gutterDigits: Int { String(max(1, state.lineCount)).count }

    func setPageRows(_ n: Int) { if n > 0, n != state.pageRows { state.pageRows = n } }

    func press(_ key: TextViewerKey) {
        let effect = state.press(key, now: Date())
        switch effect {
        case .none: break
        case .close: onClose()
        case .openFind: findFocusTick += 1
        case .closeFind: break
        case .copyPath: copy(path, "Path copied")
        case .copyText: copy(text, "Text copied")
        }
        if key == .findNext || key == .findPrevious || key == .matchNext || key == .matchPrevious { note = nil }
        syncHint()
    }

    func setQuery(_ q: String) {
        state.setQuery(q)
        let lens = lines.map(\.count)
        buckets = state.find.isEmpty ? [] : state.find.buckets(segmentLengths: lens)
    }

    func bucket(_ line: Int) -> [(index: Int, range: Range<Int>)] { buckets.indices.contains(line) ? buckets[line] : [] }

    /// The first Esc shows the hint for 0.8 s.
    private func syncHint() {
        let show = state.hintVisible(now: Date())
        if show == hint, !show { return }
        hint = show
        hintGeneration += 1
        guard show else { return }
        let g = hintGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(TextViewerState.escWindow * 1000)))
            guard let self, self.hintGeneration == g else { return }
            self.hint = false
        }
    }

    private func copy(_ s: String, _ what: String) {
        TextIO.setClipboard(s)
        note = "\(what) ✓"
        Log.info("tool", "text-viewer: \(what.lowercased()): \(name)")
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.note == "\(what) ✓" else { return }
            self.note = nil
        }
    }
}

// MARK: window

/// `TextPreviewWindow.shared.show(path:)`: reads at most 1 MB, opens (or reuses) the window. False when the file is not text or cannot be read.
@MainActor
final class TextPreviewWindow: NSObject, NSWindowDelegate {
    static let shared = TextPreviewWindow()
    static let defaultSize = NSSize(width: 920, height: 680)
    static let minSize = NSSize(width: 520, height: 360)

    private(set) var model: TextPreviewModel?
    private var window: NSWindow?
    private var monitor: Any?

    var isVisible: Bool { window?.isVisible ?? false }

    @discardableResult
    func show(path: String, findQuery: String? = nil) -> Bool {
        guard let loaded = Self.read(path) else { Log.info("tool", "text-viewer: not text, not opened: \(path)"); return false }
        let m = TextPreviewModel(path: path, loaded: loaded)
        m.onClose = { [weak self] in self?.close() }
        if let q = findQuery, !q.isEmpty { m.press(.openFind); m.setQuery(q) }
        model = m
        let w = window ?? build()
        window = w
        w.contentView = NSHostingView(rootView: TextPreviewRoot(model: m))
        w.title = m.name
        if !w.isVisible { w.setContentSize(Self.defaultSize); w.center() }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        installMonitor()
        Log.info("tool", "text-viewer: opened \(m.name), \(m.lineCount) lines\(m.truncationNote.map { ", \($0)" } ?? "")")
        return true
    }

    func close() { window?.close() }

    /// The first `TextViewerLoad.capBytes` of the file as text; nil when it is not text (or unreadable).
    static func read(_ path: String) -> TextViewerLoad.Loaded? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let total = ((try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.int64Value ?? 0
        let data = (try? h.read(upToCount: TextViewerLoad.capBytes + 1)) ?? Data()
        return TextViewerLoad.load(head: data, total: max(total, Int64(data.count)))
    }

    private func build() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: Self.defaultSize),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.appearance = NSAppearance(named: .darkAqua)   // dark on any page, never glass
        w.backgroundColor = LensInk.nsColor(ThemeStore.current.background)
        w.isReleasedWhenClosed = false
        w.minSize = Self.minSize
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.delegate = self
        return w
    }

    func windowWillClose(_ notification: Notification) {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        Log.info("tool", "text-viewer: closed \(model?.name ?? "")")
    }

    private func installMonitor() {
        if monitor != nil { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let key = KeyStroke(e)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, let w = self.window, w.isKeyWindow, let m = self.model else { return false }
                guard let intent = TextViewerKey.intent(key, findOpen: m.state.findOpen) else { return false }
                m.press(intent)
                if intent == .closeFindBar || intent == .escape { w.makeFirstResponder(w.contentView) }   // the Find box lets go: j k work again
                return true
            }
            return consumed ? nil : e
        }
    }
}

// MARK: views

struct TextPreviewRoot: View {
    let model: TextPreviewModel

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.state.findOpen { TextFindBar(model: model) }
            TextLinesView(model: model)
            statusStrip
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(LensInk.text)
        .tint(LensInk.accent)
        .environment(\.colorScheme, .dark)
        .background(LensInk.background)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: model.path)).resizable().frame(width: 18, height: 18)
            Text(model.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            Text(model.folder).font(.system(size: 11.5)).foregroundStyle(LensInk.dim).lineLimit(1).truncationMode(.head)
                .layoutPriority(-1)
            Text("\(model.lineCount) \(model.lineCount == 1 ? "line" : "lines")").font(.system(size: 10.5, weight: .medium)).foregroundStyle(LensInk.dim)
                .padding(.horizontal, 7).padding(.vertical, 2).background(Color.white.opacity(0.08), in: Capsule()).fixedSize()
            Spacer(minLength: 8)
            if let n = model.note { Text(n).font(.system(size: 12)).foregroundStyle(LensInk.success).lineLimit(1).fixedSize() }
            chip("Copy Path", "⌃C", symbol: "link") { model.press(.copyPath) }
            chip("Copy Text", "⌘⇧C", symbol: "doc.on.doc") { model.press(.copyText) }
            openWithMenu
            chip("Find", "⌘F", symbol: "magnifyingglass") { model.press(.openFind) }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(LensInk.header.opacity(0.55))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }

    private var openWithMenu: some View {
        let url = URL(fileURLWithPath: model.path)
        return Menu {
            ForEach(OpenWith.apps(for: [url]), id: \.path) { a in
                Button { OpenWith.open([url], with: a.path) } label: {
                    Text("\(a.name)\(a.isDefault ? " (default)" : "")")
                    Image(nsImage: OpenWith.icon(a.path))
                }
            }
            Divider()
            Button("Other…") { OpenWith.chooseOther(for: [url]) }
        } label: {
            chipLabel("Open With…", nil, symbol: "square.and.arrow.up.on.square")
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().focusable(false).focusEffectDisabled()
        .accessibilityLabel("Open With…")
    }

    private func chip(_ title: String, _ key: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(title, key, symbol: symbol) }
            .buttonStyle(.plain).focusable(false).focusEffectDisabled().accessibilityLabel("\(title) (\(key))")
    }

    private func chipLabel(_ title: String, _ key: String?, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11))
            Text(title).font(.system(size: 12, weight: .medium))
            if let key { Keycaps(key) }
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }

    /// `Ln 12 / 340` + the Esc hint on the left, the keys on the right.
    private var statusStrip: some View {
        HStack(spacing: 10) {
            Text(model.state.position).font(.system(size: 11, design: .monospaced)).foregroundStyle(LensInk.dim)
            if model.hint {
                Text(TextViewerState.hint).font(.system(size: 11, weight: .medium)).foregroundStyle(LensInk.warning)
                    .transition(.opacity)
            }
            if let t = model.truncationNote { Text(t).font(.system(size: 11)).foregroundStyle(LensInk.warning).lineLimit(1) }
            Spacer()
            Text("j/k Move   gg/G Top/End   / Find   Esc×2 Close").font(.system(size: 11)).foregroundStyle(LensInk.dim.opacity(0.8)).lineLimit(1)
        }
        .animation(.easeOut(duration: 0.2), value: model.hint)
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(LensInk.header.opacity(0.55))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }
}

/// Browser-style Find bar: field, `1 / N`, ‹ ›, ×. ⏎ / ⇧⏎ / Esc come from `TextViewerKey`.
struct TextFindBar: View {
    let model: TextPreviewModel

    var body: some View {
        let find = model.state.find
        let none = !find.query.isEmpty && find.count == 0
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(LensInk.dim)
            FindField(text: Binding(get: { model.state.find.query }, set: { model.setQuery($0) }), focusTick: model.findFocusTick,
                      placeholder: "Find in \(model.name)")
                .frame(height: 20)
            Text(find.counter).font(.system(size: 11, design: .monospaced)).foregroundStyle(none ? LensInk.danger : LensInk.dim).lineLimit(1).fixedSize()
            barButton("chevron.left", "Previous match (⇧⏎)") { model.press(.findPrevious) }.disabled(find.count == 0)
            barButton("chevron.right", "Next match (⏎)") { model.press(.findNext) }.disabled(find.count == 0)
            barButton("xmark", "Close Find (Esc)") { model.press(.closeFindBar) }
        }
        .padding(.horizontal, 14).padding(.vertical, 5)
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

/// The text: line numbers, the cursor line, every match (subtle blue) with the current one gold, 2-D scrolling driven by the keys.
/// Rows have one fixed height, so scrolling to a line is plain arithmetic (`ScrollPosition`), also for `h` / `l`.
struct TextLinesView: View {
    let model: TextPreviewModel
    @State private var position = ScrollPosition()
    @State private var visible = CGRect.zero

    static let rowHeight: CGFloat = 19
    private static let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private static let charWidth: CGFloat = ceil(("0" as NSString).size(withAttributes: [.font: font]).width * 100) / 100

    var body: some View {
        let digits = max(model.gutterDigits, 2)
        let gutter = CGFloat(digits) * Self.charWidth + 22
        let width = gutter + CGFloat(model.state.longestLine + 2) * Self.charWidth
        let find = model.state.find
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(model.lines.indices, id: \.self) { i in
                    row(i, gutter: gutter, active: find.currentLine == i && !find.isEmpty, width: width)
                }
            }
            .frame(minWidth: width, alignment: .topLeading)
            .textSelection(.enabled)
            .padding(.vertical, 6)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGRect.self) { CGRect(origin: $0.contentOffset, size: $0.containerSize) } action: { _, new in
            visible = new
            model.setPageRows(Int(new.height / Self.rowHeight))
        }
        .onChange(of: model.state.line) { _, line in reveal(line) }
        .onChange(of: model.state.column) { _, c in
            withAnimation(.easeOut(duration: 0.12)) { position.scrollTo(x: CGFloat(c) * Self.charWidth) }
        }
        .accessibilityLabel("Text of \(model.name)")
    }

    private func row(_ i: Int, gutter: CGFloat, active: Bool, width: CGFloat) -> some View {
        let isCursor = model.state.line == i
        let raw = model.lines[i]
        let shown = raw.count > TextViewerState.renderCap ? String(raw.prefix(TextViewerState.renderCap)) + "…" : raw
        let attr = FindPaint.apply(AttributedString(shown), model.bucket(i), active: model.state.find.current)
        return HStack(spacing: 0) {
            Text("\(i + 1)").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(isCursor ? LensInk.text.opacity(0.85) : LensInk.dim.opacity(0.5))
                .frame(width: gutter - 10, alignment: .trailing).padding(.trailing, 10).textSelection(.disabled)
            Text(attr.characters.isEmpty ? AttributedString(" ") : attr)
                .font(.system(size: 12.5, design: .monospaced)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
        .frame(width: width, height: Self.rowHeight, alignment: .leading)
        .background(isCursor ? LensInk.accent.opacity(0.14) : .clear)
        .overlay(alignment: .leading) { if isCursor { Rectangle().fill(LensInk.accent).frame(width: 2) } }
        .id(i)
    }

    /// Keeps the cursor line in view: a minimal scroll for a step, centred for a jump (gg, G, a match).
    private func reveal(_ line: Int) {
        let h = visible.height
        guard h > 0 else { return }
        let top = CGFloat(line) * Self.rowHeight + 6, bottom = top + Self.rowHeight
        let margin = Self.rowHeight * 2
        let target: CGFloat?
        if top < visible.minY - h || bottom > visible.maxY + h { target = top - h / 2 + Self.rowHeight / 2 }       // a jump
        else if top < visible.minY + margin { target = top - margin }
        else if bottom > visible.maxY - margin { target = bottom + margin - h }
        else { target = nil }
        guard let t = target else { return }
        withAnimation(.easeOut(duration: 0.14)) { position.scrollTo(y: max(0, t)) }
    }
}
