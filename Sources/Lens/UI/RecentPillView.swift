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
    var foundTotal = 0
    /// the filter text a ⌘F search is running for (nil = none); an answer for any other text is dropped
    var searching: String?
    /// The disk's answer for a filter typed as an absolute path (`RealPath`), read off the main thread; used while `realQuery` is still the filter.
    var real: RealPath.Lookup?
    var realQuery = ""
    /// ⏎ pressed before the disk answered for this filter: `enterPath` runs when it does.
    var enterWaiting: String?
    @ObservationIgnored var enterPath: () -> Void = {}
    /// ⌘⇧P: the right-hand preview pane (`filename | preview`), on by default; the choice is kept across launches.
    var showPreview: Bool = UserDefaults.standard.object(forKey: RecentPillState.previewKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(showPreview, forKey: RecentPillState.previewKey) }
    }
    static let previewKey = "lens.recent.showPreview"
    /// The list's share of the 800 pt card while the pane shows (~54 %); the pane gets the rest minus a 1 pt hairline.
    static let listWidth: CGFloat = 432

    /// ⌘R: the inline rename bar (nil = not renaming). `text` is the box, `error` what the last ⏎ refused (the box keeps the text).
    var rename: Rename?
    struct Rename { var path: String; var text: String; var error: String? }

    /// "Open 181 files? ⏎ again to open, Esc to cancel" (`RecentConfirm`); valid only while `signature` is the list's (`PaletteModel.recentAsk`).
    var ask: Ask?
    struct Ask { var action: RecentConfirm.Action; var count: Int; var signature: String }

    @ObservationIgnored var enter: () -> Void = {}
    @ObservationIgnored var menu: () -> NSMenu? = { nil }

    func reset() { rename = nil; ask = nil; marks = []; note = nil; found = nil; foundQuery = ""; foundTotal = 0; searching = nil; real = nil; realQuery = ""; enterWaiting = nil }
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
        return RecentList.rows(RecentService.shared.entries, query: query, now: Date(), found: found, offerSearch: true, real: realLookup)
    }

    /// The ⌘F line (searching / found / nothing), only while the filter is still the text it was run for.
    var recentSearchLine: String? {
        guard !query.isEmpty else { return nil }
        let searching = recent.searching == query
        return RecentList.searchLine(query: query, searching: searching, found: recent.foundQuery == query ? recent.found : nil, total: recent.foundTotal)
    }

    /// The disk's answer for the filter, when it is still the filter (a stale answer is never shown).
    var realLookup: RealPath.Lookup? { recent.realQuery == query ? recent.real : nil }

    /// Filter typed as an absolute path: stat / list it on `RealPathQueue` (its own dispatch queue, a few lookups at most, newest query
    /// wins: a hung network mount never blocks typing or Lens's other tasks), drop the answer when the filter moved on, then show it
    /// first and select it. After `RealPath.slowAfter` s without an answer the list says the drive isn't answering. On Tools an
    /// answer that found something moves to Recent Files with the same text. Never adds anything to recent.json.
    func lookupRealPath() {
        let q = query
        guard RealPath.looksLikePath(q) else { RealPathQueue.shared.cancelPending(); recent.real = nil; recent.realQuery = ""; return }
        RealPathQueue.shared.submit(q) { [weak self] q, r in
            Task { @MainActor in self?.realAnswer(r, for: q) }
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(RealPath.slowAfter))
            guard let self, self.query == q, self.recent.realQuery != q else { return }
            self.recent.real = .slow
            self.recent.realQuery = q
            self.onLayout?()
        }
    }

    private func realAnswer(_ r: RealPath.Lookup, for q: String) {
        guard query == q else { return }
        recent.real = r
        recent.realQuery = q
        if listFocus == .filter { selected = 0 }
        if pills.current == .tools, !fromDrawer, case .list = mode, RealPath.shouldOpenInRecentFiles(query: q, lookup: r) {
            switchPill(to: .recent)
            query = q                    // the Recent Files tab's own remembered filter gives way to the path
            recent.real = r; recent.realQuery = q
            selected = 0; listFocus = .filter
        }
        onLayout?()
        if recent.enterWaiting == q { recent.enterWaiting = nil; recent.enterPath() }
    }

    var shotFiles: [ShotList.File] { ShotsService.shared.files(config: config) }

    /// Marked rows, else the one under the cursor.
    var recentTargets: [RecentList.Row] { RecentList.targets(recentRows, marked: recent.marks, cursor: selected) }

    /// The pending "N files? ⏎ again" question while the tab, filter and files are still the ones it was asked about.
    var recentAsk: RecentPillState.Ask? {
        guard let a = recent.ask, a.signature == recentSignature else { return nil }
        return a
    }
    var recentSignature: String { RecentConfirm.signature(pill: pills.current.rawValue, query: query, paths: recentTargets.map(\.path)) }

    /// What ⏎ does in the app in front (the footer verb).
    /// A terminal in front never turns pictures into pasted paths: pictures just open (preview / Screenshot Editor).
    var recentEnter: RecentEnter {
        let how = RecentEnter.resolve(bundleID: ctx.bundleID, url: ctx.url)
        let t = recentTargets
        if !t.isEmpty, t.allSatisfy(\.fromDisk) { return .open }   // a typed path opens in every app (⌘K still attaches / pastes)
        if !t.isEmpty, t.allSatisfy(\.isDirectory) { return .open }   // a folder found by its path opens in Finder
        guard how == .pastePath else { return how }
        return !t.isEmpty && t.allSatisfy { LensApp.isImageFile($0.path) || $0.isDirectory } ? .open : how
    }

    /// The footer verb of ⏎: Open, or Attach / Paste path where the app in front takes a file.
    /// With 2+ pictures marked: `Open in Editor` (the Screenshot Editor, stacked and numbered).
    var recentEnterVerb: String {
        guard recentEnter == .open, markedShown >= 2 else { return recentEnter.verb }
        let t = recentTargets
        return recentEnter.verb(targets: t.count, allImages: t.allSatisfy { LensApp.isImageFile($0.path) })
    }

    /// Marks that ⏎ and the row menu act on: the marked rows the filter shows (`RecentList.targets` ignores the others).
    var markedShown: Int { recentRows.filter { !$0.isSearch && recent.marks.contains($0.id) }.count }
    /// Marked rows the current filter hides (they stay marked, but nothing acts on them until the filter shows them).
    var markedHidden: Int { max(0, recent.marks.count - markedShown) }

    func recentFooter(esc: String) -> String {
        let n = markedShown
        if recent.rename != nil { return "⏎ Rename   Esc Cancel" }
        if recentAsk != nil { return "⏎ Again to confirm   Esc Cancel" }
        let typed = !query.isEmpty && listFocus == .filter
        if pills.current == .screenshots { return ShotList.footer(marked: n, verb: recentEnterVerb, filterTyped: typed) }
        return RecentList.filesFooter(marked: n, verb: recentEnterVerb, filterTyped: typed)
    }
}

