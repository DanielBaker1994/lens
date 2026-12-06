# Lens: Definitive Usability, Product & Handoff Audit (For Opus)

Date: 2026-12-06
Scope: Complete read-only product, UX, copy, and reliability audit of `main` (`c329bb9`). **No code was modified.** This is the single definitive handoff document for Opus — unifying the UX/copy audit, structural gaps that undermine Lens's objective, hard platform limits, recommended cuts, and an execution plan.

---

## Product Objective (The Yardstick)

Lens is a stripped-down, context-aware macOS command palette that detects the active app, text field, selection, or item under the mouse and offers only the actions relevant right there. Its job is to let the user polish/draft text in place (emails, Webex) and handle tedious app-specific chores without switching apps or repeating copy/paste work — acting purely as "the eyes and the popup" over existing local tools.

**Every feature must pass one test:** *Does this beat doing it natively, reliably, without making the user babysit Lens?*

---

## Executive Summary

Lens's safety plumbing (quoted-thread splitting, pre-paste verification, clipboard fallback) is solid, but the product currently undermines its own goal in five major ways:

1. **It often loses to native tools** because Lens knows the *app*, not the *task* (asks for chat/host/folder already on screen; has no MRU/history; forces 5–7 steps where native takes 2–4).
2. **The UI reads like a developer diagnostic tool** — dumping hostname and terminal scrollback counts in the header (`Ghostty · Daniels-MacBook-Air.local: lens · field, 9782 chars · path /src/lens/docs/ACTIONS...`), exposing `AXGroup`, `401`, `mdgen email`, `AppleScript`, and raw bash commands in popups, and hiding actions silently with zero affordance.
3. **Terminal OCR + async layout are actively broken** — Ghostty's scrollback hits the 4,000-char AX cap → OCR misreads/clips `/Users/<user>` → Lens misclassifies a local file as a *remote* server path and hides all local actions, while the popup never resizes after async OCR finishes.
4. **The writing engine is slow and fragile for the #1 job** — routing trivial typo fixes through a 7–9 s Claude Code TUI screen-scraping loop (`mdgen polish` → `herdr`) instead of on-device `NSSpellChecker`, while mutating signatures and losing rich formatting on block rewrites.
5. **Heavy, brittle machinery surrounds a small high-value core** — a 25-key TOML DSL, duplicated web/desktop action blocks, a redundant `Servers` editor, a 12-hour Webex personal token, a custom `Viewer.swift`, and a 0.6 s polling `AppButton` that permanently enables Chrome's slow `AXEnhancedUserInterface`.

---

## Part 1 — Triage: Platform Limits, Recommended Cuts, and Core to Keep

### 1A. Cannot Be Reliably Fixed (Hard Platform / Third-Party App Physics)

Do not burn time trying to engineer around these — design around or drop the dependent flows instead:

1. **Preserving rich formatting during block rewrites (inline links, bold, lists, inline images, `@mentions`)**
   - Accessibility (`AXValue`) exposes plain text only, never DOM/HTML. Word-by-word `InPlaceEdits` preserves formatting for typo fixes, but any real rewrite ("shorter", "draft reply") replaces the block and will always strip inline rich formatting unless a browser extension or native app plugin exists.
2. **New Outlook for Mac AppleScript attachments**
   - Microsoft removed AppleScript support in New Outlook, and inline replies in the reading pane are not separate draft windows (`TextUtils.swift:416-457`). `OutlookAppleScript` cannot be made reliable there.
3. **Vision OCR under the mouse + macOS Screen Recording re-prompts**
   - Cropped OCR around a mouse cursor (`OCR.swift:10-50`) will always occasionally clip/split long paths (e.g. dropping `/Users/danielbaker`), and macOS periodically re-prompts for Screen Recording. **Drop OCR** rather than tuning it; use Ghostty AX line bounds (`AXRangeForLine`) + `herdr` cwd/argv instead.
