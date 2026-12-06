import CoreGraphics
import Foundation
import Testing
@testable import LensCore

/// Underline geometry: sanity filter, AX/Cocoa normalization, move translation, web leaf mapping.
struct AXDebounceTests {
    let field = CGRect(x: 100, y: 200, width: 600, height: 300)   // AX, top-left origin

    @Test func acceptsWordRectInsideField() {
        #expect(UnderlineLayout.isPlausibleWordRect(CGRect(x: 120, y: 220, width: 48, height: 16), in: field))
    }

    @Test func rejectsGarbageRects() {
        let bad: [CGRect] = [
            CGRect(x: 120, y: 220, width: 2, height: 16),      // too thin
            CGRect(x: 120, y: 220, width: 330, height: 16),    // over the 320 pt cap (field is wide enough otherwise)
            CGRect(x: 120, y: 220, width: 48, height: 5),      // too short
            CGRect(x: 120, y: 220, width: 48, height: 60),     // multi-line block
            CGRect(x: 120, y: 495, width: 48, height: 16),     // spills past the bottom border: dropped, not clamped
            CGRect(x: 90, y: 220, width: 48, height: 16),      // starts left of the field
            CGRect(x: 120, y: 900, width: 48, height: 16),     // offscreen
            CGRect(x: CGFloat.nan, y: 220, width: 48, height: 16),
        ]
        let wide = CGRect(x: 100, y: 200, width: 1000, height: 300)
        for r in bad { #expect(!UnderlineLayout.isPlausibleWordRect(r, in: wide), "\(r)") }
        // Wider than 65% of a 600 pt field.
        #expect(!UnderlineLayout.isPlausibleWordRect(CGRect(x: 120, y: 220, width: 400, height: 16), in: field))
    }

    @Test func normalizesCocoaRectsToAX() {
        let h: CGFloat = 1000
        let ax = CGRect(x: 150, y: 240, width: 40, height: 16)
        #expect(UnderlineLayout.normalizedAXRect(ax, in: field, primaryScreenHeight: h) == ax)
        let cocoa = CGRect(x: 150, y: h - ax.maxY, width: 40, height: 16)
        #expect(UnderlineLayout.normalizedAXRect(cocoa, in: field, primaryScreenHeight: h) == ax)
        #expect(UnderlineLayout.normalizedAXRect(CGRect(x: 150, y: 10, width: 500, height: 16), in: field, primaryScreenHeight: h) == nil)
    }

    @Test func detectsWholeElementAnswers() {
        let leaf = CGRect(x: 110, y: 210, width: 300, height: 18)
        #expect(UnderlineLayout.looksLikeWholeElement(leaf, elementFrame: leaf, rangeLength: 4, elementTextLength: 40))
        #expect(!UnderlineLayout.looksLikeWholeElement(leaf, elementFrame: leaf, rangeLength: 4, elementTextLength: 5))
        #expect(!UnderlineLayout.looksLikeWholeElement(CGRect(x: 120, y: 210, width: 30, height: 18), elementFrame: leaf, rangeLength: 4, elementTextLength: 40))
    }

    @Test func translatesOnlyPureMoves() {
        let moved = field.offsetBy(dx: 30, dy: -12)
        #expect(UnderlineLayout.translation(from: field, to: moved) == CGVector(dx: 30, dy: -12))
        #expect(UnderlineLayout.translation(from: field, to: CGRect(x: 100, y: 200, width: 620, height: 300)) == nil)
    }

    @Test func localRectIsBottomLeftAndKeepsBorderMargin() {
        let r = CGRect(x: 150, y: 240, width: 40, height: 16)
        #expect(UnderlineLayout.localRect(r, inAXField: field) == CGRect(x: 50, y: field.maxY - r.maxY, width: 40, height: 16))
        // Touching the bottom border: the underline would sit on it, drop.
        #expect(UnderlineLayout.localRect(CGRect(x: 150, y: 483, width: 40, height: 16), inAXField: field) == nil)
    }

    @Test func clipsFieldToScrollAreaAndWindow() {
        let doc = CGRect(x: 100, y: -500, width: 600, height: 2000)   // NSTextView scrolled: frame is the whole document
        let clip = CGRect(x: 100, y: 200, width: 600, height: 300)
        #expect(UnderlineLayout.visibleFieldFrame(field: doc, scrollArea: clip, window: nil) == clip)
        #expect(UnderlineLayout.visibleFieldFrame(field: doc, scrollArea: nil, window: CGRect(x: 0, y: 0, width: 300, height: 400))
            == CGRect(x: 100, y: 0, width: 200, height: 400))
        #expect(UnderlineLayout.visibleFieldFrame(field: field, scrollArea: CGRect(x: 0, y: 0, width: 50, height: 50), window: nil) == nil)
    }

    @Test func mapsValueRangesOntoWebLeaves() {
        // AXValue has newlines between paragraphs; Chrome's static-text leaves don't.
        let value = "Hi Sam,\n\nThe the report is ready.\nThanks"
        let leaves = ["Hi Sam,", "The the report is ready.", "Thanks"]
        #expect(UnderlineLayout.leavesMatch(value: value, leaves: leaves))
        let v = value as NSString
        let theThe = v.range(of: "The the")
        #expect(UnderlineLayout.leafSpan(for: theThe, in: value, leaves: leaves) == .init(leaf: 1, range: NSRange(location: 0, length: 7)))
        let ready = v.range(of: "ready")
        #expect(UnderlineLayout.leafSpan(for: ready, in: value, leaves: leaves) == .init(leaf: 1, range: NSRange(location: 18, length: 5)))
        let thanks = v.range(of: "Thanks")
        #expect(UnderlineLayout.leafSpan(for: thanks, in: value, leaves: leaves) == .init(leaf: 2, range: NSRange(location: 0, length: 6)))
    }

    @Test func leafMappingRefusesAmbiguousCases() {
        let value = "Hello  world"
        let leaves = ["Hello", "world"]
        let v = value as NSString
        #expect(UnderlineLayout.leafSpan(for: v.range(of: "  "), in: value, leaves: leaves) == nil)          // all blank
        #expect(UnderlineLayout.leafSpan(for: v.range(of: "Hello  world"), in: value, leaves: leaves) == nil) // crosses leaves
        #expect(UnderlineLayout.leafSpan(for: NSRange(location: 10, length: 9), in: value, leaves: leaves) == nil) // out of bounds
        #expect(!UnderlineLayout.leavesMatch(value: value, leaves: ["Hello", "world", "Placeholder"]))
        #expect(!UnderlineLayout.leavesMatch(value: value, leaves: []))
    }

    @Test func leafMappingCountsUTF16() {
        let value = "Café 👋 teh"
        let leaves = ["Café 👋 teh"]
        let r = (value as NSString).range(of: "teh")
        #expect(UnderlineLayout.leafSpan(for: r, in: value, leaves: leaves) == .init(leaf: 0, range: r))
    }
}
