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
}
