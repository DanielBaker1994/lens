# Attach to Outlook & Share to Webex as Code — Hand-off (2026-12-05)

## 1. What changed

Implemented the two approved rows per `docs/review/ATTACH-SHARE-BRIEF.md`:

1. **Attach to Outlook email (`path-outlook`, `finder-outlook`)** — local file path selected/under the mouse in terminals (`entity = "path"`, `path_scope = "local"`, app-gated to Ghostty/Terminal/iTerm2) and selected files in Finder (`apps = ["com.apple.finder"]`, `input = "files"`). When Outlook desktop (`com.microsoft.Outlook`) is running, attaches via AppleScript to the frontmost open `draft window`'s outgoing message, else creates and opens a new `outgoing message`, never sends. Otherwise uses Outlook Web in Chrome (leaves an active Outlook Web tab in front, switches to an open `/compose` or Outlook Web tab, or opens a compose deeplink), writes file URLs to the pasteboard, verifies via Accessibility that Chrome is frontmost on an Outlook Web URL with an editable `AXTextArea` compose body focused, then posts ⌘V (never Enter) and restores the previous clipboard; if verification fails, leaves the file URLs on the clipboard and explains why.
2. **Share to Webex as code (`terminal-webex-code`)** — Ghostty/Terminal/iTerm2 with text selected (`input = "selection"`, `needs = "webex"`), picks a chat via existing `lens:webex-rooms`, wraps the selection in a fenced code block (trimming trailing newlines, widening the backtick fence whenever `` ``` `` appears inside the text), and reuses the Webex attach path (`webexteams://`, Accessibility verification of the editable `AXTextArea` message box, ⌘V + clipboard restore, never sends).

All changes remain uncommitted on `main` (per brief constraints: no commit, no push/release, no live desktop driving, nothing outside `~/src/lens` touched).

### File summary

| File | Changes |
|---|---|
| `Sources/LensCore/DefaultActions.swift` | Factored `outlookWebURLPattern` out of `webmailURLPattern` and added `isOutlookWebURL(_:)`; added default rows `path-outlook`, `finder-outlook`, and `terminal-webex-code`. |
| `Sources/LensCore/TextUtils.swift` | Added `CodeBlock.wrap(_:)` (CRLF normalization, trailing newline trimming, preserved indentation/internal blank lines, dynamic backtick fence width), `OutlookWeb` (`matchesURL`, `isComposeURL`, `composeURL`), and `OutlookAppleScript.attachSource`. |
| `Sources/Lens/Core/Outlook.swift` | New `@MainActor` `Outlook.attach(_:config:)` handling file existence validation, Outlook desktop AppleScript (`make new attachment at msg with properties {file: ...}` on frontmost draft or new outgoing message; copies file URLs to clipboard on AppleScript failure), and Outlook Web fallback in Chrome. |
| `Sources/Lens/Core/Chrome.swift` | Added `Chrome.OutlookTabResult` and `Chrome.focusOutlookWebTab(composeURL:customURL:)` (leaves frontmost Outlook Web tab in front, switches to `/compose` or any Outlook Web tab, else opens `composeURL`; logs host only). |
| `Sources/Lens/Core/ContextCapture.swift` | Added `ContextCapture.focusedWebURL(pid:)` reusing `webURL(from:)` and `findWebArea(in:)` for Outlook Web URL verification before ⌘V. |
| `Sources/Lens/Core/TextIO.swift` | Refactored `TextIO.attach(_:inChat:)` into a shared `pasteIntoVerifiedCompose` + `PastePayload` (`.files` / `.text`) reused by `attach(_:inChat:)`, `pasteText(_:inChat:)`, and `attachToOutlookWeb(_:composeURL:customURL:)`; added `setFilesClipboard(_:)`. |
| `Sources/Lens/Core/Executor.swift` | Added built-ins `lens:outlook-attach` and `lens:webex-code`. |
| `Sources/Lens/App/LensApp.swift` | Added `lens:outlook-attach` and `lens:webex-code` to `switchesApp(_:)` and done-message banner display so focus stays on Outlook/Chrome/Webex and status/clipboard-fallback messages are shown. |
| `Tests/LensCoreTests/LensCoreTests.swift` | Updated existing default/Finder/local-path checks and added gating tests (`pathOutlookGatedToTerminalLocalPaths`, `finderOutlookGatedToFinderWithFiles`, `terminalWebexCodeGatedToTerminalSelectionAndWebex`), `CodeBlockTests`, and `OutlookAttachTests`. |
| `docs/ACTIONS.md`, `README.md` | Documented both new rows under Terminal (Ghostty) and Finder. |

### Key decisions

1. **App-gating `path-outlook` to `terminals`:** Matches the brief ("from a path selected/under the mouse in Ghostty (`entity = "path"`, local files only)") and keeps it out of Chrome/Webex/Outlook/Finder (Finder uses `finder-outlook`).
2. **Outlook Web compose URL resolution:** Checks optional `outlook_url` setting first (also enables live testing against `Tests/fixtures/outlook-web-compose.html` via `LENS_CONFIG`), then any Outlook Web bookmark host in Chrome profiles (`https://<host>/mail/deeplink/compose`), falling back to `https://outlook.cloud.microsoft/mail/deeplink/compose`.
3. **Outlook desktop AppleScript failure safety:** Because New Outlook for Mac can reject AppleScript (or Automation may be denied), a non-zero `osascript` exit puts the file URLs on the clipboard and shows a clear error so the user can still press ⌘V immediately.
4. **Code-block fence widening:** Follows CommonMark (`max(3, longestBacktickRun + 1)`), strips trailing `\n`/`\r\n` so terminal line selections don't add a trailing blank line inside the fence, and preserves leading indentation and internal blank lines.

---

## 2. Test & build results

- **`make test`:**
  ```text
  Build complete! (31.37 secs.)
  ✔ Test run with 63 tests in 13 suites passed after 0.014 seconds.
  ```
- **`make app`:**
  ```text
  Build complete! (40.33 secs.)
  /Users/danielbaker/Library/Caches/LensBuild/Lens.app: replacing existing signature
  built /Users/danielbaker/Library/Caches/LensBuild/Lens.app  [signed: kitchen-sink codesign]
  ```
- Zero Swift compiler warnings in both debug and release builds.

---

## 3. What Claude should test live

1. **Gating checks (`Lens items` / popup):**
   - **Ghostty with a local file path** selected or under mouse (e.g. `echo ~/src/lens/README.md`): verify `path-outlook` appears; verify it does **not** appear for a nonexistent remote path like `/var/log/does-not-exist.log` or in Chrome/Webex.
   - **Finder with 1+ files selected:** verify `finder-outlook` appears for any file type (e.g. `.pdf`, `.png`, `.md`); verify it disappears when nothing is selected.
   - **Ghostty with text selected (Webex connected):** verify `terminal-webex-code` appears; verify it disappears when no text is selected, when Webex is disconnected, or when text is selected in Chrome/Finder.
2. **Attach to Outlook Web in Chrome (using `Tests/fixtures/outlook-web-compose.html` or real Outlook Web):**
   - Serve `python3 -m http.server 8731 -d Tests/fixtures`, open `http://localhost:8731/outlook-web-compose.html#new` in Chrome, and set `outlook_url = "http://localhost:8731/outlook-web-compose.html"` in a temp `LENS_CONFIG` (or use a real logged-in `outlook.cloud.microsoft` / `outlook.office.com` compose tab without `outlook_url`).
   - **Happy path (compose body focused):** focus the compose body in Chrome, switch to Ghostty (select/hover a local file) or Finder (select 1–2 files), run `path-outlook` / `finder-outlook` via `Lens.app` (`LENS_DEV=1` `dev-run` or `hyper+space`). Verify Chrome comes to front on the Outlook tab, Accessibility verifies the compose body, ⌘V fires once (attaching the file(s) in real Outlook Web; never sends), and the prior clipboard is restored.
   - **Fallback path (compose body NOT focused):** focus the Chrome search/subject box or Inbox list (not `AXTextArea`), then trigger `path-outlook` / `finder-outlook`. Verify Lens does **not** post ⌘V, leaves the file URLs on the clipboard (confirm `pbpaste` / Finder paste sees the file URLs), and displays the `"Files are on the clipboard (…)"` message.
   - **Non-Outlook tab guard:** focus a textarea on a non-Outlook site (e.g. GitHub) in Chrome and ensure no Outlook Web tab is open, or switch away mid-wait — verify Lens refuses to paste into the wrong site.
3. **Attach to Outlook desktop (if installed on the test Mac):**
   - With Outlook running and a draft window open: trigger `path-outlook` / `finder-outlook`, verify the file attaches to the frontmost draft window and is not sent.
   - With Outlook running and no draft window open: verify a new draft opens with the file attached and is not sent.
   - (If New Outlook rejects AppleScript: verify the error banner shows and the file URLs are left on the clipboard.)
4. **Share to Webex as code (`terminal-webex-code`):**
   - In Ghostty, select a multi-line snippet (including one with a trailing newline and one containing `` ``` ``), trigger `terminal-webex-code`, pick a test Webex chat in `lens:webex-rooms`.
   - Verify Webex opens the chosen chat via `webexteams://`, verifies the compose `AXTextArea`, pastes the fenced code block without pressing Enter, and restores the prior clipboard.
   - Test with Webex minimized/unfocused compose box to confirm it aborts ⌘V and leaves the fenced code block on the clipboard with a clear message.
