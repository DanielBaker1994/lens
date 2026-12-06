# Lens: Workflow Friction Audit (2026-12-05, overnight)

```bash
open docs/review/lens-button-concept.svg      # the Liquid-Glass button concept referred to in D4 / E8
```

Scope: everything on `main` up to `7b36430` (Lens 1.0.25 build in `~/Library/Caches/LensBuild`). No code was changed.
Every claim is tagged **verified** (code reference, or a live test with how it was run) or **hypothesis** (reasoned,
not proven here). "Actions" = key presses, clicks, or picks the user makes; typing a value counts as one action plus
the typing.

The question for every feature: does this make the computer feel more seamless, or is it one more thing to drive?

## Summary

Lens's safety engineering is good. It never pasted over the quoted thread in any test, it fails safe to the
clipboard, and it logs every step. The **product** problems are elsewhere:

1. **The fastest jobs are slow, and the grammar fix restyles the email.** Fixing 9 typos in a 378-character reply
   took **9.1 s** (7.1 s agent + 2.0 s HTML). The pasted text came back in a different font, a narrower column and
   with the signature split into two paragraphs (**verified**, live). A grammar fix should be instant and leave
   nothing changed except the words.
2. **Lens knows the app but not the task.** In Webex it asks which chat you mean while that chat is on screen. In
   Ghostty it asks which server while you are `ssh`'d into it, and which folder while that folder is in the title bar.
   It cannot see the file name under the mouse in a full-screen Ghostty at all (**verified**).
3. **The terminal scp flows lose to the terminal.** For a terminal user, typing `scp f host:dir` with Tab completion
   beats "hover an absolute path, open Lens, pick a row, type the host, type the folder from memory". Lens only wins
   where it can infer the host and folder. That is not built yet, and there is no folder memory at all.
4. **scp to the user's real hosts is broken** (**verified** 2026-12-06: `Lens run scp-down --pick pihole` failed in
   0.4 s with "incorrect passphrase supplied to decrypt private key"). Lens runs scp with no terminal and no
   `SSH_ASKPASS`, and the Proxmox hosts use passphrase-protected FIDO2 keys that the agent does not hold. The only
   host it was tested on is the UTM VM, whose key has no passphrase. Transfers are also killed at 90 s.
5. **Webex runs on a 12-hour personal token.** That means a daily trip to developer.webex.com before the flagship
   Webex rows work. Attaching a file *inside* Webex needs that token too, although pasting into the open chat needs
   no API at all. **Decision (Appendix 3):** the rotation is not a real constraint. A Webex Integration (OAuth)
   refreshes itself for about 90 days at a time. Drop the personal token.
6. **Popup and button.** The popup is a fixed 680×440 box centred on the screen: it covers the draft it is fixing
   and is two-thirds empty with three rows. The button sits in the bottom-right corner, with an × that is always
   visible and a 0.6 s polling loop behind it.

---

## A. Implementation justification

Format per change: **Problem** · **Friction removed** · **Why this way / alternatives** · **Assumptions** ·
**New friction** · **Simplest?** · **Convenience-driven?**

### A1. Context capture + rows declared in TOML (`ContextCapture.capture`, `ActionMatcher.items`, `DefaultActions.toml`)
- **Problem:** show only what fits the app, field, selection or hovered item.
- **Friction removed:** no menus to navigate. Over a compose body, hotkey then ⏎ runs Fix grammar (2 actions).
- **Why / alternatives:** one AX snapshot before the popup activates (`LensApp.toggle`, `ContextCapture.swift:13`),
  plus a declarative matcher (`Actions.swift:201`). The alternative was hard-coded per-app Swift. TOML lets the user
  override rows and add prompt rows (`Actions.swift:140`).
- **Assumptions:** that app + field role + regex entities are enough to infer intent. **Partly false:** see B2/B3
  (current chat, ssh host, cwd, relative file names are all missing from `AppContext`, `Context.swift:4-38`).
- **New friction:** web and desktop rows are duplicated: 5 pairs that differ only in `apps`/`url`
  (`DefaultActions.swift:84-200`, **verified**). Scoring is coarse: most rows score the same, so the order is just the
  file order. Paste Markdown is 4th on a reply even when the clipboard holds Markdown (**verified**:
  `Actions.swift:215-254`; every compose row scores 10).
- **Simplest?** The matcher is simple enough. The TOML schema now has 25 keys (`Actions.swift:28-71`), many used by a
  single row (`instant_unless_reply`, `clipboard_markdown`, `reply_context`, `path_scope`, `file_ext`). That is
  configuration surface the user never edits.
- **Convenience-driven:** the TOML-first design (a Raycast idea) was built for extensibility the user hasn't asked
  for. The user's own settings file holds three keys and no actions (**verified**: `~/external/lens/settings.toml`).

### A2. "Your part only" split + guarded paste (`EmailSplit.split`, `Executor.prePasteCheck`, `LensApp.accept`, `ContextCapture.selectWeb`)
- **Problem:** never touch the quoted thread or another field.
- **Friction removed:** the user can trust a rewrite in a reply without checking the thread afterwards.
- **Why / alternatives:** regex reply headers, then select by range, falling back to Chrome text markers found by
  first and last words, a read-back check, and abort to clipboard on any doubt (`LensApp.swift:456-510`). The
  alternative was to edit the DOM through JS injection, which Chrome blocks without an extension. The chosen path is
  reasonable.
