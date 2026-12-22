# Lens

```bash
hyper+s                         # anywhere: the one palette key, opened on the tab you last ran something from, Tools at first (tabs Tools · Recent Files · Recent Screenshots; Tab / ⇧Tab switch; hyper+s again = next tab; on Tools: its six rows, then the actions for the active app, field, selection, or item under the mouse)
hyper+x                         # screenshot overlay (lens-shot, Lens's own helper)
make install                    # build, sign, install to /Applications via ~/.dotfiles/setup.sh apps
Lens probe                      # inspect what Lens sees in the app in front (--json, --delay 2, --app ID, --at X,Y)
Lens jobs                       # background jobs and recent activity (--json); Lens activity opens the panel
Lens permissions [--wait]       # the running app asks for each missing permission, one at a time; prints granted / asked / still missing
Lens doctor [--bench] [--json]  # permissions (the running app's four), Apple FM, tools, settings, SSH (--bench times the warm model)
Lens check-ai [--bench]         # Apple FM usable? exit 0/1 (--bench adds warm latency)
```

An app-aware macOS command palette: press `⌃⌥⇧⌘S` (`hyper+s`) or click the high-contrast right-edge Lens button, and Lens detects **which app** (and browser URL), **what you selected or are typing in**, and **what file path or Jira key is under your mouse** (via Accessibility + `rex` terminal context — no OCR or Screen Recording permission required).

Every action belongs to the app in front. Nothing generic. See **[docs/SHOWCASE.md](docs/SHOWCASE.md)** for a full visual product walkthrough with screenshots and the current roadmap.

