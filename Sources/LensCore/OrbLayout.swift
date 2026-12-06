import CoreGraphics
import Foundation

/// Pure geometry for the draggable floating Lens orb: click-vs-drag threshold, placing the default anchor plus the
/// user's saved per-app offset, and clamping so the orb always stays inside the visible screen (Cocoa coordinates).
/// Usage: `OrbLayout.place(anchor: a, offset: saved, visualSize: s, in: screen.visibleFrame)` → the orb's center.
public enum OrbLayout {
    /// Total pointer movement (pt) at or above which a press becomes a drag instead of a click.
    public static let dragThreshold: CGFloat = 4
    /// Gap kept between the orb's visible capsule and the screen's visible edges.
    public static let edgeMargin: CGFloat = 8

    /// True once the pointer has moved `dragThreshold` pt or more from where the press started.
    public static func isDrag(from start: CGPoint, to now: CGPoint) -> Bool {
        hypot(now.x - start.x, now.y - start.y) >= dragThreshold
    }

    /// `center` moved the least needed so a `visualSize` capsule sits inside `visible` with `edgeMargin` to spare.
    /// A screen too small for the capsule centers it on that axis.
    public static func clamp(center: CGPoint, visualSize: CGSize, in visible: CGRect) -> CGPoint {
        func axis(_ v: CGFloat, half: CGFloat, lo: CGFloat, hi: CGFloat) -> CGFloat {
            let a = lo + half + edgeMargin, b = hi - half - edgeMargin
            return a > b ? (lo + hi) / 2 : min(max(v, a), b)
        }
        return CGPoint(x: axis(center.x, half: visualSize.width / 2, lo: visible.minX, hi: visible.maxX),
                       y: axis(center.y, half: visualSize.height / 2, lo: visible.minY, hi: visible.maxY))
    }

    /// Where the orb goes: the default `anchor` shifted by the saved `offset`, clamped inside `visible`.
    public static func place(anchor: CGPoint, offset: CGVector, visualSize: CGSize, in visible: CGRect) -> CGPoint {
        clamp(center: CGPoint(x: anchor.x + offset.dx, y: anchor.y + offset.dy), visualSize: visualSize, in: visible)
    }

    /// Offset to save after a drop at `dropped`: measured to the clamped spot, so a stored offset never points off screen.
    /// Offsets within half a point of the anchor snap to zero.
    public static func offset(dropped: CGPoint, anchor: CGPoint, visualSize: CGSize, in visible: CGRect) -> CGVector {
        let c = clamp(center: dropped, visualSize: visualSize, in: visible)
        let d = CGVector(dx: (c.x - anchor.x).rounded(), dy: (c.y - anchor.y).rounded())
        return isZero(d) ? .zero : d
    }

    public static func isZero(_ v: CGVector) -> Bool { abs(v.dx) < 0.5 && abs(v.dy) < 0.5 }

    /// UserDefaults keys for one app's saved offset.
    public static func defaultsKeys(bundleID: String) -> (x: String, y: String) {
        ("orb.offsetX.\(bundleID)", "orb.offsetY.\(bundleID)")
    }
}