- **Assumptions:** that the user's part is everything above the reply header. **Not quite:** the signature is in
  "your part", so the agent rewrites it and the HTML step restyles it (**verified** live: `Best,⏎Daniel` came back as
  two paragraphs). Plain-text AXValue input also drops any rich content in your part: links with display text, bold,
  @mentions, inline images. **Hypothesis**, since the fixture has no rich content in the user's part.
- **New friction:** none for the user. This is the strongest part of the build.
- **Verified:** live on the Outlook Web copy: reply split 378/1036 chars; the paste selected "your message only" via
  web text markers; the quoted thread was intact (screenshots `pasted.png`; log `select: character range refused;
  web text markers selected`, `paste: done`).

### A3. The agent pipeline: `mdgen polish` (herdr "email" agent) + `mdgen email` HTML
- **Problem:** good rewrites in the user's voice, Outlook-friendly output, reusing an existing pipeline.
- **Friction removed:** no copy → chat → paste round trip, which saves about 6 actions and 2 app switches.
- **Why / alternatives:** the chain is Lens → bash → `mdgen polish` (Python) → `herdr agent prompt` → a Claude Code
  **TUI** session in a herdr pane, using Read and Edit tools → mdgen scrapes the pane for the reply → Lens reads the
  file (**verified**: `mdgen.py:922-1000`, `DefaultActions.swift:17-22`). Then a second process: pandoc + node + a
  warm Chrome worker for HTML (`mdgen.py:295-381`). Alternatives not taken: a direct Messages API call (text in, text
  out, streamable), `claude -p` headless, or the on-device spell checker for spelling.
- **Assumptions:** that 6–9 s is acceptable for "fast grammar". **Not justified:** measured **9.1 s** for 378 chars
  (**verified**, `lens.log` 23:25:47 → 23:25:56). Another assumption is that herdr is running with a healthy agent on
  the work Mac; mdgen's own error text says "If claude is stuck there: prefix+a → email, ctrl+c twice" (`mdgen.py:946`).
- **New friction:** a 9 s spinner, and the agent's chatty note fills three lines of the preview (screenshot
  `preview2.png`). Most important: `mdgen email` wraps the output in a 720 px table with Helvetica Neue 16 px
  (**verified**: `~/Library/Caches/lens/html/fix-grammar-email.email.html`, `targets/email.css:8`). The fixed part of
  the email no longer matches Outlook's Aptos 12 compose font or the rest of the body (**verified**, `pasted.png`: the
  paragraphs wrap at about 60 % width, with extra top spacing). The field grew 1415 → 1419 chars from the added
  paragraph breaks (**verified**, `lens.log`).
- **Simplest?** No. It reuses the pipeline that was already there instead of picking the one with the best latency.
- **Convenience-driven: yes.** It was the pipeline at hand.

### A4. Instant grammar on fresh drafts, preview on replies (`instant_unless_reply`, `LensApp.swift:408`)
- **Problem:** fewer confirmations.
- **Friction removed:** 1 action (⏎ on the preview) for fresh drafts.
- **Assumption:** the 9 s wait is fine if the confirmation goes away. Instead it moves the cost into waiting: the user
  stares at a spinner over their own draft, then a paste lands 9 s later. A typo-only fix could be instant and on-device.
- **New friction:** none added. The deeper problem is A3.

### A5. Rewrite as… (Polish folded in; `ask_optional`)
- **Friction removed:** one row instead of two. ⏎ on an empty field means polish.
- **Actions:** hotkey, ↓, ⏎, (type), ⏎, read, ⏎ = 6 actions + typing + 9 s.
- **Assumption:** the user remembers that an empty ⏎ means polish. The placeholder says so
  (`DefaultActions.swift:21`). That is fine.
- **Missed:** the instructions the user types ("shorter", "decline politely") are not remembered. The same 3–4
  instructions will be retyped forever (**verified**: no history in `LensApp`/`PaletteModel`).

### A6. Draft reply from my notes (`reply_context`, `ReplyPrompt`)
- **Friction removed:** writing a full reply from bullet notes. This is the biggest time saving in Lens: minutes,
  not clicks.
- **Assumptions:** the thread is safe to send to the agent. It contains other people's mail. That is a corporate
  data-handling question (F1).
- **New friction:** it is offered on every reply, including fully written ones (**verified**: `Actions.swift:213`
  only checks `hasQuotedThread`). Low cost.

### A7. Paste Markdown as Outlook formatting (`lens:paste-md-outlook`)
- **Friction removed:** paste as formatted HTML. Without Lens: open mdgen, render, copy, paste (about 5 actions + a
  terminal switch).
- **Assumptions:** the Markdown is on the clipboard. **Missed:** Markdown typed *into* the body (`**bold**`,
  `- item`) cannot be formatted in place (no "format this field" row), and the row ranks behind three AI rows (A1).
- **Verified** on the copy in earlier rounds; ranking verified by code.

### A8. Webex via the REST API: Files in a chat…, Attach a recent file…, Connect (`Webex.swift`, `PickSources.swift`)
- **Problem:** Webex's file handling is heavy on pop-ups.
- **Actions, download:** hotkey, ⏎, type the chat name, ⏎, wait for the metadata, ↓…, ⏎ = **5+ actions + typing**,
  while the chat and file are already on screen. Native: hover the file, click download = **2**. Lens only wins for
  files buried far back in a chat.
- **Actions, attach (from inside Webex):** hotkey, ↓, ⏎, pick file, type chat, ⏎ = **6+**, and it **requires the
  API token** (`DefaultActions.swift:53-61`, `needs = "webex"`, **verified**). Pasting a file URL into the *focused*
  compose box needs no API at all; the paste code already exists (`TextIO.pasteIntoVerifiedCompose`).
