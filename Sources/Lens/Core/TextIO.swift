import AppKit
import CoreGraphics

/// Gets text out of, and puts text back into, the app in front: ⌘A/⌘C/⌘V with the clipboard restored afterwards.
/// Posting keys needs Accessibility. Usage: `let t = await TextIO.copy(selectAll: true); await TextIO.paste(t, selectAll: true)`
@MainActor
enum TextIO {
    typealias Saved = [[NSPasteboard.PasteboardType: Data]]

    /// ⌘C (after ⌘A when selectAll) and wait up to 0.6 s for the clipboard to change; the old clipboard is put back.
    static func copy(selectAll: Bool) async -> String? {
        let pb = NSPasteboard.general
        let saved = save(pb)
        let before = pb.changeCount
        if selectAll {
            key(0, .maskCommand)   // a
            try? await Task.sleep(for: .milliseconds(60))
        }
        key(8, .maskCommand)       // c
        var text: String?
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(20))
            if pb.changeCount != before { text = pb.string(forType: .string); break }
        }
        restore(saved, pb)
        return text
    }

    /// Replace the selection (or, with selectAll, the whole field) with `text` via ⌘V; the old clipboard is put back.
    static func paste(_ text: String, selectAll: Bool, html: String? = nil) async {
        let pb = NSPasteboard.general
        let saved = save(pb)
        pb.clearContents()
        if let html { pb.setString(html, forType: .html) }   // Outlook / browsers take the rich version
        pb.setString(text, forType: .string)
        if selectAll {
            key(0, .maskCommand)
            try? await Task.sleep(for: .milliseconds(60))
        }
        try? await Task.sleep(for: .milliseconds(40))
        key(9, .maskCommand)       // v
        try? await Task.sleep(for: .milliseconds(500))
        restore(saved, pb)
    }

    /// ⌘C in Finder (or any app that copies files) → the file paths; the old clipboard is put back.
    static func copyFiles() async -> [String] {
        let pb = NSPasteboard.general
        let saved = save(pb)
        let before = pb.changeCount
        key(8, .maskCommand)
        var paths: [String] = []
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(20))
            if pb.changeCount != before {
                let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
                paths = urls.map(\.path)
                break
            }
        }
        restore(saved, pb)
        return paths
    }

    /// Webex: open the chat, then paste the files into its message box (an attachment waiting for you, never sent).
    /// The clipboard keeps the file paths afterwards, so "copy path" comes for free.
    static func attach(_ paths: [String], inChat room: String) async {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
        pb.setString(paths.joined(separator: "\n"), forType: .string)
        Webex.open(room: room)
        try? await Task.sleep(for: .milliseconds(1500))   // Webex switches chat and focuses its message box
        NSRunningApplication.runningApplications(withBundleIdentifier: "Cisco-Systems.Spark").first?.activate()
        try? await Task.sleep(for: .milliseconds(300))
        key(9, .maskCommand)   // ⌘V: attaches; no Enter is ever sent
    }

    static func setClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func key(_ code: CGKeyCode, _ flags: CGEventFlags) {
        guard let src = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private static func save(_ pb: NSPasteboard) -> Saved {
        (pb.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
            return d
        }
    }

    private static func restore(_ saved: Saved, _ pb: NSPasteboard) {
        pb.clearContents()
        guard !saved.isEmpty else { return }
        pb.writeObjects(saved.map { entry in
            let item = NSPasteboardItem()
            for (t, data) in entry { item.setData(data, forType: t) }
            return item
        })
    }
}