4. **Guaranteed cross-chat pasting in Webex**
   - Webex is an Electron app with a sparse, shifting AX tree and `webexteams://` deep links have no completion callback. Polling until *any* `AXTextArea` is focused (`TextIO.swift:206-220`) always risks pasting into the previous chat before Webex finishes switching rooms.
5. **100% reliable selection restoration across Electron/web app switches**
   - Because some apps steal keyboard focus from non-activating panels, `LensApp.toggle()` calls `NSApp.activate()` (`LensApp.swift:124`). Switching focus back frequently drops DOM selections, causing `restoreSelection` (`ContextCapture.swift:179-190`) to fail and abort to clipboard.

### 1B. Worth Dropping Outright (Cut First — Do Not Polish Dead Weight)

| Feature / Component | Files | Why Drop It |
|---|---|---|
| **`Download file via scp…` (`scp-down`, blind remote path entry)** | `DefaultActions.swift:306-315` | Typing a remote path from memory in a popup is always slower than `scp` in zsh with Tab completion. Keep `scp` only where Lens infers the file/host, or from Finder. |
| **`Servers` window + `~/external/lens/ssh_config` + `setup.sh` `Include`** | `Servers.swift`, `Resources/setup.sh:58-64`, `PickSources.swift:8` | Duplicates `~/.ssh/config`, strips advanced SSH options (`ProxyJump`, comments) on save, shows stale data on reopen (`Servers.swift:102-115`), and silently discards unsaved edits. Read `~/.ssh/config` directly + sort by MRU. |
| **Vision OCR + Screen Recording permission flow** | `OCR.swift`, `LensApp.swift:127-129,218-239`, `Permissions.swift` | Only used by terminals (Webex blocks screen capture), breaks paths by clipping prefixes, and causes recurring macOS Screen Recording permission prompts. Replace with Ghostty AX line bounds + `herdr`. |
| **Finder / Terminal → `Attach to Outlook`** | `Outlook.swift`, `Chrome.swift`, `DefaultActions.swift:204-211,278-285` | Ties native `⌘C → switch → ⌘V`, triggers Chrome Automation prompts, blindly picks Outlook desktop whenever running (`Outlook.swift:14-17`) even if you're composing in Outlook Web, and breaks on New Outlook AppleScript. |
| **Webex REST API (`Files in a chat…`, `WebexConnect`, `Viewer.swift`)** *(unless switching to OAuth AND work tenant allows it)* | `Webex.swift`, `WebexConnect.swift`, `Viewer.swift`, `DefaultActions.swift:43-51,74-80` | 12-hour personal tokens break every working day (`401`). Downloading requires picking a room + waiting for up to 40 `HEAD` requests (`PickSources.swift:24-49`). `Viewer.swift` poorly reinvents Quick Look (no close button, no copy confirmation, forced 70%×80% size). Without OAuth, drop the API and keep token-free local Webex actions only. |
| **25-key custom TOML action DSL + duplicated web/desktop blocks** | `Actions.swift:28-73`, `DefaultActions.swift:82-201` | Built for a generic Raycast clone nobody writes custom TOML actions for; forced duplicating every email action twice. Move built-in matching/behavior into clean Swift and keep `settings.toml` minimal (hotkey + simple `prompt = "..."` user actions). |
| **Always-on polling `AppButton` (especially Chrome, Finder, Ghostty)** | `AppButton.swift`, `GrammarBadge.swift:158-215` | Polls every 0.6 s, forces Chrome's `AXEnhancedUserInterface = true` permanently whenever Chrome is frontmost (`AppButton.swift:41`, slowing Chrome), shows over Finder/Ghostty even when the popup is empty, hardcodes `hyper+space` in its tooltip (`GrammarBadge.swift:168`), and has a tiny top-right 16×16 accidental-dismiss zone (`GrammarBadge.swift:138`). Rely on the hotkey, or restrict any floating indicator strictly to email compose fields (merged with an on-device typo badge). |

### 1C. Core Worth Keeping & Making Great

