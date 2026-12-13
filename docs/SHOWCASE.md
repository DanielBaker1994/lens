# Lens — Visual Product Guide & Roadmap

> **What Lens is:** A lightweight, native macOS (Tahoe Liquid Glass) writing assistant and app-aware command palette. Lens reads your frontmost app, active compose field, text selection, clipboard, and hovered file paths via macOS Accessibility — **no browser extensions, no OCR, no Screen Recording permission, and no cloud accounts**.

---

## At a Glance: Three Ways to Invoke Lens

| Trigger | Where It Lives | Best For |
|---|---|---|
| **Floating Lens Orb** | Anchored directly under the Subject line in email, or quietly on the right edge in other apps | Glancing at live issue count (`7` / ✓), clicking for email actions, or right-clicking to pause/hide |
| **Top macOS Menu Bar** | Lens iris icon in the macOS menu bar | Discovering every feature by app, toggling live checking / Apple Intelligence, managing per-app orbs, Undo & History |
| **Global Hotkey** | `⌃⌥⇧⌘Space` (`hyper+space`, configurable) | Zero-mouse keyboard workflows across Email, Webex, Terminal, Finder, and Jira |

---

## Complete Feature Matrix (Shipped Today)

| Surface | Trigger Context | Supported Actions | Engine / Safety |
|---|---|---|---|
| **Email** *(Outlook Desktop, Outlook Web, Gmail)* | Typing in message body | **Review N issues** *(#1 when the orb found issues: opens the Review Drawer)* · **Attach a file set…** *(#1 once a set exists)* · **Fix grammar & spelling · Apple FM** · **Fix & polish writing · Haiku** · **Strip formatting** | Apple on-device `FoundationModels` (~0.7 s) or `mdgen polish` on request; signatures & quoted threads untouched |
| **Email** *(Replies)* | Typing above a quoted thread | **Draft reply from notes** (reads thread as read-only context) | Word-level diff preview before applying; never auto-sends |
| **Email** *(Outlook + Markdown clipboard)* | Clipboard contains Markdown | **Paste Markdown as formatted email** *(ranked above the writing rows)* | Local `mdgen email` HTML conversion (no AI) |
| **Webex** *(100% token-free)* | Typing in chat / any chat | **Review N issues** *(#1 when the orb found issues)* · **Fix grammar & spelling · Apple FM** · **Fix & polish writing · Haiku** · **Attach recent file to this chat…** | Keeps valid Webex Markdown; 14-day recent file picker; never auto-sends |
| **Terminal** *(Ghostty, Terminal, iTerm2)* | Local or remote path selected, hovered, or cwd-resolved | **Mark files on screen…** *(#1 when files are on screen)* · **SCP local → remote** · **SCP remote → local** *(ssh pane, or once server folders are known)* | One line in scp's order (`[Server] : [Remote path] → [Save to]`, `[Send] → [Server] : [Remote path]`), `⌃Y` completes (ghost text, then the list); servers from active `ssh` + `~/external/lens/ssh.ini` + MRU + `~/.ssh/config`; Remote path from the paths you copied with that server (direction + age), then `ssh.ini` folders; `ControlMaster` passphrase reuse; never overwrites downloads; `⌃C` copies the full path; in an `ssh` pane the header names the server; after the first step the header is the task's breadcrumb (**SCP local → remote › Pick files**); header `⚙` menu: **Edit Servers & Folders…** (`ssh.ini`), **Edit SSH Config…**, **Open File Sets…** (recent and pinned folders live in the menu bar's Folders & Paths) |
| **Finder** | One or more files selected | **SCP local → remote** · **Open Markdown as Outlook draft** *(for `.md`)* · **Add selected files to a set…** | Background `scp` upload; local `mdgen email --open` `.eml` draft |
| **Anywhere** | Jira key (`PROJ-123`) selected or hovered | **Open Jira `{key}`** *(when `jira_url` is configured)* | Opens directly in default browser |

---

## 1. Top macOS Menu Bar (Mission Control)

Clicking the **Lens iris icon** in the top macOS menu bar opens a short native menu that changes with what you are doing. Groups always appear in the same order, and a group with nothing to show is left out:

- **Health banner (only when something needs you):** **Allow Accessibility Access…** (raises the macOS prompt with Lens already listed), **Hotkey Not Registered**, **Settings Error** (opens `settings.toml`), or **Live Checking Paused Until 15:42 — Resume**.
- **Open Lens** with the global hotkey (`⌃⌥⇧⌘Space`) right-aligned.
- **Front-app section:** headed by the app in front. First **Review N Issues…** when the orb found issues there (opens the Review Drawer). In Outlook, Outlook Web or Gmail: **Fix Grammar & Spelling · Apple FM**, **Fix & Polish Writing · Haiku**, **Draft Reply from Notes · Haiku**, **Paste Markdown as Formatted Email**, **Strip Formatting**; in Webex, the first three. An engine that can't run shows the row disabled (`— Unavailable` / `— Not Set Up`). Other apps get no section; their actions live in the palette.
- **Last edit (after Lens edited text):** **Undo Last Edit** (`⌘Z`) and **Show Last Diff Card**.
- **Activity:** **Activity…** (`⌘Y`), or a live block of running transfers (click shows the job, hold ⌥ to turn the row into **Cancel**) and unseen results.
- **Six one-level submenus:**
  - **Writing & AI:** Live Grammar Checking, Pause for 1 Hour / Resume, Use Apple Intelligence (On-Device), Apple FM and Haiku readouts, Personal Dictionary…, Add Word to Dictionary…, Reset Dismissed Suggestions (only when something was dismissed).
  - **Floating Orb:** show or hide the orb per app (Outlook, Outlook Web / Gmail, Webex, Ghostty, Finder).
  - **Folders & Paths:** pinned and frequent folders from uploads and downloads (click: reveal a local folder in Finder, or open **SCP remote → local** at a server folder; hold ⌥ to pin or unpin), server folders from ssh.ini, recent file paths (click copies the full path); empty sections are left out (one `No saved folders yet` line when all are). Always: Pin Local Folder… (folder picker), Pin Server Folder… (host + path), Edit Servers & Folders…; Clear Recent Folders & Paths (pinned stay) and Clear Pinned Folders only when there is something to clear.
  - **File Sets:** every set, most recently used first (click opens it in the File Sets window; count and missing files as a subtitle), **Open File Sets…**, and **Undo Delete “x”** for 30 s after a delete.
  - **Recent History:** Copy Last Pre-Edit Text (when there is one), recent rewrite instructions (click copies) and servers (click lists files), Clear Recent History; `No recent history yet` when empty.
  - **Settings & Files:** Open Settings… (`⌘,`), Reload Settings (`⌘R`), Edit Servers & Folders…, Edit SSH Config…, Accessibility status, Open Log, `Version 1.0.N (sha)` (click copies; also `Lens version`).

![Top macOS Menu Bar](images/01-menubar.png)

---

## 2. Email Writing Assistant (Outlook Desktop, Outlook Web & Gmail)

Lens treats email as its primary writing surface — combining instant on-device grammar repair, clean formatting tools, and strict safety guards around signatures and reply threads.

### 2.1 Adaptive Liquid Glass Floating Orb (Anchored Under Subject)

While composing an email, Lens docks a translucent **Liquid Glass capsule** directly underneath the Subject line — close to your eyes and cursor instead of stranded at the far edge of the screen.

- **Transparent surrounding margin:** Only the frosted capsule and its soft ambient shadow are visible — zero rectangular bounding box.
- **Draggable with per-app memory:** Drag the orb anywhere (≥ 4 pt travel; clicks under 4 pt still open the Review Drawer or palette) and Lens remembers the offset per app (`orb.offsetX/Y.<bundleID>`), always clamped inside the visible screen. Right-click → **Reset Orb Position** snaps it right back to its default anchor.
- **Live issue counter:** Displays a compact red badge (`7`) while grammar issues are detected (spelling is left to the mail app's own underlines), shifting to a calm green checkmark (`✓`) once clean.
- **Right-click quick controls:** Right-click the orb for *Review N Issues…*, *Open Lens*, *Fix Grammar & Spelling · Apple FM* (email or Webex; disabled with *— Unavailable* when Apple FM can't run), *Strip Formatting* (email), *Pause for 1 Hour* / *Resume Live Checking*, *Reset Orb Position* (when moved), and *Hide Orb in ⟨app⟩*.

![Floating Orb Under Email Subject](images/02-email-orb.png)

*Close-up of the adaptive Liquid Glass capsule:*

![Close-up of the Liquid Glass Orb](images/02b-orb-detail.png)

### 2.1b Anchored Review Drawer & Hover Micro-Popover

Clicking the orb when issues are present, or the palette's row 1 **Review N issues** (menu bar: **Review N Issues…**), opens the **Anchored Review Drawer** directly beneath the Subject line:

- **Instant local check (<30 ms via `WritingChecker`):** Two offline tiers in priority order: Lens's own rules, then macOS grammar. No live spelling (the mail app already underlines it), and never inside names, @mentions, email addresses, links, code or Markdown.
  - **One-click batch fix (`⇧⏎`):** **`Fix N spelling & grammar issues`** applies all deterministic correctness fixes in reverse-offset order directly in place, preserving bold text, hyperlinks, fonts, signatures, and quoted threads.
  - **Keyboard-first stepping:** `↑`/`↓` (`⌃N`/`⌃P`, `J`/`K`) selects issues (`⌥↑`/`⌥↓` page, `⌘↑`/`⌘↓` first/last, `⌘1`–`⌘9` jump), `⏎` fixes one word in place while advancing to the next, `⌫`/`D` dismisses for the session, `A` adds to `~/external/lens/dictionary.txt`, and **`Tab`** switches straight to the full **Actions** palette.
- **Explicit engine & Formatting bar:** Direct buttons for **`Apple FM`** (fast on-device grammar/spelling + light broken-Markdown fix), **`Haiku`** (more flexible grammar/writing polish), and **`Strip`** (instant formatting cleanup, no AI). Whichever AI engine isn't available on the Mac is visibly **greyed out** with its reason.
- **In-context settings (`⚙` in header, `⌘K`):** Click `⚙` beside `×` (or press `⌘K`) for **Personal Dictionary ▸** (`Add Word…`, click any saved word to remove it, `Edit dictionary.txt…`), **Reset Dismissed Suggestions**, **Live Grammar Checking** / **Pause for 1 Hour**, **Use Apple Intelligence**, **Open File Sets…** (in email, where row 1 is *Attach a file set…*) and **Open Settings…** — without leaving the drawer.
- **Hover micro-popover:** Hovering over an underlined word opens a click-through-safe Liquid Glass card for 1-click fix, Dismiss, or Add to Dictionary without stealing focus.

![Anchored Review Drawer](images/02c-review-drawer.png)

---

### 2.2 Context-Aware Email Action Palette

Clicking the orb or pressing `⌃⌥⇧⌘Space` opens a compact command palette anchored right below the orb. Only actions relevant to the exact draft state appear:

1. **Paste Markdown as formatted email** *(Instant)* — Promoted above the writing rows (below Review and Attach) whenever your clipboard holds Markdown in Outlook Desktop or Outlook Web. Converts Markdown cleanly to Outlook-safe HTML locally with no AI call.
2. **Review N issues** — Row 1 whenever the orb found issues: opens the Review Drawer (the menu bar has it too).
3. **Attach a file set…** — Row 1 once a set exists: the set opens in a compact palette beside the message (never over it); drag its files into the mail.
4. **Fix grammar & spelling · Apple FM** — On-device Foundation Models pass (greyed out when Apple FM can't run); also fixes light Markdown issues. It only changes plain words: anything that isn't plain letters (service and class names, kebab-case, file names, @mentions, emails, links, Markdown), any capitalised word mid-sentence or seen in the quoted thread (names) stays exactly as written; Markdown it may only repair.
5. **Fix & polish writing · Haiku** — Press `⏎` to polish, pick a recent rewrite style, or type a custom instruction.
6. **Draft reply from notes** *(Replies only)* — Turns rough bullet points into a complete reply using the quoted thread below as read-only context.
7. **Strip formatting** *(Instant, no AI)* — Strips pasted bold, underline, shadows, highlights, and mismatched fonts/sizes so every line becomes Outlook's default: one font (Aptos), one size (12 pt), black, no styling, like text pasted from a browser's address bar; blank lines between paragraphs stay. Resets cleanly to your email client's default body font (e.g., Aptos 12).

![Email Action Palette](images/03-email-palette.png)

---

### 2.3 Word-Level Diff Preview, Per-Paragraph Checkboxes & Thread Protection

For email replies and rewrites, Lens opens a generous **word-level diff preview** before modifying your draft:

- **Per-paragraph accept / reject checkboxes (`DiffHunks`):** Whenever 2 or more paragraphs change, each paragraph gets its own checkbox card plus a **`2 of 2 edits kept` · `All` · `None`** header so you can keep one paragraph's edits while rejecting another's.
- **Clear red/green word diff:** Deleted words appear in red strikethrough next to green replacements; press `⌘D` to toggle between **Diff** and clean **Final** views (reflecting only kept edits).
- **Strict boundary isolation (`EmailSplit`):** Lens splits out corporate confidentiality disclaimers, mobile/client footers (`Get Outlook for iOS/Android/Mac`, `Sent from my…`), trailing signatures (`Best,\nDaniel`, multi-line name + contact blocks, `-- `), and multilingual or single-line flattened quoted reply threads (`From: …`, `Von: …`, `De : …`, `On … wrote:`) so they are **never modified or sent to AI**.
- **Pre-apply verification:** Before pasting, Lens re-verifies that the target app, compose field, and draft text haven't changed underneath you; if anything shifted, it falls back safely to clipboard copy rather than corrupting your email.

![Word-Level Diff Preview with Per-Paragraph Checkboxes](images/04-email-diff-preview.png)

---

### 2.4 Post-Apply Floating Diff Toast & Instant Undo

Immediately after Lens applies grammar fixes, two things happen together:

1. The floating orb switches to a **green checkmark (`✓`)**.
2. A compact **Liquid Glass diff card** pops up directly beneath the orb listing every exact `before → after` change (`scheduel → schedule`, `was → were`, `is → are`, etc.).

- Dismiss with **`Esc`** (without stealing your draft) or click **`×`** — or click **`Undo`** to restore your exact pre-edit text **directly in place** (word-by-word so rich formatting survives!).
- Reopen the card anytime from the top menu bar (**Show Last Diff Card**, right after an edit).

![Post-Apply Diff Toast and Clean Orb](images/05-email-diff-toast.png)

*Clicking **Undo** restores every edited word directly in place without losing formatting:*

![Atomic In-Place Undo Confirmation](images/05b-atomic-undo.png)

---

### 2.4b Dark Mode Liquid Glass Contrast & Draggable Orb

Every floating surface — the **Review Drawer**, **Hover Micro-Popover**, **Actions Palette**, **Word-Level Diff Preview**, and **Post-Apply Diff Toast** — adapts automatically to macOS Dark Mode using tinted smoky Liquid Glass and high-contrast pastel red/green diff ink (`DiffInk`):

![Dark Mode Anchored Review Drawer](images/10-darkmode-review.png)

*Dark Mode word-level diff preview with per-paragraph checkboxes:*

![Dark Mode Word-Level Diff Preview](images/11-darkmode-diff.png)

*Dark Mode post-apply diff toast and clean green orb:*

![Dark Mode Post-Apply Diff Toast](images/12-darkmode-toast.png)

---

### 2.5 Custom Polish & Rewrite Prompt (with MRU History)

Selecting **Polish or rewrite…** opens an inline prompt where you can:

- Press **`⏎` on an empty box** to run a clean default polish.
- Pick one of your **Recent** instructions (`shorter and more direct`, `warmer and friendlier tone`, `turn into concise bullet points`) — automatically saved in MRU order.
- Type any one-off instruction (e.g., `decline politely and suggest Tuesday 2pm`).

![Custom Polish and Rewrite Prompt](images/06-rewrite-prompt.png)

---

### 2.6 On-Device AI Engine, Light Markdown Cleanup & Privacy

Lens uses a transparent 3-tier writing architecture:

| Tier | Engine | Latency | Network / Privacy | Used For |
|---|---|---|---|---|
| **1. Live Badge** | Lens rules → macOS grammar (`NSSpellChecker`, grammar only) | whole check < 30 ms | 100% local, offline | Live issue count on the floating orb|
| **2. Quick Grammar** | **Apple `FoundationModels`** *(macOS 26+ Apple Intelligence)* | ~0.7 s warm | 100% on-device, offline | Plain-text grammar & spelling fixes (zero unwanted Markdown) + optional light Markdown cleanup (broken backticks, unclosed links, mismatched bold) |
| **3. Heavy Rewrites & Fallback** | `mdgen polish` *(via `rex`)* | ~2–5 s | Explicit user trigger only | `Draft reply from notes`, custom tone rewrites, and automatic fallback on Macs where Apple Intelligence is disabled |

Run `Lens check-ai` (or `~/.dotfiles/setup.sh check`) anytime for an explicit, transparent status report showing whether Apple on-device Foundation Models are active or why Lens fell back to `mdgen`.

---

## 3. Webex Messaging (100% Token-Free)

Lens supports **Cisco Webex** without requiring any API tokens or bots:

- **Fix spelling & grammar · Apple FM:** Cleans up typos and grammar while preserving valid Webex Markdown (inline code, bold, bullet lists) and line breaks.
- **Polish or rewrite…:** Rewrites messages in chat voice — never adds email greetings (`Hi Sarah,`) or sign-offs (`Best, Daniel`).
- **Attach recent file to this chat…:** Opens a fuzzy-searchable picker of files modified in the last **14 days** across `~/Downloads`, `~/Desktop`, and `~/Documents`. Selecting a file pastes the attachment directly into the open Webex composer — **never auto-sends**.

---

## 4. Finder File Workflows

Select one or more files in Finder and press `⌃⌥⇧⌘Space` (or click the right-edge Lens orb):

- **SCP local → remote** — The selection is Send; type or `⌃Y` the server and the remote folder on one line (§5) and ⏎ uploads in the background via `scp`. Works whichever Finder pane has focus (sidebar included) and on macOS 26's file-reference URLs.
- **Add selected files to a set…** — The selection goes straight to **Save to…**, the same step marking in a terminal ends in: a new set named after the folder (type to rename it), or an existing set with `n new · m already in it`; a file is never added twice. Then **Saved**: Done, Open here, Upload.
- **Open Markdown as Outlook draft** *(appears automatically when only `.md` / `.markdown` files are selected)* — Renders Markdown via `mdgen email --open` straight into a formatted Outlook `.eml` draft ready to review and send.

![Finder Actions for Selected Markdown File](images/07-finder-actions.png)

---

## 5. Terminal File Transfers over SSH (`Ghostty`, `Terminal`, `iTerm2`)

Select a path, hover it, or just have it on screen in the focused pane. Lens looks in this order:

1. **Selection** in the terminal.
2. **Under the mouse**: the row and column under the pointer (Ghostty has no position queries, so Lens works it out from
   the text area's frame), cut to the split pane under it (Rex/tmux borders), and the word there.
3. **The focused pane's recent output** (`rex capture`, else the visible screen): the newest file paths first.

Relative names (`CLAUDE.md`, `docs/a.md`) resolve against the folder of the prompt above them (`me@host:~/src$`,
`~/src ❯`, starship's `~/src  main` line), else Rex's cwd: `~/src/lens` + `CLAUDE.md` →
`/Users/you/src/lens/CLAUDE.md`, offered only when it exists on this Mac. In a pane running `ssh` (Rex reports the
foreground process), paths are on the server: they resolve against the remote prompt's folder and only **SCP remote → local** is offered.

- **SCP local → remote** → the Mark-files picker over the terminal: mark what's on screen (Space, ⌃A, `*.png`, `!rejects`), ⏎ puts them in the line's **Send**: `[Send (this Mac)] → [Server] : [Remote path]`, ⏎ copies, one scp in the background.
- **SCP remote → local** → `[Server] : [Remote path] → [Save to (this Mac)]` (Save to starts at `~/Downloads/`, completes folders on this Mac, made when missing; auto-numbering, nothing is ever overwritten). In an `ssh` pane the line starts on that server at the prompt's folder. Server files kept in a set: right-click → **Download Server Files…**.

![Upload files: the Mark-files picker in upload mode](images/08-terminal-scp.png)

The line is 920 pt wide (the only step wider than the palette), in scp's own order, each part with a small label; the
active part has the accent border, and the command it will run shows under it (`scp -r utm:/srv/a.png ~/Downloads/`).

- **`⌃Y` completes.** Type and the rest of the first match shows greyed after the caret: `⌃Y` (or `→` at the end) takes
  it. On an empty part (or with no ghost) `⌃Y` opens the list; each further `⌃Y` steps down and fills the part with that
  row, `↑↓` step too. Typing filters, never reorders: names starting with the text first, then names containing it.
- **`Tab` / `⇧Tab`** move to the next / previous part (a highlighted row is taken); Tab never completes. **`⏎`** copies
  (in Server it takes the ghost / row and goes on to Remote path). **`⌃R`** swaps the direction, keeping server and path.
  **`Esc`** closes an open list (the typed text comes back), then goes back.
- **Server** rows: the pane's active `ssh` host, `~/external/lens/ssh.ini`, recently used, `~/.ssh/config` (with
  `Include`s), each once and saying where it comes from (`ssh.ini · recent`); `password` marks a `[pam]` server, whose
  Password box shows after ⏎.
- **Remote path** rows come only from Lens's own history (it never lists the server here): every path copied to or from
  that server, newest first, `↓ downloaded · 2 h ago`, `↑ uploaded · last week`, `↑↓ both`, with a count when copied more
  than once; then that server's `ssh.ini` folders. `⌫` on a highlighted path forgets it.

![SCP remote → local: ⌃Y on an empty Remote path lists what you copied with that server](images/20-scp-line-download.png)

![SCP local → remote: the marked files in Send](images/21-scp-line-upload.png)

```ini
# ~/external/lens/ssh.ini (template written on first use; opened with ~/.ssh/config from the menu bar or the pick rows)
[hosts]
mediaserver
pve-226

[mediaserver]
/srv/media
/root/scripts
```

### SSH to server…: panes that start where you work

**SSH to server…** (every terminal; needs Rex) asks Server · Panes · **Then run** · (Password for a `[pam]` server),
then makes a Rex session with the blocks stacked, each logged in with the server's `[ssh]` options and `[rc]` file. Then
run is typed into each pane once the server's prompt shows (`cd /srv/app | tail -f app.log`: ` | ` = one command per
pane), visible and in the shell's history. It starts with what you typed for that server last time, else ssh.ini's
`[run]` line; an empty box types nothing. A pane that shows no prompt in 60 s gets nothing, and a toast says so.

![SSH to server…: Then run prefilled from ssh.ini [run]](images/22-ssh-then-run.png)

```ini
[run]                       # typed into each pane once the prompt shows (first match wins)
prod*  = sudo -iu appsvc | tail -f /var/log/app.log
prompt = [$#%>❯] ?$          # optional: the cursor line that means "logged in"
[ssh]                       # extra ssh options (options and their values only; transfers use ~/.ssh/config)
prod*  = -A -J bastion
```

- **Shared `ControlMaster` connections:** Passphrase-protected SSH keys prompt once via Lens's native panel and reuse the open control socket for subsequent transfers.
- **Non-blocking background transfers:** the popup closes at once (no "Started…" panel; the activity segment and the menu
  bar icon pulse once); the segment shows `↑ 43%` and Activity has scp's live meter (size, rate, time left), output and
  Cancel (see §6). Jobs are named by what they carry: *Upload proj (2 files) → selftest:/tmp/x*; a long path loses its
  middle, never the server's name. A marked folder goes up whole (`scp -r`).

### File sets: mark once, use anywhere

**Mark files on screen…** (row 1 in a terminal that shows files) lists every file and folder the screen shows, each
kept as its full path. Space / Tab mark, `⌃A` marks only the rows the filter shows, the filter takes words, globs and
`!rejects`.

![Mark files on screen](images/14-mark-files.png)

**⏎ → Save to…**: a new set first (its name filled in with the folder), then every existing set with how many of the
marked files are new to it. Typing an existing name turns row 1 into "Add to existing"; a set that already has them all
says so and saves nothing. A file is never added twice.

![Save to…: new set first, existing sets with new / already counts](images/15-save-to.png)

![All already in the set: nothing saved](images/17-already-in-set.png)

**Saved**: ⏎ (Done) closes; or open the set right here, upload it, or mark more.

![Saved: Done, Open here, Upload, Mark more](images/16-saved.png)

A set opens **inside the palette** (here over Finder; in Outlook through **Attach a file set…**); its hint follows the
app (“into your message” in email, “into a folder” in Finder, “into any app” elsewhere; in a terminal ⏎ types the
quoted paths at the prompt): drag one row, or every
marked row (Space, ⌃A for every row shown), into the app; ⌫ takes the marked rows (or the cursor row) out of the set
and ⌘Z puts them back, as in the File Sets window; right-click for the same menu as the File Sets window: Copy, Copy Paths, Show in Finder,
Upload, Zip ▸ (Flat / Keep Folders), Rename…, Remove from Set, Move to Trash…, Delete Set…. Missing files are struck
through with a ✕ and never dragged.

![A set in the palette](images/18-set-in-palette.png)

The **File Sets** window (menu bar **File Sets ▸** only) manages every set: compact, beside the mouse, never full
screen; it stays on top only while Lens or an app you can drop into (mail, a browser, Webex, Finder, a terminal) is in
front; ⌫ removes from the set, files stay on disk; the same right-click menu on a set or its rows; double-click a set (or ⏎) to rename it in place, **New Set…**
starts one as `Untitled set` with its name ready to type. Sets are listed most recently used first.

![File Sets window with a missing file](images/20-file-sets-window.png)

---

## 6. Activity — Background Jobs Everywhere

Nothing Lens does blocks you. Transfers start in the background; **Esc** while any action runs sends it to the
background (**⌘.** cancels); your own actions can be `background = true`.

![Orb activity segment](images/13b-orb-activity.png)

- **Orb activity segment:** grows out of the orb's inner edge while jobs run: a fill with the percentage when known, a
  slow shimmer when not, `2 running` with several. Then **Sent** / **Saved** / **Done**, amber **Review** (a preview is
  ready) or red **Failed**, shrinking to a small glyph that stays until you open Activity: `↑✓` upload done, `↓✓`
  download done, `✕` failed (a glyph, not colour alone, so it never reads as the orb's green ✓). Where there is no orb,
  the menu bar icon carries the same state (↑ / ↓ / ✕ discs). Activity names the app as the palette does (*Outlook Web*,
  not *Google Chrome*).
- **Activity panel** (click the segment, the menu bar, `⌘Y` in the popup, or `Lens activity`): running jobs with
  progress, live output and **Cancel**; finished ones with **Show in Finder**, **Open result**, **Retry** (a download
  retried picks a new name), **Undo** (latest in-place edit) and **Copy output**. History: newest 50 jobs, 7 days.
- **Ready, never auto-pasted:** a rewrite finished in the background waits as *ready*. Opening it shows the usual
  preview; Replace re-checks the app, field and text, and if anything changed the result goes to the clipboard instead.
- **Fair transfers:** 2 at a time per host (the rest wait their turn); starting the same transfer twice is refused;
  quitting with jobs running asks first and they show as *interrupted* (with Retry) next time.

![Activity panel with a running upload](images/13-activity-panel.png)

---

## 7. Anywhere — Cross-App Jira Quick-Open

Set `jira_url = "https://your-org.atlassian.net"` in `~/external/lens/settings.toml`. Whenever a Jira ticket key (e.g., `OPS-421`) is selected or hovered under your cursor in **any app**, Lens offers **Open Jira `OPS-421`** to jump straight to the issue in your browser.

![Jira Quick-Open Anywhere](images/09-jira-anywhere.png)

---

## 7b. Pills: Tools · Recent Files · Recent Screenshots

One palette, three tabs under the header, always the same size and centred on the screen with the mouse (`Tab` / `⇧Tab`, `⌃Tab`, or `←` `→` on an empty filter; each tab keeps its filter and selection until the palette closes). `hyper+s` and `hyper+space` open on Tools, `hyper+x` is the screenshot overlay.

| Tab | What it lists | Keys worth knowing |
|---|---|---|
| **Tools** | Create File · Grammar fast… · SSH & SCP (`SSH ⌘1 · SCP ↓ Download ⌘2 · SCP ↑ Upload ⌘3`) · Format Text (Pretty Print · Table · To Grep · To SQL) · Find Window; below them (Pane Shot only in a terminal, with Rex), under `IN <APP>`, the actions for the app in front, the selection or the item under the mouse (everything above in this guide), numbered on from 7 | `1`–`9` run a row, `⌘⏎` the tool's main action, `⌘S` save the box, `⌘⇧C` copy the result, `⌘E` open the box as an Outlook draft (Text to Table, Grammar fast…) |
| **Recent Files** | Files that changed or arrived (downloads, Desktop, Documents, `/tmp`, folders Lens saves to), newest first, with why and where from | `⏎` does the right thing for the app in front (attach, insert path, reveal, copy); on one picture it opens the floating preview (`Esc` comes back). `Space` marks, `⌘O` open, `⌘⇧R` reveal, `⌘R` rename, `⌘⇧C` copy file |
| **Recent Screenshots** | The screenshot history, newest first, with thumbnails | `⏎` / `⌘O` / double-click the floating preview, `⌘E` editor, `⌘M` merge marked, `⌘T` Copy Text |

`⌘/` shows the keys of the step you are in; `hyper+/` shows every key (`Lens keys --json` prints them). Bansho is not needed for any of this.

---

## 8. Keyboard Shortcuts, Configuration & CLI

### Keyboard Reference

Lens follows Raycast list navigation (and Bansho's old one) everywhere: the same keys move, page, jump and accept in every
panel. Text-editing keys in the search field stay native (`⌃A` `⌃E` `⌃B` `⌃F` `⌃D` `⌃H` `⌃K` `⌃W` `⌃U`), and bare
`J`/`K` only move where there is no text field (Review Drawer, Activity).

| Context | Key | Action |
|---|---|---|
| Anywhere | `⌃⌥⇧⌘Space` | Open / toggle Lens contextual palette |
| Palette (list · pick · ask) | Type text | Fuzzy-filter rows (`word prefix` ranked above subsequence) |
| Palette (list · pick) | `↑` / `↓` · `⌃P` / `⌃N` · `⇧Tab` / `Tab` | Select previous / next row (wraps, skips unavailable rows) |
| Palette (list · pick) | `⌥↑` / `⌥↓` · `PageUp` / `PageDown` | Page up / down (5 rows) |
| Palette (list · pick) | `⌘↑` / `⌘↓` · `Home` / `End` | First / last row |
| Palette (list · pick) | `⌘1` – `⌘9` | Run / choose row 1–9 |
| Palette (list · pick · ask) | `⏎` · `⌤` · `⌃M` · `⌃J` | What the footer names: `⏎ Copy to this Mac`, `⏎ Use this server`, `⏎ Add to set`, `⏎ Open this set`… (never a bare "Run") |
| Palette (every step after the list) | — | The header is a › breadcrumb of the task (`SCP local → remote › Pick files`, `Attach › proj 2`, `Add 9 Finder items › Save to…`); the list step shows the app and context |
| Palette (every step) | `Esc` · `⌃[` | Clear the filter; when empty, go back one step; close only when there is no step behind. The footer says which (`Esc Back` / `Esc Close`). Opened from the Review Drawer (`Tab`), the list's Esc goes back to the drawer |
| Palette (pick · ask) | `⌫` on an empty field | Go back one step |
| Palette (list · pick · ask · preview) | `⌘K` | Open the searchable action menu of the highlighted row or panel (type to filter, `↑↓`/`⌃P`/`⌃N`, `⏎` runs, `Esc` closes); the header `⚙` chip is the settings menu |
| Palette (list · pick · ask) | `⌘L` | Focus the search / input field |
| Palette | `⌘,` | Open `settings.toml` |
| Action list | `⌃C` (or `⌘C` empty search) | Copy the full expanded absolute path of the selected file row |
| Action list | `⌘Y` | Open Activity (background jobs & history) |
| Ask step with *Recent* | `↓` / `↑` · `⌃N` / `⌃P` · `Tab` · `⌘1`–`⌘5` | Highlight a recent value (`⏎` submits it; `Esc` clears the highlight) |
| Running action | `Esc` · `⌘.` | Keep it going in the background · Cancel it |
| Diff preview | `⏎` · `⌃M` · `⌃J` | Replace text in app |
| Diff preview | `⌘D` · `⌘C` | Toggle **Diff** vs. **Final** view · Copy result |
| Diff preview | `⌘K` · `Esc` | `⚙` settings menu · Back one step; the result waits in Activity as *ready* (Open result), so a Haiku run is never lost |
| Message | `Esc` · `⏎` | Dismiss |
| Mark files on screen | `Space` · `Tab` (`⇧` = up) | Mark / unmark the row and step down. While typing in the filter, `Space` types a space |
| Mark files on screen | `⌃A` | Mark every row the filter shows (again: unmark them); rows the filter hides are never touched |
| Mark files on screen | `⌘L` · type | Filter: words, globs `*.png` `**.png` `docs/**/*.pdf` `[A-Z]*`, rejects `!draft`, `*/` = folders |
| Mark files on screen | `↑` / `↓` · `⌃P` / `⌃N` · `⏎` (typing) | Move (and stop typing: `Space` marks again) · Done filtering |
| Mark files on screen | `⏎` | Save…: type a name for a new set (filled in with the folder) or ↑↓ to an existing one (each shows `n new · m already in it`), ⏎ saves, Esc back |
| Saved | `⏎` · `↑↓` · `Esc` | Done (closes) · Open the set here / Upload it / Mark more · Close |
| Mark files on screen | `⌃U` | Send the marks (or the row) with SCP local → remote: they fill the line's Send |
| SCP line (SCP remote → local · SCP local → remote) | `⌃Y` · `→` (at the end) | Take the greyed rest of the first match; on an empty part (or no ghost) open the list, then each `⌃Y` fills the next row |
| SCP line | `Tab` / `⇧Tab` · `↑↓` · `⏎` | Next / previous part (never completes) · Step the list · Copy (in Server: on to Remote path) |
| SCP line | `⌃R` · `⌫` (list) · `Esc` | Swap the direction (server and path kept) · Forget the highlighted path · Close the list (typed text back), then back |
| Mark files on screen | `Esc` · `⌫` on an empty filter | Clear the filter, then back to the action list · Back to the list |
| Mark files on screen (again, same folder) | `⌃A` | Marks made earlier in this folder come back (`2 marked · kept from before · ⌃A clears`): Esc never loses them, saving them to a set clears them; ⌃A clears the kept marks. Kept until Lens quits |
| File set in the palette (Attach a file set…) | drag a row · `Space` / `⌘-click` · `⌃A` | Drag files into the mail (dragging a marked row takes every marked file; a set row in the pick list drags the whole set) · Mark (square checkbox, as in marking) · Mark every row shown |
| File set in the palette | `⏎` · `⌘C` · right-click · type · `Esc` | Copy the files (⌘V where files are accepted; in a terminal ⏎ types the quoted paths at the prompt instead) · Copy paths · Copy / Copy Paths / Show in Finder / Upload / Zip ▸ / Rename / Remove / Trash / Delete set · Filter · Clear the filter, then back (marks stay) |
| File set in the palette | `⌫` · `⌘Z` | Remove the marked rows (or the cursor row) from the set, files stay on disk · Put back (the File Sets window's undo: ⌘Z in either undoes the last remove made in either). Going back is `Esc` only |
| File Sets window | `⌃A` / `⌘A` · `⌘-click` · drag · right-click | Select all / some files; drag them out as the real files (missing / server files stay behind); right-click a set or rows for the palette's menu (Copy, Copy Paths, Show in Finder, Upload, Zip ▸, Rename / Remove, Move to Trash, Delete Set) |
| File Sets window (sidebar) | double-click · `⏎` · `Esc` while renaming | Rename the set in place (⏎ keeps the new name, Esc the old one) |
| File Sets window | `⌫` · `⌘Z` · `⏎` · `⌃N`/`⌃P` · `Esc` | Remove from the set (file stays) · Put back · Show in Finder · Move · Close |
| Review Drawer | `↑` / `↓` · `⌃P` / `⌃N` · `K` / `J` | Navigate detected grammar and clarity issues |
| Review Drawer | `⌥↑` / `⌥↓` · `PageUp` / `PageDown` · `⌘↑` / `⌘↓` · `Home` / `End` | Page · First / last issue |
| Review Drawer | `⌘1` – `⌘9` | Select issue 1–9 (never fixes by itself) |
| Review Drawer | `⏎` · `⌤` · `⌃M` · `⌃J` · `⇧⏎` | Fix selected issue in place · Fix all safe issues in batch |
| Review Drawer | `⌫` / `⌦` / `D` · `A` | Dismiss for session · Add word to personal dictionary |
| Review Drawer | `Tab` · `⌘K` · `⌘,` | Switch to full Actions palette (`Review › Actions`; Esc there comes back to the drawer) · `⚙` Writing & Dictionary menu · Open `settings.toml` |
| Review Drawer | `Esc` · `⌃[` | Close & return focus |
| Activity | `↑` / `↓` · `⌃P` / `⌃N` · `K` / `J` · `⇧Tab` / `Tab` | Select previous / next job |
| Activity | `⌥↑` / `⌥↓` · `PageUp` / `PageDown` · `⌘↑` / `⌘↓` · `Home` / `End` · `⌘1`–`⌘9` | Page · First / last · Job 1–9 |
| Activity | `⏎` · `⌤` · `⌃M` · `⌃J` | Open ready result · Show finished download in Finder · Retry failed job |
| Activity | `⌘.` · `⌘C` · `⌘R` · `⌘Z` | Cancel running job · Copy output · Retry · Undo the latest edit |
| Activity | `⌘,` · `Esc` / `⌃[` | Open `settings.toml` · Close |
| Diff toast (clicked) | `Esc` / `⌃[` · `⌘Z` | Dismiss diff toast · Undo the edit |
| Menu bar | `⌘R` | Reload `settings.toml` |

### Custom Actions & Settings (`~/external/lens/settings.toml`)

```toml
hotkey = "hyper+space"
jira_url = "https://jira.example.com"

# Add custom prompt-backed or shell-backed actions:
[[action]]
id = "summarize-bullets"
title = "Summarize into 3 bullets"
apps = ["email"]
prompt = "Summarize this message into 3 concise bullet points."
```

### Diagnostic CLI Commands

```bash
Lens probe --delay 2          # Inspect exactly what app, field, selection, and entities Lens sees
Lens probe --app com.apple.finder --no-mouse   # Read Finder's selection without bringing it forward
Lens probe --at 1036,300      # Read "under the mouse" at a screen point (mouse not moved)
Lens check-ai [--bench]       # Transparently report Apple Foundation Models status (--bench times warm FM)
Lens doctor [--bench] [--json]# Full diagnostic report (permissions, Apple FM, tools, settings, SSH; --bench times both)
Lens jobs                     # Background jobs + recent activity (--json); Lens activity opens the panel
Lens run terminal-scp-up … --live # Run an action from a terminal, streaming its output (scp's meter)
make install                  # Build, sign, and install to /Applications
make test                     # Run all Swift Testing unit tests
Tests/vm/lens-vm run popup    # Run headless macOS VM GUI verification suite
Tests/vm/lens-vm run review   # Run headless macOS VM Milestone 2 Review Drawer & Undo suite
Tests/vm/lens-vm run darkmode # Run headless macOS VM Dark Mode + orb drag/reset suite
Tests/vm/lens-vm run activity 360   # Background jobs: upload progress, Cancel, queue, ready results
Tests/vm/lens-vm run scp-transfer   # End-to-end scp upload/download, collision numbering & ControlMaster reuse
```

---

## 9. Product Roadmap

This roadmap tracks what is **already shipped** versus the remaining milestones from [`docs/review/GRAMMARLY-PRD.md`](review/GRAMMARLY-PRD.md) so we share one clear view of product priorities.

### Shipped (Complete & Verified)

| Area | Status | What Shipped |
|---|---|---|
| **Milestone 1 — Adaptive Liquid Glass Floating Orb** | **Done** | Unified translucent iris pill (transparent unclipped margins, zero bounding box), live issue badge (`9` / `✓`, red for correctness, blue for clarity-only), right-click quick controls, anchored right under Subject in email |
| **Milestone 2 — Inline Grammarly Experience** | **Done** | Unified local `WritingChecker` (spelling + deterministic grammar/clarity + tech false-positive filter), Anchored Review Drawer (`Fix all safe issues` + full keyboard nav + `Tab` to Actions), click-through-safe Hover Micro-Popover, `~/external/lens/dictionary.txt` + session dismiss, and true atomic in-place Undo |
| **Milestone 3 — Event-Driven Tracking & Underlines** | **Done** | Event-driven `AXTracker` (`AXObserver` for app switch, focus, value, selection, window move/resize + 2.0 s watched-app safety fallback, zero idle work in other apps), 320 ms typing debounce, instant hide-on-scroll + 260 ms settle redraw, and strict-sanitized native + Chrome `AXStaticText`/marker underline geometry (`UnderlineLayout`) |
| **Milestone 4 — Explicit Two-Engine Diff Workspace** | **Done** | Explicit **`Apple FM`** (fast on-device grammar/spelling with retained prewarmed session) vs. **`Haiku`** (flexible grammar/writing polish) controls across Review Drawer, Action Palette, and Menu Bar—greying out whichever engine isn't available—plus per-paragraph accept/reject checkboxes (`DiffHunks`) in the diff preview with `All` / `None` controls |
| **Top macOS Menu Bar** | **Done** | Custom iris template icon, health banner, front-app actions, Last edit, live Activity, Writing & AI, Floating Orb, Folders & Paths, Recent History, Settings & Files |
| **Apple On-Device `FoundationModels`** | **Done** | Offline ~0.7 s plain-text grammar engine + light Markdown fixes (broken backticks, links, bold), transparent `Lens check-ai` & `setup.sh` reporting, automatic `mdgen` fallback |
| **Post-Apply Floating Diff Toast** | **Done** | Compact `before → after` card below the orb with true one-click atomic in-place Undo, `×` / `Esc` dismiss, and reopen from menu bar |
| **Instant Strip Formatting** | **Done** | `lens:strip-formatting` pastes every line as Aptos 12 pt with nothing else (no bold, underline, shadow, size, colour or links) while protecting signatures & quoted threads |
| **Signature & Thread Safety** | **Done** | Hardened `EmailSplit` isolates corporate legal disclaimers, `Get Outlook for iOS` / `Sent from my…` app footers, empty drafts with auto-inserted Outlook signatures, inline `\u{FFFC}` logo lines, multi-paragraph corporate signatures (up to 12 lines, street addresses, `M:`/`Tel:`/`LinkedIn:` contact lines), and multilingual/flattened reply headers with exact UTF-16 `mineLength`; non-overlapping `PopoverLayout` with hover bridge prevents cursor flicker; pre-paste verification + clipboard preservation; never auto-sends |
| **Unified Tahoe Liquid Glass Design & Dark Mode** | **Done** | Single cohesive Tahoe Liquid Glass system (`LensSurface.swift`) across all 6 floating surfaces: regular non-interactive Liquid Glass for panels (`ActivityPanel`, `Palette`, `ReviewDrawer`, `ChangeToast`, `IssuePopover`) and interactive capsules for controls (`Orb`, `ActivityPip`), reliable header `WindowDragGesture` dragging on macOS 26 & 27 with dragged-position memory on resize (`WindowFrameMath`), Reduce Motion honored across all surfaces, ≥ 24 pt hit areas without layout shift, adaptive dual-hairline specular rims, thin-spaced high-contrast `DiffInk` in Light & Dark Mode, crescent optical iris, zero-clipping rounded shadows, hidden compact scrollbars, and draggable per-app orb offsets (`OrbLayout`) |
| **Hardened Local Grammar, Reply & Recent-File Fidelity** | **Done** | Clause-aware deterministic subject–verb agreement rules (including object `"you"` and `i.e.` / `(i)` / hyphenated-compound / NBSP / U-initialism protections from 21 competitor-regression tests), light broken-Markdown fixes outside fenced code (`<10 ms`), `ReplyTidy` preamble/fence/thread stripping, GFM table detection, `RecentFiles` junk/lockfile/partial-download filtering, balanced-paren URLs + quoted/escaped path entity detection, and BOM/curly-apostrophe-safe sorted `DictionaryFile` persistence |
| **Activity — Background Jobs & Diagnostics** | **Done** | Every action as a job: Esc-to-background, orb activity segment + menu bar mirror, Activity panel (live output, real `scp` progress via `script(1)`, Cancel, Retry, Undo, Open result), 2 transfers per host, ready results never auto-paste, email output redacted from disk, `Lens doctor [--bench] [--json]`, `Lens check-ai --bench`, and 5 automated headless VM suites (`popup`, `review`, `darkmode`, `activity`, `scp-transfer`) |
| **Finder, Terminal SCP & Jira** | **Done** | `ssh.ini` + `~/.ssh/config` + MRU host/folder picker, `ControlMaster` reuse, Ghostty split-pane/prompt/`rex` path detection, macOS 26 Finder file-reference URL resolution, Finder `.md` → Outlook `.eml`, cross-app Jira quick-open |

---

### Future Polish & Backlog Ideas

| Area | Idea | Notes |
|---|---|---|
| **Live SSH Pane VM Integration** | Add automated VM test against `utm-ubuntu` for live SSH remote path download | Unit-tested today via real `rex` JSON fixtures |

---

### Explicit Non-Goals (Guardrails)

1. **No browser extensions** — Native macOS Accessibility only.
2. **No cloud accounts, sync, or telemetry** — Config, history, and dictionary remain plain local files.
3. **No ghost-text AI autocomplete while typing** — Lens assists on pause or explicit trigger; never injects predictive text mid-sentence.
4. **No auto-sending** — Lens edits drafts and attaches files; you always click Send.
5. **No live grammar policing in terminals, code editors, or Finder** — Writing checks stay strictly inside Email and Webex.
