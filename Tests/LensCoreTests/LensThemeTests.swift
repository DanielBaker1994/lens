import Foundation
import Testing
@testable import LensCore

@Suite("Lens theme")
struct LensThemeTests {
    @Test func defaultStyleIsGlass() throws {
        #expect(LensTheme.standard.style == .glass)
        #expect(LensTheme.parse([:]) == LensTheme.glass)
        let g = LensTheme.glass
        #expect(g.background == RGB(hex: "12102A"))
        #expect(g.accent == RGB(hex: "7FE0FF"))
        #expect(g.accent2 == RGB(hex: "B18CFF"))
        #expect(g.warning == RGB(hex: "FFC46B"))
        #expect(g.dimAlpha == 0.74 && g.highlightAlpha == 0.16)
        let doc = try MiniTOML.parse("[theme]\nstyle = \"card\"\n")
        #expect(LensTheme.parse(doc.tables["theme"]?.first ?? [:]) == LensTheme.card)
        let bad = try MiniTOML.parse("[theme]\nstyle = \"neon\"\n")
        #expect(LensTheme.parse(bad.tables["theme"]?.first ?? [:]).style == .glass)
    }

    @Test func userKeysOverrideEitherPreset() throws {
        let doc = try MiniTOML.parse("[theme]\nstyle = \"card\"\naccent = \"ff0000\"\n")
        let c = LensTheme.parse(doc.tables["theme"]?.first ?? [:])
        #expect(c.style == .card && c.accent == RGB(r: 1, g: 0, b: 0) && c.text == LensTheme.card.text)
        let g = LensTheme.parse(try MiniTOML.parse("[theme]\ndim = \"cccccc\"\nbackground = \"000000\"\n").tables["theme"]?.first ?? [:])
        #expect(g.dim == RGB(hex: "cccccc") && g.dimAlpha == 1)               // an explicit colour is solid
        #expect(g.background == RGB(hex: "000000") && g.backgroundAlpha == LensTheme.glassTintOpacity)   // background stays a tint
    }

    @Test func glassTintIsTheLowestOpacityThatPassesOverWhite() {
        var t = LensTheme.glass
        #expect(t.pairs.allSatisfy { $0.foreground.contrast(with: $0.background) >= 4.5 })
        t.backgroundAlpha = LensTheme.glassTintOpacity - 0.03
        #expect(t.pairs.contains { $0.foreground.contrast(with: $0.background) < 4.5 })   // so the number is not padded
    }

    @Test func glassPairsCoverWhiteAndBlackBackdrops() {
        let names = LensTheme.glass.pairs.map(\.name)
        #expect(names.contains("text on background over white") && names.contains("text on background over black"))
        #expect(names.contains("dim on highlight over white"))
    }

    @Test func defaultsAreBanshosLiveTheme() {
        let t = LensTheme.card
        #expect(t.background == RGB(hex: "192330"))
        #expect(t.header == RGB(hex: "0F141C"))
        #expect(t.highlight == RGB(hex: "2B3B51"))
        #expect(t.danger == RGB(hex: "C94F6D"))
        #expect(t.info == RGB(hex: "63CDCF"))
    }

    @Test func parsesKeysAndIgnoresBadValues() throws {
        let doc = try MiniTOML.parse("[theme]\nbackground = \"#000000\"\ntext = \"nope\"\naccent = \"ff0000\"\n")
        let t = LensTheme.parse(doc.tables["theme"]?.first ?? [:])
        #expect(t.background == RGB(hex: "000000"))
        #expect(t.text == LensTheme.glass.text)
        #expect(t.accent == RGB(r: 1, g: 0, b: 0))
        #expect(RGB(hex: "12345") == nil)
        #expect(RGB(hex: "GGGGGG") == nil)
    }

