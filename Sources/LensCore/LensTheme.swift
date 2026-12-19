import Foundation

/// One sRGB colour, 0...1 per channel. Usage: `RGB(hex: "192330")?.contrast(with: RGB(hex: "CDCECF")!)`
public struct RGB: Equatable, Sendable {
    public var r: Double, g: Double, b: Double
    public init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    /// "RRGGBB" or "#RRGGBB" (any case); nil for anything else.
    public init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    public static let white = RGB(r: 1, g: 1, b: 1)

    /// WCAG relative luminance.
    public var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio, 1...21, symmetric.
    public func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// `self` blended `amount` (0...1) of the way to `other`.
    public func mixed(with other: RGB, _ amount: Double) -> RGB {
        RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }
}

/// The panel colours, read from `settings.toml [theme]`. `style = "glass"` (default) is Liquid Glass: blurred see-through
/// violet-navy panels; `style = "card"` is Bansho's opaque dark card (its live `commands.toml [theme]` keys and defaults).
/// Any other key overrides the chosen preset; a bad or missing value falls back to the preset's value for that key.
/// Glass colours that are translucent on screen carry an alpha (`backgroundAlpha`, `headerAlpha`, `highlightAlpha`,
/// `dimAlpha`); `pairs` composites them over a white and a black backdrop so contrast holds over any page.
/// Usage: `let t = LensTheme.parse(table)`; `t.style`, `t.background`, `t.text`, `t.pairs` (every text / background pair).
public struct LensTheme: Equatable, Sendable {
    public enum Style: String, Sendable { case glass, card }

    public var style = Style.glass
    public var background = RGB(hex: "12102A")!
    public var header = RGB(hex: "000000")!
    public var highlight = RGB.white
    public var text = RGB.white
    public var dim = RGB.white
    public var accent = RGB(hex: "7FE0FF")!
    public var accent2 = RGB(hex: "B18CFF")!
    public var success = RGB(hex: "81B29A")!
    public var warning = RGB(hex: "FFC46B")!
    public var danger = RGB(hex: "C94F6D")!
    public var info = RGB(hex: "63CDCF")!
    /// How opaque each fill is on screen (1 = solid). Glass: the violet tint over the blur, the header strip, the
    /// selected-row fill, and dim text (white at 74 %).
    public var backgroundAlpha = LensTheme.glassTintOpacity
    public var headerAlpha = 0.18
    public var highlightAlpha = 0.16
    public var dimAlpha = 0.74

    /// `[theme] photo`: the picture behind the glass (ignored in `card`). `rotate` (default) = a different bundled photo each
    /// time a panel opens, `off` = the plain aurora, `file` = a bundled file name or an absolute / `~` path.
    public enum Photo: Equatable, Sendable { case rotate, off, file(String) }
    public var photo = Photo.rotate
    /// What the panels draw: the card style never shows a photo.
    public var activePhoto: Photo { style == .glass ? photo : .off }

    public static let keys = ["style", "photo", "background", "header", "highlight", "text", "dim", "accent", "accent2",
                              "success", "warning", "danger", "info"]

    /// Tint opacity of the glass surface: the lowest value (to 0.01; the weakest pair is removed-red on the selected row) at which every glass text pair is ≥ 4.5:1 over a
    /// pure white page (the worst case; black is easier). The mockup's 0.5 gives white text only 3.5:1 there.
    public static let glassTintOpacity = 0.90

    /// Over a photo the layer under the tint is opaque, so contrast is set by the photo, not the page behind. The black scrim is
    /// sized per photo and per horizontal band (`PhotoBackgrounds.scrim(forBandLuminance:)`: just enough that text and dim text
    /// stay ≥ 4.5:1 over the band's 95th-percentile pixel); the violet tint on top is colour only (`photoTintOpacity`).
    public static let photoTintOpacity = 0.18
    /// Scrim opacity limits: never fully clear, never opaque (the photo stays visible even under snow).
    public static let photoScrimMin = 0.18
    public static let photoScrimMax = 0.90

    /// Today's opaque Bansho card.
    public static let card: LensTheme = {
        var t = LensTheme()
        t.style = .card
        t.background = RGB(hex: "192330")!; t.header = RGB(hex: "0F141C")!; t.highlight = RGB(hex: "2B3B51")!
        t.text = RGB(hex: "CDCECF")!; t.dim = RGB(hex: "AEAFB0")!
        t.accent = RGB(hex: "719CD6")!; t.accent2 = RGB(hex: "9D79D6")!; t.warning = RGB(hex: "DBC074")!
        t.backgroundAlpha = 1; t.headerAlpha = 1; t.highlightAlpha = 1; t.dimAlpha = 1
        return t
    }()
    public static let glass = LensTheme()
    public static let standard = glass

