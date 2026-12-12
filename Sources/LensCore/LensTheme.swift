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

/// The panel colours: Bansho's live `commands.toml [theme]` keys and defaults, read from `settings.toml [theme]`.
/// A bad or missing value falls back to the default for that key. Panels are dark cards on any page.
/// Usage: `let t = LensTheme.parse(table)`; `t.background`, `t.text`, `t.pairs` (every text / background pair).
public struct LensTheme: Equatable, Sendable {
    public var background = RGB(hex: "192330")!
    public var header = RGB(hex: "0F141C")!
    public var highlight = RGB(hex: "2B3B51")!
    public var text = RGB(hex: "CDCECF")!
    public var dim = RGB(hex: "AEAFB0")!
    public var accent = RGB(hex: "719CD6")!
    public var accent2 = RGB(hex: "9D79D6")!
    public var success = RGB(hex: "81B29A")!
    public var warning = RGB(hex: "DBC074")!
    public var danger = RGB(hex: "C94F6D")!
    public var info = RGB(hex: "63CDCF")!

    public static let keys = ["background", "header", "highlight", "text", "dim", "accent", "accent2",
                              "success", "warning", "danger", "info"]
    public static let standard = LensTheme()

    public init() {}

    public static func parse(_ table: [String: TOMLValue]) -> LensTheme {
        var t = LensTheme()
        func pick(_ key: String, _ path: WritableKeyPath<LensTheme, RGB>) {
            if let s = table[key]?.string, let c = RGB(hex: s) { t[keyPath: path] = c }
        }
        pick("background", \.background); pick("header", \.header); pick("highlight", \.highlight)
        pick("text", \.text); pick("dim", \.dim); pick("accent", \.accent); pick("accent2", \.accent2)
        pick("success", \.success); pick("warning", \.warning); pick("danger", \.danger); pick("info", \.info)
        return t
    }

    /// Text colour on a background it must be readable on (4.5:1), with its name for failure messages.
    public struct Pair: Sendable { public let name: String; public let foreground: RGB; public let background: RGB }

    /// Every text-on-background pair the panels draw. Danger is not here: it is for icons and borders only,
    /// removed text uses `DiffInk.removed(.dark)` (see `removedText`).
    public var pairs: [Pair] {
        var out: [Pair] = []
        for (bgName, bg) in [("background", background), ("highlight", highlight), ("header", header)] {
            for (n, c) in [("text", text), ("dim", dim)] { out.append(Pair(name: "\(n) on \(bgName)", foreground: c, background: bg)) }
        }
        for (n, c) in [("accent", accent), ("accent2", accent2), ("success", success), ("warning", warning), ("info", info)] {
            out.append(Pair(name: "\(n) on background", foreground: c, background: background))
        }
        out.append(Pair(name: "removed on background", foreground: Self.removedText, background: background))
        out.append(Pair(name: "removed on highlight", foreground: Self.removedText, background: highlight))
        out.append(Pair(name: "white on fixGreen", foreground: .white, background: Self.fixGreen))
        return out
    }

    /// `DiffInk.removed(.dark)` as RGB (kept in step by a test).
    public static let removedText = RGB(r: 1.00, g: 0.66, b: 0.64)
    /// The "apply this fix" pill fill, white text on it ≥ 4.5:1 (`DiffInk.fixGreen` reads it).
    public static let fixGreen = RGB(r: 0.07, g: 0.50, b: 0.30)
}
