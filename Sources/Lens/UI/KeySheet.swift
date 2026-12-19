import AppKit
import LensCore
import SwiftUI

/// The key sheet: ⌘/ shows the keys of the step in front (its own, then every palette step's, then the global ones),
/// Hyper+/ shows every Lens key. One table, `LensKeys` in LensCore, also feeds `Lens keys --json` and the guard.
/// Usage: `keySheet.show(scope: .recent)` · `keySheet.show(scope: nil)` (everything) · Esc, ⌘/ or ⌘W close it.
@MainActor
final class KeySheet {
    private let panel = SheetPanel()
    private var previousApp: NSRunningApplication?
    private var keyMonitor: Any?
    var isVisible: Bool { panel.isVisible }
    /// true = a palette is under the sheet and took the focus back; false = hand focus to the app the sheet came from
    var onHide: (() -> Bool)?

    func show(scope: KeyScope?, plan: HotkeyPlan) {
        PhotoStore.shared.panelOpened()
        let rows = scope.map { LensKeys.sheet(for: $0, plan: plan) } ?? LensKeys.everything(plan: plan)
        let title = scope.map { "Keys: \($0.title)" } ?? "Every Lens key"
        let host = NSHostingView(rootView: KeySheetView(title: title, rows: rows, close: { [weak self] in self?.hide() }))
        host.wantsLayer = true
        host.layer?.cornerRadius = LensRadius.panel
        host.layer?.masksToBounds = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = host
        panel.onCancel = { [weak self] in self?.hide() }
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let size = NSSize(width: 560, height: min(620, max(240, screen.height - 120)))
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2 + 40, width: size.width, height: size.height), display: true)
        if !panel.isVisible {
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front?.processIdentifier == getpid() ? previousApp : front
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        Log.info("keys", "sheet shown: \(title), \(rows.count) rows")
    }

    func hide() {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        Log.info("keys", "sheet closed")
        if onHide?() != true, NSApp.isActive { previousApp?.activate() }
    }

    private func installKeyMonitor() {
        if keyMonitor != nil { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let key = KeyStroke(e)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.panel.isVisible else { return false }   // the sheet is modal: any Lens key press while it is up reaches this first
                switch NavigationKey.classify(key) {
                case .escape, .closeNow, .showKeys, .accept: self.hide(); return true
                default: return false
                }
            }
            return consumed ? nil : e
        }
    }

    private final class SheetPanel: NSPanel {
        var onCancel: (() -> Void)?
        init() {
            super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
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
    }
}

private struct KeySheetView: View {
    let title: String
    let rows: [KeyRow]
    let close: () -> Void

    private var groups: [(scope: String, rows: [KeyRow])] {
        var out: [(String, [KeyRow])] = []
        for r in rows {
            if let i = out.firstIndex(where: { $0.0 == r.scope }) { out[i].1.append(r) } else { out.append((r.scope, [r])) }
        }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(LensInk.text)
                Spacer()
                Button(action: close) { LensCloseChip(size: 24) }.buttonStyle(.plain)
            }
            .padding(.horizontal, 16).frame(height: 44).windowDragArea().lensHeaderStrip()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(groups, id: \.scope) { g in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(KeyScope(rawValue: g.scope)?.title ?? g.scope)
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(LensInk.dim)
                            ForEach(Array(g.rows.enumerated()), id: \.offset) { _, r in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text(r.keys).font(.system(size: 12, design: .monospaced)).foregroundStyle(LensInk.accent)
                                        .frame(width: 170, alignment: .leading)
                                    Text(r.does).font(.system(size: 12)).foregroundStyle(LensInk.text)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            Text("Esc  ⌘/  ⌘W  Close").font(.system(size: 11)).foregroundStyle(LensInk.dim).frame(height: 28)
        }
        .lensCard(cornerRadius: LensRadius.panel)
    }
}
