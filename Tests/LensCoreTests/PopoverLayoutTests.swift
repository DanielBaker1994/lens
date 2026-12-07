import CoreGraphics
import Testing
@testable import LensCore

@Suite("PopoverLayout")
struct PopoverLayoutTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 288, height: 102)

    @Test func belowTheWordWithoutOverlap() {
        let word = CGRect(x: 400, y: 500, width: 60, height: 18)
        let f = PopoverLayout.frame(forWordRect: word, size: size, screenVisibleFrame: screen)
        #expect(!f.intersects(word))
        #expect(f.maxY == word.minY - 2)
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
        #expect(PopoverLayout.isInHoverZone(point: CGPoint(x: 430, y: 499), wordRect: word, popoverFrame: f))   // in the 2 pt gap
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
}
