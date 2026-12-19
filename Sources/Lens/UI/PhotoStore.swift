import AppKit
import SwiftUI
import LensCore

/// The photo behind the glass panels (`[theme] photo`). `panelOpened()` picks the photo for one open (rotate: a different one,
/// never the same twice in a row); every panel then draws `choice` until the next open. Images are decoded and downsampled
/// off the main thread once per file and cached, so opening a panel never waits on a JPEG.
/// Usage: `PhotoStore.shared.panelOpened()` where a panel shows; `LensCardSurface` reads `image`.
@MainActor @Observable
final class PhotoStore {
    static let shared = PhotoStore()
    private(set) var choice = PhotoBackgrounds.Choice.none
    private(set) var image: NSImage?
    /// The black-scrim opacity per horizontal band (top → bottom) of the current photo, sized to its brightness.
    private(set) var scrims: [Double] = []
    /// Average scrim per file path (bundled ones are measured at the first open); rotation skips the bright ones.
    private(set) var averages: [String: Double] = [:]
    private var cache: [String: (image: NSImage, scrims: [Double])] = [:]
    private var measuring = false
    private var last: String?
    private var loading = Set<String>()

    nonisolated static var folder: URL? { Bundle.main.resourceURL?.appendingPathComponent("backgrounds") }
    nonisolated static var bundledNames: [String] {
        guard let f = folder, let names = try? FileManager.default.contentsOfDirectory(atPath: f.path) else { return [] }
        return names.filter { $0.lowercased().hasSuffix(".jpg") }.sorted()
    }
    nonisolated static func readable(_ path: String) -> Bool {
        guard FileManager.default.isReadableFile(atPath: path) else { return false }
        return CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) != nil
    }

    /// Picks the photo for a panel that is opening (call before it shows; a no-op look in card style or `off`).
    func panelOpened() {
        let theme = ThemeStore.current
        measureBundled()
        let byName = Dictionary(uniqueKeysWithValues: Self.bundledNames.compactMap { n in
            Self.folder.flatMap { averages[$0.appendingPathComponent(n).path] }.map { (n, $0) } })
        let c = PhotoBackgrounds.pick(theme.activePhoto, bundled: Self.bundledNames, last: last, averageScrim: byName,
                                      customReadable: Self.readable, random: { Int.random(in: 0..<max(1, $0)) })
        choice = c
        switch c {
        case .none: image = nil; scrims = []; return
        case .bundled(let n): last = n
        case .custom(let p): last = p
        }
        let key = path(c)
        if let hit = cache[key] { image = hit.image; scrims = hit.scrims; return }
        image = nil; scrims = []
        load(key)
    }

    /// The image for what is currently chosen, once decoded (the surface redraws when it arrives).
    private func path(_ c: PhotoBackgrounds.Choice) -> String {
        switch c {
        case .bundled(let n): return Self.folder?.appendingPathComponent(n).path ?? n
        case .custom(let p): return p
        case .none: return ""
        }
    }

    private func load(_ key: String) {
        guard loading.insert(key).inserted else { return }
        Task.detached(priority: .userInitiated) {
            let img = Self.decode(key)
            let sc = Self.measure(key)
            await MainActor.run {
                self.loading.remove(key)
                Log.info("photo", "\((key as NSString).lastPathComponent): \(img.map { "\(Int($0.size.width))x\(Int($0.size.height))" } ?? "unreadable"), scrim avg \(String(format: "%.2f", PhotoBackgrounds.average(sc)))")
                if let img { self.cache[key] = (img, sc); self.averages[key] = PhotoBackgrounds.average(sc) }
                if self.path(self.choice) == key, let img { self.image = img; self.scrims = sc }
            }
        }
    }

    /// Measure every bundled photo once, in the background, so rotation can skip the ones that would need a heavy scrim.
    private func measureBundled() {
        guard !measuring, let f = Self.folder else { return }
        measuring = true
        let paths = Self.bundledNames.map { f.appendingPathComponent($0).path }
        Task.detached(priority: .utility) {
            let results = paths.map { ($0, PhotoBackgrounds.average(Self.measure($0))) }
            await MainActor.run { for (p, a) in results { self.averages[p] = a } }
        }
    }

    /// 8 band scrims of the photo: ~64 px wide, 95th-percentile luminance per band (`PhotoBackgrounds`).
    nonisolated static func measure(_ path: String, bands: Int = 8) -> [Double] {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return Array(repeating: LensTheme.photoScrimMax, count: bands) }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 64, kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return Array(repeating: LensTheme.photoScrimMax, count: bands) }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return Array(repeating: LensTheme.photoScrimMax, count: bands) }
        // the layer draws the photo at saturation 1.6: measure what it draws
        let luma: [Double] = (0..<(w * h)).map { i in
            let r = Double(px[i * 4]) / 255, g = Double(px[i * 4 + 1]) / 255, b = Double(px[i * 4 + 2]) / 255
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            func sat(_ c: Double) -> Double { max(0, min(1, y + (c - y) * LensPhotoLayer.saturation)) }
            return RGB(r: sat(r), g: sat(g), b: sat(b)).luminance
        }
        return PhotoBackgrounds.scrim(forBandLuminance: PhotoBackgrounds.bandLuminance(luma, width: w, height: h, bands: bands))
    }

    /// Decode at ≤ 1280 px on the long edge (a custom 40 MP picture never sits in memory whole).
    nonisolated private static func decode(_ path: String) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 1280, kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

/// The photo layer of a glass panel: scaled to fill, softly blurred (still recognisably the photo), under a black scrim that
/// follows the photo's own brightness band by band (`PhotoStore.scrims`: just enough for ≥ 4.5:1 text), then a light violet tint
/// (colour, not darkness). `uniform` (toasts, popovers: a small crop of the photo) uses the heaviest band everywhere.
struct LensPhotoLayer: View {
    let image: NSImage
    var scrims: [Double] = []
    var blur: CGFloat = 7
    var uniform = false
    /// The saturation boost, also applied when the photo is measured (the contrast proof sees what is drawn).
    static let saturation = 1.35

    private var stops: [Gradient.Stop] {
        let v = scrims.isEmpty ? [LensTheme.photoScrimMax] : scrims
        if uniform || v.count == 1 { let m = v.max() ?? 0.9; return [.init(color: .black.opacity(m), location: 0), .init(color: .black.opacity(m), location: 1)] }
        let n = Double(v.count)
        return v.enumerated().map { Gradient.Stop(color: .black.opacity($0.element), location: (Double($0.offset) + 0.5) / n) }
    }

    var body: some View {
        ZStack {
            Color.black
            GeometryReader { g in
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: g.size.width, height: g.size.height).clipped()
                    .saturation(Self.saturation)
                    .blur(radius: blur)
                    .scaleEffect(1.04)   // the blur's soft edge falls outside the panel
            }
            LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
            LensInk.photoTint
        }
        .clipped()
    }
}
