import AppKit
import LensCore
import SwiftUI

/// The popup: a borderless floating panel. Lens activates while the popup is visible (so apps like Webex
/// don't steal keyboard focus) and hands focus back to the previous app on close.
final class LensPanel: NSPanel {
    var onResignKey: (() -> Void)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 680, height: 440),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        becomesKeyOnlyIfNeeded = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    /// Top-left corner the popup keeps while it changes size (Cocoa coordinates).
    private var anchor = NSPoint.zero
    private var window: CGRect?

    /// Over the app in front: beside the Lens button (left edge, a little above the middle), never off screen.
    /// Without a window frame: the screen with the mouse, a fifth of the way down.
    func place(window axFrame: CGRect?, size: NSSize) {
        window = axFrame.map { GrammarBadge.cocoa($0) }
        if let w = window {
            anchor = NSPoint(x: w.minX + 56, y: w.maxY - w.height * 0.42 + 120)
        } else {
            let mouse = NSEvent.mouseLocation
            let v = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
            anchor = NSPoint(x: v.midX - size.width / 2, y: v.maxY - v.height / 5)
        }
        resize(to: size)
    }

    /// New size, same top-left corner, moved only as far as needed to stay inside the window, then on the screen.
    func resize(to size: NSSize) {
        var f = NSRect(x: anchor.x, y: anchor.y - size.height, width: size.width, height: size.height)
        if let w = window?.insetBy(dx: 8, dy: 8), w.width >= f.width, w.height >= f.height {
            f.origin.x = max(w.minX, min(f.origin.x, w.maxX - f.width))
            f.origin.y = max(w.minY, min(f.origin.y, w.maxY - f.height))
        }
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: anchor.x + 1, y: anchor.y - 1)) } ?? NSScreen.main
        if let v = screen?.visibleFrame {
            f.origin.x = max(v.minX + 8, min(f.origin.x, v.maxX - f.width - 8))
            f.origin.y = max(v.minY + 8, min(f.origin.y, v.maxY - f.height - 8))
        }
        setFrame(f, display: true, animate: false)
    }

    /// The size each mode wants: the list fits its rows; the preview takes most of the window so a whole reply fits.
    @MainActor static func size(for model: PaletteModel, window axFrame: CGRect?) -> NSSize {
        // header with search 66 + list padding 16 + footer 31 + dividers; rows 33 apart (measured in the VM, no scroller)
        let w: CGFloat = 600, chrome: CGFloat = 120, row: CGFloat = 33
        switch model.mode {
        case .list:
            let n = model.items.count
            return NSSize(width: w, height: n == 0 ? 250 : chrome + CGFloat(min(n, 10)) * row)
        case .pick:
            return NSSize(width: w, height: chrome + 20 + CGFloat(max(1, min(model.pickOptions.count, 10))) * row)
        case .ask: return NSSize(width: w, height: 210)
        case .running: return NSSize(width: w, height: 170)
        case .message: return NSSize(width: w, height: 220)
        case .result:
            guard let f = axFrame else { return NSSize(width: 780, height: 580) }
            return NSSize(width: min(1100, max(660, f.width * 0.85)), height: min(900, max(440, f.height * 0.85)))
        }
    }
}

@MainActor
@Observable
final class PaletteModel {
    enum Mode {
        case list
        case running(String)
        case result(text: String, note: String, original: String?, html: String?, replace: Executor.Replace?)
        case message(String, error: Bool)
        /// second step: choose one line ({pick}); the last row opens the Servers window for ssh hosts
        case pick(PaletteItem, [PickOption], first: PickOption?)
        /// third step: type a value ({input}) into the search field
        case ask(PaletteItem, PickOption?, PickOption?, String)
    }

    var ctx = AppContext()
    var config = Config.load()
    var query = "" { didSet { selected = 0; onLayout?() } }
    var selected = 0
    var mode: Mode = .list { didSet { onLayout?() } }
    /// called when the popup should change size (mode or number of rows changed)
    @ObservationIgnored var onLayout: (() -> Void)?
    var ocrRunning = false
    /// bumped on every show: puts the cursor back in the search field
    var focusTick = 0