/// The list: name, folder · why, age; a checkbox for marks; drag one row or all marked rows out.
struct RecentListView: View {
    @Bindable var model: PaletteModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("recentCoverageHidden") private var coverageHidden = false

    var body: some View {
        let rows = model.recentRows
        HStack(spacing: 0) {
            listColumn(rows)
                .frame(width: model.recent.showPreview ? RecentPillState.listWidth : nil)
            if model.recent.showPreview {
                Rectangle().fill(Color.primary.opacity(0.08)).frame(width: 1)
                RecentPreviewPane(path: model.recentPreviewPath(rows), tick: model.recent.tick, shots: model.showsShots)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func listColumn(_ rows: [RecentList.Row]) -> some View {
        let now = Date()
        return VStack(alignment: .leading, spacing: 0) {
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
                                    onDragStart: { n in Log.info("recent", "drag out: \(n) file(s)"); }))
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
            bottomStrip(now: now)
        }
    }

    /// Under the list: the coverage line (Recent Files) and the preview pane's toggle (never takes the keyboard: ⌘⇧P does the same).
    private func bottomStrip(now: Date) -> some View {
        HStack(spacing: 0) {
            if !model.showsShots, !coverageHidden, let cov = RecentService.shared.watch?.coverage { coverageLine(cov, now: now) }
            Spacer(minLength: 0)
            Button { model.recent.showPreview.toggle() } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 12))
                    .foregroundStyle(model.recent.showPreview ? AnyShapeStyle(LensInk.accent) : AnyShapeStyle(.secondary))
                    .frame(width: 24, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false)
            .help(model.recent.showPreview ? "Hide the preview (⌘⇧P)" : "Show the preview (⌘⇧P)")
            .accessibilityLabel(model.recent.showPreview ? "Hide preview" : "Show preview")
            .padding(.trailing, 10)
        }
        .frame(height: 24)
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

