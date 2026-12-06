# Lens: Usability, UX & Copy Audit (Handoff for Opus)

Date: 2026-12-06
Scope: Read-only audit of all user-facing UI, copy, context detection, and interaction flows on `main` (`c329bb9`). **No code was modified.** Complements [FRICTION-AUDIT.md](FRICTION-AUDIT.md) (which focused on latency, auth, and architecture) by focusing specifically on **usability gaps, confusing behavior, misleading UI chrome, and vague/inconsistent writing**.

---

## Executive Summary

Lens's underlying safety plumbing (quoted-thread splitting, pre-paste verification, clipboard fallback) is solid, but the user-facing layer reads and behaves like a **developer diagnostic tool**:

1. **The popup header dumps raw Accessibility telemetry** (`Ghostty · Daniels-MacBook-Air.local: lens · field, 9782 chars · path /src/lens/docs/ACTIONS...`) — wasting the bar on your Mac's hostname and terminal scrollback length while truncating the one thing that matters.
2. **Terminal path detection silently breaks and hides actions.** Ghostty's scrollback exceeds the 4,000-char AX cap → falls back to Vision OCR → a clipped/misread path like `/src/lens/docs/ACTIONS.md` fails `fileExists()` → all local actions vanish and it gets misclassified as a remote server file, while the popup stays stuck at 1 row tall because `ctx` updates never trigger a layout resize.
3. **Silent filtering makes the app look broken.** When hidden preconditions fail (no selection, relative filename instead of `/abs/path`, Webex disconnected), actions simply disappear with no hint why.
4. **Action titles, prompts, and error messages are vague, inconsistent, and full of developer jargon** (`via scp…`, `mdgen email`, `role=AXGroup`, `Bearer token`, `401`, `AppleScript`, raw shell commands dumped into popups, and a `"Rewrite as…"` action that hides `"Polish"` so badly that searching `"polish"` returns zero matches).

---

## P0 — Broken or Actively Misleading UX (Fix First)

### P0.1 Terminal path detection flips local files into "remote" (and hides local actions)
- **Where:** `Sources/Lens/Core/ContextCapture.swift:363-364`, `Sources/Lens/Core/OCR.swift:10-50`, `Sources/LensCore/Entities.swift:38`, `Sources/LensCore/Actions.swift:225-231`
- **What happens:**
  1. In Ghostty, `AXUIElementCopyElementAtPosition` returns the terminal pane whose `AXValue` is the entire scrollback buffer (e.g. `9782 chars`). `readUnderMouse` skips any attribute `>= 4000` chars, so AX under-mouse finds nothing.
  2. Lens falls back to Vision OCR (`OCR.linesNear`, 1200×120 pt strip around the mouse). If OCR drops/splits the leading `/Users/<name>` or `~` (or the path wraps across lines), `Entities.detect` extracts a partial path like `/src/lens/docs/ACTIONS.md`.
  3. `ActionMatcher` checks `FileManager.default.fileExists(atPath: "/src/lens/docs/ACTIONS.md")` → `false`.
  4. All 3 local actions (`path-outlook`, `path-webex`, `path-scp-up`) are hidden by `path_scope = "local"`, and Lens instead treats the local file as a **remote server path** (`path-scp-down` → `Download /src/lens/docs/ACTIONS.md via scp…`).
  5. Relative filenames (`ls` output like `ACTIONS.md` or `docs/ACTIONS.md`) **never match** because `Entities.path` requires `~/…` or at least two leading slash segments (`/a/b`).
- **Fix direction:** Stop using full-buffer AX `AXValue` + OCR for Ghostty. Use Ghostty's `AXRangeForLine` / `AXBoundsForRange` (already noted in `FRICTION-AUDIT.md` A13) + `herdr` pane `foreground_cwd` to resolve both full and relative paths cleanly without OCR misreads. Also, if a detected path matches a suffix of `cwd` or starts with `/src/...` when a local match exists, don't blindly classify it as remote.