1. **Email writing in place (Outlook Web, Outlook Desktop, Gmail):**
   - `Draft reply from notes` (highest time-saver — minutes, not clicks)
   - `Polish or rewrite…` (with MRU of recent instructions)
   - Fast **on-device** typo fix (`NSSpellChecker` < 100 ms, no restyling, no signature rewrite) + optional AI grammar pass
   - `Paste Markdown as formatted email` (with widened `MarkdownDetect` + boosted ranking)
2. **Webex compose (token-free):**
   - `Fix spelling & grammar` + `Polish or rewrite…` (symmetric with Email)
   - `Attach recent file to this chat…` (zero API/token needed; pastes into open chat)
3. **Finder → `Open Markdown as Outlook draft`** (clean, deterministic, zero AX fragility).
4. **Terminal / Finder → server transfers** *only* if paired with `herdr` cwd/ssh inference + per-host folder MRU (otherwise cut terminal `scp` completely).

---

## Part 2 — P0 Bugs & Actively Misleading UX (Fix First)

### P0.1 Terminal path detection flips local files into "remote"
- **Where:** `ContextCapture.swift:363-364`, `OCR.swift:10-50`, `Entities.swift:38`, `Actions.swift:225-231`
- **What happens:**
  1. Ghostty exposes its full scrollback buffer (e.g. `9782 chars`) as one `AXTextArea` `AXValue`. `readUnderMouse` skips any attribute `>= 4000` chars, so AX finds nothing.
  2. OCR falls back and clips/splits `/Users/danielbaker/src/lens/docs/ACTIONS.md` into `/src/lens/docs/ACTIONS.md`.
  3. `FileManager.fileExists(atPath: "/src/lens/docs/ACTIONS.md")` returns `false` → all local actions (`Attach`, `Send via scp`) vanish and Lens misclassifies the file as a **remote server path** (`Download /src/lens/docs/ACTIONS.md via scp…`).
  4. Relative filenames (`ls` output: `ACTIONS.md`, `docs/ACTIONS.md`) never match `Entities.path`, which requires `~/…` or `/a/b`.
- **Fix:** Drop OCR; use Ghostty AX line bounds (`AXRangeForLine` / `AXBoundsForRange`) + `herdr` `foreground_cwd` to resolve both full and relative paths.

### P0.2 Popup window never resizes when `model.ctx` updates asynchronously
- **Where:** `Palette.swift:98-102`, `LensApp.swift:228-235`
- **What happens:** `query` and `mode` call `onLayout?()` in `didSet`, but **`PaletteModel.ctx` does not**. When the popup opens with 1 row (`153 pt` tall) and async enrichment adds rows above it, the window stays stuck at 1 row tall (clipping rows in the `ScrollView`) and silently swaps row `0` under the user's cursor right before `⏎`.
- **Fix:** Trigger `onLayout?()` on `ctx` updates and preserve selected item identity by `PaletteItem.id` (not index `0`).

### P0.3 Popup header (`AppContext.summary`) is a developer debug dump
- **Where:** `Context.swift:62-73`, `Palette.swift:159`
- **Real observed header:** `Ghostty · Daniels-MacBook-Air.local: lens · field, 9782 chars · path /src/lens/docs/ACTIONS...`
- **What is wrong:**
  - Displays shell hostname from the window title (zero user value).
  - Displays `field, 9782 chars` in Ghostty (scrollback buffer length masquerading as a compose box).
  - `.lineLimit(1)` truncates from the right, cutting off the detected entity (the only useful signal) because hostname + char count ate the width.
  - Omits the signals that actually explain why actions appear (`Replying to thread`, `Markdown on clipboard`, `3 files selected`).
- **Fix:** Keep verbose `summary` for `Lens probe` CLI only. In the popup UI, show a clean task label:
  - Email: `Outlook · Reply draft` / `Outlook · New message` (`+ · Selection` / `+ · Markdown on clipboard`)
  - Webex: `Webex · Message draft` / `Webex`
  - Terminal: `Ghostty · ACTIONS.md` (basename) or `Ghostty · Selection` or `Ghostty`
  - Finder: `Finder · 3 files selected` / `Finder · report.md`

