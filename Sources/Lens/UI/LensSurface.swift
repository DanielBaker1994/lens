import AppKit
import LensCore
import SwiftUI

/// Panels (Palette, Review Drawer, Activity, toast, issue popover, File Sets) are opaque Bansho cards (`lensCard`, `LensInk`);
/// Liquid Glass stays on the orb and the activity pip (`lensGlassCapsule`).
/// One Tahoe Liquid Glass system for the orb and pip: semantic ink, glass tint, specular rim, radii.
/// Usage: `.lensGlass(cornerRadius: LensRadius.panel)` · `.lensGlassCapsule()` · `.foregroundStyle(DiffInk.added(colorScheme))`

/// Corner radius scale: panels (Palette, Activity, Review drawer), compact cards (toast, issue popover), inner cards.
enum LensRadius {
    static let panel: CGFloat = 14
    static let card: CGFloat = 12
    static let row: CGFloat = 9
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
/// Danger is for icons and borders only; red text is `DiffInk.removed(.dark)`.
enum LensInk {
    private static func c(_ v: RGB) -> Color { Color(red: v.r, green: v.g, blue: v.b) }
    static func nsColor(_ v: RGB) -> NSColor { NSColor(srgbRed: v.r, green: v.g, blue: v.b, alpha: 1) }
    static var background: Color { c(ThemeStore.current.background) }
    static var header: Color { c(ThemeStore.current.header) }
    static var highlight: Color { c(ThemeStore.current.highlight) }
    static var text: Color { c(ThemeStore.current.text) }
    static var dim: Color { c(ThemeStore.current.dim) }
    static var accent: Color { c(ThemeStore.current.accent) }
    static var accent2: Color { c(ThemeStore.current.accent2) }
    static var success: Color { c(ThemeStore.current.success) }
    static var warning: Color { c(ThemeStore.current.warning) }
    static var danger: Color { c(ThemeStore.current.danger) }
    static var info: Color { c(ThemeStore.current.info) }
}

/// Opaque Bansho card: theme background, hairline border, always dark (also over light pages).
struct LensCardSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    func body(content: Content) -> some View {
        content
            .foregroundStyle(LensInk.text)
            .tint(LensInk.accent)
            .environment(\.colorScheme, .dark)
            .background(LensInk.background, in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75))
            .clipShape(shape)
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

    /// Opaque Bansho card with the theme's background (Palette, Review Drawer, Activity, toast, issue popover).
    func lensCard(cornerRadius: CGFloat) -> some View {
        modifier(LensCardSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
    }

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
