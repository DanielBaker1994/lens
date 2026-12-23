import AppKit
import LensCore
import SwiftUI

/// Panels (Palette, Review Drawer, Activity, toast, issue popover, File Sets sheet) are drawn by `lensCard` in the `[theme] style`:
/// `glass` (default) = blurred see-through violet-navy Liquid Glass with a static aurora, 1 px border and a specular top
/// edge (these panels' windows are non-opaque); `card` = today's opaque Bansho card. `LensInk` tokens carry the style's
/// alpha, so the same view code renders both. The orb and the activity pip use `lensGlassCapsule` (system glass).
/// Usage: `.lensCard(cornerRadius: LensRadius.panel)` · `.lensGlassCapsule()` · `.foregroundStyle(DiffInk.added(colorScheme))`

/// Corner radius scale: panels (Palette, Activity, Review drawer), compact cards (toast, issue popover), inner rows.
/// Bigger in glass; `row(_:)` keeps a view's own `card` radius when the style is `card`.
enum LensRadius {
    static var panel: CGFloat { LensInk.isGlass ? 26 : 14 }
    static var card: CGFloat { LensInk.isGlass ? 20 : 12 }
    static var row: CGFloat { LensInk.isGlass ? 16 : 9 }
    /// A row / box radius: `legacy` in card style, 16 in glass.
    static func row(_ legacy: CGFloat) -> CGFloat { LensInk.isGlass ? 16 : legacy }
    /// Badge / key-cap radius: `legacy` in card style, 8 in glass.
    static func badge(_ legacy: CGFloat = 4) -> CGFloat { LensInk.isGlass ? 8 : legacy }
}

/// Red/green ink for removed/added words that stays legible on light glass and on dark frosted glass
/// (dark glass over a page is mid-grey, where the light-mode reds/greens fall under 2:1 contrast), plus the
/// category and confirmation colours every surface shares.
/// Usage: `.foregroundStyle(DiffInk.removed(colorScheme))`
enum DiffInk {
    static func removed(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1.00, green: 0.66, blue: 0.64) : Color(red: 0.80, green: 0.20, blue: 0.19)
    }
    static func added(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.52, green: 0.96, blue: 0.66) : Color(red: 0.07, green: 0.52, blue: 0.30)
    }
    static func removedFill(_ scheme: ColorScheme) -> Color {
        Color(red: 0.95, green: 0.30, blue: 0.28).opacity(scheme == .dark ? 0.20 : 0.11)
    }
    static func addedFill(_ scheme: ColorScheme) -> Color {
        Color(red: 0.20, green: 0.78, blue: 0.45).opacity(scheme == .dark ? 0.17 : 0.13)
    }

    /// Spelling / grammar ink (dots, struck originals).
    static func correctness(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? removed(.dark) : Color(red: 0.84, green: 0.20, blue: 0.18)
    }
    /// Clarity / style ink.
    static func clarity(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.46, green: 0.72, blue: 1.00) : Color(red: 0.15, green: 0.46, blue: 0.91)
    }
    /// Solid badge fills behind white counts.
    static let correctnessBadge = Color(red: 0.90, green: 0.26, blue: 0.24)
    static let clarityBadge = Color(red: 0.16, green: 0.48, blue: 0.92)
    /// Solid fill of the primary "apply this fix" pill (white text on it).
    static let fixGreen = Color(red: LensTheme.fixGreen.r, green: LensTheme.fixGreen.g, blue: LensTheme.fixGreen.b)
    /// Confirmation glyphs (checkmarks): the same green family as added text.
    static func confirm(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.40, green: 0.88, blue: 0.56) : Color(red: 0.11, green: 0.64, blue: 0.40)
    }

    /// Dark glass gets a light smoky tint so coloured text has a calmer, darker base than the page behind it.
    static func glass(_ scheme: ColorScheme) -> Glass {
        scheme == .dark ? .regular.tint(.black.opacity(0.30)).interactive() : .regular.interactive()
    }
}

/// The current `[theme]` (read when settings load; panels pick it up the next time they open).
enum ThemeStore {
    nonisolated(unsafe) static var current = LensTheme.standard
}

