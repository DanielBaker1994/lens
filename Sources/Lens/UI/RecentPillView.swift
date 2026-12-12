import AppKit
import SwiftUI
import LensCore

/// The Recent pill's state: what is marked, the line under the header, and the two callbacks LensApp fills in (⏎ and the
/// row menu). The list itself is `RecentService.shared.entries` filtered by the palette's query (`PaletteModel.recentRows`).
/// Usage: `model.recent.marks`, `model.recentRows`, `model.recentTargets`.
@MainActor @Observable
final class RecentPillState {
    static let width: CGFloat = 720
    static let rowHeight: CGFloat = 44

    /// Marked rows, by path (they survive filtering and a changing list).
    var marks: Set<String> = []
    /// Bumped when the watcher reports a change (the view re-reads the list).
    var tick = 0
    /// What the last action did, in the header line ("Copied 2 files").
    var note: String?
    /// ⌘F: what Spotlight found for `foundQuery` (merged into the rows while the filter is still that text)
    var found: [RecentEntry]?
    var foundQuery = ""

    @ObservationIgnored var enter: () -> Void = {}
    @ObservationIgnored var menu: () -> NSMenu? = { nil }

    func reset() { marks = []; note = nil; found = nil; foundQuery = "" }
}

extension PaletteModel {
    /// The Recent pill is showing its own list (the list step, not from the drawer).
    var showsRecentList: Bool {
        if case .list = mode { return pills.current == .recent && !fromDrawer }
        return false
    }

    var listRowHeight: CGFloat { RecentPillState.rowHeight }

    /// Rows the cursor can reach: the Recent list, or the action list.
    var listCount: Int { showsRecentList ? recentRows.count : items.count }

    var recentRows: [RecentList.Row] {
        _ = recent.tick
        let found = recent.foundQuery == query ? recent.found : nil
        return RecentList.rows(RecentService.shared.entries, query: query, now: Date(), found: found, offerSearch: true)
    }

    /// Marked rows, else the one under the cursor.
    var recentTargets: [RecentList.Row] { RecentList.targets(recentRows, marked: recent.marks, cursor: selected) }

    /// What ⏎ does in the app in front (the footer verb).
    var recentEnter: RecentEnter { RecentEnter.resolve(bundleID: ctx.bundleID, url: ctx.url) }

    func recentFooter(esc: String) -> String {
        let n = recent.marks.count
        var parts = ["⏎ \(recentEnter.verb)\(n > 1 ? " \(n)" : "")", "Space Mark", "⇧Space Look", "⌘K Actions", "⌘F Search today"]
        if inTerminal { parts.append("⌃U SCP") }
        parts += ["Tab Next pill", esc]
        return parts.joined(separator: "   ")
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
            if let line = headerLine(rows) {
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
                                    onDoubleClick: { model.selected = i; model.recent.enter() },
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
            if let cov = RecentService.shared.watch?.coverage { coverageLine(cov, now: now) }
        }
        .onAppear { _ = now }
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
        let m = model.recent.marks.count
        if m > 0 { return "\(m) marked · drag one of them to take all \(m) · ⏎ \(model.recentEnter.verb) them" }
        return nil
    }

    private var emptyState: some View {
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
            Image(nsImage: NSWorkspace.shared.icon(forFile: row.path)).resizable().frame(width: 26, height: 26)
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
