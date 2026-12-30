---
trigger: always_on
description: Enforce cross-surface UI consistency across all Lens screens, menus, actions, writing engines, shortcuts, and settings
---

# UI Surface & Cross-Surface Parity Rule

Before modifying **any** Lens UI panel, menu, action, writing engine, keyboard shortcut, or setting:

1. **Read `docs/UI-SURFACES.md` AND `docs/RAYCAST-UI-PRINCIPLES.md` first.** Find the category row in **§2 Cross-Surface Parity Matrix** (Writing Engines, SCP / Folders, Navigation & Keyboard, Settings & Toggles, Visual & Accessibility Invariants) and check every Raycast UI principle (quiet footers, no `⌘1`–`⌘4` badge clutter, no unnecessary scrollbars in `⌘K`, clear semantic section dividers, never hijacking an editor box for a preview, `Space` mark-and-advance).
2. **Apply the change across EVERY applicable surface in that row** — never update just one surface (e.g., Review Drawer) while leaving sibling entry points (Actions Palette, Top Menu Bar, Orb Right-Click Menu, Header `⚙` Menu, `Features by App ▸`, `Lens doctor`) behind.
   - If a surface intentionally omits a control, record the explicit exception in `docs/UI-SURFACES.md`.
3. **Keep `docs/UI-SURFACES.md` and `Tests/LensCoreTests/UIConsistencyGuardTests.swift` updated in the same commit.**
   - Every new `Sources/Lens/UI/*.swift` file must be registered in `docs/UI-SURFACES.md` §1.
   - Every new built-in action in `Sources/LensCore/DefaultActions.swift` must be registered in `docs/UI-SURFACES.md` §3.
   - Every new engine/action/shortcut/setting parity contract must have a guard assertion in `UIConsistencyGuardTests.swift`.
4. **No dead-end menus:** Management menus (`Directories & Paths ▸`, `Recent History ▸`, `Writing & AI ▸`, header `⚙` menus) must stay actionable when empty; hide empty `Clear` / `Reset` rows instead of leaving walls of greyed-out controls.
5. **User-Intent Equivalence, Multi-Select Cardinality & Mode-Scoped `⚙`:**
   - **Sibling-surface parity:** Whenever two surfaces fulfill the same user intent (e.g. Hyper+X Recents vs Hyper+S Recent Screenshots opening selected images in the Screenshot Editor), route them to the **same underlying capability** and test both side-by-side. Never trust a local comment (`edit takes one file`) over cross-surface cohesion.
   - **Multi-select cardinality (`1` vs `2+`):** On any list that supports marking (`Space`), test every action shown for `count >= 2` with **both 1 item and 2+ items**; silently truncating to `.first` is always a bug.
   - **Mode-scoped `⚙` menus:** Dedicated tool panels (`Grammar fast…`, `SSH & SCP`) must scope their header `⚙` menu to that tool's domain — never leak unrelated frontmost-app settings (e.g. Terminal's SSH config inside `Grammar fast…`).
6. **Remember Last Active Tab / Position Across Opens & Restarts:**
   - Every multi-tab, multi-scope, or multi-mode panel/overlay in Lens (e.g. `Hyper+Y` Chrome Tabs & Bookmarks `All · Open Tabs · Bookmarks` via `chromeViewScope`, and any future tabbed or mode-switched surface) **must remember the user's last active tab/position across opens and app restarts** so reopening bounces straight back to where the user was working. Exception (owner's choice): the `Hyper+X` overlay never remembers, it always opens on Copy Text (`[screenshot] start-mode`).
   - Explicit one-off invocations (such as `--recents`, `--region`, `--last-region`, `--text`, or a deep-link into a specific mode) must honour that explicit mode for that open **without** overwriting the user's saved position, unless the user switches tabs interactively inside the panel.
   - Only skip persisting when auto-detection is explicitly intended (e.g. `Format Text` inferring JSON/table/SQL from the clipboard), and document any such exception in `docs/UI-SURFACES.md`.
7. **Run the `ui-parity-check` skill** (`.agents/skills/ui-parity-check/SKILL.md`) and `make test` before landing any UI change.