    @Test func contrastMath() {
        #expect(abs(RGB(hex: "000000")!.contrast(with: .white) - 21) < 0.01)
        #expect(abs(RGB.white.contrast(with: .white) - 1) < 0.001)
        #expect(RGB(hex: "192330")!.contrast(with: RGB(hex: "CDCECF")!) > 9.5)
    }

    @Test func dangerIsBelowTextContrastSoItIsNotATextPair() {
        let t = LensTheme.card
        #expect(t.danger.contrast(with: t.background) < 4.5)
        #expect(!t.pairs.contains { $0.foreground == t.danger })
    }

    @Test func everyTextPairIsAtLeast4_5() {
        for t in [LensTheme.glass, LensTheme.card] {
            for p in t.pairs {
                let c = p.foreground.contrast(with: p.background)
                #expect(c >= 4.5, "\(p.name) is \(String(format: "%.2f", c)):1")
            }
        }
    }

    @Test func selectedRowUsesTextNotAccent() {
        let t = LensTheme.card
        #expect(t.text.contrast(with: t.highlight) >= 4.5)
        #expect(t.accent.contrast(with: t.highlight) < 4.5)   // why the selected row must not use accent
    }

    @Test func photoSettingParses() throws {
        func t(_ v: String) throws -> LensTheme { LensTheme.parse(try MiniTOML.parse("[theme]\n\(v)\n").tables["theme"]?.first ?? [:]) }
        #expect(LensTheme.glass.photo == .rotate)
        #expect(try t("photo = \"off\"").photo == .off)
        #expect(try t("photo = \"Rotate\"").photo == .rotate)
        #expect(try t("photo = \"04-x.jpg\"").photo == .file("04-x.jpg"))
        #expect(try t("photo = \"~/Pictures/me.jpg\"").photo == .file("~/Pictures/me.jpg"))
        #expect(try t("photo = \"\"").photo == .rotate && t("photo = 3").photo == .rotate)
        #expect(try t("style = \"card\"\nphoto = \"04-x.jpg\"").activePhoto == .off)   // ignored in card
        #expect(try t("photo = \"04-x.jpg\"").activePhoto == .file("04-x.jpg"))
    }

    @Test func bandMeasuredScrimKeepsTextReadable() {
        let t = LensTheme.glass
        for lum in stride(from: 0.0, through: 1.0, by: 0.1) {
            let s = PhotoBackgrounds.scrim(forLuminance: lum)
            let g = PhotoBackgrounds.grey(forLuminance: lum)
            let px = RGB(r: g, g: g, b: g).mixed(with: RGB(r: 0, g: 0, b: 0), s)
            for p in t.photoPairs(backdrop: px) where p.name.hasPrefix("text ") || p.name.hasPrefix("dim ") {
                #expect(p.foreground.contrast(with: p.background) >= 4.5, "lum \(lum) scrim \(s): \(p.name)")
            }
        }
        // a pure white band still passes: it just gets a heavy scrim
        let white = PhotoBackgrounds.scrim(forLuminance: 1)
        #expect(white > 0.6 && white <= LensTheme.photoScrimMax)
        for p in t.photoPairs(whiteUnderScrim: white) where p.name.hasPrefix("text ") || p.name.hasPrefix("dim ") {
            #expect(p.foreground.contrast(with: p.background) >= 4.5, Comment(rawValue: p.name))
        }
        // not padded: 0.1 less scrim than needed fails on a bright band
        let need = PhotoBackgrounds.scrim(forLuminance: 0.6)
        let g = PhotoBackgrounds.grey(forLuminance: 0.6)
        let px = RGB(r: g, g: g, b: g).mixed(with: RGB(r: 0, g: 0, b: 0), need - 0.05)
        #expect(t.photoPairs(backdrop: px).contains { ($0.name.hasPrefix("text ") || $0.name.hasPrefix("dim ")) && $0.foreground.contrast(with: $0.background) < 4.5 })
        #expect(LensTheme.photoTintOpacity < LensTheme.glassTintOpacity && LensTheme.photoTintOpacity <= 0.2)
    }
}