- **Assumptions:** a personal token is acceptable. It expires every 12 h (`FEATURES.md` §12), so the user has to
  sign in to developer.webex.com and paste a new token every working day. Corporate tenants may also block personal
  tokens (**hypothesis**).
- **New friction:** the daily token, chat pickers for the chat in front of you, and a metadata wait (40 HEADs, 6 at a
  time, `PickSources.swift:24-49`).
- **Convenience-driven: yes.** The API is easier to drive than Webex's UI, and the user's real context is ignored for it.
- **Wrong-chat risk (verified code path, consequence hypothesis):** after the `webexteams://` deep link, the paste is
  approved as soon as *any* `AXTextArea` has focus (`TextIO.swift:177-181`). The first check runs at 250 ms and can
  pass on the *previous* chat's compose box before Webex switches. Nothing compares the chat title with the chosen chat.

### A9. Attach to Outlook (terminal path / Finder) (`Outlook.attach`, `Chrome.focusOutlookWebTab`)
- **Actions:** Finder: select, hotkey, ↓↓, ⏎ = 4. Native: ⌘C, switch to Outlook, click the body, ⌘V = 4. **About a
  tie**, so the value is marginal.
- **Assumptions:** "Outlook desktop running" means the user composes there (`Outlook.swift:14-17`, **verified**). If
  both are open and you are replying in Outlook Web, the files go to desktop Outlook. New Outlook for Mac has little
  or no AppleScript (**hypothesis**: the code itself expects this to fail, `Outlook.swift:33`). Outlook desktop's
  "draft window" test misses inline replies in the reading pane, so a new message is created instead (**hypothesis**,
  `TextUtils.swift:420-431`).
- **New friction:** a Chrome Automation permission prompt for the tab switch. If no compose tab is in front, a
  *new blank* compose opens rather than the reply you were writing (`Chrome.swift:49-52`).

### A10. scp rows + the Servers window (`Executor.scpUpload/scpDownload`, `Servers.swift`, `setup.sh ssh_include`)
- **Problem:** move files to and from servers without leaving the app.
- **Actions, send from Ghostty:** the path must be **absolute** and hovered. Then hotkey, ↓↓, ⏎, type host, ⏎, type
  folder, ⏎ = **7 actions + typing a remote path from memory**. Native in the same terminal: `scp f host:dir` with
  Tab completion of both host and remote path (zsh). **Lens loses.**
- **Actions, download a path seen in a remote session:** hover, hotkey, row, type the host (Lens doesn't know you are
  on it), ⏎ → always `~/Downloads`. It could be hotkey → ⏎.
- **Assumptions:** that `scp` without a terminal can authenticate. **Probably false for this user's main hosts.**
  `Runner` runs with stdin `/dev/null` and no `SSH_ASKPASS` (`Executor.swift:570-583`; grep finds no ASKPASS in
  `Sources`, **verified**). The Proxmox hosts use passphrase FIDO2 keys picked by `yk-select`
  (`~/src/home_server/ssh/proxmox.conf:6,53-59`), `ssh-add -l` says "The agent has no identities" (**verified**), and
  the user's other tools set `SSH_ASKPASS=~/.ssh/askpass-macos SSH_ASKPASS_REQUIRE=force` for exactly this
  (`proxmox-ssh/scripts/connect.sh:33`, **verified**). **Verified 2026-12-06:** with no ControlMaster socket
  open, `Lens run scp-down --pick pihole --input /etc/hostname` (same `Runner`: no TTY, stdin `/dev/null`) failed
  after 0.4 s: `signing failed for ED25519-SK … incorrect passphrase supplied to decrypt private key`. It works only
  while a terminal `ssh` ControlMaster socket (10 min) to that host is alive. Testing had used `utm-ubuntu`, whose
  key has no passphrase.
- **Assumption:** 90 s is enough. Any file that takes longer than 90 s is killed, and the error suggests the host is
  unreachable (`Executor.swift:417,438,458`, **verified**). The popup also stays open in "running" mode for the whole
  transfer (`LensApp.swift:47`), so the user can't do anything else in Lens meanwhile.
- **Servers window:** a second editor for ssh hosts, writing `~/external/lens/ssh_config` and adding an Include line
  to `~/.ssh/config` through setup.sh. On this Mac that file is **empty** (**verified**). All 14 offered hosts come
  from `~/.ssh/config`, in file order, with no recency, and include `colima`, `kindle-usb`, `mag524` (**verified**,
  `Lens servers`).
- **Convenience-driven: yes:** typed folder, a fixed `~/Downloads`, a 90 s cap, and a parallel config file.

### A11. The Lens button (`AppButton`, `BadgePanel.showLens`)
- **Problem:** a hotkey has to be remembered; the button makes Lens discoverable.
- **Friction removed:** none for a hotkey user. One mouse click for a mouse user.
- **Why this way:** bottom-right of the focused window, polled every 0.6 s (`AppButton.swift:30,47-49`, **verified**).
- **Assumptions:** that the bottom-right corner is free. In Ghostty it covers the last screen line (prompt or herdr
  status). In Outlook Web it sits over the reading pane or scrollbar (screenshot `button.png`, **verified**: 40×40 at
  1638,1034 in a 1690×1042 window).
- **New friction:** the × is always drawn (`GrammarBadge.swift:185-186`). The button is promised even when the popup
  would be empty (Finder with nothing selected). It lags window drags by up to 0.6 s. In Chrome it switches on
  `AXEnhancedUserInterface` as soon as Chrome is in front, even if Lens is never used there (`AppButton.swift:41`).
  That is the "slower Chrome animations" known issue, now triggered by the button alone. CPU cost is small: **0.08 s
  of CPU in 30 s** over Chrome (**verified**, `ps` sample).
