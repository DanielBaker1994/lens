---
name: ui-parity-check
description: >-
  Run a structured cross-surface UI consistency audit across all Lens panels,
  menus, actions, writing engines, keyboard shortcuts, and settings before
  landing UI changes. Activate whenever adding, reordering, renaming, or
  changing any Lens UI control, engine, action, shortcut, or setting.
---

# Lens Cross-Surface UI Parity Check

Use this procedure **before** and **after** implementing any UI, action, engine, shortcut, or setting change in Lens so sibling surfaces never drift out of sync.

## 1. Classify What You Are Changing
Identify every category your change touches:
- **Writing / Grammar Engine** (adding, reordering, toggling, or changing default engine)
- **Built-in Action** (adding, renaming, removing, or changing availability/scope in `DefaultActions.swift`)
- **Menu / Context Menu** (Top Menu Bar, Orb Right-Click Menu, Header `⚙` Menu)
- **Keyboard / Navigation Event** (`NavigationKey.swift`, panel key monitors, hotkeys)
- **Setting / Toggle** (`Config.swift`, `ssh.ini`, `grammar-prompt.md`)
- **Floating Panel Chrome / Layout** (glass material, dragging, Reduce Motion, ≥ 24 pt targets, VM hit-test coordinates)

## 2. Walk the Parity Matrix in `docs/UI-SURFACES.md`
Open `docs/UI-SURFACES.md` and check **every** surface in the matching §2 table:
- **§2.1 Writing / Grammar Engines:** Actions Palette (Email + Webex), Top Menu Bar (it has no engine rows), Orb Right-Click Menu, Header `⚙` `.writing` / `.grammar` menus, `⌘K`, the Grammar fast window status row, `Lens doctor` (`GrammarDirect` / `GrammarAgent`).
- **§2.2 SCP / Folders & Paths:** Palette path rows + `Download from saved folder…` + `⌃C` copy, Top Menu Bar `Directories & Paths ▸`, Header `⚙` `.scp` menu, `PickSources`, `Settings & Files ▸`.
- **§2.3 Navigation & Keyboard:** `Palette` (`LensApp.handle`), `ActivityPanel`, `ChangeToast` — all must classify through `NavigationKey.classify` (zero ad-hoc arrow keyCodes).
- **§2.4 Settings & Toggles:** Every UI surface that reads or writes the setting; zero greyed-out dead-end lists when empty (hide empty `Clear` / `Reset` items; always expose add/pin/edit actions).
- **§2.5 Visual & Accessibility Invariants:** Regular glass on panels, interactive glass on capsules only, `.windowDragArea()` + `isMovableByWindowBackground = true` on movable panels, `accessibilityReduceMotion`, ≥ 24 pt hit targets, unchanged VM coordinates (`316` toast, `tx + tw - 66, ty + 31` Undo).

## 3. Update the Registry & Automated Guard in the Same Commit
- Add/update rows in `docs/UI-SURFACES.md` (§1 Surface Inventory, §2 Parity Matrix, §3 Action Registry).
- Add/update assertions in `Tests/LensCoreTests/UIConsistencyGuardTests.swift` if a new engine, parity group, or anchor function was introduced.
- Update `docs/SHOWCASE.md` (and refresh affected `docs/images/*.png` in `lens-test`) whenever user-visible UI changes.

## 4. Verify Before Landing
1. Run `make test` — confirm `UIConsistencyGuardTests` and all unit suites pass with zero warnings.
2. Run affected headless VM suites (`Tests/vm/lens-vm sync` + `popup`, `grammar-fast`, `darkmode`, `activity`, `scp-transfer`) and visually inspect updated screenshots via `read_file`.
