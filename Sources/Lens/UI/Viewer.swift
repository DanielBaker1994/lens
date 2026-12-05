import AppKit
import SwiftUI

/// A light photo viewer: a floating panel over the app you are in. ←/→ other images in the same folder,
/// ⌘C copy the image, ⌘R reveal in Finder, esc close. Usage: `Viewer.shared.show(url)`
@MainActor
final class Viewer {
    static let shared = Viewer()
    static let imageTypes: Set<String> = ["png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "tiff", "tif", "bmp"]

    private var panel: NSPanel?
    private var files: [URL] = []
    private var index = 0
    private var monitor: Any?
    private let model = ViewerModel()
    /// the app to give focus back to on close
    private var returnTo: NSRunningApplication?
    var isVisible: Bool { panel?.isVisible ?? false }

    static func isImage(_ url: URL) -> Bool { imageTypes.contains(url.pathExtension.lowercased()) }

    func show(_ url: URL, returnTo pid: pid_t? = nil) {
        if let pid { returnTo = NSRunningApplication(processIdentifier: pid) }
        let dir = url.deletingLastPathComponent()
        files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [url])
            .filter(Self.isImage).sorted { $0.lastPathComponent < $1.lastPathComponent }
        index = files.firstIndex(of: url) ?? 0
        if files.isEmpty { files = [url] }
        if panel == nil { build() }
        load()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let v = screen?.visibleFrame, let p = panel {
            p.setFrame(NSRect(x: v.midX - v.width * 0.35, y: v.midY - v.height * 0.4, width: v.width * 0.7, height: v.height * 0.8), display: true)
        }
        if pid == nil, let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() { returnTo = front }
        NSApp.activate()
        panel?.makeKeyAndOrderFront(nil)
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                let code = e.keyCode, cmd = e.modifierFlags.contains(.command), ch = e.charactersIgnoringModifiers ?? ""
                let used = MainActor.assumeIsolated { () -> Bool in
                    guard let self, self.panel?.isKeyWindow == true else { return false }
                    return self.key(code, cmd, ch)
                }
                return used ? nil : e
            }
        }
        Log.info("viewer", "showing \(url.path)")
    }

    private func key(_ code: UInt16, _ cmd: Bool, _ ch: String) -> Bool {
        switch code {
        case 53: close(); return true
        case 123: step(-1); return true
        case 124: step(1); return true
        default: break
        }
        if cmd && ch == "c", let img = model.image {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([img])
            Log.info("viewer", "copied image \(files[index].lastPathComponent)")
            return true
        }
        if cmd && ch == "r" { NSWorkspace.shared.activateFileViewerSelecting([files[index]]); return true }
        return false
    }

    private func step(_ d: Int) {
        guard files.count > 1 else { return }
        index = (index + d + files.count) % files.count
        load()
    }

    private func load() {
        let url = files[index]
        model.image = NSImage(contentsOf: url)
        model.title = "\(url.lastPathComponent)  ·  \(index + 1)/\(files.count)"
    }

    private func close() {
        panel?.orderOut(nil)
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        returnTo?.activate()
        Log.info("viewer", "closed")
    }

    private func build() {
        let p = ViewerPanel(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.borderless, .nonactivatingPanel, .resizable],
                            backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.contentView = NSHostingView(rootView: ViewerView(model: model))
        panel = p
    }
}

final class ViewerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
@Observable
final class ViewerModel {
    var image: NSImage?
    var title = ""
}

struct ViewerView: View {
    @Bindable var model: ViewerModel
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.title).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text("←/→  ⌘C copy  ⌘R reveal  esc close").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            if let img = model.image {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: .infinity, maxHeight: .infinity).padding(10)
            } else {
                Text("Can't show this file").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
