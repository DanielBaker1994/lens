# Lens — Visual Product Guide & Roadmap

> **What Lens is:** A lightweight, native macOS (Tahoe Liquid Glass) writing assistant and app-aware command palette. Lens reads your frontmost app, active compose field, text selection, clipboard, and hovered file paths via macOS Accessibility — **no browser extensions, no OCR, no Screen Recording permission, and no cloud accounts**.

---

## At a Glance: Three Ways to Invoke Lens

| Trigger | Where It Lives | Best For |
|---|---|---|
| **Floating Lens Orb** | Anchored directly under the Subject line in email, or quietly on the right edge in other apps | Clicking to open Lens, seeing Grammar fast working / ✓ / ✕, or right-clicking to hide it in an app |
| **Top macOS Menu Bar** | Lens iris icon in the macOS menu bar | Opening Lens, screenshots, running jobs, reading the log |
| **Global Hotkey** | `⌃⌥⇧⌘Space` (`hyper+space`, configurable) | Zero-mouse keyboard workflows across Email, Webex, Terminal, Finder |

---

## Complete Feature Matrix (Shipped Today)

| Surface | Trigger Context | Supported Actions | Engine / Safety |
|---|---|---|---|
| **Email** *(Outlook Desktop, Outlook Web, Gmail)* | Writing in a message body | **Grammar fast…** · **Strip formatting** | One stateless `claude -p` per polish (Sonnet or Haiku, ~1.3 s), written in the window and copied on request; signatures & quoted threads untouched |
| **Email** *(Replies)* | Typing above a quoted thread, or a message open in the reading pane | **Grammar fast…** with **Thread context** (reads the thread as read-only context, Sonnet / Haiku) | Written in the window, copied on request; never auto-sends |
| **Email** *(Outlook + Markdown clipboard)* | Clipboard contains Markdown | **Paste Markdown as formatted email** *(ranked above the writing rows)* | Local `mdgen email` HTML conversion (no AI) |
| **Webex** *(100% token-free)* | Writing in chat / any chat | **Grammar fast…** · **Attach recent file to this chat…** | Copy for Webex keeps valid Webex Markdown; 14-day recent file picker; never auto-sends |
| **Terminal** *(Ghostty, Terminal, iTerm2)* | Local or remote path selected, hovered, or cwd-resolved | **SCP local → remote** · **SCP remote → local** *(ssh pane, or once server folders are known)* | One line in scp's order (`[Server] : [Remote path] → [Save to]`, `[Send] → [Server] : [Remote path]`), `⌃Y` completes (ghost text, then the list); servers from active `ssh` + `~/external/lens/ssh.ini` + MRU + `~/.ssh/config`; Remote path from the paths you copied with that server (direction + age), then `ssh.ini` folders; `ControlMaster` passphrase reuse; never overwrites downloads; `⌃C` copies the full path; in an `ssh` pane the header names the server; after the first step the header is the task's breadcrumb (**SCP local → remote › Pick files**); header `⚙` menu: **Edit Servers & Folders…** (`ssh.ini`), **Edit SSH Config…**, **Open File Sets…** (plus **Pin Local Folder…**, **Pin Server Folder…** and the Clear rows) |
| **Finder** | One or more files selected | **SCP local → remote** · **Open Markdown as Outlook draft** *(for `.md`)* | Background `scp` upload; local `mdgen email --open` `.eml` draft |

---

## 1. Top macOS Menu Bar (Mission Control)

Clicking the **Lens iris icon** in the top macOS menu bar opens a short native menu (torn down 2026-12-21 to what is used; the removed rows and where each lives now are in `docs/UI-SURFACES.md` §1):

- **Health rows**, only when something is wrong: Allow Permissions…, `<key> Is Used by Another App`.
- **Open Lens** (`⌃⌥⇧⌘S`, Hyper+S) and **Screenshot** (`⌃⌥⇧⌘X`).
- **Activity rows**, only while jobs run or have an unseen result: click shows the job, hold ⌥ to turn the row into **Cancel**, then **Show All Activity…** (`⌘Y`).
- **View Logs…** (the Lens Logs window: path, version, live log, filter, Copy Path / Reveal in Finder / Open in TextEdit / Copy All).
- **Quit Lens** (`⌘Q`).

