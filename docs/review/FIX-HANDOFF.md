# Lens Code-Review Fix Hand-off (2026-12-05)

## 1. Where I stopped

- **HEAD commit:** `b310e28` (includes the core-only row cut plus the first batch of review fixes: `#1`, `#5` code, `#9`, `#10`, `#11`, `#12` regex/Webex, `#15`, `#18` helper).
- **Working tree:** Contains the remaining core fixes requested by `docs/review/CORE-BRIEF.md` (`#3`, `#2`, `#4`, `#13`, `#12` remaining parts, `#16`, `#8` attach/toast, `#17`, `#18` wiring, `#19`, unit tests for `#5`/`#12`/`#18`, and removal of unused `lens:press` / `pressNearby` / `notURL` code).
- **Not committed / not pushed:** Per brief constraints, all new edits remain cleanly unstaged in the working tree on `main` (nothing outside `~/src/lens` touched, no live desktop interaction, bundle built but not opened).

---

## 2. Finding-by-finding status (`docs/review/CODE-REVIEW.md`)

| # | Finding | Status | Where | File(s) | Notes |
|---|---|---|---|---|---|
| **1** | Swallowed `CancellationError` posts `⌘V` / early clipboard restore | **fixed** | `b310e28` | `Sources/Lens/Core/TextIO.swift` | Added `!Task.isCancelled` guards before every `key(...)`, throwing `Task.sleep` before keys (restoring clipboard on cancel), and `uncancellableSleep(500)` after `⌘V` so target apps read the pasteboard before restore. |
| **2** | Pre-paste verification ignores `nil` and `state.editable` (and missing in CLI) | **fixed** | working tree | `Sources/Lens/Core/Executor.swift`, `Sources/Lens/App/LensApp.swift`, `Sources/Lens/main.swift` | Added shared `Executor.prePasteCheck(pid:replace:app:appName:)`: aborts if target isn't frontmost, `!state.editable`, `state.role != expectedRole` (catches `nil`), or `state.value != snapshot` (catches `nil`). Wired into both `LensApp.accept()` and `Lens run --apply`. |
| **3** | `proceed()` hides panel before running, breaking spinner and `Esc` cancel | **fixed** | working tree | `Sources/Lens/App/LensApp.swift`, `Sources/Lens/Core/Executor.swift`, `Sources/Lens/Core/ContextCapture.swift` | Removed upfront `withPanelHidden` from `proceed()`. `ContextCapture.capture()` snapshots the focused field (`lastFieldSnapshot`) while the target is frontmost; `Executor.perform()` uses AX value/snapshot directly without hiding the panel, and only calls `withTargetFocused` around the brief `TextIO.copy`/`copyFiles` fallback, immediately re-activating Lens and `panel.makeKeyAndOrderFront(nil)` before the long-running command starts. |
| **4** | `Runner` early-cancel leak, grandchild pipe hang, `@MainActor` block, data races | **fixed** | working tree | `Sources/Lens/Core/Executor.swift` | Rewrote `Runner` with `posix_spawn` (`POSIX_SPAWN_SETPGROUP \| POSIX_SPAWN_CLOEXEC_DEFAULT`, `posix_spawn_file_actions_addchdir`). Signals entire process group `kill(-pgid, SIGTERM/SIGKILL)` off a background queue; handles cancel arriving during spawn under `lock`; waits via `waitid(..., WEXITED \| WNOWAIT)` so `pgid` stays pinned until final group kill + `markFinished()` before `waitpid` reaps; guards all `timedOut`/`cancelled` reads under `lock`; bounds pipe drain on cancel/timeout. |
| **5** | Path traversal in `Webex.download` and `UniquePath.next` | **fixed** | `b310e28` + tests in working tree | `Sources/LensCore/TextUtils.swift`, `Sources/Lens/Core/Webex.swift`, `Tests/LensCoreTests/LensCoreTests.swift` | Added `UniquePath.sanitize` and `UniquePath.sanitizeFolder` (strips `\0`, takes `lastPathComponent`, removes `/`, rejects `.`/`..`), applied in `UniquePath.next`, `Webex.filename`, and `Webex.download` `safeChat`. Unit tests added. |
| **6** | JXA / AppleScript / SSH option injection | **skipped** (partially fixed in `b310e28`) | `b310e28` | `Sources/Lens/Core/Chrome.swift`, `Sources/Lens/Support/Servers.swift`, `Sources/LensCore/Actions.swift` | Per `CORE-BRIEF.md`: skipped (`ssh` row was cut; Chrome is outside core). Earlier `b310e28` already hardened `Chrome.open` (`argv` + `Int` validation + `url:` check) and CRLF trimming in `SSHHosts.list` / `Servers.load`. |
| **7** | `Servers.installInclude()` permissions / read error wipe | **skipped** | — | — | Obsolete per `FIX-BRIEF.md` & `CORE-BRIEF.md` (`Servers.installInclude` now invokes bundled `setup.sh install`, commit `5d68eb4`). |
| **8** | `.done` sleep ignores cancel & `hide()` steals focus back from Webex | **fixed** | working tree | `Sources/Lens/App/LensApp.swift` | `stepBack()` cancels `runTask` and bumps `runID`; `.done` toast sleep throws on cancel and checks `!Task.isCancelled && self.runID == myRunID` before hiding; `hide(restoreFocus:)` skips reactivating previous app for app-switching actions (`lens:webex-attach`, `lens:webex-download`, `lens:webex-connect`, `lens:chrome-open`, `open …`); toast uses `orderFrontRegardless()` when app-switching so Webex keeps focus. |
| **9** | `selectedFinderFiles` falsely sets `reliable = true` & hides Finder actions | **fixed** | `b310e28` | `Sources/Lens/Core/ContextCapture.swift`, `Sources/LensCore/Actions.swift` | Only sets `reliable = true` for empty selection when the focused list/browser container itself returns `[]` and no container had non-empty items lacking `AXURL` (never from `window` alone); increased `filePath` depth to 3; `ActionMatcher` gates `fileExtensions` only when `selectedFilesReliable || !selectedFiles.isEmpty`. |
| **10** | `TextIO.attach` never enables `AXManualAccessibility` on Webex & accepts search fields | **fixed** | `b310e28` | `Sources/Lens/Core/TextIO.swift` | Calls `AX.enableWeb(..., bundleID: "Cisco-Systems.Spark")` on Webex before polling `focusedState`, and requires `state.editable && state.role == "AXTextArea"`. |
| **11** | Unchecked `as! AXValue` force casts | **fixed** | `b310e28` | `Sources/Lens/Core/ContextCapture.swift`, `Sources/Lens/UI/GrammarBadge.swift` | Guarded all three casts with `CFGetTypeID(...) == AXValueGetTypeID()`. |
| **12** | `EmailSplit` CRLF, false uncertain on clean replies, `mine_only` on Webex, quick preview focus | **fixed** | `b310e28` + working tree | `Sources/LensCore/Context.swift`, `Sources/LensCore/DefaultActions.swift`, `Sources/Lens/Core/Executor.swift`, `Sources/Lens/App/LensApp.swift`, `Tests/LensCoreTests/LensCoreTests.swift` | Regexes & paragraph-break match `\r?\n` while preserving original UTF-16 offsets; narrowed `replyTailClues` so bare times (`2:30 PM`) and inline emails in clean replies don't disable Replace; skipped `windowTitle` heuristic on partial selections; removed `mine_only = true` from `webex-polish`; `.result` always activates Lens + `makeKeyAndOrderFront(nil)` + `installKeyMonitor()` so a single `⏎` replaces immediately. Unit tests added. |
| **13** | Uncertain email split discards Outlook HTML on `⌘C` | **fixed** | working tree | `Sources/Lens/Core/Executor.swift`, `Sources/Lens/UI/Palette.swift`, `Sources/Lens/App/LensApp.swift`, `Sources/Lens/main.swift` | Carried `html: String?` directly on `Executor.Outcome.result` and `PaletteModel.Mode.result` so `copyResult()` always writes `.html` alongside `.string` even when `replace == nil`. |
| **14** | `GrammarBadge.start()` timer leak | **skipped** (partially fixed in `b310e28`) | `b310e28` | `Sources/Lens/UI/GrammarBadge.swift` | Per `CORE-BRIEF.md`: skipped (outside core; `GrammarBadge.start()` already got `timer?.invalidate()` in `b310e28`). |
| **15** | Webex 401 swallowed in `info()`, `URL(string:)!` crash, empty `LENS_WEBEX_TOKEN` mismatch | **fixed** | `b310e28` | `Sources/Lens/Core/Webex.swift`, `Sources/Lens/Core/PickSources.swift` | Made `request(_:)` throwing (`Failure.invalidURL`), guarded `Webex.open(room:)` URL, stopped HEAD task group & threw `Failure.unauthorized` when `Webex.tokenInvalidated` flips, and treated empty `LENS_WEBEX_TOKEN` as unset in both `init` and `connected`. |
| **16** | `.statusBar` panel stuck over `WebexConnectWindow` after 401 | **fixed** | working tree | `Sources/Lens/App/LensApp.swift` | Sets `model.mode = .message(...)` first, then `handleWebexAuthFailureIfNeeded` (and `.failed` 401 path in `proceed`) calls `hide(restoreFocus: false)` before opening `WebexConnectWindow.shared.show()`. |
| **17** | `Esc` after `.ask` skips back to `.pick` and discards typed text | **fixed** | working tree | `Sources/Lens/App/LensApp.swift` | `navStack` now stores `(mode, query)`; submitting `.ask` pushes `(model.mode, model.query)`; `stepBack()` restores `model.query` when popping back to `.ask`. |
| **18** | `scpDownload` creates hidden dotfiles or `~/Downloads/~` for `.`, `..`, `~` | **fixed** | `b310e28` + working tree | `Sources/LensCore/TextUtils.swift`, `Sources/Lens/Core/Executor.swift`, `Tests/LensCoreTests/LensCoreTests.swift` | Added `UniquePath.scpDownloadName(for:)` falling back to `"download"` for `.`, `..`, `~`, `~/`, `/`, `/foo/..`, empty, and wired it into `Executor.scpDownload`. Unit tests added. |
| **19** | `README.md` `## Paths` omits external paths | **fixed** | working tree | `README.md` | Added Keychain `lens-webex`, Chrome `Local State` & `Bookmarks`, `~/Downloads`/`~/Desktop`/`~/Documents`, `~/Downloads/Webex/<chat>/`, `~/Downloads/`, and `~/Library/Caches/lens/html/` rows; removed stale `press` documentation. |
| **Cleanup** | Delete code no remaining row uses | **fixed** | working tree | `Sources/LensCore/Actions.swift`, `Sources/LensCore/Context.swift`, `Sources/Lens/Core/ContextCapture.swift`, `Sources/Lens/Core/Executor.swift`, `Tests/LensCoreTests/LensCoreTests.swift` | Removed unused `lens:press`, `ContextCapture.pressNearby`, `buttons(near:)`, `lastHover`, `lastButtons`, `AppContext.nearbyButtons`, `Action.press`, and `Action.notURL` (also eliminates the 1,200-node AX traversal around the mouse on every popup open). |