### P0.2 Popup window never resizes after async OCR updates `model.ctx`
- **Where:** `Sources/Lens/UI/Palette.swift:98-102`, `Sources/Lens/App/LensApp.swift:228-235`
- **What happens:**
  - `PaletteModel.query` and `PaletteModel.mode` call `onLayout?()` in `didSet`, resizing `LensPanel`.
  - **`PaletteModel.ctx` has NO `didSet { onLayout?() }`.**
  - When opening Lens over Ghostty, `ctx.entities` is initially empty → only 1 row matches (`scp-down`) → panel sizes to **1 row tall** (`153 pt`).
  - When `ocrUnderMouse()` finishes ~200–1000 ms later and sets `model.ctx = ctx`, entity rows (score +8) are inserted at the top, pushing other rows off the bottom of a 1-row `ScrollView` — **and** silently replacing row `0` under the user's cursor right before they press `⏎`.
- **Fix direction:** Add `didSet { onLayout?() }` to `ctx` (or explicitly resize on OCR completion), and preserve selection identity (by `PaletteItem.id`) instead of blindly keeping index `0` when async results arrive.

### P0.3 Popup header (`AppContext.summary`) is a developer debug dump
- **Where:** `Sources/LensCore/Context.swift:62-73`, `Sources/Lens/UI/Palette.swift:159`
- **Current output (real example):**
  `Ghostty · Daniels-MacBook-Air.local: lens · field, 9782 chars · path /src/lens/docs/ACTIONS...`
- **What is wrong:**
  - **Window title noise:** In terminals, the shell sets the window title to `<hostname>: <dir>`. Knowing your MacBook's hostname adds zero value.
  - **Nonsensical char counts:** `field, 9782 chars` was designed for email compose fields, but Ghostty reports its whole scrollback buffer as an editable `AXTextArea`. Even in Outlook, "field, 412 chars" is debug telemetry, not user-facing context.
  - **Truncates the only useful signal:** Because `.lineLimit(1)` tail-truncates the whole concatenated string, the hostname and char count push `entities.first` off the right edge.
  - **Omits the signals that actually explain which actions appear:** Doesn't show whether you're in a *reply* (`hasQuotedThread`), whether *Markdown is on your clipboard* (`clipboardHasMarkdown`), or how many *Finder files* are selected (`selectedFiles.count`).
- **Fix direction:** Replace `AppContext.summary` in the UI with a concise, task-aware context line (keep the verbose summary for `Lens probe` CLI only):
  - **Outlook / Webmail:** `Outlook · Reply draft` / `Outlook · New message` (+ `· Selection` if text selected, `+ · Markdown on clipboard` if true)
  - **Webex:** `Webex` (+ `· Selection` or `· Message draft`)
  - **Terminals:** `Ghostty · ACTIONS.md` (basename of detected file, or `Selection (14 lines)`, or just `Ghostty`) — **never** hostname or scrollback char count
  - **Finder:** `Finder · 3 files selected` (or `Finder · report.md`)

### P0.4 1.2-second auto-dismiss destroys clipboard-fallback instructions
- **Where:** `Sources/Lens/App/LensApp.swift:407-417`, `Sources/Lens/Core/Executor.swift:380-393,404-407`, `Sources/Lens/Core/Outlook.swift:53-56`
- **What happens:**
  - When `webex-attach`, `webex-attach-here`, `webex-code`, or `outlook-attach` fails to focus the compose box and falls back to `.clipboardOnly`, `Executor` returns `.done("Files are on the clipboard (…). Click the message box in … and press ⌘V.")` instead of `.failed(...)`.
  - `LensApp` shows `.done` messages for **1.2 seconds** (`Task.sleep(for: .milliseconds(1200))`) and then automatically hides the popup.
  - Nobody can read a two-sentence recovery instruction in 1.2 seconds. The same happens for `"running in the background. The menu bar shows it; you'll get a notification when it's done."`
- **Fix direction:** Keep actionable fallback/warning messages open until dismissed (or show a clear macOS notification / persistent `.message` banner with an explicit `Done / esc` action). Reserve 1.2 s auto-dismiss strictly for 3-word confirmations like `"Copied"` or `"Attached"`.

### P0.5 Searching `"polish"` returns ZERO results
- **Where:** `Sources/LensCore/DefaultActions.swift:65,117,134`
- **What happens:**
  - `Rewrite as…` explicitly tells the user `"⏎ alone = polish"` in its placeholder — polishing is literally its default behavior.
  - Yet `"polish"` is **missing from `keywords`** on all three rewrite actions (`webex-rewrite`, `rewrite-email`, `rewrite-email-desktop`).
  - Typing `polish` in the popup shows `"No actions match \"polish\""`.
