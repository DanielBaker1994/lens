import CoreGraphics
import Foundation

/// Pure geometry for live-check underlines: sanity filters, AX/Cocoa normalization, move translation and the
/// map from a text field's value onto the web engine's `AXStaticText` leaves.
/// Usage: `UnderlineLayout.normalizedAXRect(r, in: field, primaryScreenHeight: h)` → a rect safe to draw, or nil.
public enum UnderlineLayout {
    public static let maxWordWidth: CGFloat = 320

    /// A rect looks like one word/phrase on one line and lies fully inside `field` (both AX, top-left origin).
    /// Never clamped: an offscreen or oversized rect is dropped, so no garbage bar can be drawn.
    public static func isPlausibleWordRect(_ r: CGRect, in field: CGRect, tolerance: CGFloat = 0.5) -> Bool {
        guard [r.minX, r.minY, r.width, r.height].allSatisfy(\.isFinite), !r.isNull else { return false }
        guard r.width > 2, r.width < min(maxWordWidth, field.width * 0.65),
              r.height > 6, r.height < 48 else { return false }
        return field.insetBy(dx: -tolerance, dy: -tolerance).contains(r)
    }

    /// Web engines have returned both AX (top-left) and Cocoa (bottom-left) rects for text ranges.
    /// Returns the AX rect when either reading is plausible inside `field`, else nil.
    public static func normalizedAXRect(_ r: CGRect, in field: CGRect, primaryScreenHeight h: CGFloat) -> CGRect? {
        if isPlausibleWordRect(r, in: field) { return r }
        let flipped = CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
        return isPlausibleWordRect(flipped, in: field) ? flipped : nil
    }

    /// Engines that can't measure a range sometimes answer with the whole element's frame: reject that.
    public static func looksLikeWholeElement(_ r: CGRect, elementFrame: CGRect?, rangeLength: Int, elementTextLength: Int) -> Bool {
        guard let e = elementFrame, elementTextLength > rangeLength + 3 else { return false }
        return abs(r.minX - e.minX) < 1 && abs(r.minY - e.minY) < 1 && abs(r.width - e.width) < 1 && abs(r.height - e.height) < 1
    }

    /// Offset between two frames of the same size (window/field moved, text unchanged). nil when the size changed.
    public static func translation(from old: CGRect, to new: CGRect) -> CGVector? {
        guard abs(old.width - new.width) < 0.5, abs(old.height - new.height) < 0.5 else { return nil }
        return CGVector(dx: new.minX - old.minX, dy: new.minY - old.minY)
    }

    /// AX word rect → rect local to the underline panel covering AX `field` (bottom-left origin, like an NSView).
    /// nil when it isn't plausible or would draw on the field's bottom border (underline sits 1 pt above minY).
    public static func localRect(_ r: CGRect, inAXField f: CGRect) -> CGRect? {
        guard isPlausibleWordRect(r, in: f) else { return nil }
        let local = CGRect(x: r.minX - f.minX, y: f.maxY - r.maxY, width: r.width, height: r.height)
        guard local.minY >= 2 else { return nil }
        return local
    }

    /// Visible part of a text field: the field clipped to its scroll view and window (either may be nil).
    public static func visibleFieldFrame(field: CGRect, scrollArea: CGRect?, window: CGRect?) -> CGRect? {
        var v = field
        for clip in [scrollArea, window].compactMap({ $0 }) { v = v.intersection(clip) }
        return v.isNull || v.width < 1 || v.height < 1 ? nil : v
    }

    // MARK: Web leaves

    /// A range inside one leaf string.
    public struct LeafSpan: Equatable, Sendable {
        public let leaf: Int
        public let range: NSRange
        public init(leaf: Int, range: NSRange) { self.leaf = leaf; self.range = range }
    }

    /// True when the leaves carry the same non-blank text as the field value (so non-blank counts line up).
    public static func leavesMatch(value: String, leaves: [String]) -> Bool {
        !leaves.isEmpty && leaves.reduce(0) { $0 + BlankCount.nonBlank($1) } == BlankCount.nonBlank(value)
    }

    /// Maps a UTF-16 range of `value` (blanks/newlines may differ) onto one leaf. nil when the range is all blank,
    /// out of bounds, or crosses a leaf boundary.
    public static func leafSpan(for range: NSRange, in value: String, leaves: [String]) -> LeafSpan? {
        let v = value as NSString
        guard range.location >= 0, range.length > 0, NSMaxRange(range) <= v.length else { return nil }
        let want = v.substring(with: range)
        let k0 = BlankCount.nonBlank(v.substring(to: range.location))
        let n = BlankCount.nonBlank(want)
        guard n > 0 else { return nil }
        var start = 0
        for (i, leaf) in leaves.enumerated() {
            let count = BlankCount.nonBlank(leaf)
            defer { start += count }
            guard k0 >= start, k0 < start + count else { continue }
            guard k0 + n <= start + count,
                  let p0 = BlankCount.offset(in: leaf, nonBlank: k0 - start, startOfNext: true),
                  let p1 = BlankCount.offset(in: leaf, nonBlank: k0 - start + n, startOfNext: false),
                  p1 > p0 else { return nil }
            return LeafSpan(leaf: i, range: NSRange(location: p0, length: p1 - p0))
        }
        return nil
    }
}
