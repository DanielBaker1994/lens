import AppKit
import LensCore
import SwiftUI

/// Activity: what Lens is doing in the background and what it did (transfers, background commands, previews waiting
/// for review, edits applied in place). Running jobs show progress, live output and Cancel; finished ones Reveal,
/// Open result, Retry, Undo, Copy output. Opened from the orb's activity segment, the menu bar, or ⌘Y in the popup.
/// Keys: ↑↓ ⌃N⌃P j k Tab move, ⌥↑↓ / PageUp/Down page, ⌘↑↓ / Home/End ends, ⌘1–⌘9 pick, ⏎ primary action,
/// ⌘. cancel, ⌘C copy output, ⌘R retry, ⌘Z undo, Esc close.
/// Usage: `activity.show(selecting: id, near: orbFrame)`
@MainActor
final class ActivityPanel {
    private let panel = Panel()
    private let state = ActivityViewState()
    var isVisible: Bool { panel.isVisible }
    var isKey: Bool { panel.isKeyWindow }
    /// called after the panel closed (focus goes back to the app that was in front)
    var onHide: (() -> Void)?
    private var previousApp: NSRunningApplication?
    private var keyMonitor: Any?

    init() {
        let host = NSHostingView(rootView: ActivityView(center: JobCenter.shared, state: state, close: { [weak self] in self?.hide() }))
        host.wantsLayer = true
        host.layer?.cornerRadius = LensRadius.panel
        host.layer?.masksToBounds = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = host
        panel.onCancel = { [weak self] in self?.hide() }
        panel.onResign = { [weak self] in self?.hide(restoreFocus: false) }
    }

    /// Shows the panel beside `near` (the orb) or under the menu bar, with `id` (else the most relevant job) selected.
    func show(selecting id: UUID? = nil, near: NSRect? = nil) {
        if !panel.isVisible { PhotoStore.shared.panelOpened() }
        let c = JobCenter.shared
        state.selected = id ?? c.store.active.first(where: { !$0.foreground })?.id
            ?? c.store.records.first(where: { !$0.seen && $0.state.isFinished && !$0.foreground })?.id
            ?? c.store.records.first(where: { !$0.foreground })?.id
        let size = NSSize(width: 760, height: 460)
        let screen = (near.flatMap { n in NSScreen.screens.first { $0.frame.intersects(n) } } ?? NSScreen.main)?.visibleFrame ?? .zero
        var origin: NSPoint
        if let n = near {
            origin = NSPoint(x: n.minX - size.width - 12, y: n.midY - size.height / 2)
        } else {
            origin = NSPoint(x: screen.maxX - size.width - 12, y: screen.maxY - size.height - 8)
        }
        origin.x = max(screen.minX + 8, min(origin.x, screen.maxX - size.width - 8))
        origin.y = max(screen.minY + 8, min(origin.y, screen.maxY - size.height - 8))
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.invalidateShadow()
        if !panel.isVisible {
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front?.processIdentifier == getpid() ? previousApp : front
        }
        panel.ignoreResignUntil = Date().addingTimeInterval(0.45)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        c.markAllSeen()
        Log.info("activity", "shown: \(c.store.records.count) jobs, \(c.store.active.count) active")
    }

    func hide(restoreFocus: Bool = true) {
        removeKeyMonitor()
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        if restoreFocus, NSApp.isActive { previousApp?.activate() }
        onHide?()
    }

    isolated deinit { removeKeyMonitor() }

    // MARK: keys

    private var records: [JobRecord] { JobCenter.shared.store.records.filter { !$0.foreground } }

