import SwiftUI
import AppKit
import LensCore

/// The read-only result pane of Grammar fast…: the polished text (or, with "Show original", yours) with the changed words marked in place.
/// A mark is a lighter fill, a heavier weight AND an underline, so it reads over every photo and without colour. The marks are display
/// attributes only: a copy from this pane writes plain text (`PlainCopyTextView.writablePasteboardTypes`), and the copy buttons and the
/// saved result file never see them.
/// Usage: `GrammarResultText(text: out, marks: ranges, focused: model.grammarOutputFocused) { model.grammarOutputFocused = $0 }`
struct GrammarResultText: NSViewRepresentable {
    let text: String
    let marks: [NSRange]
    let focused: Bool
    let onFocus: (Bool) -> Void

    final class Coordinator { var shown: (String, [NSRange])? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let tv = PlainCopyTextView(frame: .zero)
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.isRichText = false
        tv.allowsUndo = false
        tv.textContainerInset = NSSize(width: 3, height: 8)   // + the 5 pt line-fragment padding = the 8 pt of the box above
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.setAccessibilityLabel("Result")
        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? PlainCopyTextView else { return }
        tv.onFocus = onFocus
        let c = context.coordinator
        if c.shown?.0 != text || c.shown?.1 != marks {
            c.shown = (text, marks)
            tv.textStorage?.setAttributedString(Self.attributed(text, marks: marks))
            tv.setSelectedRange(NSRange(location: 0, length: 0))
        }
        if focused, let w = tv.window, w.firstResponder !== tv {
            DispatchQueue.main.async { [weak tv] in if let tv, let w = tv.window { w.makeFirstResponder(tv) } }
        }
    }

    /// `text` in the panel's ink, `marks` (UTF-16 ranges) filled, semibold and underlined.
    static func attributed(_ text: String, marks: [NSRange]) -> NSAttributedString {
        let ink = LensInk.nsColor(ThemeStore.current.text)
        let out = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: ink])
        let strong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let n = (text as NSString).length
        for r in marks where r.location >= 0 && r.location + r.length <= n && r.length > 0 {
            out.addAttributes([
                .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
                .backgroundColor: NSColor.white.withAlphaComponent(strong ? 0.42 : 0.24),
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: ink,
            ], range: r)
        }
        return out
    }
}

/// Selecting and copying here gives the plain words: no fill, weight or underline reaches the clipboard (or a drag).
final class PlainCopyTextView: NSTextView {
    var onFocus: ((Bool) -> Void)?
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { DispatchQueue.main.async { [weak self] in self?.onFocus?(true) } }
        return ok
    }
    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { DispatchQueue.main.async { [weak self] in self?.onFocus?(false) } }
        return ok
    }
}