- **Convenience-driven: yes** (corner maths, polling).

### A12. Grammar badge (`GrammarBadge`, off by default)
- **Problem:** proactive "you have typos", the Grammarly model.
- **It is the only proactive feature, and it is off by default** (`Config.swift:20`, **verified**). It also uses the
  on-device checker that could fix typos instantly, but clicking it starts the 9 s agent instead (`LensApp.swift:363`).
- **Assumption:** proactivity is intrusive. That is reasonable for a separate badge and underline overlay. It is a
  hypothesis that one merged element (button = badge, D4) would not be intrusive.

### A13. OCR under the mouse (`OCR.linesNear`, Screen Recording)
- **Problem:** apps whose AX hides text.
- **Reality:** Webex blocks capture (`OCR.swift` comment, `FEATURES.md` §5.3), so OCR serves only terminals. In
  Ghostty the AX element under the mouse is the **whole terminal**: one `AXTextArea` of **9,789 chars**
  (**verified** live with an AX hit-test at two points). `readUnderMouse` skips any text ≥ 4000 chars
  (`ContextCapture.swift:297`), so in a full-size Ghostty no path is ever found through AX. Paths come only from OCR,
  which costs the Screen Recording grant and macOS's recurring "bypass the system private window picker" dialog. In a
  smaller window (< 4000 chars), the **whole screen** counts as "under the mouse", and every path anywhere on it gets
  its own rows (**verified** by code).
- Relative names (`ls` output: `report.pdf`) never match: the path regex needs a leading `/` or `~`
  (`Entities.swift:38`, **verified**). That is the most common way a file appears in a terminal.
- Ghostty's AX group exposes `AXBoundsForRange`, `AXRangeForLine` and `AXLineForIndex` (**verified**, hit-test
  output), so the line under the mouse can be found without OCR (**hypothesis**: not built).

### A14. Make Outlook draft from Markdown (Finder `.md` → `.eml`)
- **Friction removed:** a terminal trip to run `mdgen email --open`.
- **Assumption:** the user's Markdown is selected in Finder. The user writes Markdown in **nvim**. herdr reports the
  focused pane's foreground process as `["nvim", "<file>"]` with its cwd (**verified**, `herdr pane process-info`),
  so the row could appear in Ghostty for the file being edited. Not built.

### A15. Logs, dev hooks, CLI (`Log`, `dev-run`, `probe`, `items`)
- Good for trust and testing. **Privacy cost:** the email text written for the agent stays in
  `~/Library/Caches/lens/<id>.md` after the run (**verified**: `fix-grammar-email.md` holds the full fixed email).
  For Draft reply the same file holds the whole quoted thread. Typed instructions are logged verbatim
  (`Executor.swift:81`).

---

## B. Friction audit: the largest remaining sources, ranked

| # | Friction | Who feels it | Evidence |
|---|---|---|---|
| B1 | **Grammar fix is slow and restyles the email** (9.1 s; font, width and paragraph changes) | every email | verified live (A3) |
| B2 | **Lens asks for things already on screen**: the Webex chat you're in; the ssh host you're on; the remote folder in the title bar; the file in your `ls` output | Webex, Ghostty | verified by code (A8, A10, A13); window title `Daniels-MacBook-Air.local: lens` verified live |
| B3 | **Ghostty: no path under the mouse without OCR; relative names never detected** | every terminal scp/attach | verified live AX hit-test + `Entities.swift:38` |
| B4 | **No remote-folder memory**: every send asks for the folder, prefilled `~` | every scp | verified `DefaultActions.swift:243-244`, no MRU anywhere |
| B5 | **scp auth without a TTY or askpass; 90 s cap; popup blocked during transfer** | real hosts, big files | verified: pihole auth fails in 0.4 s; 90 s cap in code; still hypothesis |
| B6 | **Webex 12 h token** gating downloads *and* the attach rows, which don't need it | every Webex day | verified (`needs = "webex"`); token lifetime from `FEATURES.md` |
| B7 | **Popup covers the work and is the wrong size**: 680×440 fixed, screen-centred, search field in every mode, 3 rows in 440 pt | every use | verified live `list.png`, `preview2.png`; `Palette.swift:11,32-37,102` |
| B8 | **Button placement**: bottom-right over content, × always visible, empty promise when no rows | mouse users | verified live `button.png`; `AppButton.swift:49` |
| B9 | **Paste Markdown ranks 4th** even when the clipboard holds Markdown; no "format what I typed" | Markdown → Outlook | verified by code (A1, A7) |
| B10 | **Rewrite instructions aren't remembered** | Rewrite | verified by code |
| B11 | **OCR rows can change under the cursor**: OCR arrives about 1 s after the popup shows and replaces `model.ctx`, so the top row can change before ⏎ | Ghostty | verified by code (`LensApp.swift:207-227`); seen live as `ocr: 4 lines` after `show:` |
| B12 | **Outlook attach picks the wrong Outlook** when both are open; a new blank compose instead of the current reply | attach | verified by code; New Outlook AppleScript is hypothesis |
| B13 | **Downloads always land in `~/Downloads`** (scp) or `~/Downloads/Webex/<chat>/`, never in the folder you are working in | scp, Webex | verified by code |
| B14 | **Screen Recording dialog** recurs while `ocr = true` | everyone | `FEATURES.md` §12; observed on every live test (`dlg` helper) |