### P0.4 1.2-second auto-dismiss destroys clipboard-fallback instructions
- **Where:** `LensApp.swift:407-417`, `Executor.swift:380-393,404-407`, `Outlook.swift:53-56`
- **What happens:** `.clipboardOnly` fallbacks return `.done("Files are on the clipboard (…). Click the message box in … and press ⌘V.")`. `LensApp` auto-closes `.done` messages after **1.2 seconds**, making multi-sentence recovery instructions impossible to read. Same for background transfer launch notices.
- **Fix:** Keep actionable fallback/warning messages open until dismissed (or send a notification). Reserve 1.2 s auto-dismiss strictly for brief confirmations (`"Copied"`, `"Attached"`).

### P0.5 Searching `"polish"` returns zero matches
- **Where:** `DefaultActions.swift:65,117,134`
- **What happens:** `Rewrite as…` defaults to polish (`⏎ alone = polish`), yet `"polish"` is missing from `keywords` on `webex-rewrite`, `rewrite-email`, and `rewrite-email-desktop`. Typing `polish` returns `"No actions match \"polish\""`.
- **Fix:** Rename to `Polish or rewrite…` and add `"polish"`, `"improve"`, `"clean"` to `keywords`.

---

## Part 3 — P1 Usability, Reliability & Architecture Gaps

### P1.1 Writing engine speed, fidelity, and signature safety
- **Where:** `DefaultActions.swift:17-22`, `Executor.swift:208-277`, `Context.swift:143-170`
- **Gaps:**
  1. **9-second typo fix:** `Fix spelling and grammar` invokes `mdgen polish` → `herdr` Claude Code TUI screen scraping instead of on-device `NSSpellChecker` (< 100 ms).
  2. **Signature corruption:** `EmailSplit.split` includes your email signature inside `parts.mine`, so the agent rewrites or reformats it.
  3. **Surprise instant mutation vs preview:** `instant_unless_reply = true` (`LensApp.swift:420`) replaces immediately on a new draft but previews on a reply, with zero visual cue beforehand.
  4. **Webex missing grammar fix:** Email has `Fix spelling and grammar`; Webex only has `Rewrite as…`.
  5. **`Draft reply from my notes` shows on finished replies:** Only checks `hasQuotedThread`.

### P1.2 Silent filtering + wrong-app empty states
- **Where:** `Palette.swift:282-300`, `Actions.swift:204-267`
- **Gaps:**
  - Finder with nothing selected shows *"Lens only shows actions that fit the current app, **focused compose field**, selection, or item under the mouse."*
  - Outlook/Gmail outside a compose body hides every action silently.
  - Terminals with no selection/path give no hint about what unlocks actions.
- **Fix:** App-specific empty states and subtle contextual hints.

### P1.3 Fragile web selection & strict Markdown detection
- **Where:** `ContextCapture.swift:244-247`, `TextUtils.swift:314-329`, `Actions.swift:218-261`
- **Gaps:**
  1. `selectWeb` aborts if the draft's first 8 words appear more than once on the page — common in Outlook Web when the inbox list previews the opening words of your draft.
  2. `MarkdownDetect.isMarkdown` misses tables, blockquotes, inline `` `code` ``, and single-bullet lists, hiding `Paste Markdown` on real Markdown.
  3. Even when `clipboardHasMarkdown` is true, `Paste Markdown` ties at score `10` with the 3 AI email actions and sits dead last at row #4.

### P1.4 Preview `note` bar clips safety warnings
- **Where:** `Palette.swift:241-244`, `Executor.swift:233,260-264`
- **What happens:** `note` concatenates verbose agent stdout + frontmatter + quoted-thread safety warnings + `"Outlook HTML ready (mdgen email)."` into one `.lineLimit(3)` text view. Verbose stdout silently truncates safety warnings off the bottom.
- **Fix:** Render safety warnings in a dedicated non-truncated banner; hide or collapse raw agent stdout; drop `"Outlook HTML ready (mdgen email)."`.

