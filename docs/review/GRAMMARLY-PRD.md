# Lens Next Milestone PRD: Refined Floating Widget & Grammarly-Grade Writing Experience

**Status:** Draft for review  
**Target Platform:** macOS (Apple Silicon, macOS Tahoe Liquid Glass + Sequoia fallback)  
**Primary Surfaces:** Outlook Desktop, Outlook Web (Chrome), Gmail (Chrome), Webex; restrained presence in Ghostty & Finder

---

## 1. Problem Statement & Vision

### What Is Broken Today

1. **The floating button looks like a generic search FAB, not a refined macOS assistant.**  
   In the current build (see current right-edge widget over Ghostty), Lens renders a 34 pt flat cobalt-blue circle (`rgb(33, 102, 242)` at 86–96% opacity) with a bold white `magnifyingglass` glyph and a chalky rim.
   - **Opaque cobalt defeats Liquid Glass:** Painting an ~90% opaque saturated blue fill under `.glassEffect` turns macOS glass into a bright plastic sticker that glares against dark terminals (Ghostty) and pulls peripheral attention away from white Outlook compose panes.
   - **Wrong visual metaphor:** A magnifying glass inside a blue circle signals "Search" or "Zoom," not writing assistance or contextual actions.
   - **Split, competing chrome:** `AppButton` (40 pt blue circle on the window edge) and `GrammarBadge` (22 pt red/green circle in the field corner, currently off by default) are two separate floating blobs with different designs, positions, and click targets.
   - **Clumsy dismissal and constant noise:** Dismissing relies on a fragile 14 pt hover-only `×` in the top-left corner, and the loud blue circle sits on Ghostty and Finder even when there is nothing actionable to report.

2. **The writing experience is reactive, slow, and all-or-nothing.**
   - Live checking (`GrammarBadge`) is disabled by default, omits Webex, draws jagged non-interactive red zigzags (`ignoresMouseEvents = true`), and polls every 0.8 s—leaving stale underlines floating over scrolled text.
   - Fixing a single typo cannot be done inline: clicking the badge opens the full-draft preview flow, and grammar fixes routinely pay a 4–9 s LLM round-trip instead of <100 ms local checking.
   - There is no per-issue popover (Accept / Dismiss / Add to dictionary), no distinction between objective errors (spelling/grammar) and optional clarity improvements, no signature boundary protection inside `EmailSplit`, and no per-change accept/reject in rewrite diffs.

### Vision

Unify Lens's floating chrome into **one calm, adaptive macOS-native Liquid Glass status pill** and elevate email/message composition to a **Grammarly-grade live writing experience**:
- **Invisible when you don't need it; unmistakable when you do.** Neutral frosted Liquid Glass adapts cleanly to pitch-black terminals and bright white email windows, using color only in small semantic status dots/counts.
- **Instant local precision, explicit AI power.** Spelling, basic grammar, and local clarity heuristics run 100% on-device in <100 ms with hover/click inline micro-popovers and 1-click fixes that preserve rich formatting. Heavy AI polish, tone rewrites, and reply drafting remain clearly labeled, user-triggered, diffed per change, and instantly undoable.
- **Zero trust breaks.** Lens never corrupts rich text, never touches email signatures or quoted reply threads, never sends on your behalf, and degrades gracefully when an app's Accessibility tree lacks character bounding boxes.

---

## 2. Target Surfaces & User Journeys

### Surface Matrix

| Surface | Detection | Floating Widget Behavior | Live Checking | Inline Underlines | Apply Strategy |
|---|---|---|---|---|---|
| **Outlook Desktop** (`com.microsoft.Outlook`) | Focused compose `AXTextArea` | Unified status pill docked inside compose area (bottom-right inset) | On (local) | Yes when `AXBoundsForRange` succeeds; fallback to pill + Review Drawer | In-place range edit for single issues; rich HTML (`mdgen email`) for AI block rewrites |
| **Outlook Web** (Chrome) | Title pre-filter → URL match + compose `AXTextArea` | Unified status pill docked inside compose area | On (local) | Yes via `AXBoundsForRange` / text-marker bounds; scroll-aware | In-place range edit for single issues; rich HTML for AI block rewrites |
| **Gmail** (Chrome) | Title pre-filter → URL match + compose `AXTextArea` | Unified status pill docked inside compose area | On (local) | Yes via `AXBoundsForRange` / text-marker bounds; scroll-aware | In-place range edit for single issues; plain/HTML safe replace for AI rewrites |
| **Webex** (`Cisco-Systems.Spark`) | Focused message compose `AXTextArea` | Unified status pill docked inside message composer | On (local, short-message tuned) | Best-effort (Electron AX varies); graceful fallback to pill + Review Drawer | In-place range edit; Webex-valid Markdown preserved for AI rewrites |
| **Ghostty / Terminals** | Frontmost window | **Minimal/Quiet**: subtle translucent right-edge micro-tab (or hidden by user preference); zero writing checks | Off | Off | Context actions only (`hyper+space` or click tab) |
| **Finder** | Frontmost window (ideally only when selection/actions exist) | **Minimal/Quiet**: subtle translucent right-edge micro-tab (or hidden by preference); zero writing checks | Off | Off | Context actions only |
| **All other apps / non-webmail Chrome tabs** | — | Hidden; **never** sets `AXEnhancedUserInterface` on Chrome | Off | Off | `hyper+space` on demand only |

### Core User Journeys

#### Journey 1: Inline Typo Fix (Sub-Second, Zero Modal)
1. User is typing a reply in Outlook Web and writes `"teh deployemnt is scheudled for Firday"`.
2. After a 350 ms typing pause (never underlining the word currently under the caret), Lens draws subtle red underlines beneath `teh`, `deployemnt`, `scheudled`, and `Firday`; the unified status pill in the compose corner smoothly updates to show `4`.
3. User hovers over `deployemnt` (200 ms intent delay) or clicks it. A compact Liquid Glass micro-popover appears just below the word—without stealing window focus—showing:
   - Category dot + label: `Spelling`
   - One-click primary pill: ~~`deployemnt`~~ → **`deployment`**
   - Compact secondary actions: `Dismiss` · `Add to dictionary`