    private func installKeyMonitor() {
        if keyMonitor != nil { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let key = KeyStroke(e)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.panel.isKeyWindow else { return false }
                return self.handle(key)
            }
            return consumed ? nil : e
        }
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
    }

    private func handle(_ k: KeyStroke) -> Bool {
        let c = JobCenter.shared, list = records
        let current = state.selected.flatMap { id in list.firstIndex { $0.id == id } }
        let record = current.map { list[$0] }
        if k.cmdOnly {
            switch k.characters.lowercased() {
            case ".":
                if let r = record, r.state.isActive { c.cancel(r.id) }
                return true
            case "c":
                if let r = record, r.kind != .edit { Self.copyOutput(r, center: c) }
                return true
            case "r":
                if let r = record, c.canRetry(r.id) { c.retry(r.id) }
                return true
            case "z":
                if let r = record, r.kind == .edit, r.canUndo { c.undoLatestEdit?() }
                return true
            default: break
            }
        }
        switch NavigationKey.classify(k, allowBareVimKeys: true, allowTabCycle: true) {
        case .escape:
            hide()
            return true
        case .accept:
            if let r = record { primaryAction(r, center: c) }
            return true
        case .quickSelect(let n):
            if list.indices.contains(n) { state.selected = list[n].id }
            return true
        case let i?:
            // nothing selected yet: down-ish lands on the first job, up-ish on the last
            let upward = [.moveUp, .wrapUp, .pageUp, .jumpLast].contains(i)
            guard let t = ListCursor.index(for: i, from: current ?? (upward ? list.count : -1), count: list.count) else { return false }
            state.selected = list[t].id
            return true
        case nil:
            return false
        }
    }

    /// ⏎: Open result (ready), Show in Finder (finished transfer with a file), Retry (failed / interrupted).
    private func primaryAction(_ r: JobRecord, center c: JobCenter) {
        if r.state == .ready, c.readyResult(r.id) != nil {
            c.open(r.id)
        } else if r.state == .done, let p = r.reveal, FileManager.default.fileExists(atPath: p) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)])
        } else if r.state == .failed || r.state == .interrupted, c.canRetry(r.id) {
            c.retry(r.id)
        }
    }

    /// A running job's live output tail.
    static func liveText(_ r: JobRecord, center c: JobCenter) -> String {
        (c.tails[r.id] ?? []).map { $0.hasPrefix(JobCenter.livePrefix) ? String($0.dropFirst()) : $0 }.joined(separator: "\n")
    }

    /// ⌘C / "Copy output": the job's output (its live tail while it runs).
    static func copyOutput(_ r: JobRecord, center c: JobCenter) {
        let text = r.state.isActive ? liveText(r, center: c) : c.output(r.id)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private final class Panel: NSPanel {
        var onCancel: (() -> Void)?
        init() {
            super.init(contentRect: NSRect(x: 0, y: 0, width: 760, height: 460),
                       styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            isFloatingPanel = true
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            hidesOnDeactivate = false
            isOpaque = false
            backgroundColor = .clear
            hasShadow = true
            isMovableByWindowBackground = true
        }
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
        override func cancelOperation(_ sender: Any?) { onCancel?() }
        /// clicking anywhere else closes it (it is a glance, not a window to manage)
        var onResign: (() -> Void)?
        var ignoreResignUntil: Date = .distantPast
        override func resignKey() {
            super.resignKey()
            guard Date() >= ignoreResignUntil else { return }
            onResign?()
        }
    }
}

@MainActor
@Observable
final class ActivityViewState {
    var selected: UUID?
}

struct ActivityView: View {
    private let colorScheme = ColorScheme.dark   // cards are always dark (lensCard)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let center: JobCenter
    @Bindable var state: ActivityViewState
    var close: () -> Void

    private var records: [JobRecord] { center.store.records.filter { !$0.foreground } }
    private var selectedRecord: JobRecord? { state.selected.flatMap { id in records.first { $0.id == id } } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(LensInk.dim)
                Text("Activity").font(.system(size: 13, weight: .semibold))
                let n = records.filter { $0.state.isActive }.count
                if n > 0 {
                    Text("\(n) running")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(LensInk.accent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(LensInk.accent.opacity(colorScheme == .dark ? 0.20 : 0.12), in: Capsule())
                }
                Spacer()
                if records.contains(where: { $0.state.isFinished }) {
                    Button("Clear finished") {
                        center.clearFinished()
                        if selectedRecord == nil { state.selected = records.first?.id }
                    }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(LensInk.dim)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(LensGlass.chipFill, in: Capsule())
                    .focusable(false).focusEffectDisabled()
                }
                Button(action: close) { LensCloseChip(size: 20) }
                    .buttonStyle(.plain).focusable(false).focusEffectDisabled().help("Close (Esc)")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .lensHeaderStrip()
            .windowDragArea()
            Divider().opacity(0.4)
            if records.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray").font(.system(size: 26)).foregroundStyle(LensInk.dim)
                    Text("Nothing yet").font(.system(size: 13, weight: .medium)).foregroundStyle(LensInk.dim)
                    Text("Uploads, downloads, background commands and fixes you apply show up here.")
                        .font(.system(size: 12)).foregroundStyle(LensInk.dim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(records) { r in
                                    JobRow(record: r, selected: r.id == state.selected)
                                        .id(r.id)
                                        .onTapGesture { state.selected = r.id }
                                }
                            }
                            .padding(6)
                        }
                        .scrollIndicators(.automatic)
                        .onChange(of: state.selected) { _, id in   // keyboard moves keep the job in view
                            guard let id else { return }
                            if reduceMotion { proxy.scrollTo(id) } else { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) } }
                        }
                    }
                    .frame(width: 300)
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.025))
                    Divider().opacity(0.4)
                    Group {
                        if let r = selectedRecord {
                            JobDetail(center: center, record: r)
                        } else {
                            Text("Select a job").foregroundStyle(LensInk.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: LensRadius.panel, style: .continuous))
        .lensCard(cornerRadius: LensRadius.panel)
    }
}

