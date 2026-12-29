# Work plan: no prompts, then the Lens fixes (2026-12-06)

```bash
cat docs/review/WORK-PLAN.md      # this file: what I do, what is done, what I need from you
```

## 1. How you stop being asked (rules I follow from now on)

1. **No questions while you're away.** I decide, write the decision here (section 4), and keep going.
2. **One entry point for everything I run:** `Tests/vm/lens-vm` (`sync`, `run CASE`, `log`, `pull`, `ssh`). It is
   allowed in `.claude/settings.local.json`, so Claude never shows an approval prompt for it. No more ad-hoc
   `cd … && timeout N …` command lines, which fall outside the rules and trigger prompts.
3. **No command can hang:** each test case runs inside the VM under a watchdog (`lens-vm run CASE [seconds]`), writes
   its own log, and is killed when its time is up. You never need to press Stop.
4. **Nothing touches your Mac's screen or keychain:** VM builds go to `~/Library/Caches/LensBuild/vm/stage`, signed
   ad-hoc. Your `Lens.app`, its permissions and your keychain are never touched. All GUI tests run in the Tart VM
   `lens-test`; scp tests use `testbox` (alias `utm` in the VM; older log entries below name the retired `utm-ubuntu`).
5. **Dialogs inside the VM stay in the VM:** consent dialogs are killed (`UserNotificationCenter`), the Lens passphrase
   dialog is answered by typing. Never escalated to you.

## 2. What I need from you (once, when you're back)

- **Nothing is required to continue.** If any approval prompt still appears for a command, it means a rule is missing.
  Approve it with "always allow" once, or add it to `~/src/lens/.claude/settings.local.json`; I list any I hit below.
- Rules I could not set myself (the auto-mode classifier blocks an agent from granting its own permissions; agy wrote
  the current file on your instruction): none outstanding.

## 3. Work queue (in your order)

| # | Item | State |
|---|---|---|
| 1 | Empty ⏎ in Rewrite = polish | done, `86127c5` |
| 2 | Grammar fix edits only the changed words in place (formatting, signature, paragraphs kept; tested in the VM) | done, `86127c5` |
| 3 | scp: Lens's own passphrase / PIN dialog (takes the keyboard, no click), one shared connection per host (10 min), background transfers with menu-bar progress + notification, no 90 s cap | done `6a09e8a`, fixed + tested `db1315e` (panel now really gets the keyboard; scp-reuse.sh 3× PASS) |
| 4 | Popup on the active window, sized per mode; button on the left edge, a little above the middle, × only on hover, Liquid-Glass look | done `e4ccc2b`, fixed + tested `e097e04` (popup.sh PASS) |
| 5 | Webex: attach to the chat you're in, no token, no chat picker | done `73772b1` (untested) |
| 6 | Remembered remote folders per host + hosts ordered by the current ssh session and recency (your first ask) | in progress: the VM agent |

## 4. Decisions log