4. User clicks **`deployment`** (or presses `⏎` if focused via keyboard navigation). Lens replaces only that 10-character range in place in <100 ms. Surrounding bold text, hyperlinks, and cursor position remain intact; the pill count drops to `3`.

#### Journey 2: Grammar & Clarity Suggestion
1. User writes `"In order to make sure that we are aligned, me and Sarah has reviewed the doc."`
2. Lens flags `has` with a **red (Correctness)** underline (`Subject–verb agreement` → `have`) and `In order to` with a **blue (Clarity)** underline (`Concise phrasing` → `To`).
3. Hovering `In order to` opens the micro-popover: `Clarity · Trim wordy phrase` with chip **`To`** and actions `Dismiss`.
4. User accepts `have` and dismisses `To` (because they want the emphasis). Dismissed suggestion stays suppressed for the rest of this draft session.

#### Journey 3: Whole-Draft Review & Batch Fix
1. User finishes a 3-paragraph email in Outlook Desktop. The status pill shows `5` (3 correctness, 2 clarity).
2. User clicks the status pill (or presses `hyper+space` → top row `Review 5 issues`).
3. A compact **Review Drawer** opens anchored directly beside the pill—leaving the email text visible alongside it.
4. At the top: a single primary button **`Fix 3 spelling & grammar issues`** (applies only deterministic high-confidence correctness fixes in reverse-offset order, preserving formatting) followed by individual cards for all 5 issues.
5. User clicks **`Fix 3 spelling & grammar issues`**, reviews the 2 remaining clarity cards using `↓` / `⏎` (accept) or `⌫` (dismiss), sees the pill transition to a quiet **clean checkmark**, and closes with `Esc`. If they dislike the batch apply, `⌘Z` (or the persistent 6 s `Undo` pill button) reverts cleanly.

