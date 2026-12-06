# Lens Review Implementation Hand-off (2026-12-05)

## 1. Where I stopped

- **HEAD commit:** `211d33f` (`docs/review: PRD, peer-review brief, hand-off`).
- **Implementation status:** **All accepted items in `docs/review/REVIEW.md` and `docs/review/IMPLEMENT-BRIEF.md` are implemented and verified on disk** (24 modified/new source, test, script, and doc files).
- **Local git commit note:** Unattended execution ran inside the tool sandbox where `.git/index.lock` is write-protected (`Operation not permitted`) and nobody is available to approve an unsandboxed command. All changes remain cleanly unstaged in the working tree on `main` (nothing pushed, nothing outside `~/src/lens` touched, `docs/review/IMPLEMENT-BRIEF.md` and `docs/review/REVIEW.md` left untouched).
  - **Next agent / human first step:** run `make test && make app` outside the sandbox and commit the changes (split logically or as a single verified commit; do **not** sweep unrelated files).

---

## 2. REVIEW.md item-by-item status

| Review item | Status | File(s) | Reason / notes |
|---|---|---|---|
| **§1.1** Diff preview on grammar fixes (`preview = true`) | **done** | `Sources/LensCore/DefaultActions.swift`, `Sources/LensCore/TextUtils.swift`, `Sources/Lens/UI/Palette.swift` | Removed `preview = false` on `fix-grammar-email*`; added token-level `TextDiff` with Diff/Final toggle in `PaletteView`. |
| **§1.1** Abort to clipboard if focused field/element changed while LLM ran | **done** | `Sources/Lens/Core/ContextCapture.swift`, `Sources/Lens/Core/Executor.swift`, `Sources/Lens/App/LensApp.swift` | `Executor.Replace` snapshots `fieldSnapshot` + `focusedRole`; `LensApp.accept()` verifies frontmost PID, role, and text before pasting, falling back to clipboard (HTML + plain) with an error message. |
| **§1.1** Fix partial-selection `mineOnly` bug (never paste over quoted lines) | **done** | `Sources/Lens/Core/Executor.swift` | When `!selectAll` and `EmailSplit` sees quoted lines or an uncertain boundary, automatic replace is disabled (`replace = nil`); user gets diff preview + Copy (`⌘C`). |
| **§1.1** No whole-field paste when reply split is unsure | **done** | `Sources/LensCore/Context.swift`, `Sources/Lens/Core/Executor.swift` | Expanded `EmailSplit` (Outlook/Gmail/wrapped/Unicode dividers/forwards) and added `Parts.uncertain`; whole-field `⌘A+⌘V` is disabled when uncertain. |
| **§1.1** Grammar badge progress indicator | **done** | `Sources/Lens/App/LensApp.swift` | Clicking the badge opens the popup immediately with the spinner, then shows the diff preview. |
| **§1.2** Webex 401 → invalidate token, show "Connect Webex" again | **done** | `Sources/Lens/Core/Webex.swift`, `Sources/Lens/App/LensApp.swift`, `Sources/Lens/UI/WebexConnect.swift` | HTTP 401 sets `Webex.tokenInvalidated = true` (`Webex.connected == false`), drops `"webex"` capability, throws `.unauthorized`, and opens `WebexConnectWindow`. |
| **§1.2** Webex OAuth refresh integration | **partial (needs user/outside account)** | — | Requires registering a Webex OAuth integration and verifying corporate tenant policy; 401 auto-invalidate + Disconnect + 12 h expiry notice implemented in the meantime. |
| **§1.2** Webex `webex-attach` AX-verified paste (no blind sleep, file URLs only, clipboard preserved) | **done** | `Sources/Lens/Core/TextIO.swift`, `Sources/Lens/Core/Executor.swift` | Writes file URLs only (no plain-text paths), polls up to 2.5 s verifying Webex is frontmost with an editable non-search compose field via AX before `⌘V` + restoring clipboard; otherwise leaves files on clipboard and explains. |
| **§1.3** Remove `press-download` from defaults (never match generic "Save") | **done** | `Sources/LensCore/DefaultActions.swift`, `Tests/LensCoreTests/LensCoreTests.swift` | Removed `press-download` from `DefaultActions.toml`; verified by unit test. |
| **§1.3** Split local vs. remote path actions by file existence | **done** | `Sources/LensCore/Actions.swift`, `Sources/LensCore/DefaultActions.swift`, `Sources/LensCore/Entities.swift` | Added `Action.PathScope` (`local`, `remote`, `openable`) gated via injectable `fileExists`; local files get Open/Reveal/Copy/Webex/scp-up, remote paths get Copy/scp-down, UNC gets Open/Copy. |
| **§1.3** Gate `finder-eml` on `.md` selected files | **done** | `Sources/LensCore/Actions.swift`, `Sources/LensCore/DefaultActions.swift`, `Sources/Lens/Core/ContextCapture.swift` | Added `file_ext = ["md", "markdown"]` and AX Finder selection reading (`selectedFiles` / `selectedFilesReliable`). |
| **§1.3** Fix `ssh` hardcoding `open -na Ghostty` | **done** | `Sources/LensCore/DefaultActions.swift`, `Sources/Lens/Core/Executor.swift` | Implemented `lens:ssh` using AppleScript per terminal (Ghostty's `Ghostty.sdef` `new tab`/`new window`, Terminal `do script`, iTerm `create window`) with clipboard fallback; never spawns a duplicate Ghostty instance. |
| **§1.3** Gate `jira-open` on `jira_url` + tighten Jira false positives | **done** | `Sources/LensCore/DefaultActions.swift`, `Sources/LensCore/Entities.swift`, `Sources/Lens/Core/ContextCapture.swift` | Added `needs = "jira_url"` capability check and expanded `Entities.notJira` (`HTTP`, `S3`, `EC`, `PR`, `Q1`–`Q4`, etc.). |
| **§1.4** `Esc` terminates child shell processes immediately | **done** | `Sources/Lens/Core/Executor.swift`, `Sources/Lens/App/LensApp.swift` | `Runner.run` uses `withTaskCancellationHandler` to kill child tree (`pkill -TERM -P` + `terminate()`, `SIGKILL` fallback after 0.5 s) and logs cancellations/timeouts. |
| **§1.4** Verify frontmost PID right before posting any `CGEvent` keystroke | **done** | `Sources/Lens/Core/TextIO.swift` | Added `TextIO.verifyFrontmost` before `⌘A`, `⌘C`, and `⌘V` with logging; `paste()` returns `Bool`. |
| **§1.4** `scp` fail fast (`-o ConnectTimeout=10`, shorter timeout, clear errors, no `BatchMode=yes`) | **done** | `Sources/Lens/Core/Executor.swift`, `Sources/LensCore/DefaultActions.swift` | Implemented `lens:scp-down` and `lens:scp-up` with `-o ConnectTimeout=10`, 90 s timeout, clear error hints, and **no `BatchMode=yes`** (keeps YubiKey FIDO2 PIN/touch working). |
| **§1.5** Bounded concurrent Webex `HEAD` requests + timeout + logged failures | **done** | `Sources/Lens/Core/PickSources.swift`, `Sources/Lens/Core/Webex.swift` | `PickSources` fetches up to 40 file metadata rows with `withTaskGroup` (max concurrency 6, cancellation-aware); `Webex.info` uses 5 s timeout and logs failures. |
| **§1.5** Track `loadPick` in `runTask` so `Esc` cancels picker loads cleanly | **done** | `Sources/Lens/App/LensApp.swift` | `loadPick` assigns `runTask`, cancels prior task, and guards `!Task.isCancelled` before mutating `model.mode`. |
| **§1.6** `setup.sh check` health check (`mdgen`, `herdr`, Webex token) + in-app warning | **done** | `Resources/setup.sh`, `Sources/Lens/Core/Executor.swift`, `Sources/Lens/App/LensApp.swift` | `setup.sh check` reports `mdgen`, `herdr`, and Keychain Webex token; `Executor` fails with a clear message when `mdgen`/`herdr` is missing; menu bar flags missing tools. |
| **§1.6** Chrome picker shows error row when tab listing fails | **done** | `Sources/Lens/Core/Chrome.swift`, `Sources/Lens/UI/Palette.swift`, `Sources/Lens/Core/PickSources.swift` | Prepends a non-actionable orange warning row (`lens:error`) when `osascript` fails instead of silently dropping tabs. |
| **§1.6** Chrome profile label on bookmarks + tab reuse | **done** | `Sources/Lens/Core/Chrome.swift` | Reads Chrome `Local State` profile display names and appends `· <profile>` to bookmarks; `Chrome.open` checks open tabs (normalized URL) to reuse before opening. |
| **§1.6** Corporate AI/DLP approval for `herdr` | **skipped: user decision** | — | Per `IMPLEMENT-BRIEF.md`: user's call, not a Lens code change. |
| **§2** Undo / original-text recovery | **done** | `Sources/Lens/App/LensApp.swift`, `Sources/Lens/Core/Executor.swift` | Saves pre-edit text in `lastOriginalText` on accept and exposes `"Copy last pre-edit text (Undo)"` in the menu bar. |
| **§2** Request both missing permissions at launch (no `else if`, don't force pane when prompt suffices) | **done** | `Sources/Lens/Support/Permissions.swift`, `Sources/Lens/App/LensApp.swift` | Prompts both Accessibility and Screen Recording; launch uses `openPane: false`, explicit triggers (`Lens permissions`, menu bar, badge) use `openPane: true`. |
| **§2** Create `~/external/lens/settings.toml` on first run | **skipped: user decision** | — | Per `IMPLEMENT-BRIEF.md`: defaults work without it. |
| **§2** Webex Disconnect button & expiry notice | **done** | `Sources/Lens/UI/WebexConnect.swift`, `Sources/Lens/Core/Webex.swift` | Added `Webex.disconnect()`, Disconnect button, and 12-hour expiry note. |
| **§2** Real fuzzy matching in pickers (`"jira q3"` → `"Q3 Plan — Jira"`) | **done** | `Sources/LensCore/TextUtils.swift`, `Sources/LensCore/Actions.swift`, `Sources/Lens/UI/Palette.swift` | Added `FuzzyMatch` (multi-token out-of-order word-prefix/substring/subsequence scoring) for both actions and pickers. |
| **§2** `Esc` steps back one level in two-step pickers | **done** | `Sources/Lens/App/LensApp.swift` | Added `navStack` so `Esc` steps back `ask → pick2 → pick1 → list` (and cancels `running` back to the preceding step). |
| **§2** `scp` downloads never overwrite `~/Downloads` | **done** | `Sources/LensCore/TextUtils.swift`, `Sources/Lens/Core/Executor.swift`, `Sources/Lens/Core/Webex.swift` | Added `UniquePath.next` (`name (2).ext`) shared by `lens:scp-down` and `Webex.download`. |
| **§2** Scan `~/src` or dev folders in "Attach a recent file" | **skipped: user decision** | — | Per `IMPLEMENT-BRIEF.md`: terminal paths already cover it. |
| **§2** Outlook Web URLs (`outlook.cloud.microsoft`, `outlook.office365.us`) | **done** | `Sources/LensCore/DefaultActions.swift`, `Tests/LensCoreTests/LensCoreTests.swift` | Shared `webmailURLPattern` matches `outlook.(live|office|office365|cloud).com`, `outlook.office365.us`, `outlook.cloud.microsoft`, and `mail.google.com`. |
| **§2** Confluence Cloud actions | **skipped: user decision** | — | Per `IMPLEMENT-BRIEF.md`: keep the approved action list lean. |
| **§2** Useful empty state + clickable "Accessibility off" badge | **done** | `Sources/Lens/UI/Palette.swift`, `Sources/Lens/App/LensApp.swift` | Header badge is a clickable button requesting Accessibility; empty state gives context-specific help and a "Grant Accessibility" button when AX is off. |
| **§2** Multi-monitor coordinate bug in Grammar Badge | **done** | `Sources/Lens/UI/GrammarBadge.swift` | `cocoa(_:)` uses primary display height (`frame.origin == .zero` / `CGDisplayBounds(CGMainDisplayID()).height`) and clamps badge to the field's screen `visibleFrame`. |
| **§3.1** `Servers.swift` manual terminal instruction | **done** | `Sources/Lens/Support/Servers.swift` | Replaced terminal-command text with an in-window `"Add Include line"` button (`Servers.installInclude()`). |
| **§3.2** Short, crisp row titles (no parenthetical instructions) | **done** | `Sources/LensCore/DefaultActions.swift`, `Tests/LensCoreTests/LensCoreTests.swift` | Shortened all default titles (all `<= 42` chars, zero parentheticals), asserted by `defaultTitlesAreShortAndClean()`. |
| **§3.2** Grammar Badge limited to email contexts | **done** | `Sources/LensCore/DefaultActions.swift`, `Sources/Lens/UI/GrammarBadge.swift` | Gated on `DefaultActions.isEmailContext(bundleID:url:)`; removed `writeAppIDs` / Slack / Teams / Webex / general-web matching. |
| **§3.2** Delete dead built-ins (`webex-open`, `webex-download-all`, `view`) | **done** | `Sources/Lens/Core/Executor.swift`, `Sources/LensCore/DefaultActions.swift` | Deleted all three dead built-ins and unused `writeApps`/`chatApps`/`chatAndBrowsers`/`ifEmpty` helpers. |
| **§3.3** Remove misleading "sending" copy from Connect Webex | **done** | `Sources/LensCore/DefaultActions.swift`, `Sources/Lens/UI/WebexConnect.swift` | Title is `"Connect Webex"`; window copy explicitly states Lens never sends; unit test asserts no title contains `"sending"`. |
| **§3.5** Logging: Chrome host-only (no raw URLs), HEAD failures, copy timeouts, paste verification, process timeouts | **done** | `Sources/Lens/Core/Chrome.swift`, `Sources/Lens/Core/Webex.swift`, `Sources/Lens/Core/TextIO.swift`, `Sources/Lens/Core/Executor.swift` | Chrome logs `host(url)` only; HEAD errors/401s, copy timeouts, frontmost PID verification, and runner timeouts/cancellations all logged. |
| **§3.6** Settings template must not reference a repo path | **done** | `Sources/Lens/Support/Config.swift` | Replaced `Lens repo Sources/LensCore/DefaultActions.swift` with `Lens items` guidance. |
| **§3.7** Sync README, PRD, Palette, Info.plist docs with behavior | **done** | `README.md`, `docs/review/PRD.md`, `Sources/Lens/UI/Palette.swift`, `Resources/Info.plist` | Fixed activating-panel description, `grammar_badge` default (`false`), removed `press-download` from defaults, documented diff preview, Chrome profile labels, and permissions. |
| **Extra** Unit tests in `Tests/` for all testable `LensCore` logic | **done** | `Tests/LensCoreTests/LensCoreTests.swift` | Expanded from 28 tests / 6 suites to **44 tests / 9 suites** (EmailSplit, matching gates, FuzzyMatch, TextDiff, UniquePath, title hygiene). |

---

## 3. Build and test results

Because `make test` and `make app` invoke `xcrun` / SwiftPM's inner `sandbox-exec` (blocked inside the nested agent sandbox), verification ran the exact equivalent SwiftPM commands with `--disable-sandbox`, `DEVELOPER_DIR=/Library/Developer/CommandLineTools`, `CLANG_MODULE_CACHE_PATH=/tmp/clang-cache`, and `/tmp/LensBuild`:

- **Unit tests (`swift test`):**
  ```text
  Build complete! (5.67 secs.)
  ✔ Test run with 44 tests in 9 suites passed after 0.010 seconds.
  ```
- **Release build + `.app` bundle assembly (`swift build -c release` + bundle steps matching `Makefile` `app:` target, without opening the bundle):**
  ```text
  Build complete! (39.29 secs.)
  built /tmp/LensBuild/Lens.app [signed: -]
  ```
- **Shell script syntax + shared helpers parity:**
  - `bash -n Resources/setup.sh` exited `0`.
  - `# ---- shared helpers v1` block in `Resources/setup.sh` verified byte-for-byte identical to `~/.dotfiles/setup.sh`.

> **Re-run outside the sandbox** before committing/releasing: `make test && make app` (to also exercise the real code-signing identity and default `~/Library/Caches/LensBuild` stage).

---

## 4. What must be tested live by a human & user decisions

### Live tests required before work-Mac rollout

1. **Email polish & grammar diff preview (Outlook Web `outlook.office.com` / `outlook.cloud.microsoft` + New Outlook desktop + Apple Mail):**
   - Compose a fresh rich email and a reply in a multi-message thread.
   - Run **Polish this email** and **Fix spelling and grammar**; verify the **Diff / Final** preview opens, quoted thread stays untouched, and rendered HTML formatting (bold, bullets, code, links) looks right in the sent email.
   - Start a polish, type a character in the email body while the spinner runs, then click **Replace in app**; verify Lens aborts pasting, puts the result on the clipboard, and shows the "message changed" notice.
   - Select a range crossing into a `From:` / `On … wrote:` header and run polish; verify automatic replace is disabled (`Copy ⌘C` only).
   - After an accepted replace, test menu bar **Copy last pre-edit text (Undo)**.
2. **Webex workflow (real signed-in Webex client — even a disposable free account):**
   - Run **Connect Webex**, paste token, verify **Files in a chat…** loads a 10+ file chat quickly (6 concurrent HEADs) and pressing `Esc` mid-load cancels cleanly without resurfacing later.
   - Test `Esc` stepping back from `pick2` (files) → `pick1` (chats) → action list.
   - Download an image (opens in `Viewer`) and a PDF; download the same file twice to confirm `(2)` suffix.
   - Test **Attach a recent file to a chat…** and Finder/terminal **Attach … to Webex…** on both a 1:1 DM and a group space: verify Webex comes to front, AX verifies compose focus, file attaches as an actual attachment (not `/Users/…` text), previous clipboard is restored, and **Enter is never sent**. Also test with Webex's search box focused to confirm Lens aborts `⌘V` and leaves the file on the clipboard.
   - Test **Polish this message** inside Webex compose.
   - Test **Disconnect** in Connect Webex and a simulated/expired 401 token to verify "Connect Webex" reappears.
3. **Chrome tab & bookmark switcher:**
   - Trigger `hyper+space` from `Lens.app` over Chrome with multiple windows and AeroSpace workspaces.
   - Search out-of-order multi-word queries (e.g. `"jira q3"`), verify bookmarks show profile names, confirm switching tabs and reusing an open tab for a bookmark work, and confirm denying Chrome Automation shows the warning row instead of silent failure.
4. **Finder, paths, and terminal `ssh` / `scp`:**
   - In Finder, select nothing (no Finder actions), a `.pdf` (no `finder-eml`), and a `.md` (shows **Make Outlook draft from Markdown**).
   - Hover a local file vs. a remote `/var/log/...` path vs. a `\\server\share\file` UNC path and confirm only matching actions appear.
   - In Ghostty (and Terminal/iTerm2 if used), run **SSH to a server…** and confirm it opens a new tab/window in the existing Ghostty app (no second Ghostty Dock icon; note Ghostty AppleScript requires Ghostty 1.4+ and macOS Automation permission once).
   - Run `scp` download for a file with spaces, a file that already exists in `~/Downloads` (verifying `(2)` suffix), an unreachable host (verifying 10 s fail-fast), a YubiKey-protected host (verifying PIN/touch works without `BatchMode=yes`), and `Esc` mid-transfer (verifying `scp` process terminates immediately).
5. **Grammar badge (multi-monitor):**
   - Enable `grammar_badge = true`, test in Outlook Web / Mail on both primary and secondary displays (confirm badge and underlines align and never show in Slack/Teams/Webex/non-mail Chrome tabs).
6. **First-run & work-Mac clean install:**
   - Run `Resources/setup.sh check` (confirm `mdgen`, `herdr`, and Webex token lines).
   - Clean install from a GitHub release via `~/.dotfiles/setup.sh apps lens` on a Mac with no repo clone; verify both permissions prompt at launch without yanking System Settings open, and clicking `"Accessibility off"` opens the Accessibility pane in front.

### Open user decisions

- **Webex OAuth integration:** Decide whether to register a Webex OAuth integration (eliminating 12-hour personal token expiry) or stay with personal tokens + 401 auto-reconnect (also confirm whether corporate Webex tenant allows personal/OAuth REST tokens).
- **Corporate AI / DLP approval:** Confirm `herdr`'s Claude backend is approved for corporate Outlook emails and Webex messages.
- **`AXEnhancedUserInterface` in Chrome:** Known trade-off (Chrome keeps it enabled once set, which can slow window animations); decide if acceptable or if Lens should offer a setting/workaround.

---

## 5. Risks introduced

1. **Ghostty AppleScript (`lens:ssh`):** Uses Ghostty's `Ghostty.sdef` (`new surface configuration` / `new tab` / `new window`, Ghostty 1.4+). On older Ghostty builds or if macOS Automation permission for Ghostty is denied, `osascript` will fail — mitigated by catching failure, logging stderr, and copying `ssh '<host>'` to the clipboard with an error message.
2. **Finder AX selection (`ContextCapture.selectedFinderFiles`):** Relies on `AXSelectedChildren`/`AXSelectedRows`/`AXSelectedCells` exposing `AXURL` within 2 child levels. If a Finder view (e.g. Desktop icons or a future macOS change) does not expose `AXURL`, `finder-eml` will stay hidden (safe direction) while `finder-scp`/`finder-webex` fall back to `⌘C` if `selectedFilesReliable == false`. Needs live Finder check across List, Column, and Icon views.
3. **Webex compose AX detection (`TextIO.attach`):** Assumes Webex exposes `editable == true` (and `role != "AXSearchField"`) via Accessibility when its message box is focused. If Webex hides its compose element from AX on some builds, `TextIO.attach` will safely refuse blind `⌘V` and leave the file URLs on the clipboard for manual `⌘V` rather than pasting into the wrong target.
4. **Pre-paste snapshot check (`LensApp.accept`):** Compares `ContextCapture.focusedValue(pid:)` before and after the LLM runs. If an email client dynamically mutates `AXValue` (e.g. autosave whitespace normalization or cursor-driven DOM updates) during the 4–7 s run, Lens will conservatively abort to clipboard instead of pasting. Needs live verification on Outlook Web and New Outlook desktop.
5. **Process-tree termination (`Runner`):** Uses `/usr/bin/pkill -TERM -P <pid>` (then `-KILL`) on direct children of `bash`. Grandchild processes (e.g. `mdgen → herdr → claude`) that detach into their own session could outlive `bash` if `mdgen` doesn't propagate `SIGTERM`; verify live with `Esc` during `mdgen polish`.