    var allItems: [PaletteItem] { ActionMatcher.items(config.actions, for: ctx) }
    var items: [PaletteItem] { ActionMatcher.filter(allItems, query: query) }

    /// Rows of the pick step, fuzzy-filtered by the search field.
    var pickOptions: [PickOption] {
        guard case .pick(_, let all, _) = mode else { return [] }
        return PickOption.filter(all, query: query)
    }

    func move(_ d: Int) {
        if case .pick = mode {
            let n = pickOptions.count
            if n > 0 { selected = (selected + d + n) % n }
            return
        }
        let n = items.count
        guard n > 0 else { return }
        selected = (selected + d + n) % n
    }
}

struct PaletteView: View {
    @Bindable var model: PaletteModel
    var run: (PaletteItem) -> Void
    var choose: (PickOption) -> Void
    var accept: () -> Void
    var copy: () -> Void
    var requestPermissions: () -> Void
    @FocusState private var searchFocused: Bool
    @State private var showDiff = true

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().opacity(0.4)
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .onAppear { searchFocused = true }
        .onChange(of: model.focusTick) { searchFocused = true }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let icon = appIcon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                Text(model.ctx.summary).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if model.ocrRunning { ProgressView().controlSize(.small); Text("OCR").font(.system(size: 11)).foregroundStyle(.tertiary) }
                if !model.ctx.axTrusted {
                    Button(action: requestPermissions) {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10))
                            Text("Accessibility off").font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Click to request Accessibility permission")
                }
            }
            if showsSearch {
                TextField(placeholder, text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    .focused($searchFocused)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    @ViewBuilder private var content: some View {
        switch model.mode {
        case .list:
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        let items = model.items
                        ForEach(items.indices, id: \.self) { i in
                            row(items[i], selected: i == model.selected)
                                .onTapGesture { model.selected = i; run(items[i]) }
                        }
                        if model.items.isEmpty {
                            emptyState
                        }
                    }
                    .padding(8)
                }
                .onChange(of: model.selected) { _, s in withAnimation(nil) { proxy.scrollTo(s) } }
            }
        case .pick(let item, _, let first):
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(first.map { "\(item.title)  ›  \($0.title)" } ?? item.title).font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.bottom, 4)
                        let options = model.pickOptions
                        ForEach(options.indices, id: \.self) { i in
                            pickRow(options[i], selected: i == model.selected)
                                .onTapGesture {
                                    guard options[i].value != PickSources.errorMarker else { return }
                                    model.selected = i
                                    choose(options[i])
                                }
                        }
                        if options.isEmpty { Text("No match").foregroundStyle(.secondary).padding(10) }
                    }
                    .padding(8)
                }
                .onChange(of: model.selected) { _, s in withAnimation(nil) { proxy.scrollTo(s) } }
            }
        case .ask(let item, let pick, _, let prompt):
            VStack(alignment: .leading, spacing: 8) {
                Text(item.title).font(.system(size: 12)).foregroundStyle(.secondary)
                if let pick { Text("Chosen: \(pick.title)").font(.system(size: 13)) }
                Text("\(prompt): type it above, ⏎ to run").font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        case .running(let title):
            VStack(spacing: 12) {
                ProgressView()
                Text(title).foregroundStyle(.secondary)
                Text("Press esc to cancel").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        case .result(let text, let note, let original, _, let replaceInfo):
            let replace = replaceInfo != nil
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    if !note.isEmpty {
                        Text(note).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(3)
                    }
                    Spacer()
                    if original != nil {
                        Picker("", selection: $showDiff) {
                            Text("Diff").tag(true)
                            Text("Final").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 120)
                    }
                }
                ScrollView {
                    if let original, showDiff {
                        Text(diffAttributed(original: original, revised: text))
                            .font(.system(size: 13))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(text).font(.system(size: 13, design: (replace || original != nil) ? .default : .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                HStack {
                    Spacer()
                    Button("Copy  ⌘C", action: copy)
                    if replace { Button("Replace in app  ⏎", action: accept).keyboardShortcut(.defaultAction) }
                }
            }
            .padding(14)
        case .message(let text, let error):
            ScrollView {
                Text(text).foregroundStyle(error ? .red : .primary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        VStack(spacing: 10) {
            if !model.ctx.axTrusted {
                Image(systemName: "hand.raised.slash").font(.system(size: 24)).foregroundStyle(.orange)
                Text("Accessibility permission is off").font(.system(size: 14, weight: .medium))
                Text("Lens needs Accessibility to read the active field, selection, and text under the mouse.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
                Button("Grant Accessibility", action: requestPermissions).buttonStyle(.borderedProminent)
            } else if !model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("No actions match \"\(model.query)\"").foregroundStyle(.secondary)
            } else {
                let app = model.ctx.appName.isEmpty ? "this app" : model.ctx.appName
                Text("No actions for \(app) here").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
                Text("Lens only shows actions that fit the current app, focused compose field, selection, or item under the mouse.")
                    .font(.system(size: 12)).foregroundStyle(.tertiary).multilineTextAlignment(.center).frame(maxWidth: 440)
            }
        }
        .padding(.top, 44)
    }

    private func diffAttributed(original: String, revised: String) -> AttributedString {
        var out = AttributedString()
        for seg in TextDiff.diff(original: original, revised: revised) {
            switch seg {
            case .same(let s):
                out.append(AttributedString(s))
            case .removed(let s):
                var part = AttributedString(s)
                part.foregroundColor = .red
                part.strikethroughStyle = .single
                part.backgroundColor = Color.red.opacity(0.14)
                out.append(part)
            case .added(let s):
                var part = AttributedString(s)
                part.foregroundColor = .green
                part.backgroundColor = Color.green.opacity(0.16)
                out.append(part)
            }
        }
        return out
    }

    private func pickRow(_ option: PickOption, selected: Bool) -> some View {
        let isError = option.value == PickSources.errorMarker
        let icon = isError ? "exclamationmark.triangle" : (option.value == PickSources.manageServers.value ? "slider.horizontal.3" : option.value.hasPrefix("/") ? "doc" : "chevron.right")
        return HStack(spacing: 10) {
            Image(systemName: icon)
                .frame(width: 18)
                .foregroundStyle(isError ? .orange : (selected ? .white : .secondary))
            Text(option.title).lineLimit(1).truncationMode(.middle)
            Spacer()
        }
        .font(.system(size: 14))
        .foregroundStyle(isError ? .orange : (selected ? .white : .primary))
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background((!isError && selected) ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }

    private func row(_ item: PaletteItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol(item)).frame(width: 18).foregroundStyle(selected ? .white : .secondary)
            Text(item.title).lineLimit(1).truncationMode(.middle)
            Spacer()
        }
        .font(.system(size: 14))
        .foregroundStyle(selected ? .white : .primary)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }

    private var footer: some View {
        HStack {
            Text(footerText).font(.system(size: 11)).foregroundStyle(.tertiary)
            Spacer()
            Text("Lens").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var footerText: String {
        switch model.mode {
        case .list: "⏎ run   ↑↓ select   esc close"
        case .pick: "type to filter   ⏎ choose   esc back"
        case .ask: "⏎ run   esc back"
        case .running: "esc cancel"
        case .result(_, _, _, _, let replace): replace != nil ? "⏎ replace in app   ⌘C copy   esc back" : "⌘C copy   esc back"
        default: "esc back"
        }
    }

    /// the search field only where typing does something (list, pick, ask)
    private var showsSearch: Bool {
        switch model.mode {
        case .list, .pick, .ask: true
        default: false
        }
    }

    private var placeholder: String {
        switch model.mode {
        case .pick: "Filter…"
        case .ask(let item, _, _, let prompt): item.action.askPlaceholder ?? prompt
        default: "Search actions…"
        }
    }

    private var appIcon: NSImage? {
        NSRunningApplication(processIdentifier: model.ctx.pid)?.icon
    }

    private func symbol(_ item: PaletteItem) -> String {
        switch item.entity?.kind {
        case .path: return "doc"
        case .url: return "link"
        case .jira: return "ticket"
        case .email: return "envelope"
        case nil: break
        }
        if item.action.run == "lens:paste-md-outlook" { return "doc.on.clipboard" }
        if item.action.output == .replace { return "wand.and.stars" }
        if item.action.run.hasPrefix("lens:") { return "viewfinder" }
        return "terminal"
    }
}