/// Colour and symbol per state (the orb segment uses the same).
enum JobLook {
    static func color(_ s: JobState) -> Color {
        switch s {
        case .queued, .running: .accentColor
        case .ready: .orange
        case .done: .green
        case .failed, .interrupted: .red
        case .cancelled: .secondary
        }
    }

    static func symbol(_ r: JobRecord) -> String {
        if r.kind == .edit { return r.message == "Undone" ? "arrow.uturn.backward.circle" : "text.badge.checkmark" }
        switch r.state {
        case .queued: return "hourglass"
        case .running: return r.kind == .transfer ? (r.actionID == "path-scp-down" ? "arrow.down.circle" : "arrow.up.circle") : "gearshape.2"
        case .ready: return "eye.circle.fill"
        case .done: return "checkmark.circle.fill"
        case .failed: return "xmark.octagon.fill"
        case .cancelled: return "slash.circle"
        case .interrupted: return "exclamationmark.triangle.fill"
        }
    }
}

struct JobRow: View {
    let record: JobRecord
    let selected: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: JobLook.symbol(record))
                    .foregroundStyle(record.kind == .edit ? .secondary : JobLook.color(record.state))
                    .font(.system(size: 14)).frame(width: 18).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(JobTitles.clip(record.title, 40)).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.tail)
                        .help(record.title)
                    Text(subtitle(now: ctx.date)).font(.system(size: 11)).foregroundStyle(LensInk.dim).lineLimit(1).truncationMode(.tail)
                    if record.state == .running {
                        if let f = record.progress?.fraction {
                            ProgressView(value: f).controlSize(.small)
                        } else {
                            ProgressView().progressViewStyle(.linear).controlSize(.small)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(selected ? LensInk.accent.opacity(0.14) : (!record.seen && record.state.isFinished ? Color.primary.opacity(0.05) : .clear),
                        in: RoundedRectangle(cornerRadius: LensRadius.row, style: .continuous))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: LensRadius.row, style: .continuous)
                        .strokeBorder(LensInk.accent.opacity(0.50), lineWidth: 0.8)
                }
            }
            .contentShape(Rectangle())
        }
    }

    private func subtitle(now: Date) -> String {
        var parts: [String] = []
        if !record.appName.isEmpty { parts.append(record.appName) }
        switch record.state {
        case .running:
            parts.append(JobRecord.elapsed(record.duration(now: now)))
            if let p = record.progress, !p.summary.isEmpty { parts.append(p.summary) } else if let l = record.lastLine { parts.append(l) }
        case .queued:
            parts.append("waiting for a free slot on \(record.host ?? "the server")")
        default:
            parts.append(record.state.label)
            parts.append(Self.relative(record.ended ?? record.started, now: now))
        }
        return parts.joined(separator: " · ")
    }

    static func relative(_ d: Date, now: Date) -> String {
        let s = Int(now.timeIntervalSince(d))
        if s < 60 { return "just now" }
        if s < 3600 { return "\(s / 60) min ago" }
        if s < 86400 { return "\(s / 3600) h ago" }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}