- **Fix direction:** Either include `"polish"` in the title (e.g. `Polish or rewrite…`) or at minimum add `"polish"` / `"improve"` / `"clean"` to `keywords`. Better yet, make the title itself communicate what it does (see P2).

---

## P1 — High-Impact Usability & Discoverability Gaps

### P1.1 Silent filtering + wrong-app empty-state copy
- **Where:** `Sources/Lens/UI/Palette.swift:282-300`, `Sources/LensCore/Actions.swift:204-267`
- **What happens:**
  - In Finder with nothing selected, Lens opens and displays:
    > **No actions for Finder here**
    > Lens only shows actions that fit the current app, focused compose field, selection, or item under the mouse.
    Mentioning *"focused compose field"* inside Finder is jarring and unhelpful.
  - In a Terminal with no highlighted text and no hovered absolute path, the user only sees `Download file via scp…` with zero hint that selecting text or pointing at a file path unlocks 5 more actions.
  - In Outlook/Webmail when focus is in the inbox list or Subject line (not `AXTextArea`), every email action disappears silently.
- **Fix direction:** Provide app-specific empty/hint copy:
  - **Finder:** `"Select one or more files in Finder to attach, send to a server, or convert Markdown to an Outlook draft."`
  - **Outlook / Gmail:** `"Click inside an email body (or highlight text) to fix grammar, rewrite, or draft a reply."`
  - **Terminal:** When no path/selection is detected, show a subtle muted footer/hint (e.g. `"Select text or point at a file path for attach & send actions"`), or fix terminal context capture (P0.1).

### P1.2 Writing workflows are muddled and asymmetric across apps
- **Where:** `Sources/LensCore/DefaultActions.swift:61-174`, `Sources/Lens/App/LensApp.swift:420`
- **Gaps:**
  1. **Surprise auto-replace on `Fix spelling and grammar`:** `instant_unless_reply = true` means hitting `⏎` in a new draft mutates the email immediately after a 7–9 s spinner, while hitting `⏎` in a reply opens a diff preview. Nothing in the row title, subtitle, or UI indicates whether an action will preview or apply immediately.
  2. **Hidden dual mode on `Rewrite as…`:** You cannot tell from the action list that pressing `⏎` on an empty prompt polishes the text. Only after entering the `.ask` screen do you see `⏎ alone = polish`.
  3. **Webex has no grammar fix:** Email has `Fix spelling and grammar`, `Rewrite as…`, and `Draft reply from my notes`. Webex only has `Rewrite as…`. A user wanting typo-only fixes in Webex has to pick `Rewrite as…` and manually type `"fix grammar"` (which still uses the rewrite prompt rather than the strict wording-preserving grammar prompt).
  4. **`Draft reply from my notes` shows on finished replies:** Only checks `hasQuotedThread`, so even a completed 3-paragraph reply still offers `"Draft reply from my notes"`.
  5. **Gmail is half-supported silently:** `Fix spelling and grammar`, `Rewrite as…`, and `Draft reply from my notes` all match `mail.google.com`, while `Paste Markdown as Outlook formatting` only matches Outlook Web hosts — and the floating `AppButton` only appears on Outlook Web, never Gmail (`AppButton.swift:44`).

### P1.3 Preview `note` bar clips safety warnings and leaks agent chatter
- **Where:** `Sources/Lens/UI/Palette.swift:241-244`, `Sources/Lens/Core/Executor.swift:233,260-264`
- **What happens:**
  - `note` concatenates up to 4 different things into one string: (1) `mdgen` stdout (often 2–3 lines of chatty agent explanation), (2) stripped frontmatter, (3) quoted-thread/safety warnings, and (4) `"Outlook HTML ready (mdgen email)."`.
  - `Palette.swift:243` clamps `Text(note)` to `.lineLimit(3)`. If the agent's stdout is 3 lines long, **the safety warning** (*"Whole-field replace is disabled to keep the thread safe — press ⌘C to copy"*) gets silently truncated off the end!
- **Fix direction:** Separate safety warnings into a dedicated, non-truncated banner (amber/orange), drop the `"Outlook HTML ready (mdgen email)."` debug string (or show a compact `"Formatted"` badge), and collapse verbose agent notes behind a disclosure or omit them.

