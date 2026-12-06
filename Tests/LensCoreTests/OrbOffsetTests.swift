import CoreGraphics
import Foundation
import Testing
@testable import LensCore

/// Draggable orb: click/drag threshold, saved-offset placement, clamping inside the visible screen.
struct OrbOffsetTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)   // Cocoa visibleFrame
    let size = CGSize(width: 58, height: 28)                      // the visible capsule (issues state)

    @Test func underFourPointsIsAClick() {
        let s = CGPoint(x: 100, y: 100)
        #expect(!OrbLayout.isDrag(from: s, to: s))
        #expect(!OrbLayout.isDrag(from: s, to: CGPoint(x: 102, y: 102)))   // 2.83 pt
        #expect(!OrbLayout.isDrag(from: s, to: CGPoint(x: 103.9, y: 100)))
    }

    @Test func fourPointsOrMoreIsADrag() {
        let s = CGPoint(x: 100, y: 100)
        #expect(OrbLayout.isDrag(from: s, to: CGPoint(x: 104, y: 100)))
        #expect(OrbLayout.isDrag(from: s, to: CGPoint(x: 97, y: 97)))     // 4.24 pt diagonal
    }

    @Test func zeroOffsetKeepsTheAnchor() {
        let a = CGPoint(x: 700, y: 500)
        #expect(OrbLayout.place(anchor: a, offset: .zero, visualSize: size, in: screen) == a)
    }

    @Test func offsetShiftsTheAnchor() {
        let p = OrbLayout.place(anchor: CGPoint(x: 700, y: 500), offset: CGVector(dx: -120, dy: 40), visualSize: size, in: screen)
        #expect(p == CGPoint(x: 580, y: 540))
    }

    @Test func offsetPastAnEdgeIsClampedInside() {
        // Saved on a big monitor, the window now sits near the right/top edge: the orb stays fully visible.
        let p = OrbLayout.place(anchor: CGPoint(x: 1400, y: 880), offset: CGVector(dx: 300, dy: 200), visualSize: size, in: screen)
        #expect(p == CGPoint(x: 1440 - 29 - 8, y: 900 - 14 - 8))
        let q = OrbLayout.place(anchor: CGPoint(x: 20, y: 10), offset: CGVector(dx: -500, dy: -500), visualSize: size, in: screen)
        #expect(q == CGPoint(x: 29 + 8, y: 14 + 8))
    }

    @Test func clampRespectsAnOffsetSecondScreen() {
        let right = CGRect(x: 1440, y: -200, width: 1920, height: 1055)
        let p = OrbLayout.clamp(center: CGPoint(x: 1000, y: 2000), visualSize: size, in: right)
        #expect(p == CGPoint(x: 1440 + 29 + 8, y: -200 + 1055 - 14 - 8))
    }

    @Test func tinyScreenCentersTheOrb() {
        let tiny = CGRect(x: 0, y: 0, width: 40, height: 20)
        #expect(OrbLayout.clamp(center: CGPoint(x: 500, y: 500), visualSize: size, in: tiny) == CGPoint(x: 20, y: 10))
    }

    @Test func droppedOffsetIsMeasuredToTheClampedSpot() {
        let a = CGPoint(x: 1300, y: 500)
        let d = OrbLayout.offset(dropped: CGPoint(x: 1600, y: 480), anchor: a, visualSize: size, in: screen)
        #expect(d == CGVector(dx: 1403 - 1300, dy: -20))
        #expect(OrbLayout.place(anchor: a, offset: d, visualSize: size, in: screen) == CGPoint(x: 1403, y: 480))
    }

    @Test func dropBackOnTheAnchorSnapsToZero() {
        let a = CGPoint(x: 700, y: 500)
        let d = OrbLayout.offset(dropped: CGPoint(x: 700.3, y: 499.8), anchor: a, visualSize: size, in: screen)
        #expect(OrbLayout.isZero(d) && d == .zero)
    }

    @Test func defaultsKeysArePerApp() {
        let k = OrbLayout.defaultsKeys(bundleID: "com.google.Chrome")
        #expect(k.x == "orb.offsetX.com.google.Chrome" && k.y == "orb.offsetY.com.google.Chrome")
    }
}