### P1.5 Keyboard navigation (`Esc`, `⏎`, `⌘C`) & picker empty states
- **Where:** `LensApp.swift:255-306,555-562`, `Palette.swift:219`
- **Gaps:**
  1. In `.message` mode (errors, `"No changes."`, `"Copied to the clipboard."`), `esc` and `⏎` call `stepBack()` instead of `hide()`, forcing 2–3 `esc` presses to close.
  2. Clicking `"Copy ⌘C"` switches to a stuck `.message("Copied to the clipboard.")` instead of auto-closing.
  3. In view-only `.result` (`replace == nil`), `⏎` is silently swallowed.
  4. Empty pickers unconditionally display `"No match"` even when `model.query` is empty (should distinguish `"No files found"` from `"No match for \"…\""`).
  5. No keyboard shortcut to toggle `Diff` vs `Final`.

### P1.6 Generic icons, hidden Undo, no MRU, and privacy residue
- **Where:** `Palette.swift:394-406`, `LensApp.swift:606-608`, `Executor.swift:83,211`
- **Gaps:**
  1. **Identical icons:** Every replace action uses `wand.and.stars`; every path action uses `doc`; almost every other `lens:` action uses `viewfinder`. Assign distinct SF Symbols per action type.
  2. **Hidden single-slot Undo:** `"Copy last pre-edit text (Undo)"` only lives in the menu bar dropdown and only copies to clipboard.
  3. **Zero user memory:** No MRU for rewrite instructions (`"shorter"`, `"decline politely"`), SSH hosts, or remote folders.
  4. **Plaintext residue on disk:** Every email draft and quoted reply thread stays in `~/Library/Caches/lens/<id>.md` after execution, and typed rewrite instructions are logged verbatim to `~/Library/Logs/lens/lens.log`. Delete temp input files after runs and log instruction length instead of text.

### P1.7 Fallback fixes if optional components are kept instead of cut
- **`Viewer.swift`:** Add a clickable close button (`×`), copy confirmation toast, and sensible initial sizing based on image aspect/size (or replace with Quick Look).
- **`Servers.swift`:** Recreate `ServersView` on every `show()` so config isn't stale; warn before discarding unsaved edits; don't overwrite unknown SSH directives.
- **`AppButton.swift` / `GrammarBadge.swift`:** Use `config.hotkey` in the tooltip instead of hardcoded `hyper+space`; use event-driven `AXObserver` instead of 0.6 s polling; never enable Chrome `AXEnhancedUserInterface` until Lens is actually invoked; widen hit target away from the `×` dismiss zone; align supported apps (`Edge`/`Safari`/`Brave`/`Gmail`/`Terminal`/`iTerm2`).

---

## Part 4 — Copy, Naming & Writing Consistency Audit

### 4A. Action Titles & Prompts (Current vs. Issues vs. Recommended Copy)

