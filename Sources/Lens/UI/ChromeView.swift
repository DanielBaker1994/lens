import LensCore
import SwiftUI

/// Dedicated Chrome Tabs & Bookmarks view (`.chrome` mode in the 1040 × 640 card of its own, `LensPanel.chromeSize`):
/// Scope strip (`All · Open Tabs · Bookmarks`, `Tab` / `⇧Tab`), live fuzzy search, sectioned Open Tabs + Bookmarks
/// with distinct visual anatomy, inline Full Disk Access row on TCC block, and quiet footer.
/// Pure rules: `Sources/LensCore/ChromeBookmarks.swift`. Keys: `LensApp.handleChrome`.
struct ChromeView: View {
    @Bindable var model: PaletteModel
    @FocusState private var searchFocused: Bool
    var onSelect: (ChromeItem) -> Void
    var onSwitchScope: (ChromeScope) -> Void
    var onSearchWeb: (String) -> Void

    var body: some View {
        let sections = model.chromeSections
        let flat = model.chromeItems
        let multiWindow = model.chrome.multiWindow

        VStack(alignment: .leading, spacing: 8) {
            scopeStrip
            searchBar
            if sections.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(sections) { section in
                                Text(section.title)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .tracking(0.6)
                                    .foregroundStyle(LensInk.dim)
                                    .padding(.horizontal, 10)
                                    .padding(.top, section.id == sections.first?.id ? 2 : 10)
                                    .padding(.bottom, 2)
                                ForEach(section.items) { item in
                                    let idx = flat.firstIndex(where: { $0.id == item.id }) ?? -1
                                    let on = idx == model.selected
                                    row(item, index: idx, selected: on, multiWindow: multiWindow)
                                        .id(item.id)
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            if idx >= 0 { model.selected = idx }
                                            onSelect(item)
                                        }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onChange(of: model.selected) { _, i in
                        if flat.indices.contains(i) {
                            withAnimation(.easeOut(duration: 0.08)) { proxy.scrollTo(flat[i].id, anchor: .center) }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { focusSearch() }
        .onChange(of: model.focusTick) { _, _ in focusSearch() }
        .onChange(of: model.query) { _, _ in
            model.selected = 0
            model.chrome.listBrowsing = false
        }
    }

    private func focusSearch() {
        searchFocused = true
        Task { @MainActor in
            for ms in [40, 150] {
                try? await Task.sleep(for: .milliseconds(ms))
                if !model.quickOpen && !searchFocused { searchFocused = true }
            }
        }
    }

    /// `All · Open Tabs · Bookmarks`: matches Format Text's pill strip (`LensInk.header` card, active pill in `LensInk.accent`).
    private var scopeStrip: some View {
        HStack(spacing: 2) {
            ForEach(ChromeScope.allCases, id: \.self) { s in
                let on = s == model.chrome.scope
                Button {
                    onSwitchScope(s)
                    searchFocused = true
                } label: {
                    Text(s.title)
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? AnyShapeStyle(LensInk.background) : AnyShapeStyle(LensInk.dim))
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(on ? LensInk.accent : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .focusEffectDisabled()
                .help("\(s.title) (Tab switches scope)")
                .accessibilityLabel("\(s.title) scope")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer()
            if !model.chrome.marks.isEmpty {
                Button {
                    model.chrome.marks.removeAll()
                } label: {
                    HStack(spacing: 4) {
                        Text("\(model.chrome.marks.count) marked")
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(LensInk.accent)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(LensInk.accent.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help("Clear marks")
            }
            if model.chrome.tabsLoading {
                ProgressView().controlSize(.mini).padding(.trailing, 6)
            }
        }
        .padding(3)
        .background(LensInk.header, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08)))
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(LensInk.dim)
            TextField(searchPlaceholder, text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($searchFocused)
            if !model.query.isEmpty {
                Button { model.query = ""; model.selected = 0; searchFocused = true } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(LensInk.dim)
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private var searchPlaceholder: String {
        switch model.chrome.scope {
        case .all: "Search tabs, bookmarks, and folders…"
        case .tabs: "Search open Chrome tabs…"
        case .bookmarks: "Search Chrome bookmarks and folders…"
        }
    }

    @ViewBuilder
    private func row(_ item: ChromeItem, index: Int, selected: Bool, multiWindow: Bool) -> some View {
        let isMarked = item.isMarkable && model.chrome.marks.contains(item.id)
        let showBox = isMarked || (!model.chrome.marks.isEmpty && item.isMarkable)
        HStack(spacing: 10) {
            if showBox {
                Button {
                    if isMarked { model.chrome.marks.remove(item.id) } else { model.chrome.marks.insert(item.id) }
                } label: {
                    Image(systemName: isMarked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 13))
                        .foregroundStyle(isMarked ? LensInk.accent : (selected ? LensInk.text.opacity(0.75) : LensInk.dim))
                        .frame(width: 14, alignment: .center)
                }
                .buttonStyle(.plain)
                .focusable(false)
            } else {
                // 1–9 quick jump number on the far left (only for rows 1–9)
                Text(index >= 0 && index < 9 ? "\(index + 1)" : "")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(selected ? AnyShapeStyle(LensInk.text.opacity(0.75)) : AnyShapeStyle(LensInk.dim.opacity(0.7)))
                    .frame(width: 14, alignment: .trailing)
            }

            switch item.kind {
            case .tab(let win, let tabIdx, let active):
                ZStack(alignment: .leading) {
                    if active {
                        Circle()
                            .fill(LensInk.accent)
                            .frame(width: 6, height: 6)
                            .offset(x: -9)
                    }
                    Image(systemName: "globe")
                        .font(.system(size: 13.5))
                        .foregroundStyle(selected ? LensInk.text : LensInk.accent)
                        .frame(width: 18)
                }
                twoLine(item, selected: selected, folder: "") {
                    if multiWindow {
                        Text("W\(win)·T\(tabIdx)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(selected ? LensInk.text.opacity(0.85) : LensInk.dim)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.white.opacity(selected ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 4))
                    }
                }

            case .bookmark(let folder, let openTab):
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(selected ? LensInk.text : Color(red: 0.86, green: 0.69, blue: 0.35))
                    .frame(width: 18)
                twoLine(item, selected: selected, folder: ChromeBookmarks.displayFolder(folder)) {
                    if openTab != nil {
                        Image(systemName: "macwindow")
                            .font(.system(size: 10.5))
                            .foregroundStyle(selected ? LensInk.text.opacity(0.8) : LensInk.accent.opacity(0.85))
                            .help("Already open in a Chrome tab")
                    }
                }

            case .bookmarkFolder(_, let bms):
                Image(systemName: "folder.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? LensInk.text : Color(red: 0.86, green: 0.69, blue: 0.35))
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(item.title)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(selected ? LensInk.text : .primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text("Open all · \(bms.count)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(selected ? LensInk.text.opacity(0.85) : LensInk.dim)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.white.opacity(selected ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 4))
                    }
                    Text(item.host)
                        .font(.system(size: 11.5))
                        .foregroundStyle(selected ? LensInk.text.opacity(0.75) : LensInk.dim)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

            case .moreTabs:
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? LensInk.text : LensInk.dim)
                    .frame(width: 18)
                Text(item.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(selected ? LensInk.text : LensInk.dim)
                Spacer()
                Text("Tab")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(selected ? LensInk.text.opacity(0.85) : LensInk.dim)

            case .allowFullDiskAccess:
                Image(systemName: "lock.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(selected ? LensInk.text : .orange)
                    .frame(width: 18)
                Text(item.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(selected ? LensInk.text : LensInk.dim)
                Spacer()
                Text("⏎ Allow")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(selected ? LensInk.text : LensInk.accent)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: item.isMarkable ? 52 : 36)
        .background(selected ? LensInk.highlight : .clear, in: RoundedRectangle(cornerRadius: 7))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Line 1: title + trailing badges. Line 2 (aligned with the title): dim URL, then ` · ` and the bookmark's folder path.
    private func twoLine<Badges: View>(_ item: ChromeItem, selected: Bool, folder: String, @ViewBuilder badges: () -> Badges) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(item.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(selected ? LensInk.text : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                badges()
            }
            HStack(spacing: 0) {
                Text(ChromeBookmarks.displayURL(item.url))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(0)
                if !folder.isEmpty {
                    Text(" · ").layoutPriority(2)
                    Text(folder)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .layoutPriority(1)
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(selected ? LensInk.text.opacity(0.75) : LensInk.dim)
        }
    }

    private var emptyState: some View {
        let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(spacing: 10) {
            if model.chrome.tabsLoading && q.isEmpty {
                ProgressView()
                Text("Loading Chrome tabs…").font(.system(size: 13)).foregroundStyle(LensInk.dim)
            } else if !q.isEmpty {
                Text("No tabs or bookmarks match “\(q)”")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Button { onSearchWeb(q) } label: {
                    Label("Search Google for “\(q)”", systemImage: "magnifyingglass")
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(LensInk.accent.opacity(0.18), in: Capsule())
                        .overlay(Capsule().stroke(LensInk.accent.opacity(0.5), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .focusable(false)
            } else {
                Text(model.chrome.scope == .tabs ? "No open Chrome tabs" : "No Chrome bookmarks found")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
                if model.chrome.scope == .tabs {
                    Text("Launch Google Chrome or press Tab to browse Bookmarks.")
                        .font(.system(size: 12)).foregroundStyle(LensInk.dim)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
