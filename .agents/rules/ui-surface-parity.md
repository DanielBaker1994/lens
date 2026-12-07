---
trigger: always_on
description: Enforce cross-surface UI consistency across all Lens screens, menus, actions, writing engines, shortcuts, and settings
---

# UI Surface & Cross-Surface Parity Rule

Before modifying **any** Lens UI panel, menu, action, writing engine, keyboard shortcut, or setting:

1. **Read `docs/UI-SURFACES.md` first.** Find the category row in **§2 Cross-Surface Parity Matrix** (Writing Engines, SCP / Folders, Navigation & Keyboard, Settings & Toggles, Visual & Accessibility Invariants).
2. **Apply the change across EVERY applicable surface in that row** — never update just one surface (e.g., Review Drawer) while leaving sibling entry points (Actions Palette, Top Menu Bar, Orb Right-Click Menu, Header `⚙` Menu, `Features by App ▸`, `Lens doctor`) behind.
   - If a surface intentionally omits a control, record the explicit exception in `docs/UI-SURFACES.md`.
3. **Keep `docs/UI-SURFACES.md` and `Tests/LensCoreTests/UIConsistencyGuardTests.swift` updated in the same commit.**
   - Every new `Sources/Lens/UI/*.swift` file must be registered in `docs/UI-SURFACES.md` §1.
   - Every new built-in action in `Sources/LensCore/DefaultActions.swift` must be registered in `docs/UI-SURFACES.md` §3.
   - Every new engine/action/shortcut/setting parity contract must have a guard assertion in `UIConsistencyGuardTests.swift`.
4. **No dead-end menus:** Management menus (`Directories & Paths ▸`, `Recent History ▸`, `Writing & AI ▸`, header `⚙` menus) must stay actionable when empty; hide empty `Clear` / `Reset` rows instead of leaving walls of greyed-out controls.
5. **Run the `ui-parity-check` skill** (`.agents/skills/ui-parity-check/SKILL.md`) and `make test` before landing any UI change.
