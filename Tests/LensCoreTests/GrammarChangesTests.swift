import Testing
import Foundation
import ImageIO
@testable import LensCore

@Suite("Grammar fast… · one way in, what changed, hint contrast")
struct GrammarChangesTests {
    func marked(_ s: String, _ r: [NSRange]) -> [String] { r.map { (s as NSString).substring(with: $0) } }

    // MARK: what changed

    @Test func changedWordsAreMarkedInThePolishedText() {
        let o = "I has a apple and teh dog barked loudly at night"
        let p = "I have an apple and the dog barked loudly at night"
        guard case .words(let changed, let removed) = GrammarChanges.analyse(original: o, polished: p) else { Issue.record("expected word marks"); return }
        #expect(marked(p, changed) == ["have an", "the"], "adjacent changed words read as one mark")
        #expect(marked(o, removed) == ["has a", "teh"])
    }
    @Test func unchangedAndSpacingOnly() {
        #expect(GrammarChanges.analyse(original: "same text", polished: "same text") == .unchanged)
        #expect(GrammarChanges.analyse(original: "same  text", polished: "same text") == .unchanged)
    }
    @Test func mostlyRewrittenSaysRewritten() {
        #expect(GrammarChanges.analyse(original: "send the report tomorrow morning please", polished: "Could you share the quarterly numbers by Friday afternoon?") == .rewritten)
    }
    @Test func proseThatBecameMarkdownSaysRewritten() {
        let o = "First open the lid. Then press the button. Last wait for the light and read the number on the display carefully."
        let p = "- First open the lid.\n- Then press the button.\n- Last wait for the light and read the number on the display carefully.\n"
        #expect(MarkdownDetect.isMarkdown(p))
        #expect(GrammarChanges.analyse(original: o, polished: p) == .rewritten)
        // a table made of prose, too
        let t = "| Item | Qty |\n|---|---|\n| Pens | 4 |\n| Ink | 2 |\n"
        #expect(GrammarChanges.analyse(original: "Pens 4 Ink 2", polished: t) == .rewritten)
    }
    @Test func marksAreRangesOnlyNeverTextInTheResult() {
        let p = "the cat sat"
        guard case .words(let changed, _) = GrammarChanges.analyse(original: "teh cat sat", polished: p) else { Issue.record("words"); return }
        #expect(changed == [NSRange(location: 0, length: 3)])
        #expect(p == "the cat sat", "the result text is a plain String: nothing is added to it")
    }
    @Test func emojiAndAccentsKeepValidRanges() {
        let o = "Café 😀 est ouvert"
        let p = "Café 😀 est ouvèrt"
        guard case .words(let changed, _) = GrammarChanges.analyse(original: o, polished: p) else { Issue.record("words"); return }
        #expect(marked(p, changed) == ["ouvèrt"])
    }

    // MARK: one way in

    @Test func draftAppsAreOutlookGmailOutlookWebAndWebex() {
        #expect(GrammarFast.readsDraft(bundleID: "com.microsoft.Outlook", url: nil))
        #expect(GrammarFast.readsDraft(bundleID: "com.google.Chrome", url: "https://mail.google.com/mail/u/0/"))
        #expect(GrammarFast.readsDraft(bundleID: "com.google.Chrome", url: "https://outlook.office.com/mail/0/"))
        #expect(GrammarFast.readsDraft(bundleID: "Cisco-Systems.Spark", url: nil))
        #expect(!GrammarFast.readsDraft(bundleID: "com.google.Chrome", url: "https://github.com/x"))
        #expect(!GrammarFast.readsDraft(bundleID: "com.apple.Notes", url: nil), "Notes etc. use the clipboard, as before")
    }
    @Test func theBoxSaysWhereTheTextCameFrom() {
        #expect(GrammarFast.originLine(app: "Outlook") == "From your Outlook draft")
        #expect(GrammarFast.originLine(app: "Webex", selection: true) == "From your Webex selection")
        #expect(GrammarFast.originLine(app: nil) == "From the clipboard")
    }
    @Test func aRunningOrUnseenResultSaysTheDraftWasNotLoaded() {
        #expect(GrammarFast.notLoadedWhileRunning(app: "Outlook").contains("Outlook text was not loaded"))
        #expect(GrammarFast.lastResultInHistory.contains("⌘H"))
        #expect(GrammarFast.unreadable(app: "Gmail").contains("clipboard"))
    }
    @Test func hintKeepsTheClipboardPromiseAndDropsTheFooterKeys() {
        #expect(GrammarFast.hint == "The clipboard is not touched until you copy")
        #expect(!GrammarFast.hint.contains("⌘") && !GrammarFast.hint.contains("⌃"))
        #expect(GrammarFast.footer.contains("⌘⏎ Polish"))
    }