| ID | Current Title / Prompt | Problem | Recommended Copy |
|---|---|---|---|
| `fix-grammar-email` / `-desktop` | `Fix spelling and grammar` | Doesn't clarify instant vs preview; missing in Webex | `Fix spelling & grammar` (+ subtle `Instant` / `Preview` tag) |
| `rewrite-email` / `-desktop`, `webex-rewrite` | `Rewrite as…` · Ask: `How should it change?` · Placeholder: `⏎ alone = polish · or: shorter, more direct, decline politely` | Hides `"Polish"` (and `"polish"` not in `keywords`); `.ask` view appends `: type it above, ⏎ to run` producing **`How should it change?:`** | Title: `Polish or rewrite…` (add `"polish"` keyword); Ask: `Leave blank to polish, or describe how to change it` |
| `draft-reply` / `-desktop` | `Draft reply from my notes` | Slightly wordy; fires on finished replies | `Draft reply from notes` |
| `paste-md-outlook` / `-desktop` | `Paste Markdown as Outlook formatting` | Clunky phrasing; silently absent in Gmail | `Paste Markdown as formatted email` |
| `webex-files` *(if kept)* | `Files in a chat…` | Ambiguous vs `docs/ACTIONS.md` ("Files in this chat…"); doesn't say it downloads | `Download file from a Webex chat…` |
| `webex-attach` | `Attach a file to this chat…` | Doesn't signal it only shows recent files | `Attach recent file to this chat…` |
| `webex-connect` *(if kept)* | `Connect Webex` | Missing `…` (menu bar has `Connect Webex…`) | `Connect Webex…` |
| `path-webex` / `finder-webex` *(if kept)* | `Attach {entity} to Webex…` / `Attach selected files to Webex…` | Mixes `"to Webex…"`, `"in a chat…"`, `"to this chat…"`, and picker `"person"`/`"space"` | `Attach {entity} to a Webex chat…` (pick one term: `DM` / `Space` or `chat`) |
| `terminal-webex-code` | `Share to Webex as code…` | Says "Share" instead of "Paste" (never sends) | `Paste selection to Webex as code…` |
| `path-scp-up` / `finder-scp` *(if kept)* | `Send {entity} via scp…` / `Send selected files via scp…` | Protocol jargon (`via scp…`) while prompts/menus say `"server"` | `Upload {entity} to server…` / `Upload selected files to server…` (keep `"scp"` in `keywords`) |
| `path-scp-down` *(if kept)* | `Download {entity} via scp…` | Same `via scp…` jargon | `Download {entity} from server…` (keep `"scp"` in `keywords`) |
| `finder-eml` | `Make Outlook draft from Markdown` | Odd verb (`Make`) vs rest of app | `Open Markdown as Outlook draft` |

### 4B. Developer Jargon & Internal Leaks in UI Strings