### P1.4 Keyboard navigation (`Esc`, `⏎`, `⌘C`) is inconsistent in `.message` and `.result`
- **Where:** `Sources/Lens/App/LensApp.swift:255-306,555-562`
- **Gaps:**
  1. **Double-Esc to close:** In `.message` mode (after `"No changes."`, an error, or clicking `"Copy ⌘C"`), both `esc` and `⏎` call `stepBack()` instead of `hide()`. You get bounced back to the ask/pick/list screen and have to press `esc` 2–3 times just to get back to your app.
  2. **`Copy ⌘C` leaves the popup stuck open:** Clicking `"Copy ⌘C"` switches to `.message("Copied to the clipboard.", error: false)` and never auto-closes, unlike `.done` messages.
  3. **Dead `⏎` in view-only `.result`:** When `replace == nil` (e.g., `finder-eml` output or a safety-blocked rewrite), pressing `⏎` is silently swallowed (`LensApp.swift:270`). It should either copy (when a rewrite was blocked) or close.
  4. **No visible shortcut hint for `Diff` vs `Final`:** The segmented picker in `.result` is mouse-only; there's no keyboard shortcut to toggle between Diff and Final.

### P1.5 Empty pickers lie and say `"No match"`
- **Where:** `Sources/Lens/UI/Palette.swift:219`
- **What happens:** When `options.isEmpty` in `.pick` mode, the UI unconditionally displays `"No match"` — even when `model.query` is empty!
  - If a Webex chat has no files, or `Downloads/Desktop/Documents` has no files modified in the last 14 days, seeing `"No match"` looks like a broken filter instead of an empty source.
- **Fix direction:** Distinguish empty source (`"No files found in this chat"` / `"No recent files in the last 14 days"`) from empty filter (`"No match for \"\(query)\""`).

### P1.6 Generic icons provide zero visual scannability
- **Where:** `Sources/Lens/UI/Palette.swift:394-406`
- **What happens:**
  - Every `output == .replace` action gets `wand.and.stars` (all 3 email writing rows look identical).
  - Every `entity == .path` action gets `doc` (Attach to Outlook, Attach to Webex, Send via scp, Download via scp all look identical).
  - Every other `lens:` action gets `viewfinder` (Webex files, Webex attach, Webex connect, Finder scp, Finder Webex, Finder Outlook, Terminal Webex code, and scp download all share the same icon).
- **Fix direction:** Assign meaningful per-action SF Symbols (e.g. `checkmark.circle` / `textformat.abc` for grammar, `sparkles` for rewrite, `arrowshape.turn.up.left` for draft reply, `paperclip` for attach, `arrow.up.doc` for upload, `arrow.down.doc` for download, `curlybraces` for code snippet, `envelope` for Outlook).

### P1.7 Clipboard Markdown action is buried at the bottom of the list
- **Where:** `Sources/LensCore/Actions.swift:218-261`, `Sources/LensCore/DefaultActions.swift:82-201`
- **What happens:** When the cursor is in an Outlook compose field with no selection, all four email rows score exactly `10`. Order falls back to TOML file order, so `Paste Markdown as Outlook formatting` is always #4 — even though it only appears when you specifically have Markdown on your clipboard.
- **Fix direction:** Boost `clipboardMarkdown` actions (especially when the field is empty or cursor is on a blank line) so it ranks #1 or #2 when relevant.

### P1.8 Image Viewer (`Viewer.swift`) has no clickable close/navigation controls
- **Where:** `Sources/Lens/UI/Viewer.swift:113-131`
- **What happens:**
  - Borderless floating panel with **no close button (`×`)**, no previous/next buttons, and no click-outside-to-dismiss. A mouse user who downloads a Webex photo has no visible button to close it — only tiny 11pt grey text: `←/→  ⌘C copy  ⌘R reveal  esc close`.
  - Pressing `⌘C` copies the image with **zero visual confirmation** (no toast/badge).
  - Always opens at 70% × 80% of the screen regardless of image dimensions, with no zoom or actual-size control.