![Top macOS Menu Bar](images/01-menubar.png)

---

## 2. Email Writing Assistant (Outlook Desktop, Outlook Web & Gmail)

Lens treats email as its primary writing surface — combining Grammar fast polishing, clean formatting tools, and strict safety guards around signatures and reply threads.

### 2.1 Adaptive Liquid Glass Floating Orb (Anchored Under Subject)

While composing an email, Lens docks a translucent **Liquid Glass capsule** directly underneath the Subject line — close to your eyes and cursor instead of stranded at the far edge of the screen.

- **Transparent surrounding margin:** Only the frosted capsule and its soft ambient shadow are visible — zero rectangular bounding box.
- **Draggable with per-app memory:** Drag the orb anywhere (≥ 4 pt travel; clicks under 4 pt still open Lens) and Lens remembers the offset per app (`orb.offsetX/Y.<bundleID>`), always clamped inside the visible screen. Right-click → **Reset Orb Position** snaps it right back to its default anchor.
- **Grammar fast status:** The orb shows working while any polish runs, then a green checkmark (`✓`) or a red `✕` (2 minutes, or until you next use Lens); a click opens that result. It is not a checker: Lens no longer watches what you type in other apps.
- **Right-click quick controls:** Right-click the orb for *Open Lens*, *Strip Formatting* (email), *Grammar fast…*, *Reset Orb Position* (when moved), *Hide Orb in ⟨app⟩* and *Keyboard Shortcuts…*.

![Floating Orb Under Email Subject](images/02-email-orb.png)

*Close-up of the adaptive Liquid Glass capsule:*

![Close-up of the Liquid Glass Orb](images/02b-orb-detail.png)


---

### 2.2 Context-Aware Email Action Palette

Clicking the orb or pressing `⌃⌥⇧⌘Space` opens a compact command palette anchored right below the orb. Only actions relevant to the exact draft state appear:

1. **Paste Markdown as formatted email** *(Instant)* — Promoted above the writing rows whenever your clipboard holds Markdown in Outlook Desktop or Outlook Web. Converts Markdown cleanly to Outlook-safe HTML locally with no AI call.
2. **File Sets** (Tools row 4, in every app) — pick a set: it opens in a compact palette beside the message (never over it); drag its files into the mail.
3. **Grammar fast…** — Polishes your text with Sonnet or Haiku in its own window: one fresh, stateless Claude call (about 1.3 s), a visible `Polishing · Sonnet · 4 s` status with Cancel, and a plain one-sentence error with Retry. The clipboard changes only when you copy.
4. **Grammar fast… with Thread context** *(Outlook)* — Turns rough notes (or a finished draft, or nothing) into a reply that fits the thread: who is who, what is still open, the tone people use. The thread is read from the quoted chain or the reading pane, never the attachments.
5. **Strip formatting** *(Instant, no AI)* — Strips pasted bold, underline, shadows, highlights, and mismatched fonts/sizes so every line becomes Outlook's default: one font (Aptos), one size (12 pt), black, no styling, like text pasted from a browser's address bar; blank lines between paragraphs stay. Resets cleanly to your email client's default body font (e.g., Aptos 12).

![Email Action Palette](images/03-email-palette.png)

---

### 2.3 Writing Engine & Privacy

Lens has one writing engine, and it runs only when you ask:

| Tier | Engine | Latency | Network / Privacy | Used For |
|---|---|---|---|---|
| **Grammar fast…** | `claude -p` (Sonnet or Haiku), one fresh call per polish, no session | ~1.2–1.4 s | Explicit user trigger only; your text goes to Claude, nothing else runs | Grammar and spelling polish, rewrites, and replies that use the email thread (`<thread>` tags) |

Run `Lens doctor` anytime for a status report: the `Grammar fast`, `Grammar session`, `Grammar last` and `mdgen` lines say whether Claude is found and how the last polish went. The grammar ⚙ menu and `⌘K` have `Test Claude` and `Show Files`.

---

## 3. Webex Messaging (100% Token-Free)

Lens supports **Cisco Webex** without requiring any API tokens or bots:

