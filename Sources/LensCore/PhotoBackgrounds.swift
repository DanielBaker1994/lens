import Foundation

/// Which picture sits behind a glass panel. Pure rules; the app does the file reading and drawing.
/// Usage: `PhotoBackgrounds.pick(.rotate, bundled: names, last: "01-…jpg", random: Int.random)` → `.bundled("10-…jpg")`
public enum PhotoBackgrounds {
    public enum Choice: Equatable, Sendable {
        case bundled(String)       // a file name inside Resources/backgrounds
        case custom(String)        // an absolute path (the owner's own picture)
        case none                  // aurora only
    }

    /// `~` expanded; nil when `s` is not a path (a bare file name = a bundled one).
    public static func customPath(_ s: String) -> String? {
        if s.hasPrefix("~") { return (s as NSString).expandingTildeInPath }
        return s.hasPrefix("/") ? s : nil
    }

    /// A different photo than `last` (when there is another); `random` takes a count and returns 0..<count.
    /// Photos whose measured average scrim (`averageScrim`) is above `maxAverageScrim` are skipped (they would be a dark wash);
    /// unmeasured ones stay in; if every one is too bright the whole list is used. A photo named explicitly is always usable.
    public static let maxAverageScrim = 0.7
    public static func rotate(bundled: [String], last: String?, averageScrim: [String: Double] = [:], random: (Int) -> Int) -> String? {
        var names = bundled.sorted()
        guard !names.isEmpty else { return nil }
        let visible = names.filter { (averageScrim[$0] ?? 0) <= maxAverageScrim }
        if !visible.isEmpty { names = visible }
        let pool = names.filter { $0 != last }
        let list = pool.isEmpty ? names : pool
        return list[max(0, min(list.count - 1, random(list.count)))]
    }

    /// The choice for one panel open. `customReadable` says whether an absolute path can be used; a missing / unreadable
    /// custom file or an unknown bundled name falls back to rotate.
    public static func pick(_ photo: LensTheme.Photo, bundled: [String], last: String?, averageScrim: [String: Double] = [:],
                            customReadable: (String) -> Bool = { _ in true }, random: (Int) -> Int) -> Choice {
        func rotated() -> Choice { rotate(bundled: bundled, last: last, averageScrim: averageScrim, random: random).map(Choice.bundled) ?? .none }
        switch photo {
        case .off: return .none
        case .rotate: return rotated()
        case .file(let f):
            if let path = customPath(f) { return customReadable(path) ? .custom(path) : rotated() }
            return bundled.contains(f) ? .bundled(f) : rotated()
        }
    }

    /// Why a `file` setting is not used, for `Lens doctor`; nil when it is fine (or not a file).
    public static func problem(_ photo: LensTheme.Photo, bundled: [String], customReadable: (String) -> Bool) -> String? {
        guard case .file(let f) = photo else { return nil }
        if let path = customPath(f) { return customReadable(path) ? nil : "photo \(f) is missing or unreadable: rotating the bundled photos" }
        return bundled.contains(f) ? nil : "photo \(f) is not a bundled picture: rotating the bundled photos"
    }

    // MARK: scrim sized to the photo

    /// sRGB grey (0...1) whose WCAG relative luminance is `lum`.
    static func grey(forLuminance lum: Double) -> Double {
        let l = max(0, min(1, lum))
        return l <= 0.0031308 ? l * 12.92 : 1.055 * pow(l, 1 / 2.4) - 0.055
    }

    /// The smallest black-scrim opacity (clamped to `photoScrimMin...photoScrimMax`) under which white text and dim text
    /// (white 74 %) are ≥ `target`:1 over a photo pixel of relative luminance `luminance` after scrim + violet tint.
    /// Usage: `PhotoBackgrounds.scrim(forLuminance: 0.9)` → ≈ 0.7 (snow); `(forLuminance: 0.05)` → 0.18 (dusk).
    public static func scrim(forLuminance luminance: Double, theme: LensTheme = .glass, target: Double = 4.5) -> Double {
        let g = grey(forLuminance: luminance)
        func ok(_ s: Double) -> Bool {
            let px = RGB(r: g, g: g, b: g).mixed(with: RGB(r: 0, g: 0, b: 0), s)
            return theme.photoPairs(backdrop: px).filter { $0.name.hasPrefix("text ") || $0.name.hasPrefix("dim ") }
                .allSatisfy { $0.foreground.contrast(with: $0.background) >= target }
        }
        var lo = LensTheme.photoScrimMin, hi = LensTheme.photoScrimMax
        if ok(lo) { return lo }
        if !ok(hi) { return hi }
        for _ in 0..<24 { let mid = (lo + hi) / 2; if ok(mid) { hi = mid } else { lo = mid } }
        return hi
    }

    /// Per band: the scrim for that band's 95th-percentile luminance, then widened to the brighter neighbour so the
    /// smooth gradient between two stops never dips below what either band needs.
    public static func scrim(forBandLuminance bands: [Double], theme: LensTheme = .glass, target: Double = 4.5) -> [Double] {
        let raw = bands.map { scrim(forLuminance: $0, theme: theme, target: target) }
        return raw.indices.map { i in
            max(raw[i], i > 0 ? raw[i - 1] : 0, i + 1 < raw.count ? raw[i + 1] : 0)
        }
    }

    /// Mean of the band scrims: how much of the photo is left (low = visible). Rotation skips photos above `maxAverageScrim`.
    public static func average(_ scrims: [Double]) -> Double { scrims.isEmpty ? LensTheme.photoScrimMax : scrims.reduce(0, +) / Double(scrims.count) }

    /// 95th-percentile relative luminance of each of `bands` horizontal bands, top to bottom, of a row-major luminance grid
    /// (the small downsampled photo) after a 3×3 box blur, centre-cropped to the panel's `aspect` (width / height) as
    /// `scaledToFill` does. Usage: `bandLuminance(luma, width: 64, height: 43, bands: 8)` → 8 values.
    public static func bandLuminance(_ luma: [Double], width: Int, height: Int, bands: Int = 8, aspect: Double = 800.0 / 592.0,
                                     percentile: Double = 0.95) -> [Double] {
        guard width > 0, height > 0, luma.count == width * height, bands > 0 else { return Array(repeating: 1, count: max(1, bands)) }
        // blur (clamped edges)
        var blur = luma
        for y in 0..<height { for x in 0..<width {
            var sum = 0.0
            for dy in -1...1 { for dx in -1...1 { sum += luma[min(height - 1, max(0, y + dy)) * width + min(width - 1, max(0, x + dx))] } }
            blur[y * width + x] = sum / 9
        } }
        // centre crop to the panel's aspect
        var x0 = 0, x1 = width, y0 = 0, y1 = height
        if Double(width) / Double(height) > aspect {
            let w = max(1, Int((Double(height) * aspect).rounded())); x0 = (width - w) / 2; x1 = x0 + w
        } else {
            let h = max(1, Int((Double(width) / aspect).rounded())); y0 = (height - h) / 2; y1 = y0 + h
        }
        let rows = y1 - y0
        return (0..<bands).map { b in
            let ra = y0 + rows * b / bands, rb = max(ra + 1, y0 + rows * (b + 1) / bands)
            var vals: [Double] = []
            for y in ra..<min(rb, y1) { for x in x0..<x1 { vals.append(blur[y * width + x]) } }
            vals.sort()
            return vals.isEmpty ? 1 : vals[min(vals.count - 1, Int(Double(vals.count) * percentile))]
        }
    }
}
