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
    private var cache: [String: NSImage] = [:]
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
        let c = PhotoBackgrounds.pick(theme.activePhoto, bundled: Self.bundledNames, last: last,
                                      customReadable: Self.readable, random: { Int.random(in: 0..<max(1, $0)) })
        choice = c
        switch c {
        case .none: image = nil; return
        case .bundled(let n): last = n
        case .custom(let p): last = p
        }
        let key = path(c)
        if let img = cache[key] { image = img; return }
        image = nil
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
            await MainActor.run {
                self.loading.remove(key)
                Log.info("photo", "\((key as NSString).lastPathComponent): \(img.map { "\(Int($0.size.width))x\(Int($0.size.height))" } ?? "unreadable")")
                if let img { self.cache[key] = img }
                if self.path(self.choice) == key { self.image = img }
            }
        }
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

/// The photo layer of a glass panel: scaled to fill, lightly blurred, under a dark scrim (heavier at the top, where the
/// header and the first rows are) and then the violet tint (lower than the no-photo 0.90: the photo is opaque, so
/// contrast no longer depends on the page; `LensThemeTests` proves ≥ 4.5:1 over a pure white pixel).
struct LensPhotoLayer: View {
    let image: NSImage
    var blur: CGFloat = 12
    var body: some View {
        ZStack {
            Color.black
            GeometryReader { g in
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: g.size.width, height: g.size.height).clipped()
                    .saturation(1.6)   // the scrim leaves ~10 % of a pixel: keep its colour (luminance, so the contrast proof, is unchanged)
                    .blur(radius: blur)
                    .scaleEffect(1.06)   // the blur's soft edge falls outside the panel
            }
            LinearGradient(colors: [.black.opacity(LensTheme.photoScrimTop), .black.opacity(LensTheme.photoScrimBottom)],
                           startPoint: .top, endPoint: .bottom)
            LensInk.photoTint
        }
        .clipped()
    }
}
