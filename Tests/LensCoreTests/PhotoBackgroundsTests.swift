import Foundation
import Testing
@testable import LensCore

@Suite("Photo backgrounds")
struct PhotoBackgroundsTests {
    let names = ["04-b.jpg", "01-a.jpg", "10-c.jpg"]

    @Test func rotateNeverRepeatsTheLastPhoto() {
        for last in names { for r in 0..<3 {
            #expect(PhotoBackgrounds.rotate(bundled: names, last: last, random: { _ in r }) != last)
        } }
        #expect(PhotoBackgrounds.rotate(bundled: ["only.jpg"], last: "only.jpg", random: { _ in 0 }) == "only.jpg")
        #expect(PhotoBackgrounds.rotate(bundled: [], last: nil, random: { _ in 0 }) == nil)
        #expect(PhotoBackgrounds.rotate(bundled: names, last: nil, random: { _ in 0 }) == "01-a.jpg")   // sorted
        #expect(PhotoBackgrounds.rotate(bundled: names, last: nil, random: { _ in 99 }) == "10-c.jpg")   // clamped
    }

    @Test func pickFollowsTheSetting() {
        func p(_ ph: LensTheme.Photo, readable: Bool = true) -> PhotoBackgrounds.Choice {
            PhotoBackgrounds.pick(ph, bundled: names, last: "01-a.jpg", customReadable: { _ in readable }, random: { _ in 0 })
        }
        #expect(p(.off) == .none)
        #expect(p(.rotate) == .bundled("04-b.jpg"))
        #expect(p(.file("10-c.jpg")) == .bundled("10-c.jpg"))
        #expect(p(.file("nope.jpg")) == .bundled("04-b.jpg"))
        #expect(p(.file("/tmp/me.jpg")) == .custom("/tmp/me.jpg"))
        #expect(p(.file("/tmp/me.jpg"), readable: false) == .bundled("04-b.jpg"))
        #expect(p(.file("~/me.jpg")) == .custom(NSHomeDirectory() + "/me.jpg"))
        #expect(PhotoBackgrounds.pick(.rotate, bundled: [], last: nil, random: { _ in 0 }) == .none)
    }

    @Test func doctorProblem() {
        #expect(PhotoBackgrounds.problem(.rotate, bundled: names, customReadable: { _ in false }) == nil)
        #expect(PhotoBackgrounds.problem(.file("01-a.jpg"), bundled: names, customReadable: { _ in false }) == nil)
        #expect(PhotoBackgrounds.problem(.file("x.jpg"), bundled: names, customReadable: { _ in true }) != nil)
        #expect(PhotoBackgrounds.problem(.file("/nope.jpg"), bundled: names, customReadable: { _ in false })?.contains("/nope.jpg") == true)
    }

    @Test func scrimFollowsTheBand() {
        let dark = PhotoBackgrounds.scrim(forLuminance: 0.05)   // dusk sky
        let mid = PhotoBackgrounds.scrim(forLuminance: 0.3)
        let snow = PhotoBackgrounds.scrim(forLuminance: 0.9)
        #expect(dark == LensTheme.photoScrimMin)
        #expect(mid > dark && snow > mid && snow <= LensTheme.photoScrimMax)
        #expect(snow >= 0.6)
        #expect(PhotoBackgrounds.scrim(forLuminance: 0.15) < 0.4)
        let bands = PhotoBackgrounds.scrim(forBandLuminance: [0.9, 0.05, 0.05, 0.3])
        #expect(bands[1] >= PhotoBackgrounds.scrim(forLuminance: 0.9) , "widened to the bright neighbour")
        #expect(bands[2] >= PhotoBackgrounds.scrim(forLuminance: 0.3))
        #expect(bands.allSatisfy { $0 >= LensTheme.photoScrimMin && $0 <= LensTheme.photoScrimMax })
    }

    @Test func bandLuminanceMeasuresThe95thPercentile() {
        // 8 wide × 8 high, aspect 1: top half black with one white pixel in 20 (5 %), bottom half mid grey
        var luma = [Double](repeating: 0, count: 64)
        for y in 4..<8 { for x in 0..<8 { luma[y * 8 + x] = 0.4 } }
        let b = PhotoBackgrounds.bandLuminance(luma, width: 8, height: 8, bands: 2, aspect: 1)
        #expect(b.count == 2 && b[0] < 0.2 && b[1] > 0.3 && b[1] <= 0.4)
        let white = PhotoBackgrounds.bandLuminance([Double](repeating: 1, count: 64), width: 8, height: 8, bands: 4, aspect: 1)
        #expect(white.allSatisfy { $0 > 0.99 })
        #expect(PhotoBackgrounds.bandLuminance([], width: 0, height: 0, bands: 3) == [1, 1, 1])
    }

    @Test func rotationSkipsPhotosThatNeedAHeavyScrim() {
        let names = ["01-a.jpg", "04-b.jpg", "11-snow.jpg"]
        let avg = ["01-a.jpg": 0.3, "04-b.jpg": 0.5, "11-snow.jpg": 0.85]
        for r in 0..<3 {
            #expect(PhotoBackgrounds.rotate(bundled: names, last: nil, averageScrim: avg, random: { _ in r }) != "11-snow.jpg")
        }
        #expect(PhotoBackgrounds.rotate(bundled: names, last: nil, averageScrim: ["01-a.jpg": 0.9, "04-b.jpg": 0.9, "11-snow.jpg": 0.9], random: { _ in 0 }) == "01-a.jpg", "all heavy: use them all")
        #expect(PhotoBackgrounds.pick(.file("11-snow.jpg"), bundled: names, last: nil, averageScrim: avg, random: { _ in 0 }) == .bundled("11-snow.jpg"), "named explicitly")
        #expect(PhotoBackgrounds.rotate(bundled: names, last: nil, averageScrim: [:], random: { _ in 2 }) == "11-snow.jpg", "unmeasured stays in")
        #expect(PhotoBackgrounds.average([0.2, 0.4]) - 0.3 < 1e-9)
    }
}
