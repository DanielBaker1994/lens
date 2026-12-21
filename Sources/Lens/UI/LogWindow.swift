import AppKit
import LensCore

/// "Lens Logs": a normal, resizable window on `~/Library/Logs/lens/lens.log` (and `lens.log.1`, greyed, above it): path + version in the
/// header, a monospaced selectable view scrolled to the newest line and refreshed every second while open, a filter, and Copy Path /
/// Reveal in Finder / Open in TextEdit / Copy All. From the menu bar's View Logs…, ⌘K, `Lens logs --open`.
/// Usage: `LogWindow.shared.show()`
@MainActor
final class LogWindow: NSObject, NSWindowDelegate, NSSearchFieldDelegate {
    static let shared = LogWindow()

    private var window: NSWindow?
    private let textView = NSTextView()
    private let scroll = NSScrollView()
    private let filterField = NSSearchField()
    private let countLabel = NSTextField(labelWithString: "")
    private var timer: Timer?
    private var signature = ""
    private var shown: [LogView.Line] = []

    var isVisible: Bool { window?.isVisible ?? false }

    func show() {
        let w = window ?? build()
        window = w
        signature = ""
        refresh(force: true)
        if !w.isVisible { w.center() }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(force: false) }
        }
        Log.info("logs", "window opened")
    }

    func windowWillClose(_ notification: Notification) { timer?.invalidate(); timer = nil }

    func controlTextDidChange(_ obj: Notification) { refresh(force: true) }

    // MARK: window

    private func build() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 620),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "Lens Logs"
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.minSize = NSSize(width: 560, height: 320)
        w.setFrameAutosaveName("LensLogs")

        let path = NSTextField(labelWithString: Log.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
        path.isSelectable = true
        path.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        path.lineBreakMode = .byTruncatingMiddle
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let version = NSTextField(labelWithString: "Lens \(AppVersion.display)")
        version.isSelectable = true
        version.textColor = .secondaryLabelColor
        version.font = .systemFont(ofSize: 12)
        let header = NSStackView(views: [path, NSView(), version])
        header.orientation = .horizontal
        header.spacing = 8

        filterField.placeholderString = "Filter (case-insensitive)"
        filterField.delegate = self
        filterField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        countLabel.textColor = .secondaryLabelColor
        countLabel.font = .systemFont(ofSize: 11)
        func button(_ title: String, _ sel: Selector) -> NSButton {
            let b = NSButton(title: title, target: self, action: sel)
            b.bezelStyle = .rounded
            b.controlSize = .small
            return b
        }
        let bar = NSStackView(views: [filterField, countLabel, button("Copy Path", #selector(copyPath)), button("Reveal in Finder", #selector(reveal)),
                                      button("Open in TextEdit", #selector(openInTextEdit)), button("Copy All", #selector(copyAll))])
        bar.orientation = .horizontal
        bar.spacing = 8

        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.usesFindBar = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.backgroundColor = .textBackgroundColor
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .bezelBorder

        let root = NSStackView(views: [header, bar, scroll])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 8
        root.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 12, right: 12)
        for v in [header, bar, scroll] { v.translatesAutoresizingMaskIntoConstraints = false }
        w.contentView = root
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12), header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12), bar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12), scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
        ])
        return w
    }

    // MARK: content

    private func fileSignature(_ urls: [URL]) -> String {
        urls.map { u -> String in
            let a = try? FileManager.default.attributesOfItem(atPath: u.path)
            return "\(a?[.size] ?? 0)-\((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        }.joined(separator: "|") + "|" + filterField.stringValue
    }

    /// Reloads when a file changed (or the filter did); keeps the view at the newest line unless the reader scrolled up.
    private func refresh(force: Bool) {
        let urls = Log.paths()
        let sig = fileSignature(urls)
        guard force || sig != signature else { return }
        signature = sig
        let current = (try? String(contentsOf: Log.url, encoding: .utf8)) ?? ""
        let old = urls.count > 1 ? try? String(contentsOf: urls[0], encoding: .utf8) : nil
        shown = LogView.lines(old: old, current: current, filter: filterField.stringValue)

        let clip = scroll.contentView.bounds
        let atEnd = force || clip.maxY >= textView.frame.height - 24
        let font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        let out = NSMutableAttributedString()
        for (i, l) in shown.enumerated() {
            out.append(NSAttributedString(string: l.text + (i < shown.count - 1 ? "\n" : ""), attributes: [
                .font: font, .foregroundColor: l.isOld ? NSColor.tertiaryLabelColor : (l.text.contains(" ERROR ") ? NSColor.systemRed : NSColor.labelColor),
            ]))
        }
        textView.textStorage?.setAttributedString(out)
        countLabel.stringValue = "\(shown.count) line\(shown.count == 1 ? "" : "s")" + (shown.count == LogView.maxLines ? " (newest \(LogView.maxLines))" : "")
        if atEnd { textView.scrollToEndOfDocument(nil) }
    }

    // MARK: buttons

    @objc private func copyPath() {
        TextIO.setClipboard(Log.url.path)
        countLabel.stringValue = "Path copied"
    }
    @objc private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([Log.url]) }
    @objc private func openInTextEdit() { TextFiles.open(Log.url) }
    @objc private func copyAll() {
        TextIO.setClipboard(LogView.plain(shown))
        countLabel.stringValue = "Copied \(shown.count) lines"
    }
}