    /// Dismissible status line under Recent Files (`×` hides it permanently so un-indexable folders never nag forever).
    private func coverageLine(_ cov: RecentCoverage, now: Date) -> some View {
        let t = cov.text(now: now)
        return HStack(spacing: 6) {
            Image(systemName: t.isGap ? "exclamationmark.circle.fill" : "checkmark.circle.fill").font(.system(size: 10))
            Text(t.line).lineLimit(1).truncationMode(.tail)
            Button { coverageHidden = true } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16).contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false)
            .help("Dismiss this notice permanently")
            .accessibilityLabel("Dismiss coverage notice")
        }
        .font(.system(size: 11)).foregroundStyle(t.isGap ? Color.orange : Color.green)
        .padding(.leading, 18).padding(.vertical, 5)
        .help("\(t.line) · \(RecentCoverage.notCovered)")
        .accessibilityLabel("Coverage: \(t.line)")
    }

    private func headerLine(_ rows: [RecentList.Row]) -> String? {
        if let a = model.recentAsk { return a.action.question(count: a.count) }
        if let n = model.recent.note { return n }
        if let n = model.recentSearchLine { return n }
        if let n = RecentList.realNote(model.realLookup) { return n }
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
        if let n = RecentList.realNote(model.realLookup) { return Text(n).foregroundStyle(.secondary).padding(12) }
        if model.recent.searching == model.query { return Text("Searching all files for “\(model.query)”…").foregroundStyle(.secondary).padding(12) }
        let msg = model.query.isEmpty
            ? (RecentService.shared.running ? "Nothing yet: files you create, download or copy under ~ show up here."
                                            : "The file watcher is not running (see Lens doctor).")
            : "Nothing matches “\(model.query)”."
        return Text(msg).foregroundStyle(.secondary).padding(12)
    }

    private func rowView(_ row: RecentList.Row, index: Int, cursor: Bool, marked: Bool) -> AnyView {
        let ink: AnyShapeStyle = cursor ? AnyShapeStyle(LensInk.text) : AnyShapeStyle(.primary)
        let dim: AnyShapeStyle = cursor ? AnyShapeStyle(LensInk.dim) : AnyShapeStyle(.secondary)
        if row.isSearch {   // the last row of a filtered list: ask Spotlight for files of any date by name
            return AnyView(HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(dim).frame(width: 16)
                Text(row.name).font(.system(size: 13.5)).foregroundStyle(ink).lineLimit(1)
                Spacer(minLength: 6)
            }
            .padding(.horizontal, 10).frame(height: 34)
            .lensRowBackground(cursor, radius: 7)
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
            Spacer(minLength: 4)
            Text(row.age).font(.system(size: 11.5)).foregroundStyle(dim).lineLimit(1).fixedSize().layoutPriority(2)
            if index < 9 {
                Text("\(index + 1)").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(dim)
                    .frame(width: 14)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: model.listRowHeight - 2)
        .lensRowBackground(cursor, radius: 7, other: marked ? Color.orange.opacity(0.12) : .clear)
        .contentShape(Rectangle())
        .help(row.entry.path)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.name), \(row.folder), \(row.why), \(row.age)\(marked ? ", marked" : "")"))
    }
}

