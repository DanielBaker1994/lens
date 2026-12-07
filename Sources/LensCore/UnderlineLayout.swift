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

/// Pure placement for the hover micro-popover under an underlined word (Cocoa, bottom-left origin).
/// Usage: `let f = PopoverLayout.frame(forWordRect: w, size: s, screenVisibleFrame: vf, pointer: mouse)`;
/// `PopoverLayout.isInHoverZone(point: mouse, wordRect: w, popoverFrame: f)` keeps it open while the pointer travels.
public enum PopoverLayout {
    public static let screenInset: CGFloat = 8
    /// The window is the card itself (native shadow, no transparent margin): its left edge lines up with the word.
    public static let leadingPadding: CGFloat = 0
    /// How close (pt) the pointer may come to the popover's edge before it counts as "under the pointer".
    public static let pointerClearance: CGFloat = 3

    /// Below `wordRect` with `gap` between them; flipped above when there's no room below. The frame never overlaps
    /// the word (it would sit under the pointer and fight the app's I-beam) unless neither side has room.
    /// With `pointer`, a frame that would open under (or within `pointerClearance` of) the pointer — a thin or offset
    /// `AXBoundsForRange` rect from Outlook Desktop — flips to the word's other side, or moves off the pointer.
    public static func frame(forWordRect w: CGRect, size: CGSize, screenVisibleFrame s: CGRect, gap: CGFloat = 4,
                             pointer: CGPoint? = nil) -> CGRect {
        let area = s.insetBy(dx: screenInset, dy: screenInset)
        let x = max(area.minX, min(w.minX - leadingPadding, area.maxX - size.width))
        func at(_ x: CGFloat, _ y: CGFloat) -> CGRect {
            CGRect(x: max(area.minX, min(x, area.maxX - size.width)),
                   y: max(area.minY, min(y, area.maxY - size.height)), width: size.width, height: size.height)
        }
        let below = w.minY - gap - size.height
        let above = w.maxY + gap
        let roomBelow = below >= area.minY
        let roomAbove = above + size.height <= area.maxY
        let first: CGRect
        if roomBelow {
            first = at(x, below)                            // word above the visible area: still below it (clamped)
        } else if roomAbove {
            first = at(x, above)
        } else {
            // No room either side: the side with more space, clamped on screen.
            first = at(x, (w.minY - area.minY) >= (area.maxY - w.maxY) ? area.minY : area.maxY - size.height)
        }
        guard let p = pointer else { return first }
        func clear(_ f: CGRect) -> Bool { !f.insetBy(dx: -pointerClearance, dy: -pointerClearance).contains(p) }
        if clear(first) { return first }
        let pad = pointerClearance + 1
        var candidates: [CGRect] = []
        if roomBelow, roomAbove { candidates.append(at(x, above)) }   // first went below: flip above the word
        candidates += [
            at(x, p.y - pad - size.height),                 // just below the pointer
            at(x, p.y + pad),                               // just above it
            at(p.x + pad, first.minY),                      // right of it
            at(p.x - pad - size.width, first.minY),         // left of it
        ]
        return candidates.first(where: clear) ?? first
    }

    /// Inside the word, the popover, or the corridor across the gap between them (the word's columns that the
    /// popover also spans), so moving the pointer from the word into the popover never hides it.
    public static func isInHoverZone(point p: CGPoint, wordRect w: CGRect, popoverFrame f: CGRect) -> Bool {
        func inside(_ r: CGRect) -> Bool { p.x >= r.minX && p.x <= r.maxX && p.y >= r.minY && p.y <= r.maxY }
        if inside(w) || inside(f) { return true }
        let lo = max(w.minX, f.minX), hi = min(w.maxX, f.maxX)
        let (x0, x1) = lo <= hi ? (lo, hi) : (w.minX, w.maxX)
        let (y0, y1) = f.maxY <= w.minY ? (f.maxY, w.minY) : f.minY >= w.maxY ? (w.maxY, f.minY) : (0, -1)
        guard y0 <= y1 else { return false }
        return p.x >= x0 && p.x <= x1 && p.y >= y0 && p.y <= y1
    }
}
