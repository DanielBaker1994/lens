import CoreGraphics
import Testing
@testable import LensCore

@Suite("PopoverLayout")
struct PopoverLayoutTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 272, height: 92)

    @Test func belowTheWordWithoutOverlap() {
        let word = CGRect(x: 400, y: 500, width: 60, height: 18)
        let f = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen)
        #expect(!f.intersects(word))
        #expect(f.maxY == word.minY - 4)
        #expect(f.minX == word.minX - PopoverLayout.leadingPadding)
    }

    @Test func flipsAboveNearTheBottomWithoutOverlap() {
        for y: CGFloat in [0, 10, 40, 100] {
            let word = CGRect(x: 400, y: y, width: 60, height: 18)
            let f = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen)
            #expect(!f.intersects(word), "word at y \(y)")
            #expect(f.minY >= word.maxY)
            #expect(screen.insetBy(dx: 8, dy: 8).contains(f))
        }
    }

    @Test func clampedHorizontallyOnScreenAndStillClear() {
        for x: CGFloat in [-20, 0, 1400, 1430] {
            let word = CGRect(x: x, y: 500, width: 60, height: 18)
            let f = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen)
            #expect(screen.insetBy(dx: 8, dy: 8).contains(f))
            #expect(!f.intersects(word))
        }
    }

    @Test func offsetScreenOriginWorks() {
        let second = CGRect(x: 1440, y: -200, width: 1920, height: 1080)
        let word = CGRect(x: 2000, y: -190, width: 50, height: 16)
        let f = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: second)
        #expect(!f.intersects(word))
        #expect(second.contains(f))
    }

    @Test func hoverZoneCoversWordPopoverAndBridge() {
        let word = CGRect(x: 400, y: 500, width: 60, height: 18)
        let f = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen)
        #expect(PopoverLayout.isInHoverZone(point: CGPoint(x: 430, y: 509), wordRect: word, popoverFrame: f))
        #expect(PopoverLayout.isInHoverZone(point: CGPoint(x: 600, y: 450), wordRect: word, popoverFrame: f))
        #expect(PopoverLayout.isInHoverZone(point: CGPoint(x: 430, y: 499), wordRect: word, popoverFrame: f))   // in the 4 pt gap
        #expect(PopoverLayout.isInHoverZone(point: CGPoint(x: 400, y: 498.5), wordRect: word, popoverFrame: f))
        #expect(!PopoverLayout.isInHoverZone(point: CGPoint(x: 600, y: 499), wordRect: word, popoverFrame: f))  // gap, not under the word
        #expect(!PopoverLayout.isInHoverZone(point: CGPoint(x: 430, y: 530), wordRect: word, popoverFrame: f))
        #expect(!PopoverLayout.isInHoverZone(point: CGPoint(x: 900, y: 450), wordRect: word, popoverFrame: f))
    }

    @Test func hoverZoneBridgeWhenFlippedAbove() {
        let word = CGRect(x: 400, y: 20, width: 60, height: 18)
        let f = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen)
        #expect(PopoverLayout.isInHoverZone(point: CGPoint(x: 420, y: 39), wordRect: word, popoverFrame: f))
        #expect(!PopoverLayout.isInHoverZone(point: CGPoint(x: 420, y: 10), wordRect: word, popoverFrame: f))
    }

    @Test func cardEdgeLinesUpWithTheWord() {
        #expect(PopoverLayout.leadingPadding == 0)
        let word = CGRect(x: 400, y: 500, width: 60, height: 18)
        #expect(PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen).minX == 400)
    }

    @Test func pointerOnTheWordKeepsTheNormalPlacement() {
        let word = CGRect(x: 400, y: 500, width: 60, height: 18)
        let plain = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen)
        for p in [CGPoint(x: 430, y: 509), CGPoint(x: 401, y: 500), CGPoint(x: 459, y: 517)] {
            #expect(PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen, pointer: p) == plain)
        }
    }

    /// Outlook Desktop's AXBoundsForRange can be a thin sliver above the real glyphs: the pointer then sits where
    /// the popover would open. It must flip above the word instead.
    @Test func thinOffsetRectFlipsAwayFromThePointer() {
        let word = CGRect(x: 400, y: 500, width: 60, height: 7)
        let pointer = CGPoint(x: 430, y: 494)        // under the sliver, inside the default "below" frame
        let f = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen, pointer: pointer)
        #expect(!f.insetBy(dx: -PopoverLayout.pointerClearance, dy: -PopoverLayout.pointerClearance).contains(pointer))
        #expect(f.minY >= word.maxY)
        #expect(!f.intersects(word))
    }

    @Test func neverOpensUnderThePointerAnywhere() {
        for wy: CGFloat in [10, 120, 500, 790] {
            for dy: CGFloat in [-60, -30, -8, -4, 0, 9, 20, 40] {
                for dx: CGFloat in [-30, 0, 30, 200] {
                    let word = CGRect(x: 400, y: wy, width: 60, height: 8)
                    let p = CGPoint(x: 430 + dx, y: wy + dy)
                    let f = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen, pointer: p)
                    #expect(!f.insetBy(dx: -3, dy: -3).contains(p), "word y \(wy), pointer \(p)")
                    #expect(screen.insetBy(dx: 8, dy: 8).contains(f))
                }
            }
        }
    }
}