---

## 3. Build and test results

Verified inside the sandbox using `DEVELOPER_DIR=/Library/Developer/CommandLineTools`, `CLANG_MODULE_CACHE_PATH=/tmp/clang-cache`, `--disable-sandbox`, `--sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`, and `/tmp/LensBuild` (matching `Makefile` without touching the live desktop or opening the bundle):

- **Unit tests (`swift test`):**
  ```text
  Build complete! (2.24 secs.)
  ✔ Test run with 48 tests in 9 suites passed after 0.009 seconds.
  ```
- **Release build + `.app` bundle assembly (`swift build -c release` + `Makefile` `app:` bundle steps):**
  ```text
  Build complete! (39.48 secs.)
  built /tmp/LensBuild/Lens.app  [signed: -]
  ```
- **Zero Swift compiler warnings** in both debug and release builds.

> **Before committing / releasing outside the sandbox:** run `make test && make app` to verify with the real code-signing identity and default `~/Library/Caches/LensBuild` stage.

---

## 4. What needs live testing

1. **Spinner + `Esc` cancel in Outlook Web / Outlook desktop / Mail (#3, #4):**
   - Open Outlook Web (`outlook.cloud.microsoft` / `outlook.live.com`) with no text selected in a compose box; invoke **Polish this email** or **Fix spelling and grammar**.
   - Verify the Lens popup stays visible with the spinner immediately (no disappear/flicker).
   - Press `Esc` mid-run: verify Outlook's compose modal is **not** dismissed, Lens steps back cleanly, and `ps aux | grep -E 'mdgen|herdr|claude'` shows zero surviving child/grandchild processes.
2. **Quick single-`⏎` replace & pre-paste safety (#2, #12, #13):**
   - Run **Fix spelling and grammar** on a fresh draft (and on a clean multi-paragraph `Re:` reply containing `"Can we meet at 2:30 PM?"`). Confirm the preview opens already focused so a single `⏎` replaces as rich Outlook HTML.
   - Start a polish, click away to an Outlook inbox message row (non-editable / `AXValue == nil`), then press `⏎` in the preview: verify Lens aborts pasting, puts HTML + plain text on the clipboard, and shows the abort notice.
   - Force an uncertain reply split (e.g. `> quoted line` with no header): verify Replace is disabled, press `⌘C`, paste into Outlook, and confirm **rich HTML** (bold/bullets) is pasted rather than raw Markdown.
3. **Webex files & attach (#1, #5, #8, #10, #15, #16):**
   - Run **Attach a recent file to a chat…** (and Finder **Attach selected files to Webex…**): verify Webex comes to front, compose `AXTextArea` receives file URLs (not search box), toast closes after 1.2 s **without** stealing focus back to Finder, and Enter is never sent.
   - Trigger attach and press `Esc` while polling: verify `⌘V` is not posted and the previous clipboard is restored.
   - With an expired/401 token, run **Files in a chat…** (both on initial room list and during file HEAD fetches): verify the `.statusBar` panel dismisses and `WebexConnectWindow` opens cleanly on top.
4. **Finder selection & `scp` (#9, #17, #18):**
   - In Finder List View (and Desktop), verify `.md` selection shows **Make Outlook draft from Markdown**, `.pdf` hides it, and empty selection hides all Finder actions.
   - In **Download file via scp…**, type a bad remote path, press `⏎`, wait for failure, then press `Esc`: verify Lens returns to the path prompt with your typed path preserved.
   - Test downloading `~` or `..` (or cancel `Esc` mid-`scp`) to confirm `~/Downloads/download` is used and `scp`+`ssh` terminate immediately on `Esc`.

---

## 5. Risks introduced

1. **`posix_spawn_file_actions_addchdir` availability (`Runner`, `Executor.swift`):** Uses `posix_spawn_file_actions_addchdir` (replacing deprecated `_np` on macOS 26 SDK, matching `Package.swift` `platforms: [.macOS(.v26)]`). If `Package.swift` is ever lowered below macOS 26, switch to `#available(macOS 26, *)` falling back to `posix_spawn_file_actions_addchdir_np`.
2. **`lastFieldSnapshot` fallback (`ContextCapture.swift` / `Executor.swift`):** If an app exposes `AXValue` while frontmost during `toggle()` (`capture()`) and hides it while Lens is active, `Executor` reuses `lastFieldSnapshot` without hiding the panel. Because `panel.onResignKey` dismisses the popup if the user clicks back into the target app, the snapshot stays fresh while `.list` is open; `prePasteCheck` still re-reads live `AXValue` once the target app is re-activated before pasting.
3. **Stricter `AXTextArea` check in `TextIO.attach` (#10):** Requiring `state.role == "AXTextArea"` prevents pasting into Webex's search box (`AXTextField`), but if a specific Webex build reports its compose box under a different AX role, `TextIO.attach` will safely fall back to leaving the file URLs on the clipboard with the role logged in `lens.log`.
4. **Stricter `prePasteCheck` on `nil` AX responses (#2):** If an app transiently returns `nil` for `AXRole` or `AXValue` right after `150 ms` reactivation, `prePasteCheck` will conservatively abort to clipboard (with HTML + plain text) instead of pasting blindly.