### P1.9 `Servers` window has stale state, silent data loss, and destructive saves
- **Where:** `Sources/Lens/Support/Servers.swift:44-62,102-171`
- **What happens:**
  1. `ServersWindow.show()` builds `ServersView()` only once (`if window == nil`). If `~/.ssh/config` or `~/external/lens/ssh_config` changes later, reopening `"Servers…"` displays **stale state** until Lens restarts. (By contrast, `WebexConnectWindow.show()` rebuilds its view every time.)
  2. Closing the window with unsaved edits silently discards them — only a tiny `"Not saved"` caption appears.
  3. Saving rewrites `~/external/lens/ssh_config` keeping only 5 fields (`Host`, `HostName`, `User`, `Port`, `IdentityFile`), silently deleting comments or other SSH options (`ProxyJump`, `ForwardAgent`, etc.).
  4. `"Also offered (from ~/.ssh/config, edit there)"` renders all hosts as an unreadable space-separated wall of text with no button to open `~/.ssh/config`.

### P1.10 Floating `AppButton` & `GrammarBadge` inconsistencies
- **Where:** `Sources/Lens/UI/AppButton.swift:12-46`, `Sources/Lens/UI/GrammarBadge.swift:136-169`, `Sources/Lens/App/LensApp.swift:609-619`
- **Gaps:**
  1. **Hardcoded hotkey in tooltip:** `GrammarBadge.swift:168` hardcodes `"Lens (or hyper+space) · × hides it until you come back to this app"` instead of reading `config.hotkey`.
  2. **Supported-app mismatch:** `DefaultActions` supports Chrome, Edge, Safari, Brave, Ghostty, Terminal, iTerm2, and Gmail — yet `AppButton.apps` only supports Outlook desktop, Chrome (Outlook Web only, not Gmail), Webex, Ghostty, and Finder.
  3. **Empty promise:** `AppButton` still appears in Finder when nothing is selected and in Outlook when browsing the inbox, so clicking it leads straight to an empty state.
  4. **Accidental dismiss hitbox:** The `×` dismiss zone is the top-right 16×16 px of a 40×40 px button (`GrammarBadge.swift:138`), making it easy to dismiss the button when aiming to click it.
  5. **Hidden toggle for `grammar_badge`:** `AppButton` has a menu-bar submenu, while `grammar_badge` is off by default and only discoverable by editing `settings.toml`.

### P1.11 "Undo" is hidden and doesn't actually undo
- **Where:** `Sources/Lens/App/LensApp.swift:606-608,671-675`
- **What happens:** After an edit (especially an instant grammar fix with no preview), the only recovery mechanism is a menu-bar item `"Copy last pre-edit text (Undo)"` that only copies the old text to the clipboard (and only keeps 1 slot). Nothing tells the user it exists.

---

## P2 — Copy, Naming & Writing Consistency Audit

### P2.1 Action Titles & Prompts (Current vs. Problems vs. Suggested Copy)