Doing nothing would be better than offering help in four places today: Download file via scp… (typing a remote path
from memory beats nothing; the shell does it better), Webex Files for a file that is visible, Attach to Outlook when
both Outlooks are open, and Draft reply on a reply that is already written.

---

## C. Missed opportunities (specific)

### C1. Terminal context from herdr: the biggest unlock (**verified data source**, not built)
`herdr pane list` gives the focused pane's `foreground_cwd` and `terminal_title`. `herdr pane process-info --pane ID`
gives the foreground argv (e.g. `["nvim","."]`, or `["ssh","pihole"]` when ssh'd). Lens already depends on herdr. With it:
- bare file names resolve against the pane's cwd (`ls` output → full path);
- **when the foreground process is `ssh HOST`, Lens knows the host.** The remote folder comes from the terminal title,
  which Debian/Proxmox bash sets to `user@host: dir` (**hypothesis**: default `.bashrc`, not checked on these hosts);
- `nvim notes.md` in the pane → "Make Outlook draft from notes.md" in Ghostty (A14).

That turns the scp flows into:

| Situation | Today | With C1 + C2 |
|---|---|---|
| In `ssh pihole`, at `/var/log`, mouse over `pihole.log` in `ls` output | not detected (relative, no AX) | hotkey → **Download pihole.log from pihole:/var/log** ⏎ (2 actions) → into the pane's local cwd or `~/Downloads` |
| Local pane, file `build.tar` in cwd, want it on media-stack in the usual folder | 7 actions + typing | hotkey → **Send build.tar → media-stack:/opt/stack** (top row = last host + last folder) ⏎ (2 actions) |
| Finder selection → server | 6 actions + typing | hotkey → ⏎ → (host MRU) ⏎ → (folder MRU) ⏎ (4, no typing) |

### C2. Remote folders and hosts: critical design (the user asked to "really think critically")
What fails today: three host sources (`~/.ssh/config`, Lens's `ssh_config`, herdr's `machine` list, which is empty
here), no recency, and the folder is typed every time. What **not** to build: a "favourite folders" manager window.
It is one more thing to maintain, and the user already rejected adding rows that need upkeep. Proposal:

1. **One source of truth for hosts: `~/.ssh/config`.** Retire the Servers window and `~/external/lens/ssh_config`.
   On this Mac it holds zero hosts, yet it costs a window, a setup step, an Include line and a backup file
   (`setup.sh:57-64`). Keep a menu item "Edit ~/.ssh/config". The user's hosts are managed by the proxmox-ssh skill
   anyway.
2. **Ordering by inference, then recency:** (a) the host of the live ssh session in the focused pane (C1); (b) hosts
   used by Lens before, most recent first; (c) the rest of `~/.ssh/config`. Junk such as `colima` sinks on its own; no
   blocklist is needed.
3. **Per-host folder history**, written by Lens after each *successful* transfer to
   `~/Library/Application Support/lens/transfers.json` (app-made state, per `CONVENTIONS.md`):
   `{host: {sendDirs: [MRU 8], fetchDirs: [MRU 8]}}`. The folder step becomes a **picker**. The top row is the
   inferred remote cwd (C1) or the last folder used on that host, then the MRU list. Typing filters, and ⏎ on new
   text uses it as typed.
4. **Tab completion of remote paths** while typing, via `ssh host 'ls -1p -- DIR'` over the ControlMaster socket.
   This brings Lens level with zsh's remote completion. Without it, a typed path is worse than the terminal.
5. **Optional pins, only if asked:** `[hosts.media-stack] dirs = ["/opt/stack"]` in settings.toml, shown above the
   MRU. Not needed on day one.
6. **Local side of downloads:** offer the pane's local cwd (herdr) and the front Finder window's folder above
   `~/Downloads`. Remember the last choice per host.
7. **Auth and speed:** run ssh/scp with `SSH_ASKPASS` pointing at a Lens-owned askpass mode (the Home Files app
   already uses this pattern) and `SSH_ASKPASS_REQUIRE=force`. Pass
   `-o ControlMaster=auto -o ControlPath=~/.ssh/cm/%C -o ControlPersist=10m` so one PIN/touch covers a burst of
   transfers. The work Mac has no `~/src/home_server`, so `~/.ssh/askpass-macos` can't be assumed.
8. **Transfers run in the background:** close the popup at once, show progress in the menu bar icon, notify on
   completion with "Reveal". No 90 s cap (cancel from the menu instead). `rsync --partial --info=progress2` would
   allow progress and resume (**hypothesis**: needs rsync on the far side; openrsync ships with macOS).

### C3. Webex: use the chat that is on screen
- **Attach in Webex without the token or a chat picker:** pick a file (recent files, plus the front Finder window's
  selection) → paste into the focused compose box with the existing verified-paste code. That is 2–3 actions instead
  of 6, and works on token-less days.
- **Read the current chat's name from Webex's AX tree** (**hypothesis**: untested, Webex is signed out here). Then
  match it against `/rooms?sortBy=lastactivity`, skip the chat picker and open the file list directly. Even without
  AX, put the most recently active room first and preselected (the API already sorts by last activity,
  `Webex.swift:118`).
- **Chat identity check before ⌘V** (A8).
- **Token:** replace the personal token with a Webex *Integration* (OAuth). Sign in once; Lens refreshes silently
  (Appendix 3).

### C4. Fast grammar: on-device first, AI second
- The on-device checker already finds the issues (`GrammarBadge.check`). Spelling results come with guesses
  (`NSSpellChecker.guesses`), so **typo fixes can be applied in under 100 ms with no network, no agent and no
  restyling** (**hypothesis** on quality: macOS's first guess is usually right for plain typos and not always for
  names). Only "grammar / rewrite" needs the model.
- **Make the button the badge** in compose fields: it shows the issue count; one click fixes typos instantly and the
  diff is one ⌘Z away (D4).
- **For the AI path:** a direct, streamed API call to a small fast model would put the first words in the diff in
  about 1 s instead of a 9 s spinner (**hypothesis**: measure before switching; needs an approved backend, see F1).
- **Output fidelity rule:** plain-text input with no Markdown pastes back as plain text, or minimal HTML with only
  `<p>`/`<br>`, so Outlook keeps its own font and spacing. Keep single line breaks as line breaks (signatures). Use
  `mdgen email` only when the input or the clipboard *is* Markdown.

### C5. Markdown / mdgen inside the popup (the user's ask)
- **Rendered preview:** show the `.email.html` that will be pasted in a WebKit view in the preview, as a "Formatted"
  tab next to Diff and Final. The user sees exactly what Outlook gets before pressing ⏎. mdgen already writes the
  file (`Executor.outlookHTML`). **Small cost.**
- **Format in place:** a "Format as Outlook email" row for Markdown typed in the compose body (`**`, `- `, `#`). It
  runs `mdgen email` over your part only and needs no agent: about 2 s (**verified** timing of `mdgen email`: 2.0 s
  warm).
- **Rank Paste Markdown first** when the clipboard holds Markdown and the cursor sits on an empty line. No new UI.
- **Draft from the nvim buffer** (A14, C1).
- **Signature and subject** from mdgen front matter already exist in mdgen (`email_front_matter`,
  `resolve_signature`). Lens could pass the signature so the agent never rewrites it (**hypothesis**: needs a split
  that excludes the signature block; see A2).

### C6. Popup: size, placement, content (the user's ask)
- **Place it over the active window, next to the button (left side, a little above the middle), never over the
  field being edited.** Use the focused field's AX frame (already read for the badge, `GrammarBadge.frame`) and put
  the panel beside it, or below the header if there is no room.
- **Size per mode:** in list mode, height follows the rows (3 rows ≈ 190 pt, no empty area). In preview mode, use
  about 60 % of the window width and up to 75 % of its height, so a whole reply and its diff fit without scrolling.
  Pickers show up to 10 rows.
- **No search field in preview, running and message modes.** In list mode, show it only after the first typed letter
  (type-to-filter still works). Drop the "here" label: it appears on almost every row.
- **Hide the agent's note** behind a one-line disclosure. Show "9 fixes" instead of three lines of prose.

### C7. Small, cheap wins
- **Remember Rewrite instructions** (MRU of 5 as rows in the ask step).
- **Choose the attach target by the last Outlook used** (the last active of Outlook desktop and Chrome-on-OWA), not by
  "desktop is running".
- **Delete the agent input files after the paste**, or keep only the last one.

---

## D. Simplification opportunities

| # | Remove / merge / redesign | Why | Evidence |
|---|---|---|---|
| D1 | **Remove the Servers window + `~/external/lens/ssh_config` + the Include step** | zero hosts on this Mac; a second source of truth; replaced by C2 ordering + MRU | verified empty file; `Servers.swift` 171 lines, `setup.sh:57-64` |
| D2 | **Remove "Download file via scp…" (type a path anywhere)** | the shell does it faster with completion; keep only inferred-host download | A10 |
| D3 | **Remove OCR + Screen Recording** once Ghostty uses AX line bounds + herdr | OCR's only user is terminals (Webex blocks it); removes a permission and the recurring macOS dialog | A13 |
| D4 | **Merge button and grammar badge into one element**, Liquid-Glass styled (`docs/review/lens-button-concept.svg`): left edge, about 42 % down, half tucked, 60 % opacity at rest; slides out on hover; × only on hover; a small mark shows the state (typo count, ✓, ↑ for a transfer target) | two floating panels, two timers; the badge is off and the button is noise | `GrammarBadge.swift`, `AppButton.swift` |
| D5 | **Event-driven button**: AXObserver for focused window, move and resize, plus `NSWorkspace` app activation, instead of a 0.6 s timer; enable Chrome web AX only when Lens is opened over Chrome | removes lag and the always-on `AXEnhancedUserInterface` | `AppButton.swift:30,41` |
| D6 | **Collapse the 5 web/desktop row pairs** into one row each (match `url` only when the app is a browser) | about 80 lines of TOML and two copies of every prompt | `DefaultActions.swift:84-200` |
| D7 | **Drop Webex's token requirement from attach rows** | pasting needs no API | A8 |
| D8 | **Stop routing grammar output through document styling** | C4 fidelity rule | A3 |
| D9 | **Trim the TOML schema**: built-in rows keep their behaviour in Swift; the TOML schema shrinks to the user-facing keys (`id`, `title`, `apps`, `url`, `prompt`/`run`, `enabled`) | 25 keys nobody edits; the user's file has 3 settings and no actions | `Actions.swift:28-71`, `~/external/lens/settings.toml` |

Kept on purpose: the reply split + guarded paste (A2), Draft reply (A6), logs (A15), dev hooks.

---

## E. Prioritized recommendations (friction removed ÷ cost)

Cost: S = under a day, M = 1–3 days, L = more than 3 days or blocked on others.

| Rank | Recommendation | Friction removed | Cost | Depends on |
|---|---|---|---|---|
| **1** | **Grammar fidelity**: plain or minimal HTML for non-Markdown input; keep line breaks; never rewrite the signature (C4, D8) | every grammar fix stops changing the font, width and signature | S | — |
| **2** | **scp works on real hosts**: Lens askpass + ControlMaster flags; background transfers with menu-bar progress; no 90 s cap (C2.7–8) | the scp rows fail today on pve hosts (verified: pihole, 0.4 s, passphrase can't be asked); the fix itself still needs one live test with a human at the PIN prompt | S | — |
| **3** | **Popup placement and size per mode** (C6), button left-middle with × on hover (D4 position part) | stops covering the draft; whole diff visible; no empty box | S–M | — |
| **4** | **Terminal context from herdr + Ghostty AX line bounds** (C1, A13) | file under the mouse works full-screen; relative names; inferred host and remote cwd; Screen Recording no longer needed | M | herdr (already a dependency) |
| **5** | **Per-host folder MRU + picker + remote Tab completion; host ordering by session and recency; retire the Servers window** (C2, D1, D2) | scp in 2 actions with no typing for repeat destinations | M | 4 for inference; MRU stands alone |
| 6 | **On-device instant typo fix + button-as-badge** (C4, D4) | typos fixed in < 0.1 s, proactively, nothing leaves the Mac | M | 1 |
| 7 | **Webex attach to the current chat without the token; preselect the active room; chat-identity check** (C3, D7) | Webex upload in 2–3 actions on every day, including token-less days | S–M | a signed-in Webex to test |
| 8 | **Liquid-Glass button visuals + AXObserver** (D4, D5) | polish, no lag, Chrome AX not forced on | S–M | 3 |
| 9 | **Formatted preview + "Format as Outlook email" in place + Paste Markdown ranking** (C5) | see what Outlook gets; format typed Markdown in about 2 s with no agent | S–M | — |
| 10 | **Faster AI path** (streamed direct call), measured against today's 9.1 s (C4) | 9 s → about 1–2 s first words (hypothesis) | M | backend approval (F1) |
| 11 | **Webex OAuth integration, replacing the personal token** (C3, Appendix 3) | ends the daily token chore: one sign-in, then silent refresh | M | the work tenant allowing integrations (the default) |
| 12 | **Privacy hygiene**: delete agent input files after use; log instruction length, not text (A15) | less corporate text on disk | S | — |

Do 1–3 first: each is small, and each fixes something that is visibly wrong or probably broken today. Items 4–5 are
the real product step for "fast scp in and out".

---

## F. Hard questions

1. **Is the engine acceptable for the #1 job?** A Claude Code TUI session in a herdr pane, driven by screen scraping,
   takes 9 s to fix 9 typos. It also sends corporate email, and with Draft reply other people's quoted mail, to a
   model. Is that pipeline approved on the work Mac? If not, what can run there: an on-device checker only, a
   company-approved endpoint, or nothing?
2. **Should Webex file download exist on a 12-hour personal token?** No (decided 2026-12-06, Appendix 3). The open
   question is narrower: does the work tenant allow user integrations? It does by default. If it doesn't, Webex
   support shrinks to "attach to the current chat", which needs no token.
3. **Where does Lens actually beat the terminal for scp?** For a zsh user with remote Tab completion, Lens only wins
   when it infers the host and folder, or from Finder and mail attachments. Should every scp row that asks you to
   type a host or a path be removed until inference and folder memory exist?
4. **Should grammar be invoked at all?** The product philosophy says Lens should understand context without being
   opened. The only proactive feature (the badge) is off, and the button promises actions that are sometimes empty.
   Is the right default "a glass button that shows the typo count and fixes typos in one click", with the popup kept
   for rewrites and transfers?
5. **What is the test bar?** Signed-in Outlook Web, Outlook desktop, signed-in Webex, real scp hosts and the work Mac
   have **all** gone untested. Every "tested" mark is a fixture, a mock or a VM. Which of these will be tested
   first? Is a feature removed if it fails there?

---

## Appendix 1: How things were verified (2026-12-05, 23:13–23:30)

| Check | How | Result |
|---|---|---|
| Grammar fix on a reply, end to end | `Tests/live/cap.sh`: `relaunch; nav reply; focusbody; Lens dev-run fix-grammar-email; Lens dev-accept`; screenshots in the session scratchpad | 7.1 s agent + 2.0 s HTML; your part only (378/1036); quoted thread intact; pasted text in a 720 px Helvetica Neue 16 px block; signature split; field 1415 → 1419 chars |
| Popup size, placement | `wins` + screenshot `list.png` | 680×440 at 515,249 (screen-centred), 3 rows, about 65 % empty; covers the compose body |
| Button placement | screenshot `button.png`, `wins` | 40×40 at 1638,1034, bottom-right of a 1690×1042 window; × always shown |
| Button CPU | `ps -o time` over 30 s, Chrome in front | 0.08 s CPU in 30 s |
| Ghostty AX | small hit-test tool (`AXUIElementCopyElementAtPosition`) at two points | one `AXTextArea`, 9,789 chars; group offers `AXBoundsForRange`, `AXRangeForLine`; `Lens probe`: `underMouse: "Ghostty"`, no entities |
| Ghostty title | System Events | `Daniels-MacBook-Air.local: lens` |
| herdr context | `herdr pane list`, `herdr pane process-info --pane …` | `foreground_cwd`, `terminal_title`, foreground argv available |
| ssh auth model | `ssh-add -l`, `~/.ssh/config`, `proxmox.conf`, grep of `Sources` | agent empty; FIDO2 keys with passphrase via `yk-select`; Lens sets no `SSH_ASKPASS` |
| Hosts offered | `Lens servers`, `~/external/lens/ssh_config` | 14 hosts from `~/.ssh/config`; Lens's own file empty |
| Lens restored | `pkill -x Lens; open ~/Library/Caches/LensBuild/Lens.app` | running with `~/external/lens/settings.toml` |

| scp auth on a real host (2026-12-06) | no ControlMaster socket (`ssh -O check`), no TTY (`ps -o tty` = `??`): `Lens run scp-down --pick pihole --input /etc/hostname` | exit 255 after 0.4 s, "incorrect passphrase supplied to decrypt private key"; nothing written |

Not tested here: signed-in Outlook Web, Outlook desktop, Webex signed in, the work Mac. The askpass fix for scp needs
a human to answer the PIN dialog.

## Appendix 2: Antigravity's independent take (checked against the code)

`agy` (gemini-4-neon-high, plan mode, read-only). Each claim below was re-checked here.

**New finding, verified by code. Promoted to recommendation 0: a one-line fix that comes before E1.**
- **"⏎ alone = polish" does not work from the keyboard.** In ask mode, `LensApp.handle` returns without running when
  the field is empty and `askDefault` is empty, and it never looks at `askOptional` (`LensApp.swift:284-285`). Rewrite
  as… (`ask_optional = true`, no default) ignores an empty ⏎. The earlier "tested" mark came from `Lens dev-choose`,
  which calls `proceed` directly and skips the key handler (`LensApp.swift:159-162`). **Lesson:** the dev hooks
  bypass the real key and click paths, so a pass through a hook doesn't prove the user's path works.

**Agreed and verified:**
- `recentFiles()` walks up to 3 × 4000 files synchronously on the main actor (`PickSources.swift:6,66-85`), so the
  popup freezes while "Attach a recent file" loads.
- `MarkdownDetect` misses tables, blockquotes, inline `code` and a single bullet (`TextUtils.swift:308-322`), so
  Paste Markdown can hide on real Markdown.
- `SSHHosts.list` does not expand `Include` globs (`Actions.swift:319-324`).
- The Servers window rewrites its file with only 5 fields, so any `ProxyJump` or comment added there is lost
  (`Servers.swift:44-62`). This supports D1.
- Outlook desktop wins whenever it is running (A9), OCR should be cut (D3), and folder history is needed (C2).
- `selectWeb` gives up when the field's first 8 words appear more than once in the page (`ContextCapture.swift:234`).
  In signed-in Outlook Web, the message list preview may repeat them (**hypothesis**). It fails safe to the clipboard,
  but would often fail there.

**Disagreements:**
- *Cut the button and the badge entirely:* no. The user wants a button. Merge them, move the result and make it
  event-driven (D4, D5).
- *Show "Paste as Outlook HTML" for any clipboard text:* no. Plain text pastes fine with ⌘V, so the row would be
  noise. Widen the detector instead.
- *Infer host and folder from the window title alone:* partly. The local title only carries the folder's basename
  (`Daniels-MacBook-Air.local: lens`, verified). herdr's `foreground_cwd` and the ssh argv are more reliable (C1);
  the title is the fallback for the remote folder.
- *Replace the image Viewer with Quick Look:* reasonable, low priority.

## Appendix 3: Webex token decision (2026-12-06)

**Decision: drop the 12-hour personal token. It is not a real constraint, just the quickest thing to build.**

- **Why the rotation isn't needed:** a Webex *Integration* (OAuth authorization-code flow) gives an access token that
  lasts 14 days and a refresh token that lasts 90 days. Refreshing within that window resets both, according to
  Cisco's developer blog. Some forum posts report the refresh token's countdown resetting only after 1–5 days
  (anecdotal). Either way, Lens can refresh silently: **one browser sign-in, then nothing, as long as Lens touches
  Webex at least once every ~90 days.** Sources:
  [Generating an OAuth token pair using a Webex integration](https://developer.webex.com/blog/generating-an-oauth-token-pair-using-a-webex-integration),
  [Webex authentication docs](https://developer.webex.com/docs/authentication),
  [community thread on refresh-token renewal](https://community.cisco.com/t5/webex-for-developers/access-refresh-token-renewal-process/m-p/4924095).
- **Is it allowed at work?** In Control Hub, user access to integrations is **allowed by default**. Admins can block
  all integrations, or, with Pro Pack, allow them per integration and per user
  ([Configure user access to integrations](https://help.webex.com/en-us/article/igy96e)). Whether the employer has
  changed that default is unknown (**hypothesis**). The first sign-in shows it at once: Webex refuses the
  authorization if integrations are blocked.
- **Shape of the build (M):** register one integration at developer.webex.com with scopes `spark:rooms_read` and
  `spark:messages_read`, and a redirect `http://localhost:<port>/callback`. "Connect Webex" opens the browser; Lens
  catches the code on a one-shot localhost listener and stores the refresh token in the Keychain (`lens-webex`). It
  refreshes on a 401 or when the token is older than 7 days. The client secret ships in the app, which is acceptable
  for a personal, single-user integration (**hypothesis** on corporate policy).
- **If integrations are blocked:** keep only what needs no API. That is "Attach a file to the current chat" (paste
  into the focused compose box, C3). Download falls back to Webex's own two-click download, which wins for visible
  files anyway.
- **Order:** build the token-free attach first (S, works whatever the tenant decides). Build OAuth download second,
  after one sign-in attempt on the work Mac shows integrations are allowed.
- **Value check on download, once OAuth exists:** worth keeping for files buried far back in a chat, for several
  files at once, and as the first half of **"Webex file → server"** (download from a chat and scp it to a host
  through C2's host and folder memory, no Finder in between). For one visible file, Webex's own button stays better,
  so Lens shouldn't push it.
