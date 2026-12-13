import AppKit
import SwiftUI
import LensCore

/// The Recent tabs' state (Recent Files, Recent Screenshots): what is marked, the line under the header, and the two callbacks LensApp fills in (⏎ and the
/// row menu). The list itself is `RecentService.shared.entries` filtered by the palette's query (`PaletteModel.recentRows`).
/// Usage: `model.recent.marks`, `model.recentRows`, `model.recentTargets`.
@MainActor @Observable
final class RecentPillState {
    static let width: CGFloat = 800
    static let rowHeight: CGFloat = 44
    static let shotRowHeight: CGFloat = 60

    /// Marked rows, by path (they survive filtering and a changing list).
    var marks: Set<String> = []
    /// Bumped when the watcher reports a change (the view re-reads the list).
    var tick = 0
    /// What the last action did, in the header line ("Copied 2 files").
    var note: String?
    /// ⌘F: what Spotlight found for `foundQuery` (merged into the rows while the filter is still that text)
    var found: [RecentEntry]?
    var foundQuery = ""

    /// ⌘R: the inline rename bar (nil = not renaming). `text` is the box, `error` what the last ⏎ refused (the box keeps the text).
    var rename: Rename?
    struct Rename { var path: String; var text: String; var error: String? }

    @ObservationIgnored var enter: () -> Void = {}
    @ObservationIgnored var menu: () -> NSMenu? = { nil }

    func reset() { rename = nil; marks = []; note = nil; found = nil; foundQuery = "" }
}

extension PaletteModel {
    /// A Recent tab is showing its own list (the list step, not from the drawer).
    var showsRecentList: Bool {
        if case .list = mode { return pills.current.isFileList && !fromDrawer }
        return false
    }

    /// Recent Screenshots: the same list over the screenshot history folder, with thumbnails (`ShotList`).
    var showsShots: Bool { showsRecentList && pills.current == .screenshots }
    var listRowHeight: CGFloat { pills.current == .screenshots ? RecentPillState.shotRowHeight : RecentPillState.rowHeight }

    /// Rows the cursor can reach: the Recent list, or the action list.
    var listCount: Int { showsRecentList ? recentRows.count : items.count }

    var recentRows: [RecentList.Row] {
        _ = recent.tick
        if pills.current == .screenshots { return ShotList.rows(shotFiles, query: query, now: Date()) }
        let found = recent.foundQuery == query ? recent.found : nil
        return RecentList.rows(RecentService.shared.entries, query: query, now: Date(), found: found, offerSearch: true)
    }

    var shotFiles: [ShotList.File] { ShotsService.shared.files(config: config) }

    /// Marked rows, else the one under the cursor.
    var recentTargets: [RecentList.Row] { RecentList.targets(recentRows, marked: recent.marks, cursor: selected) }

    /// What ⏎ does in the app in front (the footer verb).
    var recentEnter: RecentEnter { RecentEnter.resolve(bundleID: ctx.bundleID, url: ctx.url) }

    /// ⏎ on exactly one picture opens the floating preview (lens-shot's popup), never the Preview app; the footer says so.
    var recentOpensPreview: Bool {
        guard ShotHelperService.shared.usable else { return false }
        let t = recentTargets
        return t.count == 1 && RecentList.opensPreview(targets: 1, isImage: LensApp.isImageFile(t[0].path))
    }

    /// The footer verb of ⏎: Preview on one picture, else what the app in front needs.
    var recentEnterVerb: String { recentOpensPreview ? "Preview" : recentEnter.verb }

    /// Marks that ⏎ and the row menu act on: the marked rows the filter shows (`RecentList.targets` ignores the others).
    var markedShown: Int { recentRows.filter { !$0.isSearch && recent.marks.contains($0.id) }.count }
    /// Marked rows the current filter hides (they stay marked, but nothing acts on them until the filter shows them).
    var markedHidden: Int { max(0, recent.marks.count - markedShown) }

    func recentFooter(esc: String) -> String {
        let n = markedShown
        if recent.rename != nil { return "⏎ Rename   Esc Cancel" }
        let typed = !query.isEmpty && listFocus == .filter
        if pills.current == .screenshots { return ShotList.footer(marked: n, verb: recentEnterVerb, esc: esc, filterTyped: typed) }
        return RecentList.filesFooter(marked: n, verb: recentEnterVerb, filterTyped: typed, onePicture: recentOpensPreview, inTerminal: inTerminal, esc: esc)
    }
}