struct JobDetail: View {
    private let colorScheme = ColorScheme.dark   // cards are always dark (lensCard)
    let center: JobCenter
    let record: JobRecord
    @State private var savedOutput = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: JobLook.symbol(record)).foregroundStyle(JobLook.color(record.state)).font(.system(size: 16))
                Text(record.title).font(.system(size: 14, weight: .semibold)).lineLimit(2).truncationMode(.middle)
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(meta(now: ctx.date)).font(.system(size: 11)).foregroundStyle(LensInk.dim)
            }
            if record.state == .running {
                VStack(alignment: .leading, spacing: 4) {
                    if let f = record.progress?.fraction { ProgressView(value: f) } else { ProgressView().progressViewStyle(.linear) }
                    if let p = record.progress, !p.summary.isEmpty {
                        Text(p.summary).font(.system(size: 11, design: .monospaced)).foregroundStyle(LensInk.dim)
                    }
                }
            }
            if let m = record.message, !m.isEmpty, record.state.isFinished {
                Text(m).font(.system(size: 12))
                    .foregroundStyle(record.state == .failed || record.state == .interrupted ? .red : .primary)
                    .textSelection(.enabled).lineLimit(5).fixedSize(horizontal: false, vertical: true)
            }
            actions
            if record.kind != .edit {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Output").font(.system(size: 11, weight: .medium)).foregroundStyle(LensInk.dim)
                    output
                }
                .padding(.top, 2)
            } else {
                Spacer()
            }
        }
        .padding(14)
        .onAppear { reload() }
        .onChange(of: record.id) { reload() }
        .onChange(of: record.state) { reload() }
    }

    private func reload() { savedOutput = record.state.isActive ? "" : center.output(record.id) }

    private func meta(now: Date) -> String {
        var parts = [record.state.label]
        if !record.appName.isEmpty { parts.append("from \(record.appName)") }
        parts.append("started \(record.started.formatted(date: .omitted, time: .shortened))")
        parts.append(JobRecord.elapsed(record.duration(now: now)))
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 8) {
            if record.state.isActive {
                Button("Cancel") { center.cancel(record.id) }.keyboardShortcut(".", modifiers: .command)
            }
            if let entry = GrammarFast.entryID(fromSubject: record.subject) {
                Button("Open in Grammar fast") { center.openGrammar?(entry) }.keyboardShortcut(.defaultAction)
            }
            if record.state == .ready, center.readyResult(record.id) != nil {
                Button("Open result") { center.open(record.id) }.keyboardShortcut(.defaultAction)
            }
            if record.state == .done, let p = record.reveal, FileManager.default.fileExists(atPath: p) {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
            }
            if record.kind == .edit, record.canUndo {
                Button("Undo") { center.undoLatestEdit?() }
            }
            if center.canRetry(record.id) {
                Button("Retry") { center.retry(record.id) }
            }
            if record.kind != .edit, GrammarFast.entryID(fromSubject: record.subject) == nil {
                Button("Copy output") { ActivityPanel.copyOutput(record, center: center) }
            }
            Spacer()
            if record.state.isFinished {
                Button { center.remove(record.id) } label: { Image(systemName: "trash").font(.system(size: 11)) }
                    .buttonStyle(.borderless).foregroundStyle(LensInk.dim).help("Remove from history")
            }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
    }

    private var liveText: String { ActivityPanel.liveText(record, center: center) }

    private var output: some View {
        let text = record.state.isActive ? liveText : savedOutput
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(text.isEmpty ? (record.state.isActive ? "Waiting for output…" : "(no output)") : text)
                        .font(.system(size: 11, design: .monospaced))
                        .lineSpacing(2)
                        .foregroundStyle(text.isEmpty ? LensInk.dim : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(10)
            }
            .scrollIndicators(.automatic)
            .background(colorScheme == .dark ? Color.black.opacity(0.28) : Color.black.opacity(0.045),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75))
            .onChange(of: text) { proxy.scrollTo("end", anchor: .bottom) }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
        }
    }
}
