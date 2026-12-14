import AppKit
import SwiftUI
import LensCore

/// The ⌘K action menu: a Raycast-style card at the bottom right of the palette, above the footer. The list of actions
/// (symbol, title, keycaps) is on top, the search field sits under it and has the keyboard from the first frame.
/// Keys (↑ ↓ ⌃P ⌃N ⏎ Esc ⌘K) are `LensApp.handleQuick`; the rows are `QuickCatalog`; the filter is `QuickActionFilter`.
struct QuickMenuCard: View {
    @Bindable var model: PaletteModel
    var run: (QuickAction) -> Void
    @FocusState private var focused: Bool
    static let width: CGFloat = 330
    static let maxHeight: CGFloat = 500

    var body: some View {
        let shown = model.quickShown
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { i, a in
                            if let section = a.section {
                                if i > 0 { Divider().opacity(0.45).padding(.vertical, 4).padding(.horizontal, 6) }
                                Text(section.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.6)
                                    .foregroundStyle(LensInk.dim).padding(.horizontal, 10).padding(.top, i == 0 ? 2 : 3).padding(.bottom, 2)
                            }
                            row(a, selected: i == model.quickSelected).id(a.id)
                                .onTapGesture { if a.isEnabled { model.quickSelected = i; run(a) } }
                        }
                        if shown.isEmpty {
                            Text("No matching action").font(.system(size: 12)).foregroundStyle(LensInk.dim).padding(12)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: model.quickSelected) { _, i in
                    let list = model.quickShown
                    if list.indices.contains(i) { withAnimation(nil) { proxy.scrollTo(list[i].id) } }
                }
            }
            Divider().opacity(0.5)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(LensInk.dim)
                TextField(QuickText.searchPlaceholder, text: $model.quickQuery)
                    .textFieldStyle(.plain).font(.system(size: 13)).focused($focused)
                    .accessibilityLabel("Search actions")
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(LensInk.header)
        }
        .frame(width: Self.width)
        .frame(maxHeight: Self.maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .background(LensInk.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        .foregroundStyle(LensInk.text)
        .environment(\.colorScheme, .dark)
        .onAppear { grab() }
        .onChange(of: model.quickFocusTick) { grab() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions")
    }

    private func grab() {
        focused = true
        for ms in [40, 120, 300] { DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(ms)) { if model.quickOpen && !focused { focused = true } } }
    }

    private func row(_ a: QuickAction, selected: Bool) -> some View {
        let off = !a.isEnabled
        return HStack(spacing: 9) {
            if let app = a.appPath {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app)).resizable().frame(width: 18, height: 18)
            } else {
                Image(systemName: a.symbol).font(.system(size: 12.5)).frame(width: 18)
                    .foregroundStyle(off ? LensInk.dim.opacity(0.6) : selected ? LensInk.accent : LensInk.dim)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(a.title).font(.system(size: 13, weight: selected ? .medium : .regular)).lineLimit(1)
                if let sub = a.subtitle {
                    Text(sub).font(.system(size: 10.5)).foregroundStyle(off ? LensInk.warning.opacity(0.85) : LensInk.dim).lineLimit(1)
                }
            }
            .opacity(off ? 0.55 : 1)
            Spacer(minLength: 6)
            if let key = a.shortcut { Keycaps(key).opacity(off ? 0.45 : 1) }
        }
        .padding(.horizontal, 8).frame(height: a.subtitle == nil ? 30 : 36)
        .background(selected && !off ? LensInk.highlight : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// "⌘⇧C" as crisp keycaps: one cap per modifier glyph, the rest of the key (C, ⏎, Space) as one more.
struct Keycaps: View {
    let caps: [String]
    init(_ shortcut: String) {
        var out: [String] = [], rest = ""
        for ch in shortcut {
            if "⌘⌃⌥⇧".contains(ch) { out.append(String(ch)) } else { rest.append(ch) }
        }
        if !rest.isEmpty { out.append(rest) }
        caps = out
    }
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(caps.enumerated()), id: \.offset) { _, c in
                Text(c).font(.system(size: 10.5, weight: .medium)).foregroundStyle(LensInk.dim)
                    .frame(minWidth: 18, minHeight: 18).padding(.horizontal, c.count > 1 ? 3 : 0)
                    .background(LensInk.header, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
            }
        }
    }
}

/// The ⓘ card beside Apple FM in Grammar fast…: why it can't run, and where Lens looks.
struct AppleFMInfoCard: View {
    let reason: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle").foregroundStyle(LensInk.warning)
                Text("Apple FM isn't available").font(.system(size: 13, weight: .semibold))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("STATUS").font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(LensInk.dim)
                Text(reason).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("WHERE LENS CHECKS").font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(LensInk.dim)
                Text(QuickText.appleFMChecks).font(.system(size: 12)).foregroundStyle(LensInk.dim).fixedSize(horizontal: false, vertical: true)
            }
            Text("Esc or a click closes this").font(.system(size: 10.5)).foregroundStyle(LensInk.dim.opacity(0.8))
        }
        .padding(12)
        .frame(width: 320, alignment: .leading)
        .background(LensInk.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        .foregroundStyle(LensInk.text)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
    }
}