- **Grammar fast…:** Cleans up typos and grammar; **Copy for Webex** keeps valid Webex Markdown (inline code, bold, bullet lists, tables as a code block) and line breaks.
- **Polish or rewrite…:** Rewrites messages in chat voice — never adds email greetings (`Hi Sarah,`) or sign-offs (`Best, Daniel`).
- **Attach recent file to this chat…:** Opens a fuzzy-searchable picker of files modified in the last **14 days** across `~/Downloads`, `~/Desktop`, and `~/Documents`. Selecting a file pastes the attachment directly into the open Webex composer — **never auto-sends**.

---

## 4. Finder File Workflows

Select one or more files in Finder and press `⌃⌥⇧⌘Space` (or click the right-edge Lens orb):

- **SCP local → remote** — The selection is Send; type or `⌃Y` the server and the remote folder on one line (§5) and ⏎ uploads in the background via `scp`. Works whichever Finder pane has focus (sidebar included) and on macOS 26's file-reference URLs.
- **File Sets** (Tools row 4) — The folder's files, your selection already marked: ⏎ goes to **Save to…**: a new set named after the folder (type to rename it), or an existing set with `n new · m already in it`; a file is never added twice. Then **Saved**: Done, Open here, Upload, Mark more.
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

- **SCP local → remote** → the file picker over the terminal: mark what's on screen (Space, ⌃A, `*.png`, `!rejects`), ⏎ puts them in the line's **Send**: `[Send (this Mac)] → [Server] : [Remote path]`, ⏎ copies, one scp in the background.
- **SCP remote → local** → `[Server] : [Remote path] → [Save to (this Mac)]` (Save to starts at `~/Downloads/`, completes folders on this Mac, made when missing; auto-numbering, nothing is ever overwritten). In an `ssh` pane the line starts on that server at the prompt's folder. Server files kept in a set: right-click → **Download Server Files…**.

![Upload files: the file picker in upload mode](images/08-terminal-scp.png)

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

**File Sets** (Tools row 4, every app) lists the files of the app in front, then your saved sets. Over a terminal: every
file and folder the screen shows; over Finder: the open folder, your selection already marked. Each is
kept as its full path. Space / Tab mark, `⌃A` marks only the rows the filter shows, the filter takes words, globs and
`!rejects`.

![File Sets over a terminal](images/14-mark-files.png)

**⏎ → Save to…**: a new set first (its name filled in with the folder), then every existing set with how many of the
marked files are new to it. Typing an existing name turns row 1 into "Add to existing"; a set that already has them all
says so and saves nothing. A file is never added twice.

![Save to…: new set first, existing sets with new / already counts](images/15-save-to.png)

![All already in the set: nothing saved](images/17-already-in-set.png)

**Saved**: ⏎ (Done) closes; or open the set right here, upload it, or mark more.

![Saved: Done, Open here, Upload, Mark more](images/16-saved.png)

A set opens **inside the palette** (here over Finder; in Outlook through **File Sets** too); its hint follows the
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

## 7b. Pills: Tools · Recent Files · Recent Screenshots

One palette, three tabs under the header, always the same size and centred on the screen with the mouse (`Tab` / `⇧Tab`, `⌃Tab`, or `←` `→` on an empty filter; each tab keeps its filter and selection until the palette closes). `hyper+s` and `hyper+space` open on Tools, `hyper+x` is the screenshot overlay.

| Tab | What it lists | Keys worth knowing |
|---|---|---|
| **Tools** | Create File · Grammar fast… · Format Text (Pretty Print · Table · To Grep · To SQL · Timestamp) · File Sets · Quit a Stuck App · SSH & SCP (`SSH ⌘1 · SCP ↓ Download ⌘2 · SCP ↑ Upload ⌘3`) · Chrome Tabs & Bookmarks; below them (Pane Shot only in a terminal, with Rex), under `IN <APP>`, the actions for the app in front, the selection or the item under the mouse (everything above in this guide), numbered on from 8 | `1`–`9` run a row, `⌘⏎` the tool's main action, `⌘S` save the box, `⌘⇧C` copy the result, `⌘E` open the box as an Outlook draft (Text to Table, Grammar fast…) |
| **Recent Files** | Files that changed or arrived (downloads, Desktop, Documents, `/tmp`, folders Lens saves to), newest first, with why and where from | `⏎` does the right thing for the app in front (attach, insert path, reveal, copy); on one picture it opens the floating preview (`Esc` comes back). `Space` marks, `⌘O` open, `⌘⇧R` reveal, `⌘R` rename, `⌘⇧C` copy file |
| **Recent Screenshots** | The screenshot history, newest first, with thumbnails | `⏎` / `⌘O` / double-click the floating preview, `⌘E` editor, `⌘M` merge marked, `⌘T` Copy Text |