/// The list: name, folder · why, age; a checkbox for marks; drag one row or all marked rows out.
struct RecentListView: View {
    @Bindable var model: PaletteModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rows = model.recentRows
        let now = Date()
        VStack(alignment: .leading, spacing: 0) {
            if let r = model.recent.rename {
                renameBar(r)
            } else if let line = headerLine(rows) {
                Text(line).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 2)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                            if row.isSearch {
                                rowView(row, index: i, cursor: i == model.selected, marked: false).id(row.id)
                                    .onTapGesture { model.selected = i; model.recent.enter() }
                            } else {
                            rowView(row, index: i, cursor: i == model.selected, marked: model.recent.marks.contains(row.id))
                                .id(row.id)
                                .overlay(FileDragArea(
                                    urls: {
                                        // dragging a marked row takes every marked file; any other row goes alone
                                        let take = model.recent.marks.contains(row.id) ? model.recentTargets : [row]
                                        return take.map { URL(fileURLWithPath: $0.path) }
                                    },
                                    onClick: { flags in
                                        model.selected = i
                                        if flags.contains(.command) || flags.contains(.shift) {
                                            model.recent.marks = RecentList.toggle(row.id, in: model.recent.marks)
                                        }
                                    },
                                    onDoubleClick: { model.selected = i; model.recent.enter() },   // a double click is ⏎
                                    menu: {
                                        if !model.recent.marks.contains(row.id) { model.recent.marks = []; model.selected = i }
                                        return model.recent.menu()
                                    },
                                    onDragStart: { n in Log.info("recent", "drag out: \(n) file(s)") }))
                            }
                        }
                        if rows.isEmpty { emptyState }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 6)
                }
                .onChange(of: model.selected) { _, s in
                    if rows.indices.contains(s) { withAnimation(nil) { proxy.scrollTo(rows[s].id) } }
                }
            }
            if !model.showsShots, let cov = RecentService.shared.watch?.coverage { coverageLine(cov, now: now) }
        }
        .onAppear { _ = now }
    }

    /// ⌘R: the name in a box with the stem selected; ⏎ renames (an error stays here, with the text), Esc cancels (`LensApp.handleRename`).
    private func renameBar(_ r: RecentPillState.Rename) -> some View {
        let old = (r.path as NSString).lastPathComponent
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(LensInk.accent)
                RenameField(initial: r.text, stem: RecentRename.stemRange(r.text)) { model.recent.rename?.text = $0; model.recent.rename?.error = nil }
                    .frame(height: 24)
            }
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(r.error == nil ? LensInk.accent.opacity(0.6) : Color.orange, lineWidth: 1))
            Text(r.error ?? "Rename “\(old)” · ⏎ Rename · Esc Cancel")
                .font(.system(size: 11.5)).foregroundStyle(r.error == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange)).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 4)
    }

    /// Green: what is watched and since when there is no gap; orange: the last gap, filled from Spotlight. Always says what is not covered.
    private func coverageLine(_ cov: RecentCoverage, now: Date) -> some View {
        let t = cov.text(now: now)
        return HStack(spacing: 6) {
            Image(systemName: t.isGap ? "exclamationmark.circle.fill" : "checkmark.circle.fill").font(.system(size: 10))
            Text(t.line).lineLimit(1).truncationMode(.tail)
            Text("· \(RecentCoverage.notCovered)").foregroundStyle(.tertiary).lineLimit(1).truncationMode(.tail).layoutPriority(-1)
        }
        .font(.system(size: 11)).foregroundStyle(t.isGap ? Color.orange : Color.green)
        .padding(.horizontal, 18).padding(.vertical, 5)
        .accessibilityLabel("Coverage: \(t.line). \(RecentCoverage.notCovered)")
    }

    private func headerLine(_ rows: [RecentList.Row]) -> String? {
        if let n = model.recent.note { return n }
        let m = model.markedShown, h = model.markedHidden
        let hidden = h > 0 ? " · \(h) more marked, hidden by the filter" : ""
        if m == 0, h > 0 { return "\(h) marked, hidden by the filter · clear it to see them" }
        if m > 0, model.showsShots { return ShotList.markedLine(m, verb: model.recentEnterVerb) + hidden }
        if m > 0 { return "\(m) marked · drag one of them to take all \(m) · ⏎ \(model.recentEnterVerb) \(m == 1 ? "it" : "them")" + hidden }
        return nil
    }

    private var emptyState: some View {
        if model.showsShots {
            let d = ShotsService.historyDir(config: model.config)
            return Text(ShotList.emptyMessage(query: model.query, folder: d.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                                              folderExists: FileManager.default.fileExists(atPath: d)))
                .foregroundStyle(.secondary).padding(12)
        }
        let msg = model.query.isEmpty
            ? (RecentService.shared.running ? "Nothing yet: files you create, download or copy under ~ show up here."
                                            : "The file watcher is not running (see Lens doctor).")
            : "Nothing matches “\(model.query)”."
        return Text(msg).foregroundStyle(.secondary).padding(12)
    }

    private func rowView(_ row: RecentList.Row, index: Int, cursor: Bool, marked: Bool) -> AnyView {
        let ink: AnyShapeStyle = cursor ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary)
        let dim: AnyShapeStyle = cursor ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(.secondary)
        if row.isSearch {   // the last row of a filtered list: ask Spotlight for everything changed today
            return AnyView(HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(dim).frame(width: 16)
                Text(row.name).font(.system(size: 13.5)).foregroundStyle(ink).lineLimit(1)
                Spacer(minLength: 6)
            }
            .padding(.horizontal, 10).frame(height: 34)
            .background(cursor ? LensInk.highlight : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
            .accessibilityLabel(row.name))
        }
        return AnyView(HStack(spacing: 10) {
            Image(systemName: marked ? "checkmark.square.fill" : "square")   // the marking list's square checkbox
                .font(.system(size: 14))
                .foregroundStyle(marked ? AnyShapeStyle(Color.orange) : cursor ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(.quaternary))
                .frame(width: 16)
            if model.showsShots, let f = model.shotFiles.first(where: { $0.path == row.path }) {
                ShotThumbView(file: f)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: row.path)).resizable().frame(width: 26, height: 26)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).font(.system(size: 14)).foregroundStyle(ink).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 5) {
                    Text(row.folder).lineLimit(1).truncationMode(.head)
                    Text("·")
                    Text(row.why).lineLimit(1).truncationMode(.tail).layoutPriority(1)
                }
                .font(.system(size: 11.5)).foregroundStyle(dim)
            }
            Spacer(minLength: 6)
            Text(row.age).font(.system(size: 11.5)).foregroundStyle(dim).lineLimit(1)
            if index < 9 {
                Text("\(index + 1)").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(dim)
                    .frame(width: 14)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: model.listRowHeight - 2)
        .background(cursor ? LensInk.highlight : marked ? Color.orange.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .help(row.entry.path)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.name), \(row.folder), \(row.why), \(row.age)\(marked ? ", marked" : "")"))
    }
}