    // MARK: hint contrast over the bundled photos

    static var photosDir: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/backgrounds")
    }

    /// 8 band luminances of a bundled photo at `percentile`, as the panel draws it (64 px wide, saturation 1.35).
    static func bands(_ url: URL, percentile: Double) -> [Double]? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 64, kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        let luma: [Double] = (0..<(w * h)).map { i in
            let r = Double(px[i * 4]) / 255, g = Double(px[i * 4 + 1]) / 255, b = Double(px[i * 4 + 2]) / 255
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            func sat(_ c: Double) -> Double { max(0, min(1, y + (c - y) * 1.35)) }   // LensPhotoLayer.saturation
            return RGB(r: sat(r), g: sat(g), b: sat(b)).luminance
        }
        return PhotoBackgrounds.bandLuminance(luma, width: w, height: h, bands: 8, percentile: percentile)
    }

    /// The hint ink is `LensInk.dim` (white at `dimAlpha` over the panel): its contrast over a photo pixel of `luminance` under `scrim`.
    static func hintContrast(luminance: Double, scrim: Double) -> Double {
        let g = PhotoBackgrounds.grey(forLuminance: luminance)
        let px = RGB(r: g, g: g, b: g).mixed(with: RGB(r: 0, g: 0, b: 0), scrim)
        return LensTheme.glass.photoPairs(backdrop: px).filter { $0.name.hasPrefix("dim ") }.map { $0.foreground.contrast(with: $0.background) }.min() ?? 21
    }

    @Test func hintsAreReadableOverTheBrightestAndDarkestBundledPhotos() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.photosDir.path).filter { $0.hasSuffix(".jpg") }.sorted()
        try #require(!files.isEmpty)
        var worst = (name: "", ratio: 99.0)
        for f in files {
            let url = Self.photosDir.appendingPathComponent(f)
            guard let b95 = Self.bands(url, percentile: 0.95) else { Issue.record("\(f) unreadable"); continue }
            let scrims = PhotoBackgrounds.scrim(forBandLuminance: b95)
            for (lum, s) in zip(b95, scrims) {
                let r = Self.hintContrast(luminance: lum, scrim: s)
                if r < worst.ratio { worst = (f, r) }
                #expect(r >= 4.5, "\(f): hint ink \(String(format: "%.2f", r)):1 over a 95th-percentile band pixel")
            }
        }
        print("hint contrast, worst bundled photo band: \(worst.name) \(String(format: "%.2f", worst.ratio)):1")
        // the extremes: a pure white pixel under the heaviest scrim, and a black one under the lightest
        #expect(Self.hintContrast(luminance: 1, scrim: LensTheme.photoScrimMax) >= 4.5, "brightest possible pixel under the heaviest scrim")
        #expect(Self.hintContrast(luminance: 0, scrim: LensTheme.photoScrimMin) >= 4.5, "darkest pixel")
    }

    @Test func unseenResultOnlyForNoDraftOrTheSameText() {
        #expect(GrammarFast.showsUnseenResult(draft: nil, resultOriginal: "Hello"))
        #expect(GrammarFast.showsUnseenResult(draft: "  Hello\n", resultOriginal: "Hello"))
        #expect(!GrammarFast.showsUnseenResult(draft: "A new mail", resultOriginal: "Hello"))
    }

    @Test func onlyTheMessageBodyIsReadByItself() {
        #expect(GrammarFast.isDraftBody(role: "AXTextArea", editable: true, height: 300), "body")
        #expect(!GrammarFast.isDraftBody(role: "AXSearchField", editable: true, height: 300), "search box")
        #expect(!GrammarFast.isDraftBody(role: "AXTextField", editable: true, height: 30), "Subject")
        #expect(!GrammarFast.isDraftBody(role: "AXTextArea", editable: true, height: 28), "To: a one-line editable area")
        #expect(!GrammarFast.isDraftBody(role: "AXComboBox", editable: true, height: 300), "To as combo box")
        #expect(!GrammarFast.isDraftBody(role: "AXTextArea", editable: false, height: 400), "reading pane")
        #expect(!GrammarFast.isDraftBody(role: "AXWebArea", editable: false, height: 600), "web page")
        #expect(!GrammarFast.isDraftBody(role: "AXTextArea", editable: true, height: nil), "unknown size")
    }
}