/// The theme as SwiftUI colours. Usage: `.foregroundStyle(LensInk.text)`, `.background(LensInk.highlight)`.
/// Fills carry the style's alpha (glass: tint, header, selected row and dim text are translucent white / violet).
/// Danger is for icons and borders only; red text is `DiffInk.removed(.dark)`.
enum LensInk {
    private static func c(_ v: RGB, _ a: Double = 1) -> Color { Color(red: v.r, green: v.g, blue: v.b).opacity(a) }
    static func nsColor(_ v: RGB) -> NSColor { NSColor(srgbRed: v.r, green: v.g, blue: v.b, alpha: 1) }
    static var isGlass: Bool { ThemeStore.current.style == .glass }
    static var background: Color { c(ThemeStore.current.background, ThemeStore.current.backgroundAlpha) }
    /// The background colour at full opacity (windows, text on a solid accent).
    /// The violet tint over a photo (lower than `background`: the photo layer is opaque).
    static var photoTint: Color { c(ThemeStore.current.background, LensTheme.photoTintOpacity) }
    static var backgroundSolid: Color { c(ThemeStore.current.background) }
    static var header: Color { c(ThemeStore.current.header, ThemeStore.current.headerAlpha) }
    /// The selected-row fill (`lensRowBackground` adds the glass ring + top highlight).
    static var highlight: Color { c(ThemeStore.current.highlight, ThemeStore.current.highlightAlpha) }
    static var text: Color { c(ThemeStore.current.text) }
    static var dim: Color { c(ThemeStore.current.dim, ThemeStore.current.dimAlpha) }
    static var accent: Color { c(ThemeStore.current.accent) }
    static var accent2: Color { c(ThemeStore.current.accent2) }
    static var success: Color { c(ThemeStore.current.success) }
    static var warning: Color { c(ThemeStore.current.warning) }
    static var danger: Color { c(ThemeStore.current.danger) }
    static var info: Color { c(ThemeStore.current.info) }
    /// Text on the active pill: white on the glass pill, the card background on the accent pill.
    static var onPill: Color { isGlass ? text : backgroundSolid }
    /// Search box fill (glass: black 20 %).
    static var searchFill: Color { isGlass ? Color.black.opacity(0.20) : Color.primary.opacity(0.06) }
    /// Badge / key-cap fill (glass: white 12 %).
    static func badgeFill(selected: Bool = false) -> Color { Color.white.opacity(isGlass ? 0.12 : (selected ? 0.14 : 0.07)) }
    /// Bookmark / folder gold.
    static var gold: Color { isGlass ? warning : Color(red: 0.86, green: 0.69, blue: 0.35) }
}

/// The panel surface. `card`: opaque theme background, hairline border. `glass`: window-behind blur + violet tint +
/// static aurora + 1 px border + specular top edge. Always dark, also over light pages.
struct LensCardSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    /// Toasts and popovers are small: a photo behind them is blurred harder so it stays a colour wash.
    var photoBlur: CGFloat = 7
    /// Reduce Transparency or Increase Contrast: no blur, no photo, no aurora; the plain opaque background (text then sits on
    /// `LensInk.backgroundSolid`, far above 4.5:1).
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var schemeContrast
    private var plain: Bool { reduceTransparency || schemeContrast == .increased }
    func body(content: Content) -> some View {
        let base = content
            .foregroundStyle(LensInk.text)
            .tint(LensInk.accent)
            .environment(\.colorScheme, .dark)
        if LensInk.isGlass && plain {
            base
                .background(LensInk.backgroundSolid, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
                .clipShape(shape)
        } else if LensInk.isGlass {
            base
                .background { glassFill.clipShape(shape) }
                .overlay(shape.strokeBorder(Color.white.opacity(0.20), lineWidth: 1))
                .overlay(shape.inset(by: 1).strokeBorder(
                    LinearGradient(stops: [.init(color: .white.opacity(0.45), location: 0), .init(color: .white.opacity(0.0), location: 0.22)],
                                   startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false))
                .clipShape(shape)
        } else {
            base
                .background(LensInk.background, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75))
                .clipShape(shape)
        }
    }

    private var glassFill: some View {
        ZStack {
            LensBlur()
            if let image = PhotoStore.shared.image {
                LensPhotoLayer(image: image, scrims: PhotoStore.shared.scrims, blur: photoBlur, uniform: photoBlur > 7)
            } else {
                LensInk.background
            }
            LensAurora()
        }
    }
}