/// One thumbnail: from the cache at once, else loaded off the main thread (so the tab opens immediately).
struct ShotThumbView: View {
    let file: ShotList.File
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08))
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit) }
        }
        .frame(width: 84, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task(id: ShotList.thumbKey(file)) {
            if let c = ShotThumbs.shared.cached(file) { image = c; return }
            image = nil
            image = await withCheckedContinuation { k in ShotThumbs.shared.load(file) { k.resume(returning: $0) } }
        }
    }
}

/// The rename box: an NSTextField that takes the keyboard when it appears, with the stem (before the last `.ext`) selected.
struct RenameField: NSViewRepresentable {
    let initial: String
    let stem: NSRange
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onChange) }
    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(string: initial)
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = .systemFont(ofSize: 14)
        f.delegate = context.coordinator
        f.setAccessibilityLabel("New name")
        DispatchQueue.main.async { [weak f] in
            guard let f, let w = f.window else { return }
            w.makeFirstResponder(f)
            (f.currentEditor())?.selectedRange = stem
        }
        return f
    }
    func updateNSView(_ f: NSTextField, context: Context) {}

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let onChange: (String) -> Void
        init(_ c: @escaping (String) -> Void) { onChange = c }
        func controlTextDidChange(_ n: Notification) { if let f = n.object as? NSTextField { onChange(f.stringValue) } }
    }
}