#### Journey 4: Explicit AI Grammar & Polish (Apple FM vs. Sonnet) & Reply Drafting
1. User types an email draft or reply in Outlook and opens Lens (`hyper+space` or the Review Drawer's bottom bar).
2. User explicitly chooses either **`Fix grammar & spelling · Apple FM`** (fast on-device spelling/grammar + light broken-Markdown cleanup) or **`Fix & polish writing · Sonnet`** (more flexible phrasing/grammar polish, with optional custom note) — or **`Draft reply from notes`** on replies. Whichever engine isn't available on the Mac is visibly greyed out.
3. No preset tone-button bloat (`Shorter`, `Warmer`, `More direct`, `Bullet points` are explicitly out of scope).
4. When ready, Lens displays a clean **word-level diff** with:
   - Per-hunk accept/reject checkboxes (so the user can keep paragraph 1's edits while keeping paragraph 2 verbatim)
   - `Diff / Final` toggle (`⌘D`)
   - Explicit safety confirmation: `Signature & quoted thread untouched`
5. User presses `⏎` to apply. Lens verifies the field hasn't changed underneath, applies cleanly to the user's message only, and preserves atomic in-place undo.

#### Journey 5: Non-Email Apps (Ghostty, Finder)
1. User switches to dark-themed Ghostty.
2. There is **no bright blue search circle** and **no grammar checking**. If the user keeps the floating trigger enabled for Ghostty, only a quiet, 45% opacity neutral translucent micro-tab (6–8 pt peeking width, expanding smoothly on hover to reveal the Lens iris mark) sits tucked on the right edge—or it is hidden entirely for pure `hyper+space` operation.
3. Clicking the tab or pressing `hyper+space` opens the clean command palette (`Ghostty · report.md`) with terminal/file actions.

---

## 3. Visual & Interaction Design Requirements

### 3.1 Floating Widget: Adaptive Liquid Glass Status Pill / Edge Tab

| Dimension | Requirement |
|---|---|
| **Form Factor** | **Single unified control.** Never show both a Lens FAB and a separate Grammar badge at the same time. In compose fields: a compact horizontal **Liquid Glass capsule/pill** (`28 pt` height; `28 pt` diameter circle when dormant/clean, expanding smoothly to `44–54 pt` width when displaying an issue count or spinner). In non-compose apps (if enabled): a slim right-edge **tucked glass tab** (`8 pt` visible resting width × `36 pt` height, sliding out to `30 pt` on hover). |
| **Materiality (macOS Tahoe)** | True translucent **Liquid Glass** (`.glassEffect(.regular.interactive(), in: .capsule)` on macOS 26+, `NSVisualEffectView` `.hudWindow`/`.popover` material fallback on macOS 15). **Strict rule:** No opaque saturated fill (max tint opacity ≤ 14%). Surface contrast comes from adaptive vibrancy + a crisp dual hairline border (0.75 pt inner specular highlight + 0.5 pt outer hairline at 18–25% contrast) + soft ambient elevation shadow (`radius: 8, y: 3, opacity: 0.18`). |
| **Iconography** | **Retire `magnifyingglass`.** Use a custom minimal **Lens iris/aperture glyph** (clean 1.5 pt geometric optical ring with a subtle inner aperture arc/dot, rendered as a template vector that adapts automatically to light/dark vibrancy). Never looks like Spotlight or a search icon. |
| **Dark & Light Contrast** | Must pass visual legibility checks on `#0D0F14` (dark Ghostty), `#1F1F1F` (dark Outlook), and `#FFFFFF` (light Outlook Web/Gmail) with zero manual theme toggle. Semantic color (red/blue/green) appears **only** inside a compact 16–18 pt status badge/dot inside the neutral glass pill—never flooding the entire button. |
| **Placement & Collision Avoidance** | In compose fields: dock at the **bottom-right inside the compose editor** (`10 pt` inset from right, `10 pt` inset from bottom—shifted left/up if overlapping known bottom-bar buttons or scrollbars; if compose height < 80 pt, dock vertically centered on right inset). User may **drag the pill vertically** along the compose edge (offset persisted per app). When field bounds are unavailable, fall back to the active window's right edge at ~40% down. |
| **Dismissal & Quick Controls** | **Remove the tiny 14 pt corner `×` hit target.** Right-clicking the pill opens a native macOS menu: *Pause checking for 1 hour*, *Disable in this app*, *Hide floating widget in this app* (hotkey still works), *Personal Dictionary…*, *Settings…*. Hovering the tucked edge tab reveals a crisp tooltip showing the top context action + user's configured hotkey (dynamic, never hardcoded `hyper+space`). |

### 3.2 Floating Widget State Machine

| State | Trigger | Visual Presentation | Resting Opacity | Click Action |
|---|---|---|---|---|
| **Dormant** | Non-compose app (if enabled) or compose field with < 3 words | Neutral glass micro-tab / 28 pt iris circle, no badge | 0.48 (hover: 1.0) | Open Lens contextual palette |
| **Clean** | Compose field checked, 0 active issues | Neutral glass pill with iris mark + subtle emerald checkmark dot; after 2 s idle, softens to quiet resting opacity | 0.62 (hover: 1.0) | Open Rewrite / Polish / Actions palette |
| **Issues Found** | ≥ 1 active local issue (spelling, grammar, or clarity) | Neutral glass capsule: iris mark + compact semantic count badge (`3`, `99+`). Badge fill: **warm red** if ≥1 correctness issue, **calm blue** if clarity-only | 0.92 (hover: 1.0) | Open **Review Drawer** directly |
| **AI Working** | User-triggered Polish / Rewrite / Reply in progress | Neutral glass capsule with subtle animated glass sheen + compact progress ring | 0.95 | Focus progress sheet / click stop (`Esc`) to cancel |
| **Degraded (No Bounds)** | Compose text readable, but app lacks `AXBoundsForRange` | Same count/clean pill; subtle tooltip note `"Inline underlines unavailable in this app — click to review"` | 0.90 | Open **Review Drawer** |
| **Paused / Snoozed** | User paused checking in this app/session | Muted glass iris with subtle slash/pause indicator (or hidden if user chose Hide) | 0.40 (hover: 0.9) | Resume checking / open palette |

### 3.3 Inline Underlines & Per-Issue Popover Ergonomics

- **Underline Geometry & Palette:**
  - Smooth 1.5 pt stroke positioned 1–2 pt below baseline, clipped strictly to the visible compose viewport (`fieldFrame`). Never jagged sawtooth polygons.
  - **Correctness (Spelling & Grammar):** Solid or fine smooth-sine underline in `NSColor.systemRed` (85% alpha).
  - **Clarity & Conciseness:** Smooth underline in `NSColor.systemBlue` (80% alpha).
  - **Delivery / Tone (optional AI pass):** Dotted/smooth underline in `NSColor.systemIndigo` (75% alpha).
  - **Active-word guard:** Never underline the word touching the current text caret while typing; evaluate once the caret leaves the word or after 500 ms idle.
- **Per-Issue Micro-Popover:**
  - Width `260–320 pt`, height auto-fit (`88–150 pt`), `14 pt` corner radius, macOS Liquid Glass / `.popover` background, `6 pt` vertical gap from the underlined word (flips above if near bottom edge of screen).
  - **Hover behavior:** Opens after `180–220 ms` hover over an underline; stays open while pointer moves along a forgiving triangular hover corridor into the popover; closes `220 ms` after pointer leaves both underline and popover. **Hovering never steals keyboard focus** from the email app.
  - **Click behavior:** Clicking an underline opens the popover immediately. Clicking the primary replacement chip applies the fix via `acceptsFirstMouse` in one click without activating a modal window.
  - **Information hierarchy (max 3 visual rows):**
    1. *Meta row:* 6 pt category color dot + category name (`Spelling` / `Grammar` / `Clarity`) + short plain-English rationale (≤ 60 chars, e.g., `"Repeated word"`, `"Use active voice"`).
    2. *Fix row:* Primary suggested replacement button (styled as a crisp tinted capsule; shows up to 3 candidate chips for ambiguous spelling, with the top candidate highlighted). If deletion (e.g., duplicate word `"the the"`), shows `Remove "the"`.
    3. *Utility row:* Subtle hairline divider + compact ghost buttons: `Dismiss` · `Add to dictionary` (spelling only) · `Review all (N)` (right-aligned).

### 3.4 Whole-Draft Review Drawer & Rewrite Sheet Ergonomics

- **Non-blocking, side-anchored geometry:** Opens adjacent to the status pill (width `380–440 pt` for the Issue Review Drawer; expands to `640–820 pt` only when viewing a multi-paragraph AI rewrite diff), leaving the user's draft visible whenever screen geometry permits.
- **Clean human header:** Shows `App · Surface` (e.g., `Outlook · Reply draft`, `Webex · Message`), never hostnames, character dumps (`9782 chars`), or internal AX role names.
- **Segmented Writing Workspace (2 tabs when opened in compose):**
  - **Check (`N`):** Batch CTA (`Fix all spelling & grammar (N)`) + scrollable issue cards. Selecting or hovering a card highlights the matching span in the compose box (when bounds are available).
  - **Rewrite:** Preset chips (`Polish`, `Shorter`, `More direct`, `Warmer`, `Draft reply from notes` on replies) + custom prompt input with MRU suggestions + user-defined `prompt` actions.
- **Diff View:**
  - Clean inline word diff (muted red strikethrough for deletions, tinted green/blue highlight for insertions) + `Diff / Final` toggle (`⌘D`).
  - **Per-hunk toggles:** Each changed paragraph/sentence group has a checkbox (checked by default) so users can reject individual AI over-edits without discarding the entire rewrite.
  - **Footer bar:** Clear safety pill (`Your message only · Signature kept`) + `Esc Back` · `⌘C Copy` · Primary `⏎ Apply`.
- **Motion & Accessibility:**
  - Crisp spring transitions (`0.22 s`, damping `0.85`). When `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` is true, use `0.12 s` cross-fades with zero translation/scale bounce.
  - When `accessibilityDisplayShouldReduceTransparency` is true, swap glass for opaque system window background with a 1 pt `separatorColor` border.

---

## 4. Functional Requirements

### Area A: Unified Floating Widget & Surface Presence

| ID | Priority | Requirement | Acceptance Criteria |
|---|---|---|---|
| **FR-1** | **P0** | **Unified Floating Widget** — Merge `AppButton` and `GrammarBadge` into one `LensWidget` controller and panel. Never display two simultaneous floating Lens controls on screen. | In Outlook, Outlook Web, Gmail, and Webex compose fields, exactly one Liquid Glass pill appears. Toggling live grammar checking changes the pill's status badge rather than spawning a second window. |
| **FR-2** | **P0** | **Liquid Glass Visual System & Iris Icon** — Implement adaptive neutral Liquid Glass styling (≤14% tint), dual hairline rim, and the custom Lens iris vector glyph across all widget states (Dormant, Clean, Issues, AI Working, Degraded, Paused). | Visual verification screenshots on dark Ghostty, dark Outlook, and light Outlook Web show legible glass contrast without cobalt-blue fill or `magnifyingglass` iconography. |
| **FR-3** | **P0** | **Smart Placement & Per-App Drag Offset** — Anchor the pill cleanly inside the compose editor (bottom-right with collision inset) for email/Webex, and tucked on the right window edge for non-compose apps. Allow dragging vertically to reposition, persisted per bundle ID. | Pill never covers Outlook's Send button, Webex's Send icon, or scrollbar tracks; repositioning in Outlook persists across compose sessions and app relaunches. |
| **FR-4** | **P1** | **Right-Click Context Menu & Per-App Visibility** — Replace the 14 pt hover-`×` with a native context menu supporting *Pause checking (1 hr)*, *Disable checking in this app*, *Hide widget in this app*, and *Open Settings*. Default Ghostty/Finder floating tab to unobtrusive tucked mode (and allow hiding per app while keeping `hyper+space` active). | Right-clicking the pill shows all menu items without activating the host app; choosing *Hide widget in Ghostty* hides it immediately while `hyper+space` still opens Ghostty actions. |

### Area B: Proactive Live Checking & Inline Underlines

| ID | Priority | Requirement | Acceptance Criteria |
|---|---|---|---|
| **FR-5** | **P0** | **On-Device Live Checking Engine** — Enable proactive local checking by default in Outlook Desktop, Outlook Web, Gmail, and Webex compose fields. Run `NSSpellChecker` (spelling + macOS grammar) plus deterministic local rules (repeated words, missing space after punctuation, basic double-spaces, common wordiness/clarity patterns) strictly on the user's own body text. | Typing a typo or duplicate word (`the the`) in Outlook Web, Outlook Desktop, Gmail, or Webex updates the issue count within 500 ms of pausing typing, with zero network calls. |
| **FR-6** | **P0** | **Category Classification** — Tag every detected issue with a structured category: `spelling`, `grammar`, `punctuation` (all grouped under **Correctness** / red) or `clarity` (wordiness, passive/redundant phrases — **Clarity** / blue). | Spelling/grammar issues render with red underlines and red pill priority; clarity-only drafts render with blue underlines and a blue count badge. |
| **FR-7** | **P0** | **Interactive, Viewport-Clipped Inline Underlines** — Render smooth category-colored underlines over detected ranges using `AXBoundsForRange` (and web text-marker bounds in Chrome). Underlines must track window moves, scrolling, and text edits promptly and clip strictly to the visible compose frame. | Scrolling or moving the Outlook/Chrome window hides or repositions underlines within 100 ms (no floating ghost lines outside the compose box); active word at caret is never underlined mid-typing. |
| **FR-8** | **P0** | **Graceful Degradation Without Bounds** — When an app (e.g., Webex Electron or certain web views) returns `nil` for `AXBoundsForRange`, suppress underlines cleanly without error logs spam, keep the status pill accurate, and route clicks directly to the Review Drawer. | In a field where `AXBoundsForRange` fails, pill still shows accurate count (`3`), clicking opens the Review Drawer with all 3 issues and working Accept/Dismiss actions, and zero orphan underlines appear. |
| **FR-9** | **P1** | **Event-Driven + Low-Overhead Change Tracking** — Replace coarse 0.8 s unconditional polling with AX notifications (`AXValueChanged`, `AXFocusedUIElementChanged`, `AXMoved`, `AXResized`) plus a lightweight debounced fallback timer (350 ms after last edit, idle backoff when untouched). | CPU usage stays < 1% while idle in Outlook/Chrome/Ghostty; underlines clear immediately on app switch or scroll. |

### Area C: Per-Issue Inline Popover & Dictionary/Ignore Controls

| ID | Priority | Requirement | Acceptance Criteria |
|---|---|---|---|
| **FR-10** | **P0** | **Hover & Click Per-Issue Micro-Popover** — Enable hit-testing on underlined spans (while passing through mouse events everywhere else in the overlay) so hovering (200 ms intent) or clicking an underline opens a compact micro-popover showing category, 1-line rationale, replacement chip(s), and utility actions. | Hovering an underline opens the popover without stealing focus from the compose cursor; moving the mouse into the popover keeps it open; clicking outside or pressing `Esc` dismisses it immediately. |
| **FR-11** | **P0** | **One-Click In-Place Single-Issue Replacement** — Clicking a suggestion chip replaces **only** that exact UTF-16 range in place (via `AXSelectedTextRange` + replacement or targeted range edit) without replacing the full document, preserving bold/italic/links/cursor position. | Fixing 1 typo inside a paragraph containing bold text and a hyperlink leaves the bold formatting and hyperlink intact in Outlook Web, Gmail, and Outlook Desktop. |
| **FR-12** | **P0** | **Dismiss (Once) & Personal Dictionary** — Support **Dismiss** (ignores that exact issue instance/phrase for the current draft session) and **Add to dictionary** (persists word to Lens's local dictionary at `~/external/lens/dictionary.txt` and registers with `NSSpellChecker.shared.learnWord`). | Dismissing a flagged word removes its underline immediately and does not re-flag it while editing the same draft; adding an acronym (e.g. `herdr`, `AeroSpace`) permanently suppresses it across all apps and launches. |
| **FR-13** | **P1** | **Technical/Workplace False-Positive Suppression** — Automatically skip URLs, email addresses, file paths, inline code/backticks, `@mentions`, Jira keys (`PAY-1234`), and ALL-CAPS acronyms (2–5 chars) during spell checking. | Typing `"See https://example.com/foo_bar, @alex, PAY-42, and ~/src/lens/README.md in K8S"` yields 0 false spelling issues. |

### Area D: Whole-Draft Review, Batch Fixes & Undo

| ID | Priority | Requirement | Acceptance Criteria |
|---|---|---|---|
| **FR-14** | **P0** | **Anchored Review Drawer** — Clicking the status pill when issues > 0 opens a side-anchored Review Drawer listing every active issue with original context snippet, category badge, rationale, and 1-click Accept / Dismiss / Add to dictionary. | Clicking the pill showing `4` opens the drawer beside the compose window within 100 ms; accepting an item removes it from the list and decrements the pill in real time. |
| **FR-15** | **P0** | **Batch "Fix All Safe Issues"** — Provide a one-click **`Fix all spelling & grammar (N)`** action that applies all unambiguous correctness fixes in reverse character-offset order (so earlier offsets never shift), skipping ambiguous/clarity items unless explicitly chosen. | Clicking batch fix on a draft with 4 typos + 2 clarity suggestions fixes all 4 typos in <300 ms, leaves the 2 clarity cards for manual review, and keeps rich formatting intact. |
| **FR-16** | **P0** | **Instant, Reliable Undo** — Every single-issue apply, batch fix, or AI rewrite must support immediate Undo: native `⌘Z` in the host app works cleanly, and Lens shows a brief non-blocking `Applied · Undo` pill action (6 s) for batch/AI edits that restores the pre-edit snapshot if the field hasn't diverged. | After clicking batch fix or applying a rewrite, pressing `⌘Z` or clicking Lens's `Undo` restores the exact pre-change text cleanly. |

### Area E: AI Rewrite, Tone/Clarity & Reply Drafting

| ID | Priority | Requirement | Acceptance Criteria |
|---|---|---|---|
| **FR-17** | **P0** | **Clear Separation of Instant Local Checks vs. AI Actions** — Local checks run automatically and silently on-device. AI actions (`Polish`, `Shorter`, `More direct`, `Warmer`, `Rewrite as…`, `Draft reply from notes`, custom `prompt` actions) are **explicitly user-triggered**, labeled with an AI indicator, and never run silently in the background while typing. | Typing never triggers `mdgen` / LLM subprocesses; launching any AI rewrite clearly displays an AI progress indicator and `Esc` terminates the subprocess within 200 ms. |
| **FR-18** | **P1** | **Per-Change / Per-Hunk Accept & Reject in Diff View** — Upgrade the AI diff preview so multi-sentence/multi-paragraph rewrites break into toggleable change hunks. Users can uncheck specific hunks before pressing `⏎ Apply`, and toggle `Diff / Final` (`⌘D`) to inspect the exact merged result. | Unchecking 1 of 3 changed hunks updates the `Final` view immediately and applies only the 2 checked hunks on `⏎`. |
| **FR-19** | **P1** | **One-Click Tone & Brevity Presets + Reply Drafting** — Expose quick-pick chips (`Polish`, `Shorter`, `More direct`, `Warmer`, plus `Draft reply from notes` when in a reply thread) directly inside the Rewrite tab alongside the freeform instruction box and MRU history. | User can go from compose field to a `Shorter` rewrite diff in 2 clicks (pill → Rewrite → Shorter) or 3 keystrokes (`hyper+space` → `shorter` → `⏎`). |
| **FR-19b** | **P0** | **Strip Formatting (Reset to Default Email Style)** — Provide an instant **`Strip formatting`** action in Outlook Desktop, Outlook Web, and Gmail that removes bold, italics, underlines, shadows, background highlights, and foreign fonts/sizes from either the selection or the user's message (leaving signatures and quoted threads untouched), restoring the email editor's default body font/size without AI. | Selecting bold/underlined/shadowed/oversized text (or running over the whole draft) strips all inline formatting in <200 ms, returns to Outlook's default Aptos body font/size, and leaves the quoted thread and signature intact. |

### Area F: Formatting, Signature & Thread Safety (Zero-Trust-Break)

| ID | Priority | Requirement | Acceptance Criteria |
|---|---|---|---|
| **FR-20** | **P0** | **Strict Signature & Quoted-Thread Isolation** — Extend `EmailSplit` to detect and exclude both quoted reply threads (`On ... wrote:`, `From:/Sent:`, `--- Original Message ---`, Outlook dividers) **and** trailing email signatures (`--`, `Thanks,\nName`, `Best,\nName`, phone/title blocks) from both live checking and AI rewrites. | Typos or names inside an email signature or quoted thread are never underlined, never counted in the badge, and never modified by batch fix or AI rewrite. |
| **FR-21** | **P0** | **Pre-Apply Verification & Safe Fallback** — Before applying any inline fix, batch fix, or AI rewrite, verify the frontmost app, focused element role, and target text snapshot still match what was analyzed. If the user edited the field mid-flight or focus moved, **never** overwrite blindly: abort cleanly, place the result on the clipboard if it was an AI rewrite, and display a persistent (non-auto-dismissing) notice explaining why. | Editing the email while an AI rewrite is running causes Apply to abort safely rather than clobbering new text, showing a clear recovery message that remains visible until dismissed. |
| **FR-22** | **P0** | **Never Auto-Send & Preserve Clipboard** — Lens must never synthesize Enter/Send clicks in email or Webex, and any paste-based replacement must save and restore the user's previous clipboard contents reliably. | Running any fix, rewrite, or reply draft in Outlook, Gmail, or Webex leaves the message unsent and restores the prior clipboard string/data after completion. |

### Area G: Keyboard-First Ergonomics, Controls & Privacy

| ID | Priority | Requirement | Acceptance Criteria |
|---|---|---|---|
| **FR-23** | **P1** | **Keyboard-First Issue Navigation** — Support full keyboard operation inside the Review Drawer (`↑`/`↓` or `J`/`K` to step issues, `⏎` to accept top fix, `D` or `⌫` to dismiss, `A` to add to dictionary, `⇧⏎` to fix all safe issues, `Tab` to switch Check/Rewrite tabs, `Esc` to close and return focus to compose cursor). | A user can review and resolve 5 issues in the drawer without touching the mouse and immediately resume typing at their prior caret position on `Esc`. |
| **FR-24** | **P1** | **Snooze, Per-App Pause & Domain Controls** — Provide quick controls in the pill context menu and `settings.toml` to pause live checking (1 hour / until relaunch), disable per app (e.g., disable in Webex while keeping Outlook on), and manage the personal dictionary. | Pausing checking immediately clears underlines, stops local checks, switches pill to Paused state, and auto-resumes when the timer expires. |
| **FR-25** | **P0** | **Sensitive Field Exclusion** — Never read, inspect, or display the widget for `AXSecureTextField` (password fields), search bars, URL bars, recipient `To`/`Cc` fields, or Subject-only fields unless explicitly opted in. | Focusing a password input, Chrome address bar, or Outlook `To:` field hides the writing pill and performs zero text reads. |

---

## 5. Non-Functional Requirements

### Latency Budgets

| Operation | p50 Target | p95 Target | Notes |
|---|---|---|---|
| Typing debounce before local check | 350 ms | 400 ms | Resets on every keystroke; never lags typing |
| Local spelling + grammar + clarity check (≤ 5,000 chars) | < 35 ms | < 100 ms | Runs off main thread; publishes immutable diff to UI |
| Underline geometry recalculation (edit / scroll / move) | < 25 ms | < 50 ms | Hides stale lines immediately on scroll start; redraws on settle |
| Per-issue micro-popover open (after 200 ms hover intent) | < 30 ms | < 60 ms | Non-activating panel; zero host focus flicker |
| Single-issue in-place fix apply | < 60 ms | < 120 ms | Direct range edit; pill & underlines update in same cycle |
| Review Drawer open from pill click | < 50 ms | < 100 ms | Pre-populated from cached check results |
| AI Rewrite / Reply first progress feedback | < 100 ms | < 150 ms | Immediate visual feedback; `Esc` kills subprocess in < 200 ms |

### Formatting & Thread Safety
- Single-issue fixes and batch spelling/grammar fixes **must** use targeted range edits (`InPlaceEdits` / `AXSelectedTextRange`) so inline bold, italics, bullet lists, hyperlinks, inline images, and `@mentions` survive untouched.
- If a block AI rewrite must replace a rich-text body where inline formatting (e.g., existing hyperlinks or inline images) cannot be preserved over Accessibility, the diff preview must display a calm one-line heads-up (*"Block rewrite replaces formatting in your message"*) so the user is never surprised.
- Signatures and quoted threads are treated as immutable boundaries; if boundary detection is ambiguous on a reply, Lens flags it clearly and falls back to selection-only or safe clipboard copy rather than risking thread corruption.

### Privacy & Data Boundaries
- **100% local by default:** Live typing analysis (spelling, grammar, local clarity rules, personal dictionary, session ignores) never leaves the Mac and makes zero network requests.
- **Explicit AI consent per invocation:** Text is sent to the configured local/CLI LLM pipeline (`mdgen polish`) **only** when the user explicitly triggers an AI action (`Polish`, `Rewrite`, `Draft reply`).
- **Zero cloud accounts or telemetry:** Personal dictionary (`~/external/lens/dictionary.txt`) and preferences (`~/external/lens/settings.toml`) remain plain local files.
- **No Screen Recording permission:** All writing features rely strictly on Accessibility (`AXUIElement`) + local text APIs—never OCR or screen capture.

### Platform, Performance & Accessibility Constraints
- **Chrome performance discipline:** Never set `AXEnhancedUserInterface = true` globally across Chrome; activate only when the focused Chrome window title/URL matches an enabled webmail surface.
- **Resource ceiling:** < 1% average CPU when idle; < 60 MB resident memory for Lens background agent + live checker.
- **Multi-monitor & Retina fidelity:** Correct coordinate conversion across heterogeneous display scales, vertical/horizontal monitor arrangements, fullscreen spaces, and Stage Manager / AeroSpace tiling.
- **macOS Accessibility compliance:** Full VoiceOver labels on pill states and popover actions, `Reduce Motion` and `Reduce Transparency` support, high-contrast hairline borders, and dynamic type legibility.

---

## 6. Explicit Non-Goals

To keep Lens fast, trustworthy, and unmistakably macOS-native, the following are **explicitly out of scope** for this milestone:

1. **No browser extension (v1).** Lens works natively over macOS Accessibility without requiring a Chrome/Outlook extension (though the checking engine should remain cleanly decoupled so a future DOM bridge could plug in if ever needed).
2. **No cloud sync, user accounts, or usage analytics.** Everything stays local in `~/external/lens/`.
3. **No inline ghost-text AI autocomplete while typing.** Lens assists when you pause or ask; it never injects distracting predictive text mid-sentence.
4. **No gamified writing scores, tone emoji meters, or upsell chrome.** No "87/100 Performance Score," no smiley-face tone badges, no clutter.
5. **No live grammar policing in code editors, terminals, or IDEs.** Ghostty, VS Code, Neovim, Xcode, and Finder never receive underlines or grammar checks.
6. **No automatic sending of emails or chat messages.** Lens edits drafts only; the user always clicks Send.
7. **No background LLM polling while typing.** Every AI call must be explicitly triggered by the user so latency, cost, and privacy remain 100% predictable.


---

## 7. Gap Assessment: PRD vs. Current Lens Implementation (`b93d731`)

Audited directly against `Sources/Lens/` and `Sources/LensCore/` at `b93d731`, focusing on **features, usability, and macOS engineering feasibility**.

### 7.1 Executive Verdict

**Does Lens today offer something close to Grammarly while writing emails?**
**No — it covers about ~25% of the Grammarly experience.** Today Lens is an **on-demand, whole-draft AI rewriter** with solid safety guards (quoted-thread + signature isolation, pre-paste verification, clipboard fallback), *not* a live inline writing assistant:

- **What works well today:** Reply/signature splitting (`EmailSplit`), pre-paste safety checks, clipboard preservation, clean popup header, `Polish or rewrite…` with MRU, `Draft reply from notes`, and `InPlaceEdits` word-level replacement plumbing.
- **What is missing to feel like Grammarly:**
  1. **Unified, tasteful visual widget:** Right now `AppButton` (flat opaque cobalt search FAB) and `GrammarBadge` (separate red/green circle, off by default) are two disconnected controls.
  2. **Proactive live checking by default** across Outlook Desktop, Outlook Web, Gmail, and Webex.
  3. **Per-issue inline micro-popover** (hover/click an underline → 1-click accept / dismiss / add to dictionary) and **Review Drawer** (batch fix safe typos in <300 ms).
  4. **Real local grammar detection:** As verified live in the macOS VM, `NSSpellChecker` catches spelling typos (`scheduel`, `recieved`) but **misses obvious grammar errors** (`"we was hoping"`, `"There is two"`).

### 7.2 Requirement-by-Requirement Gap Matrix

Status key: **Done** = built and verified · **Partial** = plumbing exists, UX incomplete · **Missing** = not built.

| ID | Requirement | Current State (`b93d731`) | Status | Usability / Feature Gap |
|---|---|---|---|---|
| **FR-1** | Unified Floating Widget | `AppButton.swift` and `GrammarBadge.swift` are two separate `BadgePanel`s + two timers; enabling `grammar_badge = true` puts **two** floating circles on screen. | **Missing** | **High** — competing chrome; must merge into one `LensWidget`. |
| **FR-2** | Liquid Glass System & Iris Icon (6 states) | `GrammarBadge.swift:199-214` paints an 86–96% opaque cobalt circle + white `magnifyingglass`; no iris vector mark, no 6-state machine. | **Missing** | **High** — looks like a generic search FAB, clashes on dark Ghostty & white Outlook. |
| **FR-3** | Compose-field docking + persisted vertical drag | `AppButton` docks on the *window's* right edge (38% down); `GrammarBadge` hardcodes bottom-right of `fieldFrame` with no collision avoidance or drag. | **Missing** | **Medium** — not anchored to the active editor or user-adjustable. |
| **FR-4** | Right-click menu & quiet Ghostty/Finder micro-tab | Still uses 15×15 hover-`×` (`GrammarBadge.swift:138`); no right-click menu; Ghostty/Finder show the full loud blue circle. | **Missing** | **High** — clumsy dismissal; noisy in non-writing apps. |
| **FR-5** | On-device live checking by default (Email + Webex) + local rules | `GrammarBadge` exists (`GrammarBadge.swift:70-84`) but: (1) `grammar_badge` defaults to **`false`** (`Config.swift:20`), (2) excludes Webex, (3) runs `NSSpellChecker` only (no duplicate-word/spacing/clarity rules), (4) doesn't fetch guesses. | **Partial** | **Critical** — live Grammarly behavior is off by default and incomplete. |
| **FR-6** | Category classification (Red Correctness vs Blue Clarity) | `GrammarBadge` returns flat `[NSRange]` and draws everything red (`GrammarBadge.swift:263`). | **Missing** | **High** — cannot separate objective errors from optional clarity trims. |
| **FR-7** | Interactive, smooth, viewport-clipped underlines + caret guard | `UnderlinePanel` is click-through (`ignoresMouseEvents = true`), draws jagged 2 pt zigzags (`SquiggleView`), has **no active-word caret guard**, polls at 0.8 s (lines drift on scroll), and only calls `AXBoundsForRange` (fails in Chrome web editors). | **Partial** | **Critical** — underlines look rough, flicker/drift, and can't be hovered or clicked. |
| **FR-8** | Graceful degradation without bounds | `UnderlinePanel` hides cleanly when `bounds()` returns `nil`, but clicking the badge launches a full-draft AI pass instead of a Review Drawer, with no degraded tooltip. | **Partial** | **High** — Webex/Electron needs pill → Review Drawer fallback. |
| **FR-9** | Event-driven AXObserver + debounced tracking | Both `AppButton` (0.6 s) and `GrammarBadge` (0.8 s) poll unconditionally on `Timer`. | **Missing** | **Medium** — causes scroll lag and unnecessary polling. |
| **FR-10** | Hover & click per-issue micro-popover | Does not exist anywhere in the codebase. | **Missing** | **Critical (#1 Grammarly gap)** — fixing 1 typo forces a full-draft flow today. |
| **FR-11** | One-click in-place single-issue replacement | `ContextCapture.select(_:pid:exact:true)` + `TextIO.type` + `InPlaceEdits` **already exist** (`LensApp.swift:490-507`), but aren't wired to single-issue popovers or caret restoration. | **Partial** | **High ROI** — core replacement engine is already built and VM-tested. |
| **FR-12** | Dismiss (session) & Personal Dictionary (`dictionary.txt` + `learnWord`) | No session ignore set, no `dictionary.txt`, no `learnWord` integration. | **Missing** | **High** — names/acronyms stay permanently flagged. |
| **FR-13** | Tech/workplace false-positive suppression | `Entities.detect` already recognizes URLs/emails/paths/Jira keys, and `Executor.localSpellingFix` skips capitalized/digit/underscore tokens — **but `GrammarBadge.check` skips none of them**. | **Partial** | **High (Quick win)** — reuse `Entities` + token filter inside the live checker. |
| **FR-14** | Anchored Review Drawer | Does not exist (clicking badge runs AI `fix-grammar`; clicking button opens generic action list). | **Missing** | **Critical** — needed for multi-issue review and Webex fallback. |
| **FR-15** | Batch "Fix all safe issues" (instant local) | `Executor.localSpellingFix` (`Executor.swift:292-319`) exists, but only runs as a fallback when `mdgen`/`herdr` are missing. | **Partial** | **High ROI** — promote to first-class instant batch action in Review Drawer. |
| **FR-16** | Instant, reliable Undo (`⌘Z` + 6 s Undo pill) | `lastOriginalText` is buried in the menu bar (`Copy last pre-edit text (Undo)`) and only copies to clipboard; multi-word `TextIO.type` loops create N separate `⌘Z` steps. | **Partial** | **Medium-High** — needs an in-UI Undo toast/pill that actually restores text. |
| **FR-17** | Explicit separation of local checks vs user-triggered AI | AI actions are already strictly user-triggered with instant `Esc` subprocess-group kill (`Executor.swift:615-626`); missing AI shimmer state on widget. | **Partial** | **Low-Medium** — architecture already respects this boundary. |
| **FR-18** | Per-hunk accept/reject checkboxes in Diff View | `PaletteView` diff is all-or-nothing (`Diff / Final` with `⌘D`). | **Missing** | **Medium** — lets users reject over-eager AI edits per paragraph. |
| **FR-19** | Explicit Apple FM vs. Sonnet Engine Choice + Reply Drafting | User explicitly picks **Apple FM** (fast on-device grammar/spelling) or **Sonnet** (flexible grammar/polish + optional custom note), with unavailable engines visibly greyed out. No preset tone chips (`Shorter`/`Warmer`/`More direct`/`Bullet points` dropped as out of scope). | **Done** | **None** |
| **FR-20** | Strict Signature & Quoted-Thread Isolation | **Already built in `b93d731`!** `EmailSplit.split` (`Context.swift:199-260`) isolates both quoted threads and trailing signatures (`-- `, `Sent from my…`, `Best,/Thanks,/Regards,` on single or double newlines). Needs wider corporate-signature test cases. | **Done** | **Low** — already verified live in VM screenshots (`Best,\nDaniel` untouched). |
| **FR-21** | Pre-apply verification & persistent clipboard fallback | **Already built!** `Executor.prePasteCheck` checks PID, editability, role, and full `fieldSnapshot`; clipboard fallbacks stay visible until dismissed. | **Done** | **None** |
| **FR-22** | Never auto-send & preserve clipboard | **Already built!** `TextIO` saves/restores pasteboard and never synthesizes Enter/Send. | **Done** | **None** |
| **FR-23** | Keyboard-first issue navigation (`J`/`K`/`⏎`/`⌫`/`A`/`⇧⏎`) | Not built (depends on Review Drawer, FR-14). | **Missing** | **Medium** |
| **FR-24** | Snooze / per-app pause / dictionary UI | Only per-app button toggle in menu bar exists; no 1-hour snooze, per-app checker pause, or dictionary management. | **Missing** | **Medium** |
| **FR-25** | Sensitive field exclusion | Email actions + `GrammarBadge` already gate on `AXTextArea` (excluding password/search/URL/To/Cc fields); Webex actions lack explicit `AXTextArea` + `!AXSecureTextField` guard. | **Partial** | **Low** — 2-line guard in `ContextCapture` / `DefaultActions`. |

### 7.3 Critical Technical & Feasibility Notes (Watch-Outs Before Implementing)

1. **Chrome underline bounds require `AXBoundsForTextMarkerRange`, not just `AXBoundsForRange` (FR-7):**
   - `GrammarBadge.bounds` (`GrammarBadge.swift:100`) currently calls `kAXBoundsForRangeParameterizedAttribute`, which frequently fails or drifts on Chrome `contenteditable` fields (Outlook Web & Gmail).
   - **Solution:** Reuse the `BlankCount` + `AXTextMarker` pipeline already proven in `ContextCapture.selectWebByCount` (`ContextCapture.swift:289-340`) and call `AXBoundsForTextMarkerRange` for Chrome web editors. Without this, FR-7 will silently degrade to "no underlines" in Outlook Web and Gmail.
2. **Hover popovers must NOT make `UnderlinePanel` swallow mouse clicks (FR-7 + FR-10):**
   - Never set `ignoresMouseEvents = false` on a compose-covering `UnderlinePanel` — it would block clicking and selecting text inside Outlook.
   - **Solution:** Keep `UnderlinePanel` click-through (`ignoresMouseEvents = true`), track pointer hover via a lightweight `NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved)` hit-tested against the cached `[IssueRect]` array, and open a separate non-activating `MicroPopoverPanel` (with `acceptsFirstMouse = true`) after the 200 ms hover intent delay.
3. **Apple On-Device `FoundationModels` (`LanguageModelSession`, macOS 26+) — Empirically Verified on This Mac:**
   - Verified directly in `MacOSX26.5.sdk` with `GenerationOptions(sampling: .greedy)` and a strict plain-text grammar prompt: fixed **9/9** errors in the Outlook test email (all 7 spelling typos + both `"we was"` → `"we were"` and `"There is two"` → `"There are two"`), preserved every line break byte-for-byte with zero Markdown/rephrasing, and ran in **`0.70 s` warm** (`4.45 s` cold start, mitigated by prewarming on compose focus).
   - **Recommended 3-tier engine:** (1) `NSSpellChecker` + `Entities` false-positive filter (<30 ms instant live underlines), (2) **Apple `FoundationModels`** when `SystemLanguageModel.default.availability == .available` (~0.7 s offline grammar fixing with zero Markdown nonsense, transparently reported by `setup.sh check` and `Lens check-ai`), (3) `mdgen polish` (Claude via `herdr`) as automatic fallback when Apple Intelligence is unavailable (e.g. MDM-disabled work Macs or Tart VMs) and for heavy `Draft reply from notes` / custom rewrites.
4. **Atomic Undo for batch in-place fixes (FR-16):**
   - Applying 5 word edits via `TextIO.type` creates 5 separate `⌘Z` undo entries in Outlook/Chrome. To make Lens's **Undo** truly one-click reliable, wire the 6-second `Applied · Undo` pill action to restore `lastOriginalText` cleanly into `mineRange` (not just copy it to the clipboard).

### 7.4 Recommended Build Sequence (Highest Usability Impact First)

1. **Milestone 1 — Unified Liquid Glass Widget & Visual Overhaul (FR-1, FR-2, FR-3, FR-4):**
   Merge `AppButton` + `GrammarBadge` into one adaptive Liquid Glass `LensWidget` with the custom iris icon, neutral frosted pill, semantic status badge, right-click menu, compose-field docking (with drag offset), and quiet tucked micro-tab in Ghostty/Finder.
2. **Milestone 2 — Local Checking Engine + Micro-Popover + Review Drawer (FR-5, FR-6, FR-10, FR-11, FR-12, FR-13, FR-14, FR-15, FR-16):**
   Build the unified local `WritingChecker` (`NSSpellChecker` + deterministic/Harper grammar & clarity rules + `Entities` false-positive filter + `dictionary.txt` + session dismiss), wire the Review Drawer (`Fix all safe issues` + keyboard navigation + 1-click Undo), and add the click-through-safe hover micro-popover using existing `InPlaceEdits` plumbing.
3. **Milestone 3 — Smooth Chrome/Native Underlines + Event-Driven Tracking (FR-7, FR-8, FR-9):**
   Replace sawtooth `SquiggleView` with smooth category-colored underlines, add `AXBoundsForTextMarkerRange` for Chrome Outlook Web/Gmail, add active-word caret guard, and migrate from 0.8 s polling to `AXObserver` + scroll hide-on-start.
4. **Milestone 4 — Explicit Two-Engine Diff Workspace (FR-17, FR-18, FR-19, FR-24):**
   Expose explicit **Apple FM** vs. **Sonnet** choices (greying out whichever is unavailable), per-paragraph accept/reject checkboxes in the diff view, and snooze/per-app pause controls. (No preset tone-button tab.)
