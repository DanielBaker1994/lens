# Hand-off: Liquid Glass + photo backgrounds, two-line Chrome rows, Hyper+S last tab (Lens, 2026-12-19)

Lens shipped all of this on `main` (release `eed58d9`, installed 1.0.411). Use it as the reference implementation;
this note gives the design, the rules that matter, and where the code lives. Commits, oldest first:
`f49e347` Chrome rows · `008dc1e` Liquid Glass · `488f516` photos v1 · `0ba4c1e` Hyper+S · `1ce6e88` photos v2 (visible) + Hyper+Space fix.

## 1. Liquid Glass panel look (`[theme] style = "glass"`, default; `"card"` = old opaque grey-blue)

Approved mockup: https://claude.ai/artifact/5X21GfEuTSTfMfrEGnEVjd (direction **A · Liquid Glass**).

| Token | Value |
|---|---|
| Panel | behind-window blur (`NSVisualEffectView`, `.hudWindow`, `.behindWindow`, dark) + violet-navy tint `#12102A` + 1 px border white 20 % + specular top edge (inner 1 px, white 45 % → 0 over the top ~22 %) + soft shadow. Radius 26 (panel), 20 (card), 16 (row), 8 (badge) |
| Text | `#FFFFFF`; dim = white 74 %; section headers white 62 %, bold, letter-spaced |
| Accents | accent cyan `#7FE0FF`, accent2 violet `#B18CFF`, warning / bookmark gold `#FFC46B` |
| Pill strip | capsule track white 8 % + border white 14 %; active pill = white 42 %→20 % vertical gradient, inner top highlight, shadow black 25 % r4 y2, white text |
| Search box | black 20 %, border white 12 %, radius 16 |
| Selected row | white 16 % fill + inner ring white 14 % + top highlight (white 30 % → 0 over 35 %), radius 16 |
| Badges / key caps | white 12 %, radius 8, monospaced |

Rules that matter:
- Panel windows must be non-opaque with a clear background, or the blur never shows.
- Without a photo, the tint is **0.90**: the mockup's 0.5 gives white text only 3.5:1 over a white page. Every text pair is
  checked ≥ 4.5:1 composited over both pure white and pure black (`LensTheme.pairs`, `LensThemeTests`).
- Everything goes through tokens (`LensInk.*`) and modifiers (`lensCard`, `lensPillTrack`, `lensPill`, `lensSearchBox`,
  `lensRowBackground`, `lensBadge`), so `style = "card"` renders exactly as before. No literal colours in views.

Code: `Sources/LensCore/LensTheme.swift` (style, presets, alphas, contrast pairs), `Sources/Lens/UI/LensSurface.swift`
(`LensCardSurface`, `LensBlur`, `LensAurora`, the modifiers).

## 2. Photo backgrounds (`[theme] photo`)

- Values: `"rotate"` (default in glass: a new photo each time a panel opens, stable while open, no immediate repeat),
  `"off"` (aurora instead), a bundled file name, or an absolute / `~` path. Ignored in `card` style. A bad custom path
  falls back to rotate and `Lens doctor` reports it.
- Photos: 8 Wikimedia Commons pictures copied from `~/.dotfiles/ghostty/images/japan/` (01 Fuji + maples, 04 Kinkaku-ji,
  05 Togetsu-kyō, 06 Hirosaki Castle blossoms at night, 07 Kansa-gū, 10 Hondo-ji autumn, 11 leaves in snow,
  15 Shinjuku Gyoen bridge). Downscaled to ≤ 1800 px, JPEG ~70, about 2 MB in all, in `Resources/backgrounds/` with
  `CREDITS.md` (CC0 / CC BY / CC BY-SA: credits must ship with them; README links them). An installed app never reads
  `~/.dotfiles`.
- Drawing, from the bottom up: photo `scaledToFill`, blur 7 (10 on toast / popover), saturation 1.35 → black scrim as
  a vertical gradient → violet tint 0.18 → border + specular edge.
- **The scrim is what makes it work.** v1 held contrast against a pure-white pixel, which needs scrim ~0.85 and left
  an invisible purple wash. v2 measures each photo instead: downsample to ~64 px, apply the same blur, split into 8
  horizontal bands, and take each band's 95th-percentile luminance. `PhotoBackgrounds.scrim(forBandLuminance:)` returns the
  least scrim per band (clamped 0.18–0.90) that keeps white AND dim text ≥ 4.5:1. Average scrims: Hirosaki 0.47, Kinkaku-ji 0.57,
  snow 0.59, Hondo-ji 0.64, Fuji 0.66. Rotation skips photos averaging above 0.7 (`maxAverageScrim`).
- Decoding, measuring and caching happen off the main thread (`Sources/Lens/UI/PhotoStore.swift`). Opening a panel never waits on a JPEG.

Code: `Sources/LensCore/PhotoBackgrounds.swift` (choice, rotation, scrim maths, band luminance), `PhotoStore.swift`,
the glass branch of `LensCardSurface`. VM case: `Tests/vm/cases/photos2.sh`.

## 3. Chrome Tabs & Bookmarks: wider card, two-line rows

- `.chrome` gets its own card, `LensPanel.chromeSize` = 1040 × 640, capped at 92 % of the screen and recentred. It is the one Tools step
  that resizes the window.
- Rows are 52 pt. Line 1: number, icon, full title (13.5 pt medium), and on the right the `W·T` badge or the "already open" mark. Line 2: dim
  URL (`ChromeBookmarks.displayURL`: host + path, no scheme / `www.` / query), plus ` · Folder › Sub` for bookmarks
  (`displayFolder`). The `+N more` and Full Disk Access rows stay 36 pt, one line.

## 4. Hyper+S reopens on the last tab you ran something from

- `LastPill` (LensCore, `Pills.swift`) is saved in UserDefaults `lens.palette.lastPill` and survives restarts. It is recorded when a row
  **runs** (⏎, double click, number key, ⌘K action, drag-out), never on browsing or Tab. A Tools row that steps into a
  sub-view records Tools. The Review Drawer's palette records nothing.
- Only Hyper+S and the Lens button follow it (`HotkeySlot.followsLastPill`). Hyper+Space always opens Tools, because it shows
  the rows for the app in front. Dedicated tab hotkeys keep their own tab.

## Process notes

- UI Parity Rule: `docs/UI-SURFACES.md`, README and `UIConsistencyGuardTests` were updated with each change.
- Work ran in the `lens-test` VM (now 6 CPU / 8 GB). Workers batch builds (`Tests/vm/README.md`): write the step, build
  once, then test everything.
- Not yet tested over a photo: toast, Review Drawer, key sheet, Activity, issue popover, a custom-path photo. Not tested with real
  Chrome (the VM uses a stub tab list). Not tested with Reduce Transparency.
