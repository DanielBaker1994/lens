import AppKit
import SwiftUI

/// A transparent layer over a SwiftUI row that drags real files out of Lens (any number at once, copy only, so the
/// target app gets the originals' contents and nothing is moved), passes plain clicks back, and shows a right-click
/// menu. Usage: `row.overlay(FileDragArea(urls: { files }, onClick: { select() }, menu: { buildMenu() }))`
struct FileDragArea: NSViewRepresentable {
    /// The files a drag starting here carries (asked when the drag starts, so it follows the current selection).
    var urls: () -> [URL]
    /// A click that did not turn into a drag; the flags say whether ⌘ / ⇧ were held.
    var onClick: (NSEvent.ModifierFlags) -> Void = { _ in }
    var onDoubleClick: () -> Void = {}
    /// Right-click (or ⌃-click) menu; nil = none.
    var menu: () -> NSMenu? = { nil }
    var onDragStart: (Int) -> Void = { _ in }

    func makeNSView(context: Context) -> FileDragNSView { FileDragNSView() }

    func updateNSView(_ v: FileDragNSView, context: Context) {
        v.urls = urls
        v.onClick = onClick
        v.onDoubleClick = onDoubleClick
        v.menuProvider = menu
        v.onDragStart = onDragStart
    }
}

final class FileDragNSView: NSView, NSDraggingSource {
    var urls: () -> [URL] = { [] }
    var onClick: (NSEvent.ModifierFlags) -> Void = { _ in }
    var onDoubleClick: () -> Void = {}
    var menuProvider: () -> NSMenu? = { nil }
    var onDragStart: (Int) -> Void = { _ in }
    private var downAt: NSPoint?
    private var dragging = false
    /// The palette is movable by its background: while a row is pressed it must not follow the mouse.
    private var lockedWindow: NSWindow?
    private var wasMovable = true

    private func lockWindow() {
        guard lockedWindow == nil, let w = window else { return }
        lockedWindow = w
        wasMovable = w.isMovable
        w.isMovable = false
    }

    private func unlockWindow() {
        lockedWindow?.isMovable = wasMovable
        lockedWindow = nil
    }

    /// The row is not a handle for moving the palette window.
    override var mouseDownCanMoveWindow: Bool { false }

    /// Rows of draggable files on screen per window: while any are there, the window is not movable by its
    /// background (AppKit decides that before the row sees the press), so a drag takes files, not the window.
    /// The palette's header and footer still move it (`.windowDragArea()`).
    @MainActor private static var live: [ObjectIdentifier: (count: Int, wasMovable: Bool)] = [:]

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let w = window {
            let id = ObjectIdentifier(w)
            if var e = Self.live[id] {
                e.count -= 1
                if e.count <= 0 { w.isMovableByWindowBackground = e.wasMovable; Self.live[id] = nil } else { Self.live[id] = e }
            }
        }
        if let w = newWindow {
            let id = ObjectIdentifier(w)
            if var e = Self.live[id] { e.count += 1; Self.live[id] = e } else {
                Self.live[id] = (1, w.isMovableByWindowBackground)
                w.isMovableByWindowBackground = false
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), let m = menuProvider() {
            NSMenu.popUpContextMenu(m, with: event, for: self)
            return
        }
        downAt = event.locationInWindow
        dragging = false
        lockWindow()
        if event.clickCount == 2 { onDoubleClick(); downAt = nil }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downAt, !dragging else { return }
        let p = event.locationInWindow
        guard hypot(p.x - start.x, p.y - start.y) > 4 else { return }
        let files = urls()
        guard !files.isEmpty else { return }
        dragging = true
        let origin = convert(start, from: nil)
        let items: [NSDraggingItem] = files.enumerated().map { i, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            let off = CGFloat(min(i, 6)) * 4
            item.setDraggingFrame(NSRect(x: origin.x - 16 + off, y: origin.y - 16 - off, width: 32, height: 32), contents: icon)
            return item
        }
        onDragStart(files.count)
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .pile
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        if downAt != nil, !dragging { onClick(event.modifierFlags) }
        downAt = nil
        dragging = false
        unlockWindow()
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        unlockWindow()
        downAt = nil
        dragging = false
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider() }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []   // never .move / .generic: Finder would move the originals
    }
}

/// A menu item that runs a closure (for menus built next to the rows they act on).
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, symbol: String? = nil, enabled: Bool = true, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: enabled ? #selector(fire) : nil, keyEquivalent: "")
        target = self
        isEnabled = enabled
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { run() }
}