| Location | Current String | Fix |
|---|---|---|
| `Palette.swift:229` | `"\(prompt): type it above, ⏎ to run"` | Remove hardcoded `: type it above, ⏎ to run` (fixes `How should it change?:` double punctuation and placeholder duplication). |
| `Palette.swift:365-370` vs `269-270` | Lowercase footer (`⏎ replace in app   ⌘C copy   esc back`) right below Sentence-case buttons (`Copy  ⌘C`, `Replace in app  ⏎`) | Standardize casing and stop duplicating button labels in the `.result` footer. |
| `Palette.swift:386` | `Search actions…` | Show only when > ~5 actions or after typing (a 2-row contextual menu shouldn't look like Spotlight). |
| `Executor.swift:227` | `"\(a.title) failed (\(why)).\n\(msg)\n\nCommand: \(command)\nLog: ~/Library/Logs/lens/lens.log"` | Show a short human error + `"Show details"` / `"Open log"` button instead of dumping a 300-char bash command. |
| `Executor.swift:264` | `"Outlook HTML ready (mdgen email)."` | Remove internal CLI name; show a compact `"Formatted"` pill if needed. |
| `Executor.swift:293,296,345` | `"mdgen is not installed (expected in ~/.local/bin or PATH). Install it via ~/.dotfiles or run setup.sh check."` | Remove personal `~/.dotfiles` / `setup.sh` assumptions from runtime error copy. |
| `TextIO.swift:169,201,217` | `"Webex message box is not focused (role=AXGroup)"` / `"(role=none)"` | Drop `(role=...)` Accessibility enums from user-facing messages. |
| `Outlook.swift:33` | `"Outlook desktop didn't accept AppleScript (New Outlook or Automation denied)."` | Plain English: `"Couldn't attach directly in Outlook. Files were copied to your clipboard — click your draft and press ⌘V."` |
| `WebexConnect.swift:32-51` | `"401"`, `"Keychain"`, `"Bearer token"`, `"Webex API"` | Plain English: `"Token expired"`, `"Paste your Webex token"`, etc. |
| `LensApp.swift:600` | `"Show Lens (hyper+space)"` | Format hotkey with standard macOS glyphs or readable label. |
| `LensApp.swift:605` | `"Show over the app in front in 3 s"` | Gate behind `LENS_DEV=1` — remove from production menu bar. |
| `LensApp.swift:603-604` | `"Missing: mdgen (needed for email/Webex polish)"`, `"Missing: herdr (needed for mdgen polish)"` | Consolidate into one actionable status item if missing. |
| `LensApp.swift:641` | `"Edit ~/external/lens/settings.toml"` | Use `"Open Settings…"` (no raw filesystem path). |
| `Actions.swift:117` | `"lens.toml \(error)"` | Update stale filename to `settings.toml`. |
| `AskPass.swift:31,112` | `"Lens · ssh"` vs `"Lens: Servers"` / `"Lens: Connect Webex"` | Pick one window-title format across all windows. |

### 4C. Documentation & Codebase Drift (Watch Out When Reading Existing Docs)
- `docs/ACTIONS.md` is stale vs `DefaultActions.swift`: says `"Files in this chat…"`, omits `webex-attach`, `webex-connect`, `jira-open`, omits Gmail, and uses different titles for terminal/Finder rows.
- `Config.swift:61` and `TextUtils.swift:364` still reference Apple Mail (`com.apple.mail` / `"Mail"`) even though Apple Mail was removed from `DefaultActions.mailAppIDs`.
- `Actions.swift:4,117` still reference `lens.toml` instead of `~/external/lens/settings.toml`.

---

## Part 5 — Definitive Execution Plan for Opus

Execute in this order so dead weight is removed *before* polishing the remaining UX:

1. **Phase 1 — Prune Dead Weight (Cut First)**
   - Remove `scp-down` (blind remote path), `Servers.swift` + `~/external/lens/ssh_config` + `setup.sh` `Include` wiring (read `~/.ssh/config` directly), `OCR.swift` + Screen Recording permission prompts, and Outlook attach (`Outlook.swift` / `Chrome.swift` if user confirms dropping Finder/Terminal → Outlook).
   - Decide Webex API fate: either replace personal token with Webex OAuth integration (and swap `Viewer.swift` for Quick Look), **or** drop `Webex.swift` / `WebexConnect.swift` / `Viewer.swift` entirely and keep token-free local Webex actions only.
   - Remove always-on `AppButton` from Chrome/Finder/Ghostty (stop forcing Chrome's `AXEnhancedUserInterface` on idle) and shrink the 25-key TOML DSL to Swift built-ins + simple user `prompt` actions.

2. **Phase 2 — Popup UX, Header & Copy Overhaul**
   - Replace `AppContext.summary` in the popup with clean task-aware context labels (keep verbose summary for `Lens probe`).
   - Add `didSet { onLayout?() }` to `PaletteModel.ctx` and preserve selection by `PaletteItem.id`.
   - Fix `.done` 1.2 s auto-dismiss on `.clipboardOnly` fallbacks, `.message` `Esc`/`⏎` close behavior, post-copy auto-close, empty-picker `"No match"`, app-specific empty states, and preview `note` safety-warning truncation.
   - Apply all copy/naming fixes in Part 4 (rename to `Polish or rewrite…`, add `"polish"` keyword, remove `?:`, strip jargon/raw commands/dev menu items, add per-action SF Symbols).

3. **Phase 3 — Core Product Upgrades (Where Lens Actually Wins)**
   - **Email:** On-device instant typo fix (`NSSpellChecker`), signature-aware `EmailSplit`, widened `MarkdownDetect` + boosted `Paste Markdown` ranking, MRU of recent rewrite instructions, fix `selectWeb` duplicate-snippet abort, delete temp `.md` cache files after runs.
   - **Webex:** Add `Fix spelling & grammar` alongside `Polish or rewrite…`; keep token-free `Attach recent file to this chat…`.
   - **Terminal (only if keeping terminal transfers):** Replace OCR with Ghostty AX line bounds (`AXRangeForLine`) + `herdr` `foreground_cwd` / `ssh` host inference + per-host folder MRU.