    public init() {}

    public static func parse(_ table: [String: TOMLValue]) -> LensTheme {
        var t = table["style"]?.string?.lowercased() == "card" ? card : glass
        // An explicit colour is that exact colour: text and fills lose the glass alpha. The background stays a tint.
        func pick(_ key: String, _ path: WritableKeyPath<LensTheme, RGB>, solid: WritableKeyPath<LensTheme, Double>? = nil) {
            guard let s = table[key]?.string, let c = RGB(hex: s) else { return }
            t[keyPath: path] = c
            if let solid { t[keyPath: solid] = 1 }
        }
        if let p = table["photo"]?.string?.trimmingCharacters(in: .whitespaces), !p.isEmpty {
            switch p.lowercased() { case "rotate": t.photo = .rotate; case "off": t.photo = .off; default: t.photo = .file(p) }
        }
        pick("background", \.background); pick("header", \.header, solid: \.headerAlpha)
        pick("highlight", \.highlight, solid: \.highlightAlpha)
        pick("text", \.text); pick("dim", \.dim, solid: \.dimAlpha); pick("accent", \.accent); pick("accent2", \.accent2)
        pick("success", \.success); pick("warning", \.warning); pick("danger", \.danger); pick("info", \.info)
        return t
    }

    /// Text colour on a background it must be readable on (4.5:1), with its name for failure messages.
    public struct Pair: Sendable { public let name: String; public let foreground: RGB; public let background: RGB }

    /// Backdrops a translucent surface is checked over (a white page and a black one).
    public static let backdrops: [(name: String, rgb: RGB)] = [("white", .white), ("black", RGB(r: 0, g: 0, b: 0))]

    /// `fg` at `alpha` over opaque `base`.
    static func over(_ fg: RGB, _ alpha: Double, _ base: RGB) -> RGB { base.mixed(with: fg, alpha) }

    /// Every text-on-background pair the panels draw, with translucent fills composited over each backdrop (one set
    /// per backdrop for glass, one for card). Danger is not here: it is for icons and borders only, removed text uses
    /// `DiffInk.removed(.dark)` (see `removedText`).
    public var pairs: [Pair] { pairs(backdrops: style == .card ? [("", RGB.white)] : Self.backdrops.map { ($0.name, $0.rgb) }) }

    /// The pairs over a photo backdrop (`photoTintOpacity` instead of `backgroundAlpha`); `backdrop` = the photo pixel after the scrim.
    public func photoPairs(backdrop: RGB) -> [Pair] {
        var t = self; t.backgroundAlpha = Self.photoTintOpacity
        return t.pairs(backdrops: [("photo", backdrop)])
    }
    /// Worst case: a pure white photo pixel under `scrim` of black.
    public func photoPairs(whiteUnderScrim scrim: Double) -> [Pair] {
        photoPairs(backdrop: RGB.white.mixed(with: RGB(r: 0, g: 0, b: 0), scrim))
    }

    func pairs(backdrops backs: [(String, RGB)]) -> [Pair] {
        var out: [Pair] = []
        for (backdropName, backdrop) in backs {
            let sfx = backdropName.isEmpty ? "" : " over \(backdropName)"
            let bg = Self.over(background, backgroundAlpha, backdrop)
            let hi = Self.over(highlight, highlightAlpha, bg)
            let head = Self.over(header, headerAlpha, bg)
            for (bgName, b) in [("background", bg), ("highlight", hi), ("header", head)] {
                for (n, c) in [("text", text), ("dim", Self.over(dim, dimAlpha, b))] {
                    out.append(Pair(name: "\(n) on \(bgName)\(sfx)", foreground: Self.over(c, 1, b), background: b))
                }
            }
            for (n, c) in [("accent", accent), ("accent2", accent2), ("success", success), ("warning", warning), ("info", info)] {
                out.append(Pair(name: "\(n) on background\(sfx)", foreground: c, background: bg))
            }
            out.append(Pair(name: "removed on background\(sfx)", foreground: Self.removedText, background: bg))
            out.append(Pair(name: "removed on highlight\(sfx)", foreground: Self.removedText, background: hi))
        }
        out.append(Pair(name: "white on fixGreen", foreground: .white, background: Self.fixGreen))
        return out
    }

    /// `DiffInk.removed(.dark)` as RGB (kept in step by a test).
    public static let removedText = RGB(r: 1.00, g: 0.66, b: 0.64)
    /// The "apply this fix" pill fill, white text on it ≥ 4.5:1 (`DiffInk.fixGreen` reads it).
    public static let fixGreen = RGB(r: 0.07, g: 0.50, b: 0.30)
}
