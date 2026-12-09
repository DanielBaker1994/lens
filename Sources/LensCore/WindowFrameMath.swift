import CoreGraphics
import Foundation

/// Pure geometry for resizing a panel the user has dragged: keep the corner they placed (top-right for the popup,
/// top-left for the Review drawer), apply the new size, and clamp inside the screen's visible frame (Cocoa coordinates).
/// Usage: `WindowFrameMath.resize(keepingTopRightOf: panel.frame, to: size, in: screen.visibleFrame)`
public enum WindowFrameMath {
    /// Gap kept between the panel and the screen's visible edges.
    public static let edgeMargin: CGFloat = 8

    /// `frame` resized to `size` with its top-right corner fixed, then clamped inside `visible`.
    public static func resize(keepingTopRightOf frame: CGRect, to size: CGSize, in visible: CGRect?) -> CGRect {
        let f = CGRect(x: frame.maxX - size.width, y: frame.maxY - size.height, width: size.width, height: size.height)
        return visible.map { clamp(f, in: $0) } ?? f
    }

    /// `frame` resized to `size` with its top-left corner fixed, then clamped inside `visible`.
    public static func resize(keepingTopLeftOf frame: CGRect, to size: CGSize, in visible: CGRect?) -> CGRect {
        let f = CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height)
        return visible.map { clamp(f, in: $0) } ?? f
    }

    /// `frame` moved the least needed to sit inside `visible` with `edgeMargin` to spare. Too wide: pinned left;
    /// too tall: pinned to the top, so the header (the drag handle) stays reachable.
    public static func clamp(_ frame: CGRect, in visible: CGRect) -> CGRect {
        var f = frame
        let minX = visible.minX + edgeMargin, maxX = visible.maxX - f.width - edgeMargin
        f.origin.x = maxX < minX ? minX : min(max(f.origin.x, minX), maxX)
        let minY = visible.minY + edgeMargin, maxY = visible.maxY - f.height - edgeMargin
        f.origin.y = maxY < minY ? maxY : min(max(f.origin.y, minY), maxY)
        return f
    }

    // MARK: drag-out surfaces (UI audit F1)

    /// Width of a palette step you drag files out of (`.fileSet`): compact, so the app you drop into stays in view.
    public static let dragOutWidth: CGFloat = 360
    /// Marking (`.mark`) lists monospaced names: a little wider, still beside the terminal's text.
    public static let markWidth: CGFloat = 440
    /// Narrowest a drag-out surface gets to fit beside the target; below this it docks to a screen edge instead.
    public static let dragOutMinWidth: CGFloat = 280   // over a mail app's folder list is fine, over the message is not
    /// The marking picker never takes more than this share of the screen's height.
    public static let markHeightShare: CGFloat = 0.6

    /// The one placement rule for every surface you drag out of (the palette's `.fileSet` and `.mark`, like the File
    /// Sets window): beside `content` (the field or window you drop into) on the side with more free screen, never over
    /// it, its top level with the content's top. When neither side has room for `dragOutMinWidth`, it docks to the
    /// screen edge opposite the caret (`caretX`; nil = the content's left edge, where text starts), so the text you
    /// look at stays clear. Cocoa coordinates; the result is always inside `visible`.
    public static func dragOutFrame(size: CGSize, avoiding content: CGRect, in visible: CGRect, caretX: CGFloat? = nil) -> CGRect {
        let m = edgeMargin
        let height = min(size.height, visible.height - 2 * m)
        let leftRoom = content.minX - visible.minX - 2 * m
        let rightRoom = visible.maxX - content.maxX - 2 * m
        let top = min(content.maxY, visible.maxY - m)
        let y = max(visible.minY + m, top - height)
        let room = max(leftRoom, rightRoom)
        if room >= min(size.width, dragOutMinWidth) {
            let w = min(size.width, room)
            let x = rightRoom >= leftRoom ? content.maxX + m : content.minX - m - w
            return CGRect(x: x, y: y, width: w, height: height)
        }
        let w = min(size.width, visible.width - 2 * m)
        let caret = caretX ?? content.minX
        let x = caret < visible.midX ? visible.maxX - m - w : visible.minX + m
        return CGRect(x: x, y: y, width: w, height: height)
    }
}