/// Behind-window blur (dark HUD material) so the glass shows the page through it.
struct LensBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Three large soft radial blobs (pink, cyan, violet), static and faint: the glass looks alive over any page.
struct LensAurora: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, r = max(w, h) * 0.55
            ZStack {
                blob(Color(red: 1.0, green: 0.49, blue: 0.71), r).position(x: w * 0.08, y: h * 0.05)
                blob(Color(red: 0.50, green: 0.88, blue: 1.0), r).position(x: w * 0.95, y: h * 0.40)
                blob(Color(red: 0.69, green: 0.55, blue: 1.0), r).position(x: w * 0.35, y: h * 1.0)
            }
        }
        .opacity(0.16)
        .allowsHitTesting(false)
    }
    private func blob(_ c: Color, _ r: CGFloat) -> some View {
        RadialGradient(colors: [c, c.opacity(0)], center: .center, startRadius: 0, endRadius: r / 2)
            .frame(width: r, height: r)
    }
}

/// Glass pill chrome: the track a strip of pills sits in, the active pill, search box, selected row, badge.
/// All fall back to today's card drawing when `[theme] style = "card"`.
struct LensPillTrack: ViewModifier {
    func body(content: Content) -> some View {
        if LensInk.isGlass {
            content.background(Color.white.opacity(0.08), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        } else {
            content.background(LensInk.header, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08)))
        }
    }
}

struct LensPill: ViewModifier {
    let on: Bool
    var off: Color = .clear
    func body(content: Content) -> some View {
        if LensInk.isGlass && on {
            content
                .background(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.20)], startPoint: .top, endPoint: .bottom), in: Capsule())
                .overlay(Capsule().inset(by: 0.5).strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
        } else {
            content.background(on ? LensInk.accent : off, in: Capsule())
        }
    }
}

struct LensSearchBox: ViewModifier {
    func body(content: Content) -> some View {
        let r = LensInk.isGlass ? 16.0 : 8.0
        content
            .background(LensInk.searchFill, in: RoundedRectangle(cornerRadius: r, style: LensInk.isGlass ? .continuous : .circular))
            .overlay { if LensInk.isGlass { RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1) } }
    }
}

struct LensRowBackground: ViewModifier {
    let on: Bool
    let legacyRadius: CGFloat
    var other: Color = .clear
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: LensRadius.row(legacyRadius), style: LensInk.isGlass ? .continuous : .circular)
        if LensInk.isGlass && on {
            content
                .background(LensInk.highlight, in: shape)
                .overlay(shape.inset(by: 0.5).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                .overlay(shape.inset(by: 1).strokeBorder(
                    LinearGradient(stops: [.init(color: .white.opacity(0.30), location: 0), .init(color: .white.opacity(0), location: 0.35)],
                                   startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false))
        } else {
            content.background(on ? LensInk.highlight : other, in: shape)
        }
    }
}

struct LensBadge: ViewModifier {
    var selected = false
    var legacyRadius: CGFloat = 4
    func body(content: Content) -> some View {
        content.background(LensInk.badgeFill(selected: selected), in: RoundedRectangle(cornerRadius: LensRadius.badge(legacyRadius), style: LensInk.isGlass ? .continuous : .circular))
    }
}

/// Specular rim + quiet chip fills shared by all surfaces.
enum LensGlass {
    /// Interactive glass: only for real controls (orb, activity pip) that should flex and highlight on press.
    static func surface(_ scheme: ColorScheme) -> Glass { DiffInk.glass(scheme) }
    /// Regular glass, kept for any surface that opts back in; the panels use `lensCard`.
    static func panel(_ scheme: ColorScheme) -> Glass {
        scheme == .dark ? .regular.tint(.black.opacity(0.30)) : .regular
    }
    /// Inner light catch (0.75 pt strokeBorder).
    static func rimHighlight(_ scheme: ColorScheme, boost: Bool = false) -> Color {
        Color.white.opacity((scheme == .dark ? 0.18 : 0.38) + (boost ? 0.12 : 0))
    }
    /// Outer separation line (0.5 pt stroke) against busy content behind the glass.
    static func rimShadow(_ scheme: ColorScheme) -> Color {
        Color.black.opacity(scheme == .dark ? 0.30 : 0.16)
    }
    /// Fill of small round/capsule controls (close ×, secondary pills).
    static let chipFill = Color.primary.opacity(0.08)
}

/// Glass + dual hairline rim on any insettable shape.
struct LensGlassSurface<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S
    var boost = false
    var interactive = false

    func body(content: Content) -> some View {
        content
            .glassEffect(interactive ? LensGlass.surface(colorScheme) : LensGlass.panel(colorScheme), in: shape)
            .overlay(shape.inset(by: 0.5).strokeBorder(LensGlass.rimHighlight(colorScheme, boost: boost), lineWidth: 0.75))
            .overlay(shape.strokeBorder(LensGlass.rimShadow(colorScheme), lineWidth: 0.5))
            .clipShape(shape)
    }
}

