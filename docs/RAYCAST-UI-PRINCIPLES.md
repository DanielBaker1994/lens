# Lens Raycast-Inspired UI Principles

Every panel, list, overlay, footer, and `⌘K` Action Menu in Lens must adhere to these principles. Before shipping any UI change, audit it against every rule below.

---

## 1. Quiet, Scannable Footers (Never Shortcut Soup)

- **At most 2–3 primary anchors on the left, `⌘K Actions` on the right.**
  - Good: `⌘⏎ Polish   ⌃C Copy   Tab Engine` … `⌘K Actions`
  - Good: `⏎ Open   Tab Next tab` … `⌘K Actions`
  - Bad: `⌘⏎ Polish   ⌃C Copy result   ⌘1–⌘3 Engine   ⌘P Prompt   ⌘H History   ⌘E Outlook   Esc`
- **Universal muscle memory is assumed, not advertised:** users always assume `⌘K` opens actions, `⌃C` copies, `⌘⏎` submits/polishes, and `Esc` dismisses.
- Secondary actions belong inside **`⌘K`**, never crammed into the footer bar.

---

## 2. No Niche `⌘1` / `⌘2` / `⌘3` / `⌘4` Shortcut Clutter

- **Do not attach `⌘1`–`⌘4` (or `⌘N`/`⌘H`/`⌘P`) keycap badges to engine/mode toggles or `⌘K` rows.**
  - Users cycle engines/modes with **`Tab` / `⇧Tab`** or fuzzy-search them in **`⌘K`**.
  - Reserve keycap badges in `⌘K` for genuinely universal or high-frequency muscle-memory chords (`⏎`, `⌘⏎`, `⌃C`, `⌘E`, `⌘T`, `⌘⇧R`, `⌘/`, `⌘,`).
- Consistency beats cleverness: if `Hyper+S` doesn't require `⌘1`–`⌘3` to switch tabs, sub-panels shouldn't advertise `⌘1`–`⌘3` on chips either.

---

## 3. `⌘K` Action Panel Sizing & Semantic Grouping (Model Raycast)

- **No unnecessary scrollbars:** size `QuickMenuCard` tall enough (`maxHeight: 500 pt` inside the `592 pt` card) so normal menus (6–12 items) display completely with zero scrollbar. Scroll only when an item list genuinely overflows (>12 items).
- **Clear semantic sections with dividers:** never dump unrelated actions under a previous section's header.
  - Every distinct group gets a crisp `Divider` + uppercase section header (`POLISH`, `VIEW & HISTORY`, `PROMPT & DATA`, `MODE`, `CONFIG`, `LENS`).
  - Example (`Grammar fast…`):
    - **Polish:** `Polish Now (⌘⏎)`, `Copy` / `Copy for Email` · `Copy for Webex` · `Copy Markdown` (⌃C on the first), `Use Sonnet`, `Use Haiku`
    - **View & History:** `Preview Prompt`, `Show / Hide History`, `New Polish`, `Open as Outlook Draft`
    - **Prompt & Data:** `Edit Grammar Prompt…`, `Clear History` (hidden when empty)
- **Focused-item scoping:** `⌘K` always acts on the currently highlighted row or active tool panel — never hijack `⌘K` to open the top-right `⚙` settings menu.

---

## 4. Never Hijack the User's Input / Editor Box

- **Previews are overlays, never replacements:** toggling a read-only preview (such as `Grammar fast…` → `Prompt`) must **never** swap out or replace the user's primary text box.
- Present read-only previews as a distinct floating overlay/sheet with a dimmed backdrop, a clear `Read-only preview` badge, an explicit `Edit…` action when editable on disk, and instant `Esc` / click-outside dismissal — leaving the user's text visibly intact underneath.

---

## 5. Unified Prompt & Behavior Parity Across Engines

- Switching engines (`Sonnet`, `Haiku`) changes **which model runs**, not the core editing rules.
- Keep the core grammar/polishing rules defined in one place (`GrammarFast.coreRules`) so Claude (`Sonnet` / `Haiku`) follows the same rules and the Prompt preview never surprises the user with contradictory instructions.

---

## 6. Consistent Multi-Select (`Space` Marks & Advances Everywhere)

- On **every** markable list (`Mark files on screen`, `File Sets`, `Recent Files`, `Recent Screenshots`), pressing **`Space`** toggles the mark on the focused row **and advances selection to the next row** so the user can tap `Space, Space, Space` rapidly without alternating with `↓`.
- Every action available when `count >= 2` must forward **all `N` marked items** (never silently truncate to `.first`).

---

## 7. Restraint & Visual Calm

- **Measure quality by how little you show, not how much.** Fewer, clearer groups beat a wall of 12 flat options.
- **Minimal macOS Menu Bar (6 top-level items):** The top menu bar dropdown shows only `Open Lens`, `Screenshot`, `Activity…`, `Preferences ▸` (housing Settings & Files, Writing & AI, Floating Orb, Folders & Paths, File Sets, Recent History), `Reload Settings`, and `Quit Lens` (plus health warnings only when broken). Never dump front-app AI, Grammar, or SCP rows into the top-level menu bar — those live in `Hyper+S`.
- Keep fixed `800 × 592` Bansho dark cards (`LensInk` / `LensTheme`, never `Color.accentColor`, never glass on cards).
- Every diagnostic state (like a missing `claude`) must explain **why** and **where Lens checks** in a lightweight, Esc-dismissible popover.

---

## 8. Remember the User's Last Tab / Position Across Opens & Restarts

- **Bounce back where the user left off:** Any panel or overlay with tabs, scopes, or modes (e.g. `Hyper+Y` `All · Open Tabs · Bookmarks` in `UserDefaults`, `Hyper+X` `Copy Text · Screenshot · Recent` in `screenshot-state.json` `lastStop`) must persist the user's last active tab across opens and app restarts. Someone taking screenshots is far more likely to take another screenshot than switch back to Copy Text.
- **Explicit deep-links don't clobber saved state:** Programmatic or one-off triggers (`--recents`, `--last-region`, `--region`, `--text`, or menu deep-links) open directly in the requested mode for that invocation without overwriting the user's remembered default position.
- **Document deliberate exceptions:** Only skip persistence when content-driven auto-detection is the explicit goal (e.g. `Format Text` auto-detecting JSON/XML/table/SQL from the clipboard).
