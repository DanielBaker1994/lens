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
}