extension PaletteModel {
    /// The path the preview pane shows: the row under the cursor (never the `Not here?` row).
    func recentPreviewPath(_ rows: [RecentList.Row]) -> String? {
        rows.indices.contains(selected) && !rows[selected].isSearch ? rows[selected].path : nil
    }
}

/// The right-hand pane of the Recent tabs: header (name + meta), the preview, the full path. Loads off the main thread (`FilePreviewLoader`),
/// a cached row shows at once, a moving cursor cancels what it left behind. Never takes the keyboard.
struct RecentPreviewPane: View {
    let path: String?
    let tick: Int
    let shots: Bool
    @State private var data: FilePreviewData?
    @State private var loadedPath: String?

    private var shown: FilePreviewData? { data?.path == path ? data : nil }

    var body: some View {
        VStack(spacing: 0) {
            if let path {
                header(path)
                Divider().opacity(0.5)
                content(path).frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider().opacity(0.5)
                Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 10.5)).foregroundStyle(LensInk.dim).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 12).frame(height: 24, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Select a file to preview").font(.system(size: 13)).foregroundStyle(LensInk.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: "\(path ?? "")#\(tick)") {
            guard let path else { data = nil; return }
            if let c = FilePreviewLoader.shared.cachedLatest(path) { data = c } else {
                data = nil
                try? await Task.sleep(nanoseconds: 70_000_000)   // a quick ↓ ↓ ↓ never starts the loads it passes
                if Task.isCancelled { return }
            }
            if let d = await FilePreviewLoader.shared.load(path), !Task.isCancelled { data = d }
        }
    }

    private func header(_ path: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text((path as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            Text(shown?.meta ?? " ").font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func content(_ path: String) -> some View {
        if let d = shown {
            switch d.kind {
            case .image:
                if let img = d.image {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black.opacity(0.22))
                }
            case .pdf:
                if let img = d.image {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).background(Color.white)
                        .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
                        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.primary.opacity(0.05))
                }
            case .text:
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(d.text ?? "").font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        if d.truncated { Text("… truncated (first 120 lines · 16 KB)").font(.system(size: 10.5)).foregroundStyle(LensInk.dim) }
                        if d.text?.characters.isEmpty ?? true, !d.truncated { Text("Empty file").font(.system(size: 12)).foregroundStyle(LensInk.dim) }
                    }
                    .padding(10)
                }
            case .folder:
                folder(d)
            case .binary, .missing:
                card(d)
            }
        } else {
            Color.clear
        }
    }

    private func folder(_ d: FilePreviewData) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(d.entries) { e in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: e.path)).resizable().frame(width: 18, height: 18)
                        Text(e.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 6)
                        if let s = e.size { Text(FilePreview.sizeText(s)).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize() }
                    }
                    .padding(.horizontal, 12).frame(height: 24)
                }
                if d.entries.isEmpty { Text("Empty folder").font(.system(size: 12)).foregroundStyle(LensInk.dim).padding(12) }
            }
            .padding(.vertical, 4)
        }
    }

    private func card(_ d: FilePreviewData) -> some View {
        VStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: d.path)).resizable().frame(width: 72, height: 72)
            Text(d.name).font(.system(size: 13, weight: .medium)).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
            if d.kind == .missing {
                Text("File moved or deleted").font(.system(size: 12)).foregroundStyle(.orange)
            } else {
                if !d.typeDescription.isEmpty { Text(d.typeDescription).font(.system(size: 12)).foregroundStyle(.secondary) }
                Text(d.meta).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Text(d.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.system(size: 10.5)).foregroundStyle(LensInk.dim)
                .lineLimit(3).truncationMode(.middle).multilineTextAlignment(.center).padding(.horizontal, 16)
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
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
    var label = "New name"
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onChange) }
    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(string: initial)
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = .systemFont(ofSize: 14)
        f.delegate = context.coordinator
        f.setAccessibilityLabel(label)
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