`⌘/` shows the keys of the step you are in; `hyper+/` shows every key (`Lens keys --json` prints them). Bansho is not needed for any of this.

---

## 8. Keyboard Shortcuts, Configuration & CLI

### Keyboard Reference

Lens follows Raycast list navigation (and Bansho's old one) everywhere: the same keys move, page, jump and accept in every
panel. Text-editing keys in the search field stay native (`⌃A` `⌃E` `⌃B` `⌃F` `⌃D` `⌃H` `⌃K` `⌃W` `⌃U`), and bare
`J`/`K` only move where there is no text field (Activity).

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
| Palette (every step) | `Esc` · `⌃[` | Clear the filter; when empty, go back one step; close only when there is no step behind. The footer says which (`Esc Back` / `Esc Close`). |
| Palette (pick · ask) | `⌫` on an empty field | Go back one step |
| Palette (list · pick · ask · preview) | `⌘K` | Open the searchable action menu of the highlighted row or panel (type to filter, `↑↓`/`⌃P`/`⌃N`, `⏎` runs, `Esc` closes); the header `⚙` chip is the settings menu |
| Palette (list · pick · ask) | `⌘L` | Focus the search / input field |
| Action list | `⌃C` (or `⌘C` empty search) | Copy the full expanded absolute path of the selected file row |
| Action list | `⌘Y` | Open Activity (background jobs & history) |
| Ask step with *Recent* | `↓` / `↑` · `⌃N` / `⌃P` · `Tab` · `⌘1`–`⌘5` | Highlight a recent value (`⏎` submits it; `Esc` clears the highlight) |
| Running action | `Esc` · `⌘.` | Keep it going in the background · Cancel it |
| Diff preview | `⏎` · `⌃M` · `⌃J` | Replace text in app |
| Diff preview | `⌘D` · `⌘C` | Toggle **Diff** vs. **Final** view · Copy result |
| Diff preview | `⌘K` · `Esc` | `⚙` settings menu · Back one step; the result waits in Activity as *ready* (Open result), so a Haiku run is never lost |
| Message | `Esc` · `⏎` | Dismiss |
| File Sets | `Space` · `Tab` (`⇧` = up) | Mark / unmark the row and step down. While typing in the filter, `Space` types a space |
| File Sets | `⌃A` | Mark every row the filter shows (again: unmark them); rows the filter hides are never touched |
| File Sets | `⌘L` · type | Filter: words, globs `*.png` `**.png` `docs/**/*.pdf` `[A-Z]*`, rejects `!draft`, `*/` = folders |
| File Sets | `↑` / `↓` · `⌃P` / `⌃N` · `⏎` (typing) | Move (and stop typing: `Space` marks again) · Done filtering |
| File Sets | `⏎` | Save…: type a name for a new set (filled in with the folder) or ↑↓ to an existing one (each shows `n new · m already in it`), ⏎ saves, Esc back |
| Saved | `⏎` · `↑↓` · `Esc` | Done (closes) · Open the set here / Upload it / Mark more · Close |
| File Sets | `⌃U` | Send the marks (or the row) with SCP local → remote: they fill the line's Send |
| SCP line (SCP remote → local · SCP local → remote) | `⌃Y` · `→` (at the end) | Take the greyed rest of the first match; on an empty part (or no ghost) open the list, then each `⌃Y` fills the next row |
| SCP line | `Tab` / `⇧Tab` · `↑↓` · `⏎` | Next / previous part (never completes) · Step the list · Copy (in Server: on to Remote path) |
| SCP line | `⌃R` · `⌫` (list) · `Esc` | Swap the direction (server and path kept) · Forget the highlighted path · Close the list (typed text back), then back |
| File Sets | `Esc` · `⌫` on an empty filter | Clear the filter, then back to the action list · Back to the list |
| File Sets (again, same folder) | `⌃A` | Marks made earlier in this folder come back (`2 marked · kept from before · ⌃A clears`): Esc never loses them, saving them to a set clears them; ⌃A clears the kept marks. Kept until Lens quits |
| File set in the palette | drag a row · `Space` / `⌘-click` · `⌃A` | Drag files into the mail (dragging a marked row takes every marked file; a set row in the pick list drags the whole set) · Mark (square checkbox, as in marking) · Mark every row shown |
| File set in the palette | `⏎` · `⌘C` · right-click · type · `Esc` | Copy the files (⌘V where files are accepted; in a terminal ⏎ types the quoted paths at the prompt instead) · Copy paths · Copy / Copy Paths / Show in Finder / Upload / Zip ▸ / Rename / Remove / Trash / Delete set · Filter · Clear the filter, then back (marks stay) |
| File set in the palette | `⌫` · `⌘Z` | Remove the marked rows (or the cursor row) from the set, files stay on disk · Put back (the File Sets window's undo: ⌘Z in either undoes the last remove made in either). Going back is `Esc` only |
| File Sets window | `⌃A` / `⌘A` · `⌘-click` · drag · right-click | Select all / some files; drag them out as the real files (missing / server files stay behind); right-click a set or rows for the palette's menu (Copy, Copy Paths, Show in Finder, Upload, Zip ▸, Rename / Remove, Move to Trash, Delete Set) |
| File Sets window (sidebar) | double-click · `⏎` · `Esc` while renaming | Rename the set in place (⏎ keeps the new name, Esc the old one) |
| File Sets window | `⌫` · `⌘Z` · `⏎` · `⌃N`/`⌃P` · `Esc` | Remove from the set (file stays) · Put back · Show in Finder · Move · Close |
| Activity | `↑` / `↓` · `⌃P` / `⌃N` · `K` / `J` · `⇧Tab` / `Tab` | Select previous / next job |
| Activity | `⌥↑` / `⌥↓` · `PageUp` / `PageDown` · `⌘↑` / `⌘↓` · `Home` / `End` · `⌘1`–`⌘9` | Page · First / last · Job 1–9 |
| Activity | `⏎` · `⌤` · `⌃M` · `⌃J` | Open ready result · Show finished download in Finder · Retry failed job |
| Activity | `⌘.` · `⌘C` · `⌘R` · `⌘Z` | Cancel running job · Copy output · Retry · Undo the latest edit |
| Activity | `Esc` / `⌃[` | Close |
| Diff toast (clicked) | `Esc` / `⌃[` · `⌘Z` | Dismiss diff toast · Undo the edit |

### Custom actions (an optional TOML file, developers only: see README "Development")

```toml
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
Lens doctor [--json]           # Full diagnostic report (permissions, Claude / Grammar lines, tools, SSH)
Lens jobs                     # Background jobs + recent activity (--json); Lens activity opens the panel
Lens run terminal-scp-up … --live # Run an action from a terminal, streaming its output (scp's meter)
make install                  # Build, sign, and install to /Applications
make test                     # Run all Swift Testing unit tests
Tests/vm/lens-vm run popup    # Run headless macOS VM GUI verification suite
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
| **Milestone 1 — Adaptive Liquid Glass Floating Orb** | **Done** | Unified translucent iris pill (transparent unclipped margins, zero bounding box), working / ✓ / ✕ for Grammar fast (the live issue badge was removed 2026-12-31), right-click quick controls, anchored right under Subject in email |
| **Milestone 2 — Inline Grammarly Experience** | **Removed 2026-12-31** | The live checker (`WritingChecker`, Review Drawer, Hover Micro-Popover, `dictionary.txt`, dismissed suggestions) is gone; Grammar fast… is the one grammar path, and the in-place Undo remains for Strip formatting and pastes |
| **Milestone 3 — Event-Driven Tracking & Underlines** | **Removed 2026-12-31** | Underlines, typing debounce and hover / scroll monitors are gone; `AXTracker` now listens to focus / window events only |
| **Milestone 4 — Explicit Engine Choice** | **Done** | **Sonnet** (default) vs. **Haiku** in Grammar fast…, one stateless `claude -p` per polish, visible status, Cancel and Retry; per-paragraph accept/reject checkboxes (`DiffHunks`) in the diff preview with `All` / `None` controls |
| **Top macOS Menu Bar** | **Done** | Open Lens, Screenshot, running jobs, View Logs…, Quit (plus permission and hotkey-clash rows only when something is wrong) |
| **Post-Apply Floating Diff Toast** | **Done** | Compact `before → after` card below the orb with true one-click atomic in-place Undo, `×` / `Esc` dismiss, and reopen from menu bar |
| **Instant Strip Formatting** | **Done** | `lens:strip-formatting` pastes every line as Aptos 12 pt with nothing else (no bold, underline, shadow, size, colour or links) while protecting signatures & quoted threads |
| **Signature & Thread Safety** | **Done** | Hardened `EmailSplit` isolates corporate legal disclaimers, `Get Outlook for iOS` / `Sent from my…` app footers, empty drafts with auto-inserted Outlook signatures, inline `\u{FFFC}` logo lines, multi-paragraph corporate signatures (up to 12 lines, street addresses, `M:`/`Tel:`/`LinkedIn:` contact lines), and multilingual/flattened reply headers with exact UTF-16 `mineLength`; pre-paste verification + clipboard preservation; never auto-sends |
| **Unified Tahoe Liquid Glass Design & Dark Mode** | **Done** | Single cohesive Tahoe Liquid Glass system (`LensSurface.swift`) across the floating surfaces: regular non-interactive Liquid Glass for panels (`ActivityPanel`, `Palette`, `ChangeToast`) and interactive capsules for controls (`Orb`, `ActivityPip`), reliable header `WindowDragGesture` dragging on macOS 26 & 27 with dragged-position memory on resize (`WindowFrameMath`), Reduce Motion honored across all surfaces, ≥ 24 pt hit areas without layout shift, adaptive dual-hairline specular rims, thin-spaced high-contrast `DiffInk` in Light & Dark Mode, crescent optical iris, zero-clipping rounded shadows, hidden compact scrollbars, and draggable per-app orb offsets (`OrbLayout`) |
| **Hardened Local Grammar, Reply & Recent-File Fidelity** | **Done** | `ReplyTidy` preamble/fence/thread stripping, GFM table detection, `RecentFiles` junk/lockfile/partial-download filtering, balanced-paren URLs + quoted/escaped path entity detection |
| **Activity — Background Jobs & Diagnostics** | **Done** | Every action as a job: Esc-to-background, orb activity segment + menu bar mirror, Activity panel (live output, real `scp` progress via `script(1)`, Cancel, Retry, Undo, Open result), 2 transfers per host, ready results never auto-paste, email output redacted from disk, `Lens doctor [--json]`, and automated headless VM suites (`popup`, `grammar-fast`, `darkmode`, `activity`, `scp-transfer`) |
| **Finder, Terminal SCP & Jira** | **Done** | `ssh.ini` + `~/.ssh/config` + MRU host/folder picker, `ControlMaster` reuse, Ghostty split-pane/prompt/`rex` path detection, macOS 26 Finder file-reference URL resolution, Finder `.md` → Outlook `.eml`, cross-app Jira quick-open |

---

### Future Polish & Backlog Ideas

| Area | Idea | Notes |
|---|---|---|
| **Live SSH Pane VM Integration** | Add automated VM test against `testbox` for live SSH remote path download | Unit-tested today via real `rex` JSON fixtures |

---

### Explicit Non-Goals (Guardrails)

1. **No browser extensions** — Native macOS Accessibility only.
2. **No cloud accounts, sync, or telemetry** — Config and history remain plain local files.
3. **No ghost-text AI autocomplete while typing** — Lens assists on pause or explicit trigger; never injects predictive text mid-sentence.
4. **No auto-sending** — Lens edits drafts and attaches files; you always click Send.
5. **No live checking anywhere** — Lens does not watch what you type in other apps; Grammar fast… runs only when you ask.
