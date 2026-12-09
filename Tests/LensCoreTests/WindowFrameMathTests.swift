import CoreGraphics
import Foundation
import Testing
@testable import LensCore

/// Dragged panels: resizing keeps the corner the user placed and stays inside the visible screen.
struct WindowFrameMathTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)   // Cocoa visibleFrame

    @Test func paletteKeepsTopRightCorner() {
        let dragged = CGRect(x: 300, y: 400, width: 600, height: 320)
        let f = WindowFrameMath.resize(keepingTopRightOf: dragged, to: CGSize(width: 780, height: 450), in: screen)
        #expect(f.maxX == dragged.maxX)
        #expect(f.maxY == dragged.maxY)
        #expect(f.size == CGSize(width: 780, height: 450))
    }

    @Test func paletteShrinkKeepsTopRightCorner() {
        let dragged = CGRect(x: 500, y: 200, width: 780, height: 580)
        let f = WindowFrameMath.resize(keepingTopRightOf: dragged, to: CGSize(width: 600, height: 240), in: screen)
        #expect(f == CGRect(x: 680, y: 540, width: 600, height: 240))
    }

    @Test func drawerKeepsTopLeftCorner() {
        let dragged = CGRect(x: 200, y: 300, width: 392, height: 400)
        let f = WindowFrameMath.resize(keepingTopLeftOf: dragged, to: CGSize(width: 392, height: 250), in: screen)
        #expect(f == CGRect(x: 200, y: 450, width: 392, height: 250))
    }

    @Test func growingPastTheBottomIsPushedUp() {
        let dragged = CGRect(x: 200, y: 20, width: 392, height: 200)   // top at 220
        let f = WindowFrameMath.resize(keepingTopLeftOf: dragged, to: CGSize(width: 392, height: 400), in: screen)
        #expect(f.minY == screen.minY + WindowFrameMath.edgeMargin)
        #expect(f.minX == 200)
        #expect(f.height == 400)
    }

    @Test func growingPastTheLeftIsPushedRight() {
        let dragged = CGRect(x: 100, y: 300, width: 600, height: 320)   // right edge at 700
        let f = WindowFrameMath.resize(keepingTopRightOf: dragged, to: CGSize(width: 1000, height: 320), in: screen)
        #expect(f.minX == screen.minX + WindowFrameMath.edgeMargin)
        #expect(f.maxY == dragged.maxY)
    }

    @Test func draggedOffTheTopRightIsPulledBackIn() {
        let dragged = CGRect(x: 1200, y: 800, width: 600, height: 320)
        let f = WindowFrameMath.resize(keepingTopRightOf: dragged, to: dragged.size, in: screen)
        #expect(f.maxX == screen.maxX - WindowFrameMath.edgeMargin)
        #expect(f.maxY == screen.maxY - WindowFrameMath.edgeMargin)
    }

    @Test func tooTallPinsTheTopSoTheHeaderStaysReachable() {
        let f = WindowFrameMath.clamp(CGRect(x: 100, y: 0, width: 600, height: 1000), in: screen)
        #expect(f.maxY == screen.maxY - WindowFrameMath.edgeMargin)
    }

    @Test func secondScreenOffsetsAreRespected() {
        let right = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        let f = WindowFrameMath.clamp(CGRect(x: 1400, y: 500, width: 600, height: 320), in: right)
        #expect(f.minX == right.minX + WindowFrameMath.edgeMargin)
        #expect(f.minY == 500)
    }

    @Test func noScreenLeavesTheFrameUnclamped() {
        let f = WindowFrameMath.resize(keepingTopRightOf: CGRect(x: -50, y: 0, width: 100, height: 100),
                                       to: CGSize(width: 200, height: 50), in: nil)
        #expect(f == CGRect(x: -150, y: 50, width: 200, height: 50))
    }

    // MARK: drag-out placement (UI audit F1): beside the drop target, never over it; else docked opposite the caret

    @Test func dragOutGoesBesideTheTargetOnTheFreerSide() {
        let mail = CGRect(x: 100, y: 200, width: 700, height: 600)   // 640 free on the right, 100 on the left
        let f = WindowFrameMath.dragOutFrame(size: CGSize(width: 360, height: 300), avoiding: mail, in: screen)
        #expect(!f.intersects(mail), "never over the content you drop into (§2.5)")
        #expect(f.minX == mail.maxX + WindowFrameMath.edgeMargin)
        #expect(f.maxY == mail.maxY)
        #expect(f.width == 360)
        let leftMail = CGRect(x: 700, y: 200, width: 700, height: 600)
        let g = WindowFrameMath.dragOutFrame(size: CGSize(width: 360, height: 300), avoiding: leftMail, in: screen)
        #expect(!g.intersects(leftMail))
        #expect(g.maxX == leftMail.minX - WindowFrameMath.edgeMargin)
    }

    @Test func dragOutShrinksToFitASideBeforeDocking() {
        let mail = CGRect(x: 0, y: 0, width: 1090, height: 900)   // 334 free on the right
        let f = WindowFrameMath.dragOutFrame(size: CGSize(width: 360, height: 300), avoiding: mail, in: screen)
        #expect(!f.intersects(mail))
        #expect(f.width == 334)
        #expect(screen.contains(f))
    }

    @Test func aNarrowFolderListBesideTheMailIsRoomEnough() {
        // a 1024 pt screen, the compose body from x 313 to 933: ~300 pt free on the left (Outlook's folder list)
        let small = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let body = CGRect(x: 313, y: 79, width: 620, height: 344)
        let f = WindowFrameMath.dragOutFrame(size: CGSize(width: 360, height: 220), avoiding: body, in: small)
        #expect(!f.intersects(body), "beside the message, never over it")
        #expect(f.maxX <= body.minX)
    }

    @Test func noRoomDocksOppositeTheCaret() {
        let full = CGRect(x: 20, y: 20, width: 1400, height: 860)
        let size = CGSize(width: 360, height: 300)
        let right = WindowFrameMath.dragOutFrame(size: size, avoiding: full, in: screen, caretX: 200)
        #expect(right.maxX == screen.maxX - WindowFrameMath.edgeMargin)
        let left = WindowFrameMath.dragOutFrame(size: size, avoiding: full, in: screen, caretX: 1200)
        #expect(left.minX == screen.minX + WindowFrameMath.edgeMargin)
        let noCaret = WindowFrameMath.dragOutFrame(size: size, avoiding: full, in: screen)
        #expect(noCaret.maxX == screen.maxX - WindowFrameMath.edgeMargin, "text starts at the left: dock right")
        #expect(screen.contains(right) && screen.contains(left))
    }

    @Test func dragOutNeverLeavesTheScreen() {
        let tall = WindowFrameMath.dragOutFrame(size: CGSize(width: 360, height: 2000), avoiding: CGRect(x: 0, y: 0, width: 300, height: 900), in: screen)
        #expect(tall.height == screen.height - 2 * WindowFrameMath.edgeMargin)
        #expect(screen.contains(tall))
    }
}