extension View {
    /// Liquid Glass rounded-rect surface with the shared dual rim.
    func lensGlass(cornerRadius: CGFloat) -> some View {
        modifier(LensGlassSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
    }

    /// The panel surface in the theme's style: glass (default) or the opaque Bansho card (Palette, Review Drawer, Activity, toast, issue popover).
    func lensCard(cornerRadius: CGFloat, photoBlur: CGFloat = 7) -> some View {
        modifier(LensCardSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), photoBlur: photoBlur))
    }

    /// A strip of pills (scope / mode / engine strip): glass capsule track, or the card's header-colour box.
    func lensPillTrack() -> some View { modifier(LensPillTrack()) }
    /// One pill in such a strip; `on` = the active one (glass pill, or the accent capsule in card style).
    func lensPill(_ on: Bool, off: Color = .clear) -> some View { modifier(LensPill(on: on, off: off)) }
    /// The search field box.
    func lensSearchBox() -> some View { modifier(LensSearchBox()) }
    /// A list row's selection background (`other` is the fill when not selected). `legacyRadius` is the card-style radius.
    func lensRowBackground(_ on: Bool, radius legacyRadius: CGFloat = 7, other: Color = .clear) -> some View {
        modifier(LensRowBackground(on: on, legacyRadius: legacyRadius, other: other))
    }
    /// A key cap / count / W·T badge.
    func lensBadge(selected: Bool = false, radius: CGFloat = 4) -> some View { modifier(LensBadge(selected: selected, legacyRadius: radius)) }

    /// The darker strip across the top of a card (title / filter row).
    func lensHeaderStrip() -> some View { background(LensInk.header) }

    /// Liquid Glass capsule (orb, activity segment); `boost` brightens the rim (hover).
    func lensGlassCapsule(boost: Bool = false) -> some View {
        modifier(LensGlassSurface(shape: Capsule(), boost: boost, interactive: true))
    }

    /// Drags the hosting window from this view's empty background area.
    /// Uses SwiftUI's WindowDragGesture so dragging still works when macOS 27's
    /// isMovableByWindowBackground path fails on borderless floating panels,
    /// without stealing clicks from foreground buttons.
    func windowDragArea() -> some View {
        background(Color.white.opacity(0.001).gesture(WindowDragGesture()))
    }
}

/// Borderless panel that knows whether the user dragged it since Lens last placed it, so a resize can keep the
/// user's spot instead of snapping back to the anchor.
/// Usage: `markPlaced()` on a fresh open · `setFrameProgrammatically(f)` for every Lens-made move · read `userMoved`
class LensMovablePanel: NSPanel {
    /// True once the panel moved without Lens asking (a drag) since the last `markPlaced()`.
    private(set) var userMoved = false
    private var isProgrammaticMove = false

    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backing, defer: flag)
        NotificationCenter.default.addObserver(self, selector: #selector(didMove(_:)), name: NSWindow.didMoveNotification, object: self)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// A fresh open: forget the last drag.
    func markPlaced() { userMoved = false }

    /// Moves/resizes without counting as a user drag.
    func setFrameProgrammatically(_ frame: NSRect) {
        isProgrammaticMove = true
        defer { isProgrammaticMove = false }
        setFrame(frame, display: true, animate: false)
    }

    /// The visible frame of the screen the panel is on (or the main screen).
    var currentVisibleFrame: NSRect? { screen?.visibleFrame ?? NSScreen.main?.visibleFrame }

    @objc private func didMove(_ note: Notification) {
        if !isProgrammaticMove { userMoved = true }
    }
}

/// The 20×20 circular close chip used by every surface's ×.
struct LensCloseChip: View {
    var size: CGFloat = 20
    var body: some View {
        Image(systemName: "xmark")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .background(LensGlass.chipFill, in: Circle())
            .contentShape(Circle())
            .accessibilityLabel("Close")
    }
}

/// The 20×20 circular icon chip beside `LensCloseChip` (⚙ action settings), with a 28 pt hit area that doesn't
/// change layout. Usage: `Button(action: open) { LensIconChip(symbol: "gearshape", label: "Action settings") }`
struct LensIconChip: View {
    let symbol: String
    let label: String
    var size: CGFloat = 20
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .background(LensGlass.chipFill, in: Circle())
            .padding(4).contentShape(Rectangle()).padding(-4)
            .accessibilityLabel(label)
    }
}