| Where you are | What you get |
|---|---|
| **Outlook desktop, Outlook Web, Gmail** | **Review N issues** (row 1 when the orb found issues: opens the Review Drawer; also in the menu bar), **Attach a file set…** (first once a set exists), **Fix grammar & spelling · Apple FM** or **Fix & polish writing · Haiku** (you pick it explicitly: **Apple FM**, on-device in ~0.7 s offline with zero Markdown, greyed out when unavailable, or **Haiku** via `mdgen polish`; there is no automatic fallback; protects signatures and quoted threads; a diff preview before anything is applied, `⏎` alone polishes; remembers recent instructions), **Paste Markdown as formatted email** (Outlook desktop & Outlook Web when clipboard holds Markdown; ranked above the writing rows), **Strip formatting** (instantly clears bold, underlines, shadows, and foreign fonts/sizes back to the email's default body font) |
| **Email, Webex, browsers, Slack, Teams, Notes, TextEdit, Messages, terminals** | **Grammar fast…** (Tools row 2; menu bar **Grammar Fast…**, orb menu, header ⚙ Writing): paste a block into one box (prefilled with the clipboard), pick Haiku · Sonnet · Apple FM (`⌘1`–`⌘3`), `⌘⏎` polishes it in the window and shows the result under the text; the clipboard is untouched until you copy it (`⌃C`, `⌘⇧C` or the Copy button). `⌘P` shows the engine's prompt, `⌘H` a history of the last 30 polishes. **In Outlook (desktop or Outlook Web) it can read the email thread**: the quoted chain under your text in a reply, else the message open in the reading pane (never attachments). A **Thread context** chip (`⌘T`, on by default) and a line `Thread: 4 messages · Anna, Raj, you · 1.2k words` appear; click the line to see exactly what is sent. With it on, `⌘⏎` sends your box (a finished draft, rough notes like "say yes to thursday, ask raj for the numbers", or nothing) and the thread to Sonnet or Haiku, which writes a reply that fits who is who and the tone of the thread (`Replied with thread · 2.4s · Sonnet · 4 messages`). Apple FM cannot use the thread (Sonnet runs instead). A guard refuses prefaces, fences, front matter and big length changes |
| **Webex** *(token-free)* | **Review N issues** (row 1 when the orb found issues), **Fix grammar & spelling · Apple FM**, **Fix & polish writing · Haiku** (keeps valid Webex Markdown), **Attach recent file to this chat…** (pastes into the open chat box; never sends) |
| **Ghostty / Terminal / iTerm2** | **SCP remote → local** (in an `ssh` pane, or once Lens knows server folders) and **SCP local → remote** (local panes: the Mark-files picker first, ⏎ puts what you marked in Send): one line in scp's order, `[Server] : [Remote path] → [Save to]` or `[Send] → [Server] : [Remote path]` (920 pt wide). `⌃Y` completes: the rest of the first match shows greyed after the caret and `⌃Y` (or `→` at the end) takes it; on an empty part `⌃Y` opens the list and each further `⌃Y` (or `↑↓`) fills the next row. `Tab` / `⇧Tab` move between parts (never complete), `⏎` copies (in Server: on to Remote path), `⌃R` swaps the direction, `⌫` on a highlighted path forgets it, `Esc` closes the list. Remote path completes from what you copied with that server before (Lens never lists the server here): newest first, `↓ downloaded · 2 h ago`, `↑ uploaded · last week`, `↑↓ both`, then its `ssh.ini` folders; Save to completes folders on this Mac (default `~/Downloads/`, made when missing, nothing overwritten). In an `ssh` pane the line starts on that server at the prompt's folder. Relative names on screen resolve against Rex's cwd or the shell prompt's folder. Servers: active `ssh` host, `ssh.ini`, recent, `~/.ssh/config` (each row says which; `password` for `[pam]`). Menu bar group C has the same two rows (**SCP Remote → Local…**, **SCP Local → Remote…**). `⌃C` (or `⌘C` with an empty search) copies a path row's full path (`/Users/…`, or the server path as written). Menu bar **Folders & Paths ▸** pins folders (⌥); clicking a server folder opens **SCP remote → local** at that folder. **Mark files on screen…** (row 1 when the screen shows files): every file and folder the terminal shows (`ls`, `git status`, `grep -n`, `ls -l`…), each kept as its full path (prompt folder or Rex cwd + the name; in an `ssh` pane `host:path`, from the prompt, nothing checked). Filter with words, globs (`*.png`, `**.png`, `docs/**/*.pdf`) and rejects (`!draft`); `Space`/`Tab` mark, `⌃A` marks every row shown (only those), `⏎` opens **Save…** (new set first, its name filled in; or an existing set, each showing how many of the marks are new to it; a file is never added twice), then **Saved** (⏎ closes; Open here, Upload, Mark more), `⌃U` sends the marks with **SCP local → remote**. Marks are kept per folder until Lens quits: Esc never loses them, reopening in the same folder brings them back (`⌃A` clears them), saving them to a set clears them |
| **Ghostty / Terminal / iTerm2** *(always)* | **SSH to server…** (typing `ssh` or a server's name finds it): Server (completions from `~/.ssh/config` + `Include`s and `ssh.ini`, recent first; any name works) · `Tab` · Panes (1–8, empty = 2) · `Tab` · Then run (typed into each pane after login, `cd /srv/app \| tail -f app.log` = one command per pane; starts with what you typed for that server last time, else its `[run]` line; empty = nothing typed) · `Tab` · `Log in with a password` (a checkbox for any server that is not `[pam]`: a PAM or password-only login with no key; `Space` toggles it, off every time) · Password (a `[pam]` server, or with the box on; hidden, `⌘V` pastes; sshpass gets it through its environment, no second prompt in the pane) · `⏎`. Lens kills the Rex session named after the server if there is one, makes a new one with the blocks stacked top to bottom in equal rows, each running `Lens ssh SERVER` (the server's `[ssh]` options and `[rc]` file as its bash rc), and brings the terminal back in front (AeroSpace when it runs). Once a pane shows the server's prompt (past a password or one-time code, up to 60 s) Lens types its Then run command there, visible and in the shell's history; a pane that shows none gets nothing and a toast says **Didn't see a prompt on SERVER: nothing typed**. Needs Rex (the row says **Needs Rex** otherwise; Rex.app must be installed, and its Remote Control setting lets Lens show the new session). From a terminal: `Lens ssh-space SERVER [PANES] [--run "CMD \| CMD"] [--password]` (`--password`: ask for the password on any server; without `--run`: the `[run]` line) |
| **Finder** *(files selected)* | **SCP local → remote** (the selection is Send; menu bar **SCP Local → Remote…**), **Open Markdown as Outlook draft** (when `.md`/`.markdown` files are selected), **Add selected files to a set…** (straight to **Save to…**: a new set named after the folder, or an existing set showing how many are new to it; then **Saved**: Done, Open here, Upload) |
| **Outlook / Outlook Web / Gmail** *(once a set exists)* | **Attach a file set…**: drag a set straight from the list (all its files), or open it to see its files in the palette and drag one, some (`Space` / `⌘-click` marks, `⌃A` marks every row shown) or all of them into the mail; right-click for copy, Finder, zip, remove, delete |
| **Anywhere** | **Open Jira `{entity}`** when `jira_url` is set in settings |

Keys in the popup: type to filter, `↑`/`↓` (`⌃N`/`⌃P`, `Tab`), `⌥↑`/`⌥↓` page, `⌘↑`/`⌘↓` first/last, `⌘1`–`⌘9` run row, `⏎` run, `⌘K` searchable actions of the row or panel (`⚙` is the settings chip), `Esc` clears the filter, then goes back one step, and closes only when nothing is behind (the footer says `Esc Back` or `Esc Close`; from the Review Drawer's `Tab` it goes back to the drawer; in preview: `⏎` replace, `⌘C` copy, `⌘D` toggle Diff/Final, `Esc` back, and the result waits in Activity as ready). Full table: `docs/SHOWCASE.md` → Keyboard Reference.

## File sets: files from anywhere, as one folder

A set is a named list of full paths (nothing is copied). Make one from a terminal (**Mark files on screen…**), from
Finder (**Add selected files to a set…**, the same Save to… step) or by dropping files on the **File Sets** window (menu bar **File Sets ▸**,
the menu bar only; sets otherwise open inside the palette). It opens small beside the mouse (never
full screen, so the app you drag into stays in view) and lists a set's files with the folder each lives in: `⌃A` (or `⌘A`) /
`⌘-click`, then drag them into Outlook, Slack, Finder or an upload box; `⌫` takes files out of the set (they stay on
disk, `⌘Z` puts them back; the same in a set opened in the palette, one undo for both). A set and its items get the same right-click menu here and in the palette: Copy · Copy
Paths · Show in Finder · Upload… · **Zip ▸** Flat / Keep Folders (`~/Downloads/<set>.zip`, flat with `Makefile (twigly)`
for clashing names, or one folder per parent) · **Rename…** · Remove from Set · **Move to Trash…** (the one action that
touches files, and asks first) · **Delete Set…** (the list only, Undo for 30 s). Rename a set in place: double-click it
or press ⏎ in the sidebar (in the palette, Rename… opens the name field). Sets are listed most recently used first. A file that is moved or deleted stays listed, struck
through with a ✕ (animated when it happens while you look), and is left out of drags and zips; it comes back if the
file does. Server files (`host:path`) are listed but can't be dragged.

Uploading sets: in a terminal, **SCP local → remote** lists your sets under the screen's files (**FILE SETS**, each
with its file count). `Space` marks a whole set, `→` opens it (all its files marked, missing ones ✕ and left out; unmark
what you don't want), and `→` on a folder on screen opens it one level. `←` goes back with your marks kept, so marks from
the screen, sets and folders go up as one upload (⏎ puts them in the SCP line's Send). A whole set on its own offers a
subfolder named after the set in Remote path (made on the server first). The set menus open the same line: the File
Sets window (right-click **Upload…**), the menu bar (**File Sets ▸ NAME ▸ Upload to Server…**); from a terminal:
`Lens sets upload NAME --to HOST:/path`.

## Activity: nothing blocks you

Every action that takes a while runs as a job: transfers start in the background at once, and **Esc** while an action
runs sends it to the background instead of throwing it away (**⌘.** cancels). The orb grows a small segment on its
inner edge while jobs run (a fill when there is a percentage, a shimmer when not; it and the menu bar icon pulse once
when a job starts, and the popup closes at once), then shows a glyph until you open Activity: `↑✓` upload done, `↓✓`
download done, `✕` failed, amber for ready to review; the menu bar icon mirrors it where there is no orb. Nothing in
the popup closes by itself: a finished step stays until ⏎ Done or Esc.

**Activity** (click the segment, the menu bar, **⌘Y** in the popup, or `Lens activity`) lists running jobs with
progress (scp's own meter: %, size, rate, time left), live output and **Cancel**, and the last 50 jobs / 7 days with
Show in Finder, Open result, Retry, Undo (latest in-place edit) and Copy output. A preview finished in the background
waits as *ready* and never pastes by itself: Replace checks the app, field and text are unchanged, otherwise the
result goes to the clipboard. At most 2 transfers per host run at once (the rest wait); the same transfer twice is
refused. Quitting with jobs running asks first. Your own actions run as jobs with `background = true`.
Email text is never written to the history; recent-output path suggestions skip `~/.ssh`, keys and `.env` files.

## Common servers and folders: `~/external/lens/ssh.ini`

Written as a commented template the first time a server is picked (menu bar **Settings & Files ▸ Edit SSH Config…** or the picker's **Edit servers & folders** row open it with `~/.ssh/config`).
`[hosts]` lists servers first in the SCP line's Server list; a `[host]` section lists folders offered in its Remote
path list after the paths you copied (you can still type any path).

```ini
[hosts]
mediaserver
pve-226

[mediaserver]
/srv/media
/root/scripts

[rc]                        # SSH to server…: the bash rc each server's shell loads (first match wins)
prod*    = prod.bashrc      # files in ~/external/lens/rc/; ssh_config-style globs, space-separated, !negation
uat dev  = work.bashrc
*        = default.bashrc

[pam]                       # servers that log in with a password (typed every time, never stored)
legacy-* bastion
prompt = assword            # what sshpass waits for (sshpass -P), default "assword"

[run]                       # SSH to server…: typed into each pane once the server's prompt shows (first match wins)
prod*  = sudo -iu appsvc | tail -f /var/log/app.log   # ` | ` = per pane: pane 1 | pane 2 …
uat    = cd /srv/app        # one command = every pane
prompt = [$#%>❯] ?$          # optional: regex for "logged in" (the cursor line); this is the default

[ssh]                       # extra ssh options for SSH to server… (first match wins)
prod*  = -A -J bastion
*      = -o ServerAliveInterval=30
```

`[rc]` and `[pam]` are settings, never servers. The rc file goes to the server base64-encoded inside the ssh command
(`exec bash --rcfile <(echo … | base64 -d) -i`): nothing is written there, no quoting problems; no match or no file =
plain `ssh`. A `[pam]` server's password stays in Lens's memory and reaches each pane's `Lens ssh` over a unix socket
(one fetch per pane, 60 s, then zeroed), which hands it to `sshpass -e` in its own environment only; a wrong password
says so in the pane, an extra prompt (a one-time code) falls back to plain ssh. SCP to or from a `[pam]` server
asks the password once per copy, after ⏎ on the line (the same box) and opens the shared connection with it.

`[run]`, `[ssh]` are settings too. `[run]` fills SSH to server…'s **Then run** box (what you type there wins, for that
connection, and is remembered per server in Lens's `history.json`; an empty box types nothing even when `[run]`
matches). The line splits per pane only on a `|` with spaces around it, so `ps aux|grep x` stays a pipe; more panes than
commands: the extra panes get nothing. Lens waits until ssh runs in the pane and the cursor line matches `prompt`
(polling `rex capture`, 60 s), checks ssh is still in front (never the local shell's `%`),
then types the command with Enter. Only ` #` starts a comment in `[run]` / `[ssh]` (`;` is the shell's). `[ssh]` words
are split like a shell (quotes work) and go before the server in `Lens ssh`'s ssh command; every word must be an option
or an option's value, so a line with a bare word (`-A bastion`: a second server or a remote command) is not used at all
and `Lens doctor` names it. SCP transfers don't use `[ssh]`: they read `~/.ssh/config`, so put options they need there.

## Paths

| Path | What |
|---|---|
| `~/external/lens/settings.toml` | settings and your own actions |
| `~/external/lens/ssh.ini` | common SSH hosts and their folders; `[rc]` (rc file per server), `[pam]` (password servers), `[run]` (typed after login) and `[ssh]` (extra ssh options) for SSH to server… (`$LENS_SSH_INI` overrides it for tests; the panes inherit it) |
| `~/external/lens/rc/` | the rc files `[rc]` names (`prod.bashrc` …), next to ssh.ini |
| `~/external/lens/dictionary.txt` | your personal spelling dictionary |
| `~/external/lens/grammar-prompt.md` | the prompt Grammar fast gives Sonnet and Haiku: **Edit Grammar Prompt…** (menu bar, Grammar fast ⚙, ⌘K) creates it from the built-in prompt and opens it in TextEdit; it applies on the next polish; delete it to get the built-in prompt back (Apple FM keeps its own short built-in rules) |
| `~/Library/Application Support/lens/recent.json` | the Recent list, the last FSEvents event id (replayed at the next start), the coverage / gap record and the Spotlight miss count (`$LENS_RECENT` overrides it for tests); `~/Library/Logs/lens/lens.log` logs every `recent: MISS` |
| `[recent]` in `settings.toml` | `ignore = [...]`, `include = ["~/.config/nvim"]` (dot folders to show; git-repo dot folders such as `~/.dotfiles` show without it), `days`, `limit` |
| `[theme] photo` | a picture of yours to put behind the glass panels (read only, decoded at ≤ 1280 px; the bundled ones live in `Lens.app/Contents/Resources/backgrounds/`) |
| `~/.ssh/config` (+ `Include`s) | every SSH host alias (read only; created empty if you open it via Edit and it is missing) |
| `~/Library/Caches/lens/` | `cm/%C` ssh ControlMaster sockets and transient temp files |
| `~/Library/Caches/lens/handoff/` (0700) | `<pid>.sock` (0600): the password handoff sockets of the app and of `Lens ssh-space` runs; passwords live only in memory |
| `~/Downloads/` | where **SCP remote → local** saves by default (its Save to part picks another folder; existing names are never overwritten: `name (2).ext`) |
| `~/Library/LaunchAgents/dev.danielbaker.lens.plist` | login item |
| `~/Library/Preferences/dev.danielbaker.lens.plist` | app preferences |
| `~/Library/Application Support/Lens/grammar-agent/` | Grammar fast's agent: `CLAUDE.md` (your `grammar-prompt.md`, else the bundle's, copied before every polish when it differs) and `.claude/settings.json` from the app bundle, plus its `req-*.md` request files (newest 30 kept; an agent's file shows in Activity when the guard refuses it) |
| `~/Library/Application Support/lens/sets.json` | file sets: names and full paths (`$LENS_SETS` overrides it for tests) |
| `~/Library/Application Support/lens/history.json` | recent rewrite instructions, hosts, remote folders, pinned / frequent folders, recently moved files, `remoteTransfers`: every path copied to or from a server with direction and time (the SCP lines' Remote path list), and `sshRun`: SSH to server…'s Then run per server when it differs from `[run]` (older files without them still load) |
| `~/Library/Application Support/lens/activity.json` | Activity history (newest 50 jobs, 7 days) |
| `~/Library/Caches/lens/activity/<id>.log` | each job's output (last ~1 MB) |
| `~/Library/Logs/lens/lens.log` | log (`lens.log.1` after 1 MB): **View Logs…** in the menu bar (or ⌘K, or `Lens logs [--tail N] [--open]`) shows it live |
| `~/Library/Logs/lens/lens-shot.log` | the screenshot helper's log (2 MB, then `.1`) |
| `$TMPDIR/lens-shot.sock` | the screenshot helper (`lens-shot`, started and restarted by Lens): Hyper+X, Pane Shot and the picture preview send `screenshot[\tWORDS]`, `pane-shot`, `edit\tPATH`, `merge\tPATH…`, `copy-text\tPATH…`, `state`, `ping`, `quit` there (`$LENS_SHOT_SOCK` overrides it for tests) |
| `~/Library/Application Support/Lens/lens-shot.toml` | the helper's config: Lens writes it from `settings.toml` `[screenshot]` / `[pane-shot]` at start and whenever settings.toml changes (do not edit) |
| `~/Library/Application Support/lens/recent.json` | the Recent Files list (path, time, why, download source), written by the file watcher a few seconds after changes; `$LENS_RECENT` points tests elsewhere. `[recent]` in settings.toml: `ignore = ["*.psd", "scratch/"]` (added to the built-in ignore list, Bansho's old `paths.ignore`), `days = 14`, `limit = 200` |
| `~/Library/Application Support/Lens/screenshots/` | every capture you keep (Recents): history you browse, so not in a cache. `setup.sh install` moves the old `~/Library/Caches/bansho/screenshots` here once, when this folder does not exist |
| `~/Library/Application Support/Lens/screenshot-state.json` | the helper's last overlay state |
| `~/Library/Caches/dev.danielbaker.lens/` | Vision's compiled accurate-OCR model for Copy Text (rebuilt once, ~45 s, in the background) |

## Pills and keys

The palette has three tabs, in Tab order: **Tools · Recent Files · Recent Screenshots**, always the same size and centred on the screen with the mouse (it moves only when you drag it, or for the drag-out steps that sit beside the drop target). `hyper+s` opens on the tab you last **ran** something from (Tools at first; `⏎`, a double click, a number key, a `⌘K` command or a drag-out on Recent Files / Recent Screenshots counts, so does running a Tools row; only browsing or Tab does not; it is remembered across restarts, and the next open has a fresh filter), **Tools** is one numbered list: 1 Create File, 2 Grammar fast…, 3 Format Text, 4 Find Window, 5 Pane Shot (Rex only), 6 **SSH & SCP**; below them, under `IN <APP>` (e.g. `IN TERMINAL`), the actions for the app in front, the selection or the item under the mouse, numbered on from 7 (no such actions: no divider); `hyper+x` takes screenshots. **SSH & SCP** is one panel with three modes, `SSH ⌘1 · SCP ↓ Download ⌘2 · SCP ↑ Upload ⌘3` (also `⌃Tab`, or click); type `upload`, `get`, a server's name or `scp` on Tools first and it opens in the fitting mode; the server carries over when you switch. Bare `1`–`9` on an empty filter (or `⌘1`–`⌘9` any time) runs that row on Tools. **Recent Files** (files that changed or arrived anywhere under `~`, OneDrive / Dropbox / Google Drive (not iCloud Drive), git-repo dot folders such as `~/.dotfiles`, `/tmp`, documents in `$TMPDIR`, Lens's screenshot folder), and **Recent Screenshots** (the screenshot folder, newest first, with thumbnails). On either Recent tab `⏎` (also `⌘O` and a double click) on one picture opens a small floating preview, never the Preview app; `Esc` closes it and you are back in the list with the same tab, filter and selection. `Tab` / `⇧Tab` (also `⌃Tab`, or `←` `→` on an empty filter) go to the next / previous tab, one press each (Tools → Recent Files → Recent Screenshots → Tools); `hyper+s` again = next tab. In forms (SSH, SCP, mark, Create File) Tab still moves between the boxes. `Space` marks (on a Recent tab with a filter typed, press `↑` `↓` first), `Esc` clears the filter, then goes back one step, then closes. Under the Recent Files list a coverage line says what is watched and whether there was a gap; a filtered list ends with `Not here? Search all files changed today (⌘F)` (Spotlight). `[recent] include = ["~/.config/nvim"]` adds dot folders that are not git repos. `⌘/` shows the keys of the step you are in, `hyper+/` every key (`Lens keys --json`). Text to Table and Grammar fast… also take `⌘E`: **Open as Outlook draft** (the table's Markdown, or the box, or the clipboard when the box is empty, through `mdgen email --open`; no `.md` file to save first).

## Known limits

- Recent ignores iCloud Drive on purpose and does not cover sshfs (`~/Files`) or external drives (the line under the list says so); OneDrive / Dropbox / Google Drive are watched through FSEvents plus the 5-minute Spotlight cross-check, which needs Spotlight indexing on for the home folder. Spotlight does not index hidden folders, so a gap in `~/.dotfiles` is not filled (the replayed journal covers Lens being off).
- Changelog 2026-12-12: Lens uses Rex (the `rex` CLI) instead of herdr for terminal context, SSH to server… and Pane Shot; Grammar fast no longer keeps a warm agent (`claude -p` only).

- The menu bar is only Open Lens, Screenshot, running jobs, Edit Grammar Prompt…, Edit Settings…, View Logs…, Quit (teardown 2026-12-21; removed rows: `docs/UI-SURFACES.md` §1). Live checking and Apple FM are settings.toml keys (`grammar_badge`, `apple_ai`), no longer menu toggles.
- Desktop Outlook and WebEx are untested end to end (Outlook Web runs against `Tests/fixtures/`). Grammar fast's Thread context in desktop Outlook (the quoted chain and the reading-pane read through Accessibility) is untested too; Outlook Web's compose quote and reading pane are tested on the fixtures only, not on a live mailbox.
- No rendered Outlook preview of Markdown text: the draft itself is the preview (accepted).
- The VM cases (`Tests/vm/cases/`) use stand-ins for `mdgen` and Haiku; a real Haiku round trip is only checked by hand.
- Needs: Accessibility, Screen Recording, Automation of Google Chrome (Chrome tabs and bookmarks) and Full Disk Access (`Lens permissions` asks for each missing one in turn, in the running app; the app is signed with the `apple-events` entitlement, `Resources/Lens.entitlements`), `cargo` to build (not to install the zip), `mdgen` for the email and polish rows, `rex` (Rex.app) for Pane Shot and SSH to server….

## Settings and custom prompts: `~/external/lens/settings.toml`

Open from the menu bar (**Edit Settings…** (⌘,)); it opens in TextEdit and Lens reloads it by itself half a second after each save (there is no Reload row). Top-level keys: `grammar_badge` (`true`), `apple_ai` (`true`: use Apple Foundation Models when available), and any `name = "value"` exposed as `$LENS_NAME` (e.g. `jira_url`). Add custom `[[action]]` entries with `prompt = "..."` (or `run = "..."`), override any built-in by `id`, or set `enabled = false` to hide it. Global keys live in a `[hotkeys]` table (keep it below the top-level keys): `palette = "hyper+s"` (opens on the tab you last ran something from), `screenshot = "hyper+x"`, `keys = "hyper+/"` (every Lens key on one sheet; `⌘/` in a panel shows that step's keys; `Lens keys --json` prints them), and (Hyper+Space is gone: an old top-level `hotkey = …` or `here = …` line is ignored, and `Lens doctor` says to delete it) `recent` / `shots` / `tools` (empty = off: open straight on that pill). `""` turns any key off; a key that fails to register or is used twice gets its own line in the menu bar and in `Lens doctor`. If Bansho is installed, its `quick-hotkey-palette` / `quick-hotkey-screenshot` must be empty (Lens holds those keys). Bansho keeps only Jira + Confluence; Lens does not need it.

**Look: `[theme]` table.** `style = "glass"` (default) draws every panel as Liquid Glass: blurred see-through violet-navy (`#12102A`, tint opacity 0.90 so every text colour stays ≥ 4.5:1 even over a plain white page), a faint aurora, a 1 px border and a bright top edge. `style = "card"` is the older opaque dark card. Optional colour keys override either style (`#RRGGBB`): `background`, `header`, `highlight`, `text`, `dim`, `accent`, `accent2`, `success`, `warning`, `danger`, `info`. Glass defaults: `text #FFFFFF`, `dim` white 74 %, `accent #7FE0FF`, `accent2 #B18CFF`, `warning #FFC46B`; card defaults: `background #192330`, `text #CDCECF`, `accent #719CD6`. An explicit `text` / `dim` / `highlight` / `header` is used solid; `background` stays a tint in glass. Panels pick it up the next time they open (after Reload). **`photo`** (glass only): a Japanese landscape photo behind the glass, softly blurred (still recognisably the photo) under a black scrim measured per photo and per horizontal band, just heavy enough that text and dim text stay ≥ 4.5:1 over that band's brightest (95th-percentile) pixel, plus a light violet tint; a bright photo (snow) gets a heavier scrim in its bright bands, and rotation skips photos whose average scrim would exceed 0.7 (still usable when named). `"rotate"` (default) = a different one of the 8 bundled photos each time a panel opens, `"off"` = just the aurora, a bundled file name (`"04-water-reflection-of-kinkaku-ji-temple-a.jpg"`), or the path of your own picture (`"~/Pictures/me.jpg"`; missing / unreadable → rotate, and `Lens doctor` says so). Ignored with `style = "card"`. **Photo credits:** Wikimedia Commons, CC BY / CC BY-SA / CC0, listed with licence and URL in the app's `Contents/Resources/backgrounds/CREDITS.md` (`Resources/backgrounds/CREDITS.md` in the repo).

## Development

`make test` runs the Swift tests and `cargo test --workspace` (the screenshot helper, `rust/`). `make` / `make run` /
`make install` / `make zip` / `make release` build the helper with `cargo build --release -p lens-shot` and put it at
`Lens.app/Contents/MacOS/lens-shot` (plus `Contents/Resources/bin/ks-livetext`, Copy Text's Live Text stand-in), so the
Mac that builds needs **cargo** (`https://rustup.rs`); a Mac that only installs the zip does not.

`rust/ks-core` is Bansho's screenshot engine with its git history (`git log -- rust/ks-core`), cut down to what `lens-shot`
reaches; `rust/lens-shot` is the binary (`lens-shot --config FILE`). Lens starts it with `Process`, never launchd or
`open`, so Lens's own Screen Recording grant covers it. VM case: `Tests/vm/cases/screenshot.sh`.