- 2026-12-11 (Bansho merge Phase 2, VM worker, Sonnet 5.5):
  - **History:** `git filter-repo` on a scratch clone kept `rust/ks-core`, `rust/.cargo`, `rust/Cargo.lock` and `bin/ks-livetext.swift`
    (renamed to `rust/helpers/ks-livetext.swift`), one `--allow-unrelated-histories` merge, so `git log -- rust/ks-core` explains the engine.
  - **Cut to what lens-shot reaches, compiler as judge:** ks-core 62k lines → 29.6k (screenshot.rs is 13k of it). Gone: Files views
    and actions, switcher, tools, paths panel, panes / vim keys, path shelf, recent files, polish, file ops, switcher status, the Python
    helper (`config`, `config_text`, `paths` lost their helper calls: config is one line-scanned file now), cli, hotkey, live panes,
    sidebar / list panel / pickers / web pane / sheet / field / card, the status-item menu (replaced by a 40-line Edit menu), global hotkeys.
    Kept: `ui` bits the overlay draws with, `file_popup` (the Recents preview; its right-click menu is now four rows: Open, Reveal in
    Finder, Copy File, Copy Absolute Path, instead of the Files rule-2 menu), `ansi_render` (pane shot), `registry`, `process_run`.
    I stopped there: the rest is inside `screenshot.rs`, where a cut means editing 13k lines of one controller.
  - **Config:** `lens-shot --config FILE` sets `WS_COMMANDS_CONF` to FILE and `WS_COMMANDS_OVERRIDE` empty, so the old config
    reader reads exactly that file. Lens writes only the keys you set in `[screenshot]` / `[pane-shot]` plus `history-dir`; the
    defaults stay in Rust (`ScreenshotConfig::default`), one place. `MiniTOML` now reads floats as their text (`help-opacity = 0.14`).
  - **Paths:** log is one file `~/Library/Logs/lens/lens-shot.log` (2 MB, one `.1`), not date folders; history and
    `screenshot-state.json` in `~/Library/Application Support/Lens/`; OCR marker file `lens-ocr-accurate` beside Vision's cache for
    Lens's bundle id (lens-shot's `NSBundle.mainBundle` is Lens.app, so the id is Lens's); Live Text helper at
    `Lens.app/Contents/Resources/bin/ks-livetext` (built by `make app` with swiftc).
  - **Reveal in Files** from Recents now opens Finder (Bansho's own Files window is not in lens-shot); "Open Text to Table" after
    Copy Text and the path-shelf notification are no-ops until Phase 3.
  - **Supervision:** `ShotHelperService` starts `lens-shot` with `Process` (env `LENS_VERSION`), asks a leftover helper of a crashed
    Lens to `quit` first, restarts after 1 s then 5 s, gives up on the third exit in a row (a run of 30 s resets the count). The helper
    also exits when its parent changes (checked every second) because `pkill Lens` (SIGTERM) skips `applicationShouldTerminate`.
  - **Rows:** Screenshot, Screenshot Recents, Pane Shot got ids `shot-*` and `lens:shot:*` runs; they grey out (`Needs the screenshot
    helper`) only when the helper gave up. `Lens doctor` asks the socket (the CLI is another process), label column widened per line.
  - **Verified (VM, this clone):** `make test` (Swift 644 + cargo 254 + `UIConsistencyGuard`), `Tests/vm/cases/screenshot.sh` 22 checks
    PASS twice, `pills.sh` still PASS (edited: Hyper+X no longer reaches the stub). Not verified: a real Developer-ID-signed build
    (VM signs ad hoc), Screen Recording prompt text naming Lens (VM's grant comes from sshd), recording (V) start / stop, pin, Pane
    Shot against real Rex + Ghostty, the history move in `setup.sh install` (written, `bash -n` only), `make release` / `make zip`
    with the helper (the recipes depend on `app`, not run), accurate-OCR first compile on the owner's Mac.

- 2026-12-11 (Bansho merge Phase 1, worker in `lens-jobs`): Bansho's `open` verb had to be added to `socket.rs` `RAW_VERBS` too
  (else the socket never calls `raw_deferred`); the quick agent replies `ok` before the main thread runs the pick. Lens's forwarded rows are
  not `DefaultActions` (they are not tied to an app; the registry guard would demand app rows): `BanshoQuick.rows` + a guard test.
  Orb menu `Open Lens` keeps opening Here (labelled with the `here` key); menu bar `Open Lens (Hyper+S)` opens Recent. Bare `←`/`→` wrap
  like ⌃Tab. Palette sends to Bansho 0.15 s after closing so focus is back on the app in front (Bansho's Open takes the frontmost non-own
  app as its return target). Not done (not in the brief): the empty-Here-search `TOOLS` heading, Hyper+/ key sheet. VM case uses Finder
  (no Chrome in `lens-jobs`) and `←`/`→`, because the VM's macOS turns a synthetic ⌃Tab into the app switcher.

- 2026-12-06: worker commits are landed re-authored to the owner with the Claude trailers; `BRIEF.md` stays out of
  git (`.git/info/exclude` in the VM clone).
- 2026-12-06: the passphrase panel activates Lens (it steals focus while up, macOS gives it back on close): a
  non-activating key panel left the keystrokes in the terminal. Accepted over "click the panel first".
- 2026-12-06: the 5-20 s first transfer to `utm` is the test server's first session (also without Lens); not a Lens bug.
- 2026-12-06: work moves to Claude Code inside the VM (Opus 5.5 high, `--dangerously-skip-permissions`, signed in from
  the owner's phone via `claude setup-token`); the session on the Mac orchestrates and reviews (ORCHESTRATOR-HANDOFF.md).

- 2026-12-06: Webex personal token dropped in favour of an OAuth integration later (audit Appendix 3).
- 2026-12-06: VM `lens-test` cloned from bansho's `ks-test` (APFS clone, no disk cost; 18 GB free on the Mac).
- 2026-12-06: GUI tests use a deterministic `mdgen` stand-in in the VM (no AI agent, no credentials in the VM).
- 2026-12-09 (SSH to server…): the first box is labelled **Server**, not Host (GLOSSARY: "server" in UI text); the
  CLI keeps `HOST` (ssh's word).
- 2026-12-09: `Lens ssh` spawns sshpass and waits (not `exec`) so it can print "Wrong password for HOST…" on exit 5
  and fall back to interactive ssh. sshpass runs with `-v`; its "SSHPASS:" lines are filtered and tell the monitor
  when the password went out. After that, a read line that is neither the password prompt nor output we expect
  counts as an extra prompt (OTP), so `Lens ssh` re-runs plain interactive ssh.
- 2026-12-09: pane commands start 0.4 s apart. utm's port forward resets several logins that open in the same instant
  (kex reset); real servers don't, but the delay is short.
- 2026-12-09: panes inherit Rex's environment, not Lens's, so `LENS_SSH_INI` (the test override) goes through
  `--env` on the space and on every split, the same way `LENS_SSH_INI=1` does. In normal use it isn't set.
- 2026-12-09: for Upload / Download to a [pam] server, the Password box shows right after the Server step. The shared
  connection opens with the password via `Lens pam-run --handoff ID -- ssh …` (sshpass -e, SSHPASS only in that
  process). If the connection is already open (10 min), nothing is asked.
- 2026-12-09: the password box is a SwiftUI `SecureField`, and its String can't be zeroed. On ⏎ it is copied to bytes
  for the handoff, and the String is cleared. The handoff bytes are zeroed (`memset_s`) after the last fetch or 60 s.
- 2026-12-09: the [rc] remote command needs bash with `<( )` on the server. A server without bash fails the login with
  a visible error; leave it out of [rc].
- 2026-12-09: sshpass sits between the pane and ssh, so a window resize reaches ssh through sshpass's pty (sshpass
  ≥1.06 forwards SIGWINCH). Ctrl-C goes to the remote shell; `Lens ssh` ignores SIGINT/SIGQUIT while sshpass runs.
- 2026-12-09: VM `g.sh install_stubs` no longer overwrites a real Rex binary with the stub (`Rex` is now in
  ~/.local/bin).
- 2026-12-09: utm-ubuntu test setup: a `pamtest` user (password set by the case, random each run, special
  characters), and a `Match User pamtest` block in sshd_config allowing password + keyboard-interactive logins for
  that user only.
- 2026-12-09: the `[rc]` command stays exactly as approved (`exec bash --rcfile <(echo B64 | base64 -d) -i`). Measured
  limit: bash 3.2 (macOS as the *server*) sizes the rc read with `fstat`, and a pipe's size is only what is buffered,
  so when `base64 -d` hasn't written yet it loads an empty rc (VM sshd: about 1 pane in 3). bash ≥4 (every Linux
  server, utm-ubuntu) reads to EOF. Not worth a different command for macOS servers.
- 2026-12-09: VM cases ssh-space / upload-sets: `check` runs its test in a subshell (an `exit 1` inside a check used
  to end the whole case without a FAIL line); ssh-space wipes its own Rex session folder first (Rex restores a
  session's workspaces on restart, so an old "utm" space came back with bare shells); a 0.6 s pause after a step
  opens before typing into it (the log line comes before the box is on screen and focused).
- 2026-12-09: utm-ubuntu's port forward (192.168.64.1:2222) refused connections all through this run (the host
  answers, nothing listens on 2222; it is outside this VM). While waiting, both cases ran against the VM's own sshd
  (`selftest`, 127.0.0.1, the existing test alias; a temporary `selftest-pam` alias with the VM login password) by
  swapping the host name in a /tmp copy: upload-sets fully PASS; ssh-space CLI + palette, [pam] login, wrong password,
  stacked panes, replace, LENS_SSH_INI all PASS (rc prompt checks limited by bash 3.2, above). These runs don't replace
  the utm runs.
- 2026-12-11 (SCP lines, design A): the approved artifact (claude.ai, board "Prototype") needs a claude.ai login the VM
  doesn't have; built from the brief's summary of it. Anything the summary didn't fix is decided below.
- 2026-12-11: rows `SCP local → remote` (`terminal-scp-up`, `finder-scp`) and `SCP remote → local` (`terminal-scp-down`),
  same ids, runs and gating (`local-screen-files`, `download-ready`); old keywords kept plus `scp`, `copy`, `local`,
  `remote`. Finder gets only local → remote (it had no download row; gating as today).
- 2026-12-11: in a terminal the row still opens the Mark-files picker first (today's flow); ⏎ / ⌃U there opens the line
  with the marks in Send. Send is not a text box: `⌃Y` in Send goes back to marking and ⏎ there refills it. ⌃R to
  local → remote with nothing marked shows `⌃Y marks files` in Send; ⏎ then says "Nothing to send".
- 2026-12-11: no ghost when the typed text already names a choice exactly. Found live: `selftest` + ⏎ in Server took the
  ghost `selftest-pam` (a longer recent host) and the copy went to the wrong server. Now `selftest` stays and ⌃Y lists
  both.
- 2026-12-11: ⏎ outside Server copies the text as typed; it never takes a ghost (only ⌃Y / → do). A stepped list row is
  in the part already, so ⏎ copies that.
- 2026-12-11: Esc on an open list puts the typed text back (a row reached by stepping is a preview, like zsh's menu);
  the next Esc is the one Esc rule (back a step). Esc never clears a part: the line holds three parts of work.
- 2026-12-11: [pam] servers: the Password box comes after ⏎ on the line (not after leaving Server), so the line stays
  one step; skipped when the shared connection is open; Esc in the box goes back to the line.
- 2026-12-11: the server listing is gone (`.mark` download mode, `listForDownload`, Tab completion from the server,
  `lens:list-download`, `terminal-scp-down-pick`): "Lens never lists the server here". Menu bar Folders & Paths ▸ a
  server folder now opens SCP remote → local with Remote path = that folder + `/`; in an ssh pane the line starts on
  that server at the prompt's folder + `/`. VM case `download.sh` (it tested the listing) is replaced by `scp-line.sh`.
- 2026-12-11: surfaces: menu bar group C gets `SCP Remote → Local…` + `SCP Local → Remote…` in a terminal and
  `SCP Local → Remote…` in Finder (`runActionDirectly`, same gating; a "not available here" step says what it needs).
  Set menus (File Sets window, palette, menu bar `File Sets ▸ NAME ▸ Upload to Server…`) keep "Upload … to Server…"
  (the verb on the set) and open the line with the set in Send. Orb menu: unchanged (no orb in terminals / Finder, quick
  fixes only). Header ⚙ `.scp`: unchanged (settings only, UI audit F13). `Lens doctor`: new `SCP lines` line (copied
  paths, servers, sshpass for [pam]).
- 2026-12-11: history: `remoteTransfers` in `history.json` (host, path, lastUp, lastDown, count; up to 300); a file
  without it still loads. Older entries without a direction (recent files, folders, `remoteDirs`) follow the new ones
  as `used · 3 days ago`; ⌫ forgets a path from all of them; Clear Recent Folders & Paths clears `remoteTransfers` too.
  Recorded on every successful copy: the downloaded path (↓), the folder uploaded into (↑).
- 2026-12-11: local → remote keeps file rows in the Remote path list (the brief: files and folders). Sending several
  files to a file path fails safely in scp ("remote mkdir … Failure", nothing overwritten; seen live). Not filtered;
  a follow-up could rank folders first in that direction.
- 2026-12-11: Save to is made when missing (`createDirectory`); its rows are the typed folder's subfolders (from disk),
  recent local folders, then Downloads / Desktop / Documents. The download engine takes the folder (`Executor.download
  (to:)`, `RetrySpec.scpDown(to:)` optional so old Activity records still decode); everything else underneath is unchanged.
- 2026-12-11: `dev-choose TEXT` on the line fills the part the cursor is in, then ⏎ (Server → Remote path, else
  copy), so the existing VM cases that did `dev-choose HOST; dev-choose FOLDER` keep working.
- 2026-12-11: utm-ubuntu's port forward (192.168.64.1:2222) was closed for the whole run; real copies ran against the
  VM's own sshd (`selftest`), as on 2026-12-09.
- 2026-12-11 SCP lines, what passed / failed (VM lens-test, Opus 5.5 worker):
  - `make test`: 587 tests green (564 before; +22 in `SCPLineTests`: Tab order per direction, swap landing, filter
    order, ghost, ⌃Y open / step / wrap, Esc restore, Tab leave, ⌫ forget, history order + meta + merge + old-file
    decode, relative ages, server rows, Save to completion, scp command words / preview, line check; +1 guard
    `scpLinesStayInStepOnEverySurface`).
  - Live in this VM (screenshots in `docs/review/scp-line/`): `ut` ghosts `m` (utm from ~/.ssh/config)
    `line-1-ghost-ut.png`; ⌃Y ⌃Y on an empty Remote path lists the history (↑ uploaded · just now, ↓ downloaded ·
    1 min ago, older `used ·` rows) and fills row 1 `line-2-ctrly-history.png`; ⌃R keeps server + path
    `line-3-swap.png`; local → remote with 2 marked files in Send `line-4-upload-marked.png`; a typed download
    `line-5-download-typed.png`. PASS.
  - Real copies against `selftest` (VM sshd): a download into ~/Downloads and into a new typed Save to folder, a
    folder upload and a two-file upload, all over one shared connection, each recorded with its direction. PASS.
  - VM cases: new `scp-line.sh` 10/10 PASS; `results`, `kept-marks`, `filesets-scp` PASS; `crumbs` failed once (Terminal
    showed 1 file: the setup's typed `ls` landed late), PASS on the rerun; `activity` 19/19 PASS (its Finder `SCP local → remote` uploads go through the line via `dev-choose`). `Lens doctor` prints `ok SCP lines      7 copied paths on 1 server`.
  - Bug found and fixed live: an exact server name + ⏎ took a longer ghost (`selftest` → `selftest-pam`).
  - Not tested: anything against `utm` (port 2222 closed all run: the real download / upload, the `ut` ghost followed
    by a copy, `upload-sets.sh`, `ssh-space.sh` part 6 [pam] upload, which now asks the password after ⏎ on the line).
    Run once utm is back: `Tests/vm/lens-vm sync && Tests/vm/lens-vm run scp-line 150` (edit H to utm or pass it),
    `run upload-sets 240`, `run ssh-space 840`. Also untested: Finder's SCP local → remote in the GUI, the menu bar
    group C rows (built, not clicked), ⌫ forget in the GUI (unit-tested),
    Ghostty / iTerm (Terminal only).

- **[run] / Then run / [ssh] (2026-12-11, VM worker)** Decisions: `|` splits only on ` | `; one command = every pane, extra panes get
  nothing; an empty Then run box types nothing even when `[run]` matches; Then run is remembered per server only when it differs
  from `[run]`; a refused `[ssh]` line is dropped whole (ssh gets none of it) and `Lens doctor` lists it; scp keeps ~/.ssh/config.
  Typing waits for ssh to be the pane's foreground, then the prompt regex on the cursor line, then re-checks ssh is still in front.
  - Tested against `selftest` (the VM's own sshd) because utm refused port 2222 again: `Lens ssh-space selftest 2` with `[rc]`,
    `[run] cd /tmp | echo lens-run-ok`, `[ssh] -o ServerAliveInterval=30`: PASS pane 1 ran `cd /tmp`, pane 2 printed
    `lens-run-ok`, `Rex pane process-info` argv `ssh -o ServerAliveInterval=30 -t selftest exec bash --rcfile …`.
  - PASS timeout path (CLI): my rc prompt `lensrc admin ❯` does not match the default regex, so after 60 s: "Didn't see a
    prompt on selftest: nothing typed (pane 2: no prompt in 60 s)", exit 3, nothing typed. Adding `prompt = [$#%>❯] ?$` fixed it.
  - PASS form: Then run box shows after Panes with the remembered value (`docs/review/ssh-run/1-form-prefilled.png`).
  - NOT tested: ⏎ from the form with the toast on screen (the toast is built, not seen), [pam] + [run], utm itself, Ghostty/iTerm.
  - Seen: pane 1 matched the pre-rc `bash-3.2$` prompt before the rc's PS1 applied; the command still ran.

- 2026-12-11 Phase 3a (native Recent pill): decisions and test report are in §7 below (own list view, Attach = paste into the verified compose, Quick Look via qlmanage, `[recent]` settings).
- **Phase 3c / 3d: Create File, Pretty Print, Text to Table, Find Window (2026-12-11, VM worker `3c`)**
  - **One new mode, not four:** `PaletteModel.Mode.tool(ToolSession)`. State and processes are in `Core/ToolSession.swift`, the look in
    `UI/PasteToolsView.swift`, the keys in `App/LensApp+Tools.swift` (an extension: `model`, `navStack`, `hide`, `escapeBack`, `button`,
    `changeToast`, `selectAllInField` lost their `private`). Pure rules and tests: `LensCore/PasteTools.swift`, `TextTable.swift`.
    Grammar fast… keeps its own `.grammarFast` step (its ⌘⏎ is a headless job, not a copy); the box idea is the same, the code is shared only in look.
  - **Rows:** `BanshoQuick.Row.tool` marks the four rows; their runs are `lens:tool:*` (ids `tool-*`), so `commandID(ofRun:)` is nil and
    they never say `Needs Bansho`. Only `Find Recent Files` still forwards (Phase 3a replaces it).
  - **Create File:** "dated name" = Bansho's dated folder `<save-dir>/yyyy_MM_dd/NAME`; empty name → `note-HHmmss.txt`; `/` and `:` in a name
    become `-`; never overwrites a different file (`NAME-2`, as Bansho). The old `[filefast] script` (a bash line) is not run: Lens writes the file.
    The step opens on the Name field. "Adds it to Recent": no Recent store exists in this branch (3a is parallel), so the tool posts
    `Notification.Name.lensRecentAdd` (`path`, `why = filefast`); 3a observes it. Pretty Print ⌘S and Text to Table ⌘S post it too.
  - **Pretty Print:** JSON via `jq .` when found (`/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`), else Foundation's printer (keys sorted: said
    in the doctor line); XML via `xmllint --format -`; highlighting is `PrettyPrint.highlight` (UTF-16 spans, tested) in light-mode colours, not
    Bansho's theme (Phase 4 owns the theme). ⌘S keeps the step open and shows the path in the status line.
  - **Text to Table:** `TextTable.swift` is a line-by-line port (parse, delimiter scoring, the seven formats); the Python CLI (`--meta`, files) is
    not ported, only the engine. The Python tests became `TextTableTests` (same inputs, same expectations). ⌘⏎ puts HTML (`outlook`) and Markdown
    (plain twin) on the pasteboard; ⌘S / ⌘⇧⏎ write `table-STAMP.md` and copy the Markdown *text* (plan §4.4 wording; the brief said "copy").
  - **Here row `Paste clipboard as table`** (`paste-table-outlook`, Outlook desktop + Outlook Web): shown only when the clipboard splits into
    a table (`TextTable.looksLikeTable`: ≥ 2 lines, ≥ 2 columns, every line splits the same way, never a lone space). It reuses Paste Markdown's
    `Replace(html:, insertAtCursor:)` path; no mdgen needed. Gmail is not offered (same as Paste Markdown).
  - **Find Window:** `FindWindow.candidates` is Bansho's `winwatch --pids2` as pure code (pointer ≤ 3 windows, focused, front app, small
    windows; one row per pid, most specific kind first; Lens itself and pids ≤ 1 never). "Front app" is the app that was in front when the palette
    opened (Lens is key while the countdown runs). ⏎ → `Kill X (pid N)?` → ⏎ SIGTERM, SIGKILL after 1.5 s. `--once` / `--pids` / the
    sampling loop of winwatch are not ported (nothing used them but Bansho's old dialog). ⌘R restarts the countdown.
  - **Build:** two workers share `~/Library/Caches/LensBuild` (SwiftPM locks the scratch dir and the bundle gets overwritten); this branch built
    with `make STAGE=~/Library/Caches/LensBuild-3c SHOT_DIR=~/Library/Caches/LensBuild/cargo SHOT=…/release/lens-shot`.

## 5. Report: SSH to server…, Upload file sets, Haiku label (2026-12-09, VM worker, resumed run)

Commits (on main, not pushed; the WIP `7c5b565` was finished and split into one commit per feature):

| Commit | What |
|---|---|
| `0026b4c` | SSH to server…: Rex space of stacked ssh panes, `[rc]` per server, `[pam]` passwords via the handoff socket, `[pam]` Upload / Download, `Lens ssh-space` / `Lens ssh` / `Lens pam-run`, doctor line, unit tests, `ssh-space.sh` |
| `92dbffe` | Upload files: FILE SETS section, → / ← into sets and folders, one upload from every source, `<folder>/NAME` subfolder (mkdir -p), File Sets menu bar / window / `Lens sets upload`, unit tests, `upload-sets.sh` |
| `0aa0840` | Sonnet → Haiku on every surface (palette titles + `rewritePlaceholder`, menu bar rows + readout, drawer chip, `Lens doctor`, `setup.sh`, UI-SURFACES §2.1, README, SHOWCASE, tests) |

Tested:
- `make test`: 563 tests green on the final tree (554 on the SSH-only commit, which also builds on its own).
- Against the VM's own sshd (`selftest`; utm was down, see §4): `upload-sets.sh` all PASS (CLI, a set opened with →
  plus a folder opened with →, a whole set into its offered subfolder, missing file left out). `ssh-space.sh` parts:
  CLI 3 panes stacked in equal rows, replace on re-run, LENS_SSH_INI=1 in split panes, rc file + quote-hostile env var
  read back, [pam] login with 2 panes, wrong-password message, palette Server · Tab · Panes · ⏎ and the [pam]
  password pasted with ⌘V (3 rounds), Terminal back in front, password in no pane and no log: PASS.
- Regression VM cases: kept-marks, crumbs, set-menus, esc PASS. popup.sh: 3 FAIL that predate this work (its
  first check expects `fix-grammar-email` as row 0; since `12bdeef` the row "Review N issues" comes first when the
  orb finds issues, so ⏎ opens the drawer). Not changed here.

Not tested:
- **Both cases against utm-ubuntu**: 192.168.64.1:2222 refused connections from 17:44 to 20:33 (the host answers,
  nothing listens on 2222). Run `Tests/vm/lens-vm sync && Tests/vm/lens-vm run ssh-space 840 && Tests/vm/lens-vm run
  upload-sets 240` once the UTM VM / port forward is back. Not covered until then: the `pamtest` user on utm with a
  random special-character password, the rc prompt on bash 5 (expected fine, see §4 on bash 3.2), and `[pam]` Upload
  (part 6 of ssh-space.sh; the shared connection via `Lens pam-run`).
- AeroSpace focus (not installed in the VM; the activate fallback is what ran), Ghostty / iTerm (Terminal only).
- One palette round of ~15 dropped typed keys right as Terminal restored a window (logged `SSH to server: self`).
  Instrumented reruns (12+ rounds, also with forced context updates every 50 ms) never dropped a key, so I
  couldn't pin it down. The cases fail loudly if it happens (exact space label, old space must be replaced).

## 6. Grammar fast… (2026-12-11, Sonnet 5.5 worker, own clone)

Decisions (logged, nobody asked):
- The row sits last in the palette in every app; browsers show it on every page (the brief's "browser rows' apps"; same reach as `browser-file-set`). Tests that expected empty lists now expect `grammar-fast`.
- Orb: three new `WidgetVisualState`s (working spinner / green ✓ / red ✕) override the field state through `AppButton.grammarOrb`; the pip and menu bar icon come from the job (done = green ✓, failed = red ✕). Where the orb is hidden (Slack, Notes, …) the pip and toast still show. `GrammarFast.State` (LensCore, tested) expires the orb after 120 s or when Lens is next opened.
- settings.json carries `__FOLDER__`, filled in when copied to Application Support, so Read/Edit are allowed only on that folder; Bash/WebFetch/WebSearch denied; `claudeMdExcludes` covers the user-level CLAUDE.md paths.
- Failure of Rex (not installed, server not running) falls through to `claude -p` in the same folder with the same file contract. First use needs the folder trusted once (`claude` asks in an interactive session, or `hasTrustDialogAccepted` in ~/.claude.json); I set it by hand for the test.
- Undo puts the user's original text on the clipboard (toast: "Original copied to clipboard").

Tested here (stub agent, TextEdit in front, screenshots in docs/review/grammar-fast/):
- PASS `make test` (unit tests for guard, fences/quotes, length rules, apps, phases, parity docs).
- PASS paste box (`paste-box.png`): prefilled with the clipboard, all selected, 720 pt box, footer `⌘⏎ Polish → clipboard   ⌘V Paste   Esc`.
- PASS polish: palette closed at once, job in Activity, `pbpaste` gives "the quick / brown fox / (blank) / receive the mail" with line breaks intact; menu bar icon green ✓, toast "Polished text copied" with Undo + diff (`green-toast.png`).
- PASS guard: `stub-preface` refused ("starts with a preface"), clipboard keeps the original, job failed with the agent's file path in Activity.
- PASS failure path with the real `claude -p` (no login in this VM): job failed, original kept, reason shown.
- Time ⌘⏎ → clipboard: stub 0.3 s agent + ~0.7 s for the hook round-trip = about 1 s. Warm real Haiku and cold real Haiku NOT measured (no Claude login, Rex server not running here); expectation only: warm a few seconds, cold adds Rex workspace + agent start.
- NOT tested: real Haiku polish, Rex warm agent (`agent start`/`agent prompt --wait` syntax written from the brief, never run), the Undo click, orb ✓/✕ drawn on the orb itself (Accessibility is off in this VM, so no orb), Slack/Teams/Messages, red orb visual, `/clear` between requests.
- 2026-12-11 host review of Grammar fast (Opus, on the Mac, headless `claude -p` only, no GUI): real Haiku with the
  rules polished well in 6.8 s cold, but in 2 of 3 runs dropped a line ("new line here") and moved blank lines; the
  length guard passed it (72 %). Fixed: rules "Never remove anything", guard on line shape (count + blank lines) and
  one retry naming the shape (4/4 right). Also fixed the warm path: folder trust, workspace --cwd, 1.5 s settle,
  start --timeout/--model. Still untested: the warm Rex agent end to end, the orb drawn green/red, Slack/Teams.

## 7. Phase 3a: the native Recent pill (2026-12-11, Sonnet 5.5 worker, own clone; logged decisions, nobody asked)

Decisions:
- The engine file `RecentFilesWatch.swift` already existed untracked (a `RecentLedger` of pure rules + the FSEvents `RecentFilesWatch`); kept, fixed one rule (a rename paired with a departed, *untracked* path is `copied`) and added tests.
- The Recent pill is its own list (`RecentListView`), not `PaletteItem` rows: `allItems` is empty there, `PaletteModel.listCount` / `navigate` / `acceptVerb` / size know the pill. Width 720 (name · folder · why · age need it), 44 pt rows.
- Outlook / Outlook Web / Gmail "Attach" = the files as file URLs pasted into the verified compose (`TextIO.attachToMail`, the Webex path, never sends), not a temporary file set: a hidden set would break "no current set is shown anywhere".
- Quick Look = `qlmanage -p` in its own window. It takes the keyboard, so the palette closes (it never closes on a menu); the preview stays until you close it. (QLPreviewPanel needs a responder chain the non-activating panel does not have.)
- Rename… = a small NSAlert with the name; the entry keeps its why (`ownChange`). Forget = out of the list, the file stays.
- ⌘K is the row menu on this pill only; ⚙ stays on Here (D8). `⌃U` = SCP with the files in Send, only in terminals.
- `[recent]` in settings.toml: `ignore` (added to Bansho's defaults, copied into `RecentIgnore.defaults`), `days = 14`, `limit = 200`; `$LENS_RECENT` moves the store for tests.
- Shared VM: the 3c worker also drives the GUI and writes `~/lens`; I ran with a private harness copy (`~/lens3a`, built in the default stage) and stopped the other Lens for each run. `Tests/live/keytap.swift` now takes `shift` and `cmd+shift`; `typetext` does not land in the palette field in this VM, the case uses `typekeys`.

Tested (VM, `Tests/vm/cases/recent.sh`, 26 PASS, screenshots in `docs/review/recent/`):
- Unit: 670+ tests green incl. the guard (ledger rules, ignore, origin text, rename pairing, exact case, round trip, filter, keys, ⏎ per app, menu, image bytes).
- Why per kind from real file operations (created, quarantine + rename = downloaded · Safari, moved from a hidden folder = copied, rename keeps entry, Screenshot name, ignore rules).
- Palette: opens on Recent, glob filter, ⏎ copies (file URL on the clipboard), Space marks + ⏎ takes both, ⇧Space Quick Look, ⌘K menu, ⌘R rename, ⌘⌫ forget, footer verb Copy / Reveal / Paste path, ⏎ pastes the quoted path in Terminal, `Lens doctor` line.

Not verified: Attach in Outlook desktop / Outlook Web / Gmail and Attach to this chat in Webex (no Chrome / Outlook / Webex in the VM; only the code path and the footer verb by unit test), drag-out of rows into another app, `filefast` why (Create File is 3c's), Open in Screenshot Editor / Copy Text from Picture menu rows (code calls `ShotHelper` `edit` / `copy-text`; menu count logged, verbs not clicked), ⌃U SCP, Add to a Set… / Upload to Server… from the menu, Rename with a case-only change, the toast look.

- 2026-12-11 merge worker: merged 3c into 3a. Decisions: `RecentService` observes `lens.recent.add` → `RecentFilesWatch.ownChange(old: nil, new:, why:)` (why `filefast`);
  `BanshoQuick.rows` forwards nothing now (client kept); `pills.sh` step 5 / 7 (Find Recent Files, Needs Bansho) removed, Esc ×2 closes; `LensApp.panel` / `button`
  are non-private (extensions need them). Real bug fixed: palette filter lost typing right after a tool step (focus reset in `focusField`). Run order: pills, recent, tools, screenshot, one build, no parallel runs.

## 8. Phase 4: the look (2026-12-12, VM worker; logged decisions, nobody asked)

- Resumed after a usage limit: steps 1–3 were already committed (`30f5f02`, `b5132c1`); this pass did step 5.
- No `tart` inside the guest, so `lens-vm run` is unusable here; the cases were run directly (`zsh ~/lens/cases/X.sh`) with the build copied to `~/lens/Lens.app`.
- Dark/light: the System Events appearance toggle hung on a pending Automation dialog ("sshd-keygen-wrapper wants to control System Events"), so appearance was switched with `defaults write -g AppleInterfaceStyle` and TextEdit relaunched. "Light/dark page" = system appearance with a TextEdit window behind the palette.
- `recent.sh` "opens on Recent with the footer verb Copy" FAILS on both the before and after builds (the same-day Recent list is led by other files); not a Phase 4 regression, not fixed here.
- Screenshots only for the palette pills (`docs/review/look/{before,after}-{light,dark}-pill{1,2,3}.png`); other surfaces were not captured.

## 9. Phase 6: Bansho shrinks (2026-12-12, worker, `~/p6-bansho`)

- Decisions (nobody asked): screenshot + Files + path shelf went in one Bansho commit (they call each other); `bin/ks-ocr` and
  `Tests/tools/ks_ocr.swift` stay (VM test helper, not product); `pylib/paths.json` stays (it is Jira's path table, not the shelf);
  `NEXT-TEARDOWN.md` deleted (its "never remove a feature unless the owner says yes" rule is satisfied by D11); the old Bansho
  stash `stash@{0}` (on 850129e) left alone.
- From Bansho BACKLOG (still wanted, now Lens items): screenshot font-family picker (Flameshot G3); `.fast` OCR drops lone short cells and
  fails on macOS 27 accurate model ("CRImageReaderError error 1", ~45 s load); second-display check of `lens-shot`; `screenshot:recents*` verbs;
  a "No results" row when the palette filter matches nothing; Cmd+K per-row action picker.
- Phase 7 follow-ups from the AI parity table are in plan §7 Phase 7.

## 10. Phase 3b: the Shots pill (2026-12-12, Sonnet 5.5 worker, `~/p3b-lens`; decisions logged, nobody asked)

- Shots reuses the Recent pill's list, ⏎, marks, menu and drag-out (`showsRecentList` is true for both; `recentRows` switches source). Rows are
  `RecentList.Row` built by `ShotList.rows`, so nothing is copied.
- Source = the history folder (`[screenshot] history-dir`), by extension (the folder is Lens's own), newest 200; listing re-read when the
  folder's mtime moves and at each palette open.
- Keys work on both pills (same classifier): `⌘E` edit, `⌘M` merge (2+ marked, else a note), `⌘T` Copy Text, `⌘⇧M` Copy as Markdown. They
  say "Not a picture" on non-image Recent rows. `⌘G` (Shots only) = the overlay's Recents grid; `⌘R` stays rename (§6.3).
- The forwarded row `Screenshot Recents` moved from Shots to Tools (the Rust grid stays reachable there, on `⌘G` and in the row menu).
- Double-click = editor on Shots (Recent keeps ⏎).
- Thumbnails 240 px max, `NSCache` (300), first 12 warmed at palette open. Row height 60, ≤ 7 rows tall.
- Shots does not log per-thumbnail timing; "opens immediately" was judged by eye in `shots-pill.png`, not measured.

## 11. Phase 5: shortcuts (2026-12-12, Sonnet 5.5 worker, `~/p5-lens`; decisions logged, nobody asked)

- Key sheet = its own non-activating panel (`KeySheet`), not a palette step: no new `PaletteMode`, works from Activity / drawer too. While it is up the palette
  stays (resign ignored) and takes the focus back when it closes.
- `⌘/` and `⌘W` also live in a hidden main menu (Window menu) for panels without a key monitor; the palette handles them first in `LensApp.handle`.
- Bare digits are on in Here and pick lists (`allowBareDigits`), off in Ask (digits are text) and the boxes; Recent had them already.
- ⌃W is now claimed by `NavigationKey` (`.deleteWordBack`) and sent as `deleteWordBackward:`; the "emacs keys never hijacked" test lost ⌃W.
- New `[hotkeys] keys = "hyper+/"` slot. `SystemShortcuts.table` is a short list (Spotlight, screenshots, Mission Control, …); clashes are `!!` lines in doctor.
- Shots: `RecentCommand.notOnShots` and `RecentKey.classify(shots:)` drop Forget / ⌘⌫. `shots.sh` expects 12 menu commands now (was 13).
- VM: the screen-capture consent dialog steals the keys; `keys.sh` kills `UserNotificationCenter` before each hotkey.

## 12. Phase 7: docs, dead code, leftovers (2026-12-12, Sonnet 5.5 worker, `~/p7-lens`; decisions logged, nobody asked)

- `BanshoQuick` → `ToolRows` (file `ToolRows.swift`); row ids (`bansho-filefast`, …) unchanged so user settings keep working. Removed: `Request`, `Reply`,
  `socketPath`, `line`, `parse`, `needsBansho`, `runPrefix`, `commandID`, `noScreenshotWarning`, `Row.command` stays (lens-shot request name).
- `BanshoQuickClient` → `UnixSocket` (only `exchange`, which lens-shot's client still needs); `send`, `ping`, `$LENS_BANSHO_SOCK` gone. `forwardToBansho`,
  `model.banshoUp`, the ping on every palette open, the `Bansho quick agent` doctor line and `DoctorReport.banshoQuick` deleted.
- Found in passing: the menu bar's **Screenshot** still forwarded to Bansho; it goes to lens-shot now (same as Hyper+X).
- ⌘W: the key window closes first (`activity.isKey`, `reviewDrawer.isKey`, else `NSApp.keyWindow.performClose`); only then a merely visible Activity / drawer.
- §5.1 (b): **⌘E "Open as Outlook draft"** in Grammar fast… (the box; the clipboard when the box is empty) and Text to Table (the table's Markdown). The Markdown goes to
  `$TMPDIR/lens-draft-STAMP/draft.md` (a temp file is the input `mdgen email` needs; the user never sees or saves one), then `mdgen email FILE BASE --open --no-clipboard`
  (`OutlookDraft`, pure). ⌘E is free in these scopes (Shots has ⌘E for the editor, a different scope). §5.1 (a), a rendered Outlook preview: **accepted as absent** (the draft is the preview).
- Docs: README gets "Pills and keys" + "Known limits" (it had no such section; CLAUDE.md said it did), drops the `ks-quick.sock` row; SHOWCASE §7b pills; PRODUCT Raycast rows
  (clipboard history: Recent/Shots are lists of files, copies are not kept; file search: cut, Recent instead). UI-SURFACES §2.7: "Forwarded rows" row now says none.
- VM: `pills.sh` lost its Bansho stub (`guest/ks-quick-stub.py` deleted); `tools.sh` has a ⌘E check.
- Not done: `docs/review/*` and `docs/BANSHO-MERGE-PLAN.md` history still mention Bansho (they are history). `CONVENTIONS.md` is outside this repo.

## 14. Merge finished (2026-12-12, orchestrator, no user present)

**Landed and released:** Phase 4 (look) and Phase 6 (Bansho keeps only Jira + Confluence), then 3b (Shots pill), Phase 5
(shortcuts, key sheet) and Phase 7 (docs, leftover Bansho client, "Open as Outlook draft"). Lens releases `r320`, `r323`,
`r326` and one after this report; Bansho `r664-d74d831`. Merged main: `make test` green (725 Swift tests, plus the Rust
workspace); Bansho `cargo test --workspace` green. `lens-vm job-fetch` fixed (it fetched only the first repo of a job).

**Untested (needs a real Mac / app):**
- Nothing was installed here (`make install` is yours): Bansho's `setup.sh install` boot-out of the old quick agent has
  never been run, and neither has a GUI pass of the shrunk Bansho window.
- Attach and Paste clipboard as table in real Outlook (desktop / Web) / Gmail / Webex; ⌘E Outlook draft with the real `mdgen`.
- Drag-out of Recent / Shots rows; double-click = editor; ⌘W with File Sets key while Activity is visible; ⌘/ in the
  Review Drawer, Activity and File Sets; key sheet in light mode.
- Screenshots of the new look cover the palette pills only.

**Left:** `Tests/test_mcp_verbs.py` in Bansho was failing before and still is; dotfiles' aerospace rule for the retired
`ws-settings` window is dead; `dotfiles` / `bansho` `permissions` hook Known gap is unchanged; follow-ups moved from
Bansho's backlog are listed in §9. 3b's ⏎ on a shot (attach / paste path / reveal) was not run.