| ID | Current Title / Prompt | What's Vague or Inconsistent | Suggested Copy |
|---|---|---|---|
| `fix-grammar-email` / `-desktop` | `Fix spelling and grammar` | Doesn't distinguish instant (new draft) vs preview (reply); clear otherwise, though "Proofread" / "Fix typos & grammar" is punchier | `Fix spelling & grammar` (with subtle badge/subtitle `Instant` or `Preview`) |
| `rewrite-email` / `-desktop`, `webex-rewrite` | `Rewrite as…` / Ask: `How should it change?` / Placeholder: `⏎ alone = polish · or: shorter, more direct, decline politely` | Hides "Polish" completely (and `"polish"` isn't even a keyword); `.ask` view appends `: type it above, ⏎ to run` creating **`How should it change?:`** (broken double punctuation) | Title: `Polish or rewrite…` (add `"polish"` keyword); Ask label: `Leave blank to polish, or describe how to rewrite (e.g. shorter, more direct, decline politely)` |
| `draft-reply` / `-desktop` | `Draft reply from my notes` | Accurate, slightly wordy; shows even when no notes exist or reply is already drafted | `Draft reply from notes` |
| `paste-md-outlook` / `-desktop` | `Paste Markdown as Outlook formatting` | Clunky grammar ("as Outlook formatting") | `Paste Markdown as formatted email` |
| `webex-files` | `Files in a chat…` | Ambiguous vs `docs/ACTIONS.md` ("Files in this chat…"); doesn't say it downloads | `Download file from a Webex chat…` or `Browse chat files…` |
| `webex-attach` | `Attach a file to this chat…` | Good, clear — contrasts nicely once `webex-files` is clearer | `Attach recent file to this chat…` (clarifies it only lists recent files, not a full Finder browser) |
| `webex-connect` | `Connect Webex` | Missing `…` even though it opens a window (menu bar uses `Connect Webex…`) | `Connect Webex…` |
| `path-outlook` / `finder-outlook` | `Attach {entity} to Outlook` / `Attach selected files to Outlook` | Inconsistent with `finder-eml` ("Make Outlook draft…") and Webex ("to Webex…") | `Attach {entity} to Outlook draft` / `Attach selected files to Outlook draft` |
| `path-webex` / `finder-webex` | `Attach {entity} to Webex…` / `Attach selected files to Webex…` | Says "to Webex…" here, "to this chat…" / "in a chat…" inside Webex, and picker labels rooms `"person"` / `"space"` | `Attach {entity} to a Webex chat…` / `Attach selected files to a Webex chat…` (use "chat" or "DM / Space" consistently) |
| `terminal-webex-code` | `Share to Webex as code…` | Uses "Share" instead of "Paste" or "Send" (and remember it pastes into the box, never sends) | `Paste selection to Webex as code…` |
| `path-scp-up` / `finder-scp` | `Send {entity} via scp…` / `Send selected files via scp…` | Exposes protocol jargon (`via scp…`) while every prompt/menu says `"server"` / `"Servers…"` | `Upload {entity} to server…` / `Upload selected files to server…` (keep `"scp"` in `keywords`) |
| `path-scp-down` / `scp-down` | `Download {entity} via scp…` / `Download file via scp…` | Same `via scp…` jargon | `Download {entity} from server…` / `Download file from server…` (keep `"scp"` in `keywords`) |
| `finder-eml` | `Make Outlook draft from Markdown` | Odd verb (`Make`) compared to all other actions | `Open Markdown as Outlook draft` |

### P2.2 Developer Jargon & Telemetry Leaked Into User-Facing Strings

| Location | Current User-Facing String | Issue |
|---|---|---|
| `Palette.swift:229` | `"\(prompt): type it above, ⏎ to run"` | Produces `"How should it change?: type it above, ⏎ to run"` (awkward `?:` punctuation) and duplicates the placeholder for `"Folder on the server"` / `"Path on the server"`. |
| `Palette.swift:365-370` vs `269-270` | Footer: `⏎ replace in app   ⌘C copy   esc back` (lowercase) vs Buttons: `Copy  ⌘C`, `Replace in app  ⏎` (Sentence case) | Mixed capitalization right next to each other; also repeats the exact same shortcuts twice in `.result` mode. |
| `Palette.swift:386` | `Search actions…` | Always shown even when only 1–3 actions exist; makes a tiny contextual menu look like Spotlight. |
| `Executor.swift:227` | `"\(a.title) failed (\(why)).\n\(msg)\n\nCommand: \(command)\nLog: ~/Library/Logs/lens/lens.log"` | Dumps a huge shell-escaped command line directly into the popup. Keep the command/log behind a `"Show details"` / `"Open log"` button. |
| `Executor.swift:264` | `"Outlook HTML ready (mdgen email)."` | Leaks internal CLI tool name into the email preview bar. |
| `Executor.swift:293,296,345` | `"mdgen is not installed (expected in ~/.local/bin or PATH). Install it via ~/.dotfiles or run setup.sh check."` | Hardcodes personal repo conventions (`~/.dotfiles`, `setup.sh check`) in runtime error messages. |
| `TextIO.swift:169,201,217` | `"Webex message box is not focused (role=AXGroup)"` / `"(role=none)"` | Leaks macOS Accessibility role names (`AXGroup`, `AXTextArea`, `role=none`) to users. |
| `Outlook.swift:33` | `"Outlook desktop didn't accept AppleScript (New Outlook or Automation denied)."` | Exposes AppleScript internals; just say `"Couldn't attach directly in Outlook. Files were copied to your clipboard — click your draft and press ⌘V."` |
| `WebexConnect.swift:32-51` | `"401"`, `"Keychain"`, `"Bearer token"`, `"developer.webex.com"`, `"Webex API"` | Reads like an engineering spec. Plain English: `"Sign in token expired"`, `"Paste your Webex token"`, etc. |
| `LensApp.swift:600` | `"Show Lens (hyper+space)"` | Raw config syntax `hyper+space` instead of readable shortcut formatting. |
| `LensApp.swift:605` | `"Show over the app in front in 3 s"` | Developer screenshot/testing helper exposed in the production menu bar. |
| `LensApp.swift:603-604` | `"Missing: mdgen (needed for email/Webex polish)"`, `"Missing: herdr (needed for mdgen polish)"` | Disabled, unactionable menu items referencing internal tool names. |
| `LensApp.swift:641` | `"Edit ~/external/lens/settings.toml"` | Raw filesystem path in a menu item. Use `"Open Settings File…"` (or `"Settings…"`). |
| `Actions.swift:117` | `"lens.toml \(error)"` | Stale filename — config was moved to `~/external/lens/settings.toml`. |
| `AskPass.swift:31,112` | `"Lens · ssh"` | Uses `·` separator, while other windows use `"Lens: Servers"` and `"Lens: Connect Webex"`. Pick one window-title convention (`Lens — ...` or `Lens: ...`). |

---

## P3 — Documentation & Codebase Drift (For Opus's Awareness)

- **`docs/ACTIONS.md` is out of date vs `Sources/LensCore/DefaultActions.swift`:**
  - Lists `"Files in this chat…"` (actual title is `"Files in a chat…"` and requires picking a chat).
  - Omits `"Attach a file to this chat…"` (`webex-attach`), `"Connect Webex"` (`webex-connect`), and `"Open Jira {entity}"` (`jira-open`).
  - Lists `"Attach to a Webex chat…"` and `"Send to server (scp)…"` (actual titles are `"Attach {entity} to Webex…"` and `"Send {entity} via scp…"`).
  - Omits Gmail (`mail.google.com`), even though `DefaultActions.webmailURLPattern` includes Gmail for 3 of the 4 email actions.
- **Leftover Apple Mail references:** Apple Mail was removed from `DefaultActions.mailAppIDs`, yet `Config.swift:61` (`template`) still lists `"com.apple.mail"` and `TextUtils.swift:364` still includes `"Mail"` in `emailAppNames`.
- **Stale `lens.toml` references:** `Actions.swift:4` and `Actions.swift:117` still refer to `lens.toml` instead of `~/external/lens/settings.toml`.

---

## Suggested Work Breakdown for Opus

1. **PR 1 — Popup Header, Copy & Naming Cleanup (Low risk, highest perceived polish)**
   - Replace `AppContext.summary` in `PaletteView` with task-aware context labels (drop hostname and scrollback char counts).
   - Standardize all action titles, ellipses, ask prompts (fix `?:`), window titles, menu items, and error messages per P2.1/P2.2; add `"polish"` keyword to rewrite actions; remove `"Show over the app in front in 3 s"` from non-dev builds.
   - Give every action type a distinct SF Symbol (`Palette.swift:394-406`).
   - Fix `AppButton` tooltip to use `config.hotkey` instead of hardcoded `"hyper+space"`.
2. **PR 2 — Popup Layout, Navigation & Feedback Fixes**
   - Add `didSet { onLayout?() }` to `PaletteModel.ctx` and preserve selected item ID across async updates (P0.2).
   - Stop auto-dismissing `.clipboardOnly` fallback instructions in 1.2 s (P0.4).
   - Fix `Esc` / `⏎` / post-copy behavior in `.message` and non-replace `.result` (P1.4).
   - Separate safety warnings from truncated 3-line `note` in `.result` (P1.3).
   - Distinguish empty picker source from `"No match"` (P1.5), add app-specific empty states (P1.1), boost `Paste Markdown` ranking (P1.7).
   - Add close button + copy feedback to `Viewer.swift` (P1.8) and fix stale reload/unsaved warning in `ServersWindow` (P1.9).
3. **PR 3 — Terminal Context & Writing Symmetry**
   - Replace Ghostty full-buffer AX + OCR path detection with Ghostty AX line bounds + `herdr` cwd/argv resolution (P0.1 + `FRICTION-AUDIT.md` C1).
   - Add `fix-grammar-webex` (or unify grammar fix across Email & Webex) and surface instant-vs-preview clearly (P1.2).
