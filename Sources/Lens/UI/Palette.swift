import AppKit
import LensCore
import SwiftUI

/// The popup: a borderless non-activating panel that takes the keyboard without activating Lens,
/// so the app underneath stays the active app and gets focus straight back on close.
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

    /// Centre horizontally on the screen with the mouse, a fifth of the way down.
    func place() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.screens.first
        guard let v = screen?.visibleFrame else { return }
        setFrameOrigin(NSPoint(x: v.midX - frame.width / 2, y: v.maxY - v.height / 5 - frame.height))
    }
}

@MainActor
@Observable
final class PaletteModel {
    enum Mode {
        case list
        case running(String)
        case result(text: String, note: String, replace: Executor.Replace?)
        case message(String, error: Bool)
        /// second step: choose one line ({pick}); the last row opens the Servers window for ssh hosts
        case pick(PaletteItem, [PickOption], first: PickOption?)
        /// third step: type a value ({input}) into the search field
        case ask(PaletteItem, PickOption?, PickOption?, String)
    }

    var ctx = AppContext()
    var config = Config.load()
    var query = "" { didSet { selected = 0 } }
    var selected = 0
    var mode: Mode = .list
    var ocrRunning = false
    /// bumped on every show: puts the cursor back in the search field
    var focusTick = 0

    var allItems: [PaletteItem] { ActionMatcher.items(config.actions, for: ctx) }
    var items: [PaletteItem] { ActionMatcher.filter(allItems, query: query) }

    /// Rows of the pick step, filtered by the search field.
    var pickOptions: [PickOption] {
        guard case .pick(_, let all, _) = mode else { return [] }
        let q = query.lowercased()
        return q.isEmpty ? all : all.filter { $0.title.lowercased().contains(q) }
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
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().opacity(0.4)
            footer
        }
        .frame(width: 680, height: 440)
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
                    Text("Accessibility off").font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                }
            }
            TextField(placeholder, text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .focused($searchFocused)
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
                            Text("No actions for this context").foregroundStyle(.secondary).padding(.top, 40)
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
                            pickRow(options[i], selected: i == model.selected).onTapGesture { model.selected = i; choose(options[i]) }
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
            }
        case .result(let text, let note, let replaceInfo):
            let replace = replaceInfo != nil
            VStack(alignment: .leading, spacing: 8) {
                if !note.isEmpty { Text(note).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(3) }
                ScrollView {
                    Text(text).font(.system(size: 13, design: replace ? .default : .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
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

    private func pickRow(_ option: PickOption, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: option.value == PickSources.manageServers.value ? "slider.horizontal.3" : option.value.hasPrefix("/") ? "doc" : "chevron.right")
                .frame(width: 18).foregroundStyle(selected ? .white : .secondary)
            Text(option.title).lineLimit(1).truncationMode(.middle)
            Spacer()
        }
        .font(.system(size: 14))
        .foregroundStyle(selected ? .white : .primary)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
    }

    private func row(_ item: PaletteItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol(item)).frame(width: 18).foregroundStyle(selected ? .white : .secondary)
            Text(item.title).lineLimit(1).truncationMode(.middle)
            Spacer()
            if item.score >= 4 { Text("here").font(.system(size: 10, weight: .medium)).foregroundStyle(selected ? .white.opacity(0.8) : .secondary) }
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
        case .result(_, _, let replace): replace != nil ? "⏎ replace in app   ⌘C copy   esc back" : "⌘C copy   esc back"
        default: "esc back"
        }
    }

    private var placeholder: String {
        switch model.mode {
        case .pick: "Filter…"
        case .ask(_, _, _, let prompt): prompt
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
        if item.action.output == .replace { return "wand.and.stars" }
        if item.action.run.hasPrefix("lens:") { return "viewfinder" }
        return "terminal"
    }
}
