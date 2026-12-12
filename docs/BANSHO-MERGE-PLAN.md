# Plan: Bansho's quick tools move into Lens (one floating service)

```bash
cat ~/src/lens/docs/BANSHO-MERGE-PLAN.md     # this plan; decisions in §9 are settled
```

Written 2026-12-11 from a read of both repos (`~/src/lens` at `cbfb526`, `~/src/bansho` at `2502047`). Nothing in it is
built yet. Delete this file once the phases land; fold anything still open into `docs/review/WORK-PLAN.md`.

## 0. The short version

- **Lens becomes the one resident service.** Nothing you open and nothing in the Dock: hotkeys, the palette, the orb and
  the menu bar icon. It takes over **Hyper+S** (palette, opens on Recent), **Hyper+X** (screenshot) and **Hyper+/** (Lens's key
  sheet). Hyper+Space stays for now and opens on Here; it retires later.
- **Bansho keeps only Jira and Confluence** (its window, the Jira poller, Confluence search, health checks). It loses its
  quick agent, its global hotkeys, the palette, screenshots, Find Recent Files, the small tools, the AI view, the Files
  view, `ws-settings` and notifications.
- **No big rewrite.** The screenshot system (overlay, editor, OCR, QR, record, pin, merge, Recents: about 19k lines of
  Rust that work) **stays Rust**. It moves into the Lens repo and ships *inside* `Lens.app` as a small helper process
  that Lens starts and talks to over a socket. Bansho's quick agent already works this way today.
- **The small tools become Swift** and live in the Lens palette, where they can use Lens's context: Find Recent Files,
  Screenshot Recents, Create File, Pretty Print, Text to Table, Find Window. Each is small, or its original Swift is
  still in Bansho's git history (`git show 191d107^:RecentFiles.swift`).
- **One palette, several pills.** Hyper+S opens one panel with a pill strip, for example `Here · Recent · Shots · Tools`.
  `⌃Tab` (or `←` / `→` on an empty filter) switches pills. **Here** is today's Lens: rows only for the app in front,
  so that rule still holds. The other pills are the everywhere tools.
- **Look:** panels take **Bansho's colours** (the opaque dark card from `commands.toml [theme]`). **Liquid Glass stays
  on the orb and the activity pip**, which are the controls that float over other apps.
- **Shortcuts:** §6 compares Bansho's key grammar with Lens's, key by key. Lens is missing a few things Bansho gets
  right: an Edit menu, so ⌘C/V/X/A/Z work in every field; bare `1`–`9` on an empty filter; Quick Look; ⌘⇧C to copy the
  file itself; ⌘S in paste boxes; `⌘/` for a key sheet; ⌘W.
- **Order:** first, one key in one place (Lens forwards to the Bansho quick agent you already run: days, not weeks).
  Then bring the screenshot engine into Lens. Then the Swift tools, the look and the shortcuts. Bansho shrinks last.

Two readings of your message, in case they are wrong:

- "Hyper key S over hyper key caps lock" = Hyper+S rather than Lens's **Hyper+Space**. Caps lock is the Hyper key
  (Karabiner), so Hyper+Space is caps-lock+space.
- "Toggle between those fields in that single menu" = switching between Find Recent Files, Screenshot Recents and the
  tools inside one panel, like Tab between Copy Text · Screenshot · Recent in the Hyper+X overlay.

---

## 1. What exists today

### 1.1 Size and shape

| | Lens | Bansho |
|---|---|---|
| Language | Swift + SwiftUI/AppKit (SwiftPM) | Rust + AppKit via objc2; Python for Jira / Confluence / text-table / notify / ws-settings |
| Code | ~22.8k lines (`Sources/Lens` 14.7k, `Sources/LensCore` 8.2k, tested) | ~94k lines Rust (`ks-core` shared core, `ws-rs` main app, `ws-helpers`), plus `pylib/`, `jira/`, `settings_hub/` |
| Processes | one: `Lens` (agent, menu bar icon, orb) | two: `bansho quick` (Hyper+S / Hyper+X, LaunchAgent `dev.danielbaker.bansho.quick`) + the main app (shared window, Jira poller `com.jira.poll`) |
| Hotkey | `hyper+space` (Carbon `RegisterEventHotKey`, `Sources/Lens/Core/Hotkey.swift`) | `hyper+s`, `hyper+x`, `hyper+/` (`[app] quick-hotkey-*`, `ks-core/src/platform/global_hotkey.rs`) |
| Idea | the app in front: what is selected, focused, under the mouse; act on it | tools always one key away, never moving focus, instant |
| Settings | `~/external/lens/settings.toml`, `ssh.ini` | `commands.toml` + `~/external/bansho/` override; every string and size in config |
| Look | Liquid Glass panels (`LensSurface.swift`), light + dark | opaque dark card in a terminal theme (`commands.toml [theme]`), tmux-like header |

### 1.2 Bansho features and where each goes

| Bansho feature | Code today | Goes to | How | Size |
|---|---|---|---|---|
| Hyper+S palette | `ks-core/src/app/quick.rs`, `views/switcher.rs` | Lens palette, new pill strip | Swift: Lens's existing palette gets pills | M |
| Find Recent Files (FSEvents recents, compact Files view) | `engines/recent_files.rs` (1.7k), `engines/path_shelf.rs`, `views/files*.rs` | Lens **Recent** pill | Swift: port the engine (Swift original 383 lines in history + Rust fixes since: inode rename pairing, `recent.json`, `config/paths.ignore`); list in the palette | L |
| Screenshot Recents (palette row) | `screenshot --recents` on the quick socket | Lens **Shots** pill | Swift list of the history folder; ⏎ / Shift-click merge open the Rust editor | M |
| Hyper+X overlay, editor, OCR (Copy Text), QR, colour grab, pin, record, merge, retake, recents grid | `views/screenshot.rs` (14.9k), `engines/screenshot_annotations.rs` (2.5k), `engines/screenshot_text.rs` (1k) | `lens-shot` helper inside `Lens.app` | **stays Rust**, moved into the Lens repo | L (move, not rewrite) |
| Pane Shot (herdr pane + scrollback as a picture) | `engines/pane_shot.rs` | `lens-shot` verb; a **Here** row in terminals | Rust stays; Lens row calls the verb | S |
| Copy Text from Picture, Copy as Markdown, Open in Screenshot Editor, Merge N Photos | file-list right-click menus | right-click / ⌘K on Recent and Shots rows (and Finder **Here** rows on images) | verbs on the helper socket | S |
| Create File (filefast) | `views/tools.rs` | Tools pill → a paste box (same step as Grammar fast…) | Swift | S |
| Pretty Print (jq / xmllint + highlighting) | `views/tools.rs`, `ui/syntax_text.rs` | Tools pill → paste box with a formatted preview | Swift (shells out to `jq` / `xmllint` as today) | S–M |
| Text to Table (OCR text → Outlook table / Markdown) | `pylib/text_table` (~650 lines Python) + `bin/text-table` | Tools pill, and a **Here** row in Outlook / Outlook Web: "Paste clipboard as table" | Swift port into `LensCore` (pure, unit-tested; Lens must not need Python on the work Mac) | M |
| Find Window PID (point at a stray window, kill it) | `app/find_window.rs` + `bin/winwatch.swift` (156 lines, already Swift) | Tools pill | Swift (move winwatch in) | S |
| Unread counts row (Outlook / Messages dock badges) | `notify/notify_poll.py`, `ws-helpers/dock_badges.rs` | **dropped** (D6) | none | none |
| `ws-settings` (Hyper+/: every shortcut across app, aerospace, herdr, ghostty, vim; clash check) | `settings_hub/` (Python TUI) | **retired** (D5). Hyper+/ opens Lens's own key sheet (K7); the clash check against macOS shortcuts moves into `Lens doctor` (`system_shortcuts.toml` becomes data in `LensCore`) | Swift, small | S |
| Permissions panel | `ToolKind::Permissions` | dropped: `Lens permissions` / `Lens doctor` already cover it | none | none |
| AI view (Polish, Open in Outlook) | `ws-rs/src/views/ai*.rs` | **retire** (D4): Lens has Fix & polish · Haiku, Grammar fast…, Paste Markdown as formatted email, Open Markdown as Outlook draft | delete after a parity check (Phase 6) | S |
| Files view (full browser in the shared window) | `views/files.rs` (3.9k) + friends | **retire** (D3) | delete | S |
| Jira, Jira Config, Jira poller, Confluence, Health Checks | `ws-rs/src/views/jira*.rs`, `confluence*.rs`, `jira/`, `pylib/` | **stay in Bansho** | none | none |

### 1.3 Why the screenshot code stays Rust

- It is about 19k lines with roughly 700 Rust tests, and 35 commits landed on it after the Swift → Rust port
  (2026-10-10). The Swift original (~4.5k lines) is missing most of that work: merge, recording, QR, the side panel,
  Recents, retake and accurate OCR.
- It is a full-screen overlay with its own key monitor. Lens only needs to start it and get the result. Rewriting it
  would cost weeks and gain nothing you can see.
- Find Recent Files and the small tools are different. They are lists and text boxes, which the Lens palette already
  draws well, and they get better with Lens's context (§4.3). Those move to Swift.

---

## 2. Architecture

### 2.1 The target

```
Lens.app (one bundle, one signature, one Screen Recording + Accessibility grant)
├── Contents/MacOS/Lens         Swift: hotkeys, palette + pills, orb, menu bar, Activity, all Swift tools
└── Contents/MacOS/lens-shot    Rust: screenshot overlay / editor / OCR / record / pin / merge / pane-shot
                                started and restarted by Lens; socket $TMPDIR/lens-shot.sock

bansho.app                      Rust: Jira + Confluence window, Jira poller; no global hotkeys, no quick agent
```

- **Lens owns every global hotkey.** A Hyper+X press is a Carbon callback in Lens, then one line on the helper's socket
  (`screenshot`). A second Hyper+X while recording sends the same verb, which stops the recording, as today.
- **The helper is the existing quick agent with parts removed.** `ks-core/src/app/quick.rs` already has the socket,
  the verbs (`screenshot[\tWORDS]`, `pane-shot`, `state`, `ping`, `quit`), the prewarm and the focus hand-back. What
  goes: the palette, `PickRoute::Tool` / `Paths` / `FindWindow`, the Files panel, hotkey registration and the
  forwarding to the main daemon.
- **Lens spawns the helper itself** (`Process`, not a LaunchAgent). macOS then counts Lens as the helper's
  *responsible process*, so Lens's Screen Recording grant covers the capture and any prompt names Lens. Spike S1 (§7)
  must prove this in the VM before anything else is built on it.
- **Supervision:** Lens restarts the helper when it exits (back-off: 1 s, 5 s, then give up and show it in
  `Lens doctor`). Each restart is logged. `Lens doctor` gets a `Screenshot helper` line (running, pid, socket, version
  matches Lens).

### 2.2 Why a helper process and not a linked library

You suggested a shared library, so I looked at it properly. Bansho's `ks-core` could be built as a `staticlib` with a
C API and linked into Lens through SwiftPM `linkerSettings`. It is possible, but it is the worse option here:

| | Helper process (recommended) | Rust static library inside Lens |
|---|---|---|
| New code | almost none: the quick agent's socket and verbs exist and are tested | a C API, `catch_unwind` on every export, an "embedded" start that skips `NSApplication.run`, config / log path injection |
| A screenshot crash | the helper restarts; Lens, its Activity jobs and running scp transfers carry on | Lens dies, and so do background transfers and anything waiting in Activity |
| Key handling | two processes, two key monitors that never see each other | two `NSEvent` local monitors in one app; each must ignore the other's windows (Bansho's `route_key_event` vs `LensApp.handle`) |
| Hyper+X latency | + one local socket write (well under 5 ms, and the agent is already warm) | direct call |
| Build | `cargo build -p lens-shot`, copy the binary into the bundle | cargo + a Swift link step with AppKit, ScreenCaptureKit, Vision, WebKit, QuickLookUI and PDFKit flags |
| Permissions | must prove "responsible process = Lens" (spike S1) | Lens's grant applies for certain |

If S1 fails (the helper needs its own grant), the fallback order is (1) run the helper with `Lens` as its executable
name in a nested `LensShot.app` signed with the same identity, then (2) the static library. Both are written up in
the spike's result.

### 2.3 Where the Rust lives (the conventions rule)

`CONVENTIONS.md`: *code never reads another repo's checkout*. So Lens cannot build from `~/src/bansho`:

1. Copy `rust/ks-core` and the quick agent into `~/src/lens/rust/` **with history** (`git filter-repo --path rust/ks-core
   --path …` into a branch, then merge it into lens with `--allow-unrelated-histories`), so `git log` still explains the
   screenshot code.
2. Add `rust/lens-shot/` (a `[[bin]]`: `main.rs` = `quick::run` without the palette) to a workspace in `lens/rust/`.
3. Delete what lens-shot never reaches, with the compiler as the judge (the `codebase-teardown` skill): the Files views,
   `switcher.rs`, `tools.rs`, `path_shelf`, panes / vim keys, the Python helper (lens-shot must not need Python).
   Expected: well under the full 55k lines of ks-core.
4. Bansho keeps its own `ks-core` for the Jira / Confluence window and deletes the screenshot, quick, palette, tools and
   files code (§5). The two copies then share only generic UI pieces (`toast`, `theme`, `style`, `menu_kit`). That
   duplication is accepted: the two apps would otherwise be tied together at build time.

### 2.4 Paths and settings after the move

| What | Today (Bansho) | After (Lens) |
|---|---|---|
| Screenshot settings | `commands.toml [screenshot]` | `settings.toml [screenshot]`, same keys. Lens writes the section to the helper's config file at start and on change |
| Screenshot history | `~/Library/Caches/bansho/screenshots` | `~/Library/Application Support/Lens/screenshots`: history you browse shouldn't sit in a cache that is "safe to delete any time". `setup.sh install` moves the old folder once |
| Accurate OCR model | `~/Library/Caches/dev.danielbaker.bansho` | `~/Library/Caches/dev.danielbaker.lens` (rebuilt once, ~45 s, in the background) |
| Recent files store | `recent.json` + `config/paths.ignore` (Bansho home) | `~/Library/Application Support/lens/recent.json`; ignore rules in `settings.toml [recent] ignore = [...]` |
| Helper log | `logs/YYYY_MM_DD/daemon.log` | `~/Library/Logs/lens/lens-shot.log` (the CONVENTIONS line format) |
| Helper socket | `$TMPDIR/ks-quick.sock` | `$TMPDIR/lens-shot.sock` |

Every new path goes in the Lens README "Paths" table in the same commit (CONVENTIONS).

---

## 3. The palette: one panel, pills

### 3.1 Layout

```
┌───────────────────────────────────────────────────────────────┐
│ [Outlook Web icon] Here · Recent · Shots · Tools            ⚙  │  header: app, pills
│ ▸ filter…                                                      │
│   report.pdf      ~/Downloads · downloaded · 5 min ago      ⌘1 │
│   shot 14-02.png  Screenshots · screenshot · 1 h ago        ⌘2 │
│   …                                                            │
│ ⏎ Attach   Space Mark   ⌃Tab Next pill   ⌘K Actions   Esc Close │
└───────────────────────────────────────────────────────────────┘
```

| Pill | Rows | ⏎ does |
|---|---|---|
| **Here** | today's Lens rows for the app in front (unchanged; the rule "every row tied to the app in front" stays here) | run the row |
| **Recent** | Find Recent Files: newest first, with why each one is here (`created`, `downloaded`, `copied`, `screenshot`, `filefast`: Bansho's `path_shelf::Why`) and its folder; filter accepts Lens globs (`*.png`, `**.pdf`, `!draft`) | depends on the app in front (§4.3) |
| **Shots** | Hyper+X history: thumbnail, time, size; Shift-click or marks + `⌘M` merge | depends on the app in front (§4.3); `⌘E` opens it in the screenshot editor |
| **Tools** | Screenshot · Create File · Pretty Print · Text to Table · Find Window · Pane Shot (only with herdr) · Grammar fast… · Keys | open the tool step |

- **Hyper+S opens on Recent** (D1). Here sits one step left of it (`⌃⇧Tab` or `←`). Pressing Hyper+S again while
  the palette is open goes to the next pill (Recent → Shots → Tools → Here) instead of closing it. Esc closes, as today.
- **Hyper+Space opens on Here** while it lasts (D2: kept for now, retired later; then Here is `←` from Recent).
- **Switching pills:** `⌃Tab` / `⌃⇧Tab`, or bare `←` / `→` while the filter is empty and the step has no row that opens
  with `→`. Click a pill. Typing never switches pills on its own, but an empty Here search also shows matching Tools
  rows under a `TOOLS` heading, so `pretty` ⏎ works from any pill.
- **Optional direct keys** (`[hotkeys]`, §6.4): for example `shots = "hyper+r"` opens straight on Shots. Off by default.
- Each pill keeps its own filter and selection until the palette closes; reopening starts fresh (Bansho PRD: "palette
  query is not restored").
- The breadcrumb, `Esc Back` / `Esc Close` and the navStack work as they do now. A tool opened from the Tools pill
  returns to the Tools pill on Esc (Bansho's Raycast PRD = Lens's one Esc rule; they already agree).

### 3.2 What changes in the rules

- Lens `CLAUDE.md`: "Every action must be tied to the app in front… Never add generic rows" becomes: "**Here** rows must
  be tied to the app in front or to what is selected / under the mouse. The everywhere tools live only in the Recent,
  Shots and Tools pills." The quote stays, because it is the reason the pills exist.
- `docs/UI-SURFACES.md`: new rows for the pill strip, the Recent / Shots lists and each Tools step, the Menu bar
  (group B `Open Lens (Hyper+S)`, a `Screenshot (Hyper+X)` row, `Recent Screenshots ▸`), `Lens doctor` (helper line),
  and the guard's marker lists. The glossary gets `pill`.

---

## 4. The Swift tools in detail

### 4.1 Recent (Find Recent Files)

- **Engine** (`LensCore/RecentFilesWatch.swift` + the existing pure `RecentFiles.swift`): FSEvents over `~`, with
  Bansho's flags (`FileEvents`, `IgnoreSelf`, `UseExtendedData`) and rename pairing by inode. It keeps a "why" per entry
  and saves `recent.json`. Start from `git -C ~/src/bansho show 191d107^:RecentFiles.swift`, then add what the Rust
  version learned since: `departed` pairing, exact-case `present`, in-scope prefixes and the ignore rules.
  Tests: port `Tests/test_recent_files.swift` (deleted in `1c00505`, still in history) and the Rust unit tests.
- **List:** `FileDragArea` rows (drag one or many into Outlook / Slack / Finder, as in a file set). Columns: name,
  folder (`PathDisplay`), why, age (`RecentFiles.age`).
- **Row actions** (right-click and ⌘K, one menu built like `FileSetMenu`): Open, Reveal in Finder, Copy Path, Copy File,
  Quick Look, Add to a Set…, Upload to Server… (the SCP line), Open in Screenshot Editor / Copy Text from Picture (images
  only, checked by the file's bytes, as in Bansho), Copy as Markdown (`![](/abs/path)`), Rename…, Forget.
- **Not ported:** the full Files view's file manager (new folder, duplicate, cut/paste of files, eject, tabs, Get Info).
  Finder does those.

### 4.2 Shots (Screenshot Recents)

- Reads the history folder (§2.4). Thumbnails come from `CGImageSourceCreateThumbnailAtIndex` off the main thread,
  cached by path + mtime, so the pill opens immediately.
- `⌘E` / double-click: `lens-shot` opens it in the editor. Two or more marked + `⌘M`: the merge editor
  (`ScreenshotController::open_merged_in_editor` on a socket verb; add the verb if the quick socket lacks one).
- `⌘T`: Copy Text from Picture (Vision, in the helper). `⌘⇧M`: Copy as Markdown.
- The overlay's own Recents grid (⌘R / Tab in Hyper+X) stays as it is: both are views of the same folder.

### 4.3 What the move gains: context-aware ⏎

This is why the tools should live in Lens and not beside it. ⏎ on a Recent or Shots row does what the app in front
needs, and the footer verb says which (`PaletteModel.acceptVerb`):

| App in front | ⏎ on a file / shot | Built on |
|---|---|---|
| Outlook desktop / Outlook Web / Gmail | **Attach** to the open mail | the "Attach a file set…" path |
| Webex | **Attach to this chat** (never sends) | `Attach recent file to this chat…` (already in Lens) |
| Ghostty / Terminal / iTerm2 | **Paste path** at the prompt (quoted); `⌃U` = SCP local → remote with it in Send | `TextIO` paste, `startUpload` |
| Finder | **Reveal** | — |
| anywhere else | **Copy** the file (Bansho's `[paths] return = file`), with a toast | — |

Text to Table works the same way. In Outlook, ⏎ pastes a real table into the mail, using the HTML paste path that
"Paste Markdown as formatted email" already uses. Elsewhere it copies.

### 4.4 Paste-box tools

Grammar fast… already built the step these need: one big box, prefilled from the clipboard, `⌘⏎` to commit. So:

| Tool | Box | `⌘⏎` | Other keys (from Bansho) |
|---|---|---|---|
| Create File | name field + paste box (`Tab` switches) | save to `save-dir/<dated name>`, copy the path, add it to Recent (`why: filefast`) | `⏎` in the name = the same |
| Pretty Print | paste box + formatted preview (JSON / XML, highlighted) | copy the formatted text and close | `⌘S` save to a file and copy its path · `⌘⇧C` copy without closing |
| Text to Table | paste box (prefilled with Hyper+X Copy Text) + table preview | copy for Outlook (HTML + plain twin) and close | `⌘S` / `⌘⇧⏎` save Markdown and copy it · `⌘⇧C` copy Markdown text |
| Find Window | a countdown step ("point at the window: 2 s"), then the candidate list | kill the chosen pid (asks first) | — |

---

## 5. What Bansho becomes

**Bansho = the Jira and Confluence window.** It is opened from its menu bar icon (or a Lens row, below). It has no
global hotkeys and no login-time quick agent.

Removed from Bansho (owner said yes to every row on 2026-12-11, D11; Bansho's teardown rule 1 needs that yes):

| Remove | Main code | Note |
|---|---|---|
| quick agent + its LaunchAgent | `ks-core/src/app/quick.rs`, `dev.danielbaker.bansho.quick.plist`, `bin/bansho.sh` quick paths | `setup.sh install` boots the old agent out once |
| Hyper+S palette, view switcher palette mode | `views/switcher.rs` (palette half) | Ctrl+B W view switcher stays (Jira ⇄ Confluence) |
| screenshot, pane-shot, OCR | `views/screenshot.rs`, `engines/screenshot_*`, `engines/pane_shot.rs`, `bin/ks-livetext*` | moved to Lens |
| tools (filefast, prettyprint, text-table, find-window, permissions) | `views/tools.rs`, `pylib/text_table`, `bin/text-table`, `bin/winwatch*` | moved to Lens |
| Files view + Find Recent Files | `views/files*.rs`, `views/file_popup.rs`, `views/paths.rs`, `engines/recent_files.rs`, `engines/path_shelf.rs`, `pylib/shelf.py` | retired (D3) |
| AI view | `ws-rs/src/views/ai*.rs`, `engines/polish.rs`, `[ai]` | retired after the parity check (D4) |
| ws-settings | `settings_hub/`, `bin/ws-settings` | retired (D5) |
| notifications | `notify/`, `ws-helpers` | dropped (D6) |
| Screen Recording, mic, speech TCC rows | `bin/lib.sh`, `bin/grant-permissions.sh`, `Info.plist` | nothing left needs them; also closes a BACKLOG item |

What stays: `ws-rs` host + shared window (Jira, Jira Config, Confluence, Health Checks, Setup), `jira/`, the Jira /
Confluence parts of `pylib/`, the headless socket + `ks-mcp`, the menu bar icon.

### 5.1 AI view parity check (D4, 2026-12-11, Phase 6 worker)

| Bansho AI view (`views/ai*.rs`, `[ai]`) | Lens row | Parity |
|---|---|---|
| Left pane "Markdown": editable text box | Grammar fast… paste box (prefilled from the clipboard, `⌘⏎`) | same shape; Lens has no live side-by-side editor |
| ✦ Polish ⌃↩ (`mdgen polish` → herdr agent `email`; replaces text, ⌘Z undoes) | Fix & polish writing · Haiku (`mdgen polish`, diff preview, undo); Grammar fast… (headless Haiku, guard) | covered, and Lens works in place in the app the text lives in |
| Right pane "Changes" (diff of the last polish) | Diff preview before apply; Show changes in the Grammar fast toast | covered |
| Right pane "Outlook" (pandoc-rendered preview) | none (Lens pastes the render, it does not preview it) | **gap (minor)** |
| ✉ Open in Outlook (`mdgen email --open`) | Open Markdown as Outlook draft (Finder `.md` selection); Paste Markdown as formatted email | covered for files and clipboard; **gap:** no "open the text I just typed as a draft" without saving a `.md` first |
| Stop ⌘. (cancel a running polish) | Activity cancel on a running job | assumed covered, unverified |
| `[ai]` colours / font / split | Lens theme | n/a |

Gaps do not block removal (brief); they are follow-ups in Phase 7.

Optional link between them: a Lens **Here** row "Open `{entity}` in Bansho" next to "Open Jira `{entity}`" when Bansho is
installed (`needs = "bansho"`), sending `do:open:jira` plus the key to Bansho's socket.

---

## 6. Shortcuts: what Bansho teaches Lens

Sources: `commands.toml [shortcuts]` (Bansho's catalog, ~150 rows), `rule.md`, `PRD-palette-navigation.md`,
`settings_hub/data/parity.toml`; Lens's `NavigationKey.swift`, `docs/UI-SURFACES.md` §2.3, README keys.

### 6.1 Already the same (keep)

| Intent | Both apps |
|---|---|
| move | `↑↓`, `⌃N` / `⌃P`, `Tab` / `⇧Tab` in lists |
| first / last | `⌘↑` / `⌘↓` |
| run row by number | `⌘1`–`⌘9` |
| Esc | clear filter → back one step → close; a tool opened from the palette returns to it (Raycast model) |
| commit a box | `⌘⏎` (Bansho text-table / prettyprint, Lens Grammar fast) |
| never steal focus | non-activating panels; hand focus back to the app you came from |

### 6.2 Bansho has it, Lens lacks it: adopt

| # | Bansho | Lens today | Plan |
|---|---|---|---|
| K1 | **Edit keys in every field** (rule 1: ⌘C/V/X/A/Z, ⇧⌘Z, routed to the field editor) | no Edit menu; ⌘V / ⌘A patched per box (`selectAllInField`, "Lens has no Edit menu" ×4 in `LensApp.swift`) | add a hidden main menu with a standard Edit menu (Undo, Redo, Cut, Copy, Paste, Select All). Key equivalents then work in every key Lens panel; delete the per-box patches |
| K2 | **bare `1`–`9`** run the row when the filter is empty | only `⌘1`–`⌘9` | add to `NavigationKey.classify` with `isQueryEmpty` (digits typed into a non-empty filter still filter) |
| K3 | **Quick Look**: `Space` / `⌘Y` on a file row | none | `⇧Space` (Space stays mark, D7; same "not while typing in the filter" rule) and a Quick Look row in the ⌘K menu; `⌘Y` stays Activity |
| K4 | **⌘⇧C copy the file** (⌘C / ⌘K copy the path) | `⌃C`, or `⌘C` with an empty search, copies the path | keep Lens's path copy; add `⌘⇧C` = the file itself on every file / set / shot row |
| K5 | `⌘O` open · `⌘⇧R` reveal in Finder · `⌘R` rename · `⌘⌫` forget | right-click only | add to Recent / Shots / set rows (same menu, now with key hints) |
| K6 | `⌘S` save the box to a file | none | the paste-box tools (§4.4) |
| K7 | **`⌘/` = this view's shortcuts**; Hyper+/ = every shortcut on the Mac | footers only | `⌘/` shows the key sheet for the current step, **Hyper+/** the whole sheet (every Lens step, the global keys and the screenshot overlay's keys), from one table in `LensCore` (`LensKeys`) that also feeds `Lens keys --json` and the guard. `Lens doctor` checks Lens's global keys against macOS's own (Bansho's `system_shortcuts.toml`) |
| K8 | `⌃W` delete the word before the cursor in any field | "never claimed", so nothing happens in most SwiftUI fields | route `⌃W` → `deleteWordBackward:` in Lens fields (the terminal is unaffected) |
| K9 | `⌘W` close | none | `⌘W` closes the palette at once, whatever is on the stack (Esc stays one step back) |
| K10 | per-press latency in the log (`hotkey: … recv->shown`) | none | log Hyper+S and Hyper+X press → shown; budget = Bansho's measured warm time (spike S3) |
| K11 | a parity file that checks views against expected keys (`parity.toml`) | `UIConsistencyGuardTests` (surfaces, not keys) | add key expectations to the guard from `LensKeys` (K7) |

### 6.3 Clashes to settle

| Key | Bansho | Lens | Proposal |
|---|---|---|---|
| `⌘K` | actions for the selected row (Raycast / VS Code) | header ⚙ settings menu | **⌘K = actions for the selected row** wherever a row has a menu (Recent, Shots, sets); ⌘K stays ⚙ on Here rows, which have no row menu (D8) |
| `Space` | Quick Look (file lists) | mark (`.mark`, `.fileSet`) | **Space marks everywhere, Recent and Shots too** (D7); Quick Look is `⇧Space` |
| `⌘Y` | Quick Look | Activity | Lens keeps Activity |
| `⌘R` | rename (paths) · recents (screenshot) | menu bar item | the palette uses `⌘R` = rename on file rows; the overlay keeps ⌘R = recents (separate process, no clash) |
| `⌃U` | delete to line start in fields | send marks (`.mark`) | keep Lens; `.mark`'s filter is the only field affected and it says so in its footer |
| Hyper+Space | — | Lens | kept for now, opens on Here; retired later (D2) |

### 6.4 Global keys after the merge

```toml
# ~/external/lens/settings.toml
[hotkeys]
palette    = "hyper+s"      # was hotkey = "hyper+space" (still read: it means palette)
screenshot = "hyper+x"
keys       = "hyper+/"      # the Lens key sheet
here       = "hyper+space"  # Here pill; empty it to retire the key
recent     = ""             # optional: open straight on a pill
shots      = ""
```

`Hotkey.register` already supports several keys (its `callbacks` map). Registration failures (`-9878`, taken by another
app) show in the menu bar health group and `Lens doctor`, one line per key.

### 6.5 Bansho keys that do not come over

- the shared-window keys (`⌃H/J/K/L` panes, `Ctrl+B` prefix, vim normal mode, `⌘+/⌘-` zoom, `⌃⇧HJKL` resize): they
  belong to the Jira / Confluence window and stay in Bansho.
- the Files view's file-manager keys (new folder, duplicate, cut/paste files, eject, tabs, hidden files, sorting): see §4.1.
- the screenshot overlay keys: unchanged, because they live in the Rust helper. Bansho's `[shortcuts] "screenshot: …"`
  rows move into `LensKeys` so Hyper+/ still lists them.

---

## 7. Phases

Each phase ends with `make test`, the VM cases, `docs/UI-SURFACES.md` and README updated, a commit, a push and
`make release` (lens and/or bansho). Big jobs go to the Claude worker in `lens-test` (Sonnet 5.5 medium; §8), one
clone per job, and are reviewed on the host before landing.

### Phase 0: spikes and decisions (1 day)

| Spike | Question | How (VM `lens-test`) | Pass |
|---|---|---|---|
| S1 | Does a helper that Lens spawns capture the screen under Lens's grant? | copy today's `bansho` binary into a test `Lens.app/Contents/MacOS/lens-shot`, spawn `lens-shot quick` from Lens, send `screenshot --raw` | a capture lands; no new prompt; `tccutil`-reset Lens and the one prompt names Lens |
| S2 | Can Lens hold Hyper+S / X / / while Bansho runs? | set Bansho's `quick-hotkey-*` empty, register the three in Lens | all three fire; nothing logs `-9878` |
| S3 | Latency budget | press Hyper+X 20× via Bansho today and via Lens → socket; read `recv->shown` | Lens path ≤ today + 5 ms |
| S4 | The look | render the palette in both Bansho colour sets (live `[theme]` and DESIGN.md's) over light and dark pages, measure text contrast | the orchestrator picks (D9); screenshots go in the phase report |

#### Phase 0 results (2026-12-11, VM `lens-test`, macOS 26.6.2; probe: `Tests/vm/spikes/helper-tcc/`)

| Spike | Result |
|---|---|
| S1 | **Pass.** The same ad-hoc-signed helper binary is **granted** when started from ssh (sshd's session holds Screen Recording: `preflight=true`, `SCShareableContent` 98 windows) and **refused** when an app opened with `open` spawns it (the app has no grant: `preflight=false`, "user declined"). So macOS judges a spawned helper by the app that launched it. A `lens-shot` spawned by Lens with `Process` runs under Lens's grant. It must not be started by launchd or `open`, which would make it its own responsible process. |
| S2 | **Pass, with a catch.** Two processes both register Hyper+S with status 0: Carbon does **not** refuse a combo another process holds, so Lens's `-9878 taken by another app` check never sees Bansho's quick agent. Phase 1 must empty Bansho's `quick-hotkey-*` **before** Lens takes the keys, and `Lens doctor` should flag a running Bansho quick agent (`$TMPDIR/ks-quick.sock` answers `ping`) while Lens holds Hyper+S / X. |
| S3 | **Pass.** Unix-socket round trip, app → helper: connect + ping + close median **32 µs** (p95 57 µs); kept-open median 17 µs. Next to a ~10–50 ms overlay show, the hop costs nothing; no need to keep the connection open. |
| S4 | **Done by measurement, not screenshots** (owner: "you choose"). WCAG contrast on Bansho's live `[theme]`: text 10.1:1 on the background (7.2 on the selected row), dim 7.2 (5.2), accent 5.6 (4.0), success 6.6, warning 8.9, info 8.4. Lens's dark `DiffInk` holds up: removed 8.6, added 11.8, clarity 7.6, confirm 9.5. Fixes for Phase 4: **danger `C94F6D` is 3.6:1**, so icons / borders only, and text uses `DiffInk.removed(.dark)`; **accent / accent2 text on the selected row** (4.0 / 3.3), so the selected row uses `text`; white on `fixGreen` is 3.4:1 (already true in Lens today), so darken the pill to ≥ 4.5. |

### Phase 1: one key, one place (forwarding; 2–3 days, S–M) — **done 2026-12-11** (VM worker, `lens-jobs`; not pushed, not released)

Lens owns Hyper+S, Hyper+X and Hyper+/; the pills exist; the Tools / Recent / Shots rows **forward to Bansho's running
quick agent** (`$TMPDIR/ks-quick.sock`: `paths`, `screenshot-recents`, `filefast`, `text-table`, `prettyprint`,
`find-window`, `pane-shot`, `screenshot`). Bansho's quick hotkeys are set empty in your `~/external/bansho` override.

- What you get at once: one key, one menu, Here and the tools side by side. Nothing is ported yet, so nothing can be
  lost. If Bansho isn't running, the rows say "Needs Bansho" (the `needs` capability).
- Lens: `[hotkeys]` table, pill strip, `BanshoQuick` socket client (`LensCore`: verb formatting + replies, unit-tested).
- **Verified:** `make test` 635 pass (hotkey plan, pill state / keys, BanshoQuick messages and rows, settings template, parity guard);
  Bansho `cargo test -p ks-core` 546 pass (`open\tID` round trip); VM case `pills.sh` all PASS against a python3 stub (Hyper+S opens on Recent,
  ← → switch and wrap, Hyper+S while open = next pill, per-pill filter kept, Create File sends `open\tfilefast` after the palette closes,
  Hyper+X sends `screenshot`, stub stopped → `Needs Bansho` and the Hyper+X warning); screenshots of every pill in `~/lens/runs/`.
- **Not verified:** against the real Bansho quick agent (the Rust change is unit-tested only; focus hand-back after `open` and the real
  `ping` / `screenshot` closing without a reply); ⌃Tab / ⌃⇧Tab live (macOS swallows the synthetic key in the VM; unit-tested);
  Hyper+/ and the empty-Here `TOOLS` heading (later); `Lens doctor` run by hand; the `[hotkeys]` file on the owner's Mac
  (set Bansho's `quick-hotkey-*` empty in `~/external/bansho` first, or both processes hold Hyper+S: Carbon does not refuse it).
- This is the strangler step: every later phase replaces one forwarded row with a native one, and you can see the
  difference.

### Phase 2: the screenshot engine moves into Lens (1 week, L, VM worker) — **done 2026-12-11** (VM worker, `lens-jobs`; not pushed, not released)

1. `git filter-repo` ks-core into `lens/rust/` (§2.3); `rust/lens-shot` binary; `Makefile` builds it with cargo and
   copies it into the bundle; `make release` likewise. The work Mac only installs the zip, so it needs no cargo.
2. Strip `quick.rs` down to the screenshot / pane-shot verbs; no hotkeys, no palette, no Python.
3. Lens: `ShotHelper` (spawn, socket, restart with back-off, `Lens doctor` line, `state` for tests); Hyper+X and the
   Shots pill talk to it instead of Bansho.
4. Settings: `[screenshot]` in `settings.toml`; paths per §2.4, with the one-time move of the history folder in
   `setup.sh install`.
5. Tests: the Rust suite (`cargo test -p lens-shot`, the screenshot parts of ~700) in `make test`; a VM case
   `screenshot.sh` (Hyper+X → select → ⌘C → clipboard holds a PNG; record start/stop; Copy Text over a known image).
6. Bansho: quick agent off (`quick-hotkey-*` empty by default; LaunchAgent removed in Phase 6).
- **Result:** `rust/ks-core` (history kept) + `rust/lens-shot`; ks-core 62k → 29.6k lines, 254 Rust tests; `lens-shot` 1.6 MB.
  Lens starts it with `Process` and restarts it (1 s, 5 s, give up); Hyper+X, Tools `Screenshot`, Shots `Screenshot Recents`
  and `Pane Shot` go to it; Find Recent Files, Create File, Pretty Print, Text to Table and Find Window still forward to Bansho.
  `Lens doctor` `Screenshot helper`; `[screenshot]` / `[pane-shot]` in `settings.toml` → `~/Library/Application Support/Lens/lens-shot.toml`;
  `setup.sh install` moves the history folder once. Extra verbs for Phase 3b: `edit\tPATH`, `merge\tPATH…`, `copy-text\tPATH…`.
- **Verified (VM):** `make test` green (Swift 644, Rust 254, parity guard incl. the new `screenshotHelperStaysInStep`); VM case
  `screenshot.sh` 22 PASS twice: the helper's parent is Lens, region capture + Return leaves a PNG on the clipboard and a file in the
  history folder, Copy Text over a rendered "LENS SHOT 4721" returns it, `edit` opens the editor, `kill -9` → new pid, Lens's child, logged,
  Hyper+X logs `recv->shown`, Esc closes, helper exits with Lens; `pills.sh` PASS.
- **Not verified:** Developer-ID build (VM is ad hoc) and the Screen Recording prompt naming Lens; recording, pin, Pane Shot with real
  herdr; `setup.sh install`'s history move (`bash -n` only); `make zip` / `make release` with the helper; first accurate-OCR compile
  for Lens's bundle id on the owner's Mac (~45 s); Bansho's quick agent still has its own copy of these keys until Phase 6.

### Phase 3: the Swift tools (1–2 weeks, M–L, two or three VM workers in parallel)

- 3a Recent pill: engine + list + row menu + context ⏎ (§4.1, §4.3). L. — **done 2026-12-11** (VM worker; not pushed). Verified: engine rules, list, filter, marks, ⏎ copy / reveal / paste path, Quick Look, row menu, rename, forget, doctor (`recent.sh`, 26 checks). Unverified: Attach in Outlook / Outlook Web / Gmail / Webex, drag-out, screenshot-editor / OCR menu rows, ⌃U SCP. See WORK-PLAN §7.
- 3b Shots pill: thumbnails, editor / merge / OCR verbs (§4.2). M. — **done 2026-12-12** (VM worker `p3b`; not pushed). Verified: thumbnail list of the history folder (newest first, filter, empty state), ⌘E editor, two marked + ⌘M merge, ⌘T Copy Text (OCR of a known image), ⌘⇧M Markdown, ⇧Space Quick Look, ⏎ Copy in TextEdit, ⌘K menu, ⌘G Recents grid, doctor line (`Tests/vm/cases/shots.sh`, 17 checks, real keys; `make test` 717 green, guard included; picture `docs/review/look/shots-pill.png`). Unverified: double-click = editor (no synthetic double-click run), ⏎ Attach / Paste path / Reveal on a shot (same code as Recent, only Copy and menu run here), drag-out of a shot, thumbnail speed on a 200-picture folder (not timed), a merge's result pixels (only that lens-shot opened 2 pictures). See WORK-PLAN §10.
- 3c Paste-box tools: Create File, Pretty Print, Text to Table (Swift port of `pylib/text_table` with its tests),
  Outlook table paste (§4.4). M.
  **Done 2026-12-11 (VM worker 3c; not pushed).** Verified: `TextTable` port + tests (same cases as `test_text_table.py`), `PasteTools` tests, guard,
  `make test` green; in the VM (`Tests/vm/cases/tools.sh`, real keys): Create File (name, dated file, path on the clipboard, Recent notification, palette
  closes), Pretty Print (JSON via jq: ⌘S file + path, ⌘⏎ copy + close; XML via xmllint), Text to Table (⌘⏎ HTML + Markdown on the pasteboard, ⌘S
  Markdown file). Unverified: the Outlook Web / desktop row `Paste clipboard as table` in a real compose box (no Chrome in the VM; only the matcher is
  unit-tested, the Executor path is built and not run); a single clean run of the whole case (two workers drove the same screen and `~/lens`, so later
  steps lost the keyboard to the other worker's TextEdit consent dialog and `pkill Lens`); ⌘S-then-copy Markdown check was fixed after the last full run.
- 3d Find Window (winwatch into Lens), Pane Shot row in terminals. S.
  **Find Window done 2026-12-11 (3c worker).** Verified: candidates logic (unit tests); in the VM the countdown, the candidate list, ⏎ asks, Esc backs out
  without killing. Unverified: the kill itself (the throwaway-window step in `tools.sh` lost the screen to the other worker's tests) and the pointer
  candidate on a real orphan window. Pane Shot row in terminals: untouched (Phase 2 row).
- **Phase 3 merged 2026-12-11 (3a + 3c in one branch, not pushed): done except 3b's thumbnail grid.** One serial clean pass in the VM, one build:
  `pills.sh` 11/11, `recent.sh` 26/26, `tools.sh` 26/26, `screenshot.sh` 22/22, `make test` 702 tests green (guard included). Create File's file shows
  in Recent with why `filefast` (`RecentService` observes `lens.recent.add`). Nothing forwards to Bansho any more (the client and `ping` stay, no rows).
  The pass found and fixed one real bug: after a tool step closed the palette, the next open lost typing (stale `searchFocused`). Unverified:
  Outlook Web / desktop `Paste clipboard as table` and Recent `Attach` in a real compose box (no Chrome in the VM), Webex, Ghostty / iTerm paste path,
  Find Window on a real orphan window (the kill is verified on a throwaway window).
- Each lands with its UI-SURFACES rows; each one switches its Phase 1 row from forwarding to native.

### Phase 4: the look (3–4 days, M; can run alongside Phase 3)

**Done 2026-12-12 (VM worker, not pushed).** `LensTheme` + contrast tests; opaque card + header strip on all panels; glass stays on orb and pip; S4 fixes (danger icons/borders only, selected row uses `text`, `fixGreen` darkened); `make test` green incl. the guard. Screenshots before/after (palette Recent/Shots/Tools pills, over a light and a dark system appearance): `docs/review/look/`. `pills.sh` all PASS; `recent.sh` one FAIL that also fails on the pre-Phase-4 build. Review Drawer, Activity, toast, issue popover and File Sets were not screenshotted.

- `LensTheme` in `LensCore`: tokens read from `settings.toml [theme]`, with the same keys and default values as
  Bansho's live theme (`commands.toml [theme]`: background `192330`, header `0F141C`, highlight `2B3B51`, text `CDCECF`,
  dim `AEAFB0`, accent `719CD6`, accent2 `9D79D6`, success `81B29A`, warning `DBC074`, danger `C94F6D`, info `63CDCF`).
  Bansho's `DESIGN.md` still lists an older Macchiato set (`#24273A`…); S4 screenshots settle which one you mean.
- Opaque card + header strip on **Palette, Review Drawer, Activity, toast, issue popover, File Sets window content**.
- **Liquid Glass stays** on the orb (`BadgePanel` / `WidgetPillView`, `lensGlassCapsule`) and the activity pip.
- `DiffInk` and the correctness / clarity colours re-checked for contrast on `192330` (4.5:1 for text). They are tuned
  for glass today.
- Light mode: the Bansho card is dark only, so panels stay dark on light pages (as in Bansho), and the orb keeps
  following the system.

### Phase 5: shortcuts (3–4 days, M; after Phase 3a/3b so the rows exist)

K1–K11 and the clash decisions in §6.3; `LensKeys` table + `⌘/` sheet + `Lens keys --json`; guard extended.

**Done (2026-12-12, worker `~/p5-lens`).** Verified (`make test` 727 green; `Tests/vm/cases/keys.sh` 18 checks with real keys; `pills.sh`, `recent.sh`, `shots.sh` re-run PASS):
K1 hidden Edit menu (⌘A ⌘C in a filter), K2 bare digits (Here, pick lists, Recent; not Ask), K7 `⌘/` + Hyper+/ sheet, `LensKeys`, `Lens keys [--json]`,
K8 ⌃W, K9 ⌘W (palette), K10 latency lines, K11 guard (`keysStayInStep`), doctor `Keys` line + `SystemShortcuts` clash check, no `Forget` on Shots.
Unverified: K3/K4/K5 row keys were already in from 3a/3b (checked there); ⌘W and ⌘/ in the Review Drawer / Activity / File Sets window
(through the hidden menu, no VM case); the orb-menu and ⚙-menu `Keyboard Shortcuts…` rows (guard-tested, not clicked); K6 ⌘S exists for the tools (3c).

### Phase 6: Bansho shrinks (3–5 days, M, in the bansho repo)

Remove the §5 list, item by item (all approved, D11). Update Bansho's `README.md`, `PRODUCT.md` (Hyper+S / Hyper+X
are no longer "the product"), `AGENTS.md`, `rule.md` (rule 6's quick agent half goes), `setup.sh` (boot out
`dev.danielbaker.bansho.quick` once, drop the Screen Recording request), `commands.toml`, `BACKLOG.md` (close palette /
screenshot items or move them to Lens's WORK-PLAN). `make release`.

**Done 2026-12-12 (worker, in `~/p6-bansho`, not pushed, no `make release`).** One commit per theme: quick agent, palette, tool panels,
AI view, then screenshot + Files + path shelf in one (`files_actions` called into `views::screenshot`, so neither compiled alone), then
`settings_hub` / `ws-settings`, `notify/` + `ws-helpers`, pylib helpers, packaging (Info.plist mic/speech/NSServices, entitlements
audio-input, Screen Recording pane, `ks-livetext`), `commands.toml`, docs, AGENTS.md. ~44k Rust lines removed.
- Verified: `cargo test --workspace` ks-core 238 ok, ws-rs 155 ok + 1 fail; Python `test_helper` 26, `test_jsonmgr` 28, `test_config_text`,
  all `test_jira_*`, `test_confluence*` ok; `bansho headless` in `bin/ks-mcp-sandbox.sh`: `state` answers, `do:open:jira` -> `views.jira.shown = true`.
- Not verified / known: `jira_poll_on_headless_reenables_config` fails in the sandbox (also at the parent commit; writes commands.toml);
  `Tests/test_mcp_verbs.py` still fails (was failing before; verb table trimmed of screenshot/paths but cycle/back/esc-hides/jira-poll-off rows need a fresh look);
  no GUI run of the shared window, no `make install`/DMG build, `bin/linux-check` n/a; `setup.sh install` boot-out of the quick LaunchAgent only read, not run;
  `ks-core/src/app/socket.rs` / `config.rs` still mention `screenshot` verbs / `[screenshot]` as generic test fixtures; `bin/ks-mcp.py` verb list not touched.

### Phase 7: settings hub and docs (2 days, S–M)

- ws-settings is retired (D5); Bansho deletes `settings_hub/` and `bin/ws-settings` in Phase 6. Lens's Hyper+/ sheet
  and `Lens doctor` clash check (K7) take over the parts that matter.
- `CONVENTIONS.md`: Lens builds need cargo; the Known gaps line for bansho's `permissions` hook changes, since Bansho
  no longer needs Screen Recording.
- Lens `PRODUCT.md`: the Raycast table's "File search: cut (bansho filefast)" and "Clipboard history: cut (bansho)"
  rows updated; `docs/SHOWCASE.md` gets the pills.

- Follow-ups from the Phase 6 AI parity check (§5.1): (a) an Outlook-rendered preview of Markdown text, or accept its absence;
  (b) "Open this text as an Outlook draft" from a Tools paste box (clipboard Markdown → `mdgen email --open`) so no `.md` file is needed.

**Done 2026-12-12 (worker `~/p7-lens`, not pushed).** Verified: `make test` 725 green (incl. `UIConsistencyGuardTests`); app built (`make app`, ad-hoc signed) and `pills.sh`, `tools.sh` (now with a ⌘E check), `keys.sh` all PASS in the VM with real keys.
Done: docs (README pills / keys / known limits, SHOWCASE pills, PRODUCT rows); quick-agent client, ping, doctor line and "Needs Bansho" deleted (`BanshoQuick` → `ToolRows`, `BanshoQuickClient` → `UnixSocket`); ⌘W closes the key window first; ⌘E Open as Outlook draft (§5.1 b); (a) accepted. 
Unverified: ⌘W with File Sets key while Activity is visible (no VM case; code path only); ⌘E in Grammar fast… (same code as Text to Table's, checked only there); a real `mdgen email --open` into Outlook (the VM's mdgen is a stand-in); the `CONVENTIONS.md` lines (outside this repo).

### Dependencies

```
Phase 0 ─► Phase 1 ─► Phase 2 ─► Phase 3 (3a 3b 3c 3d in parallel) ─► Phase 5 ─► Phase 6 ─► Phase 7
                         └──────► Phase 4 (any time after 1)
```

Rough total: 4–6 weeks of worker time. You get the unified key after Phase 1 (week 1) and the screenshot engine in
Lens after Phase 2 (week 2).

---

## 8. Working it (VM worker briefs)

- One brief per phase item (`BRIEF.md` in its own clone in `lens-test`), each naming: the files, the UI-SURFACES rows to
  touch, the VM case that proves it, "commit each step, don't push".
- **Model: Sonnet 5.5 medium for everything, the orchestrator included** (owner, 2026-12-11: keep token use low; "if it
  could be done by Sonnet, let it cook"). The risky parts are pinned down before any worker starts: TCC is spike S1,
  and Phase 2 is mostly a mechanical move with a compiler and ~700 tests as the judge. **Opus only as an escalation:**
  when a Sonnet worker fails the same item twice (tests red or the review rejects it), rerun only that item on
  Opus 5.5 high, and say why in its brief.
- Keeping tokens down:
  - each brief quotes only its own section of this plan plus the file list, not the whole plan or the repos;
  - workers read the files named in the brief, and search before opening anything else;
  - the orchestrator reviews `git diff --stat`, then the diff, never whole files, and pulls in a VM log only when a case
    fails;
  - one worker per item, no re-briefing mid-run; status checks read only the tail of the log (`tail -c 2000`);
  - Phase 0 spikes are shell scripts the orchestrator runs itself: they don't need a worker.
- Review on the host before landing (`docs/review/ORCHESTRATOR-HANDOFF.md`). Never test on your screen: GUI cases run in
  `lens-test`; the Bansho side can use `ks-test` (`bin/ks-vm`). Two VMs at once is Apple's limit, and that fits.
- Bansho's own rules still apply in its repo: one commit per theme, evidence in the message, and nothing removed without
  your yes.

---

## 9. Decisions (owner, 2026-12-11)

| # | Decision | Decided |
|---|---|---|
| D1 | Which pill Hyper+S opens on | **Recent**. Hyper+S again = next pill; Here is one step left (`⌃⇧Tab` / `←`) |
| D2 | Hyper+Space | **kept for now**, opens on Here; retired later (empty `[hotkeys] here`) |
| D3 | Bansho's full Files view | **retired** (owner's "yes" to every §5 row, D11) |
| D4 | Bansho's AI view | **retired** after Lens's writing rows are checked against it (Phase 6) |
| D5 | ws-settings (Hyper+/) | **retired** (owner: "move or retire, you decide"). Why: what it adds over Lens is a search across aerospace / herdr / ghostty / vim configs that live in dotfiles and are read there, and moving a Python TUI costs a phase. Hyper+/ becomes Lens's key sheet; the clash check moves into `Lens doctor` (K7) |
| D6 | Unread counts (MAIL / MESSAGES) | **dropped** |
| D7 | `Space` on file rows | **mark**, everywhere; Quick Look = `⇧Space` + the ⌘K menu |
| D8 | `⌘K` | **actions for the selected row** where rows have a menu; ⚙ on Here (the recommendation; the answer was left blank, so say if you want ⚙ everywhere) |
| D9 | Panel colours | **Bansho's live `commands.toml [theme]`** (the one you see daily), opaque card; Liquid Glass on the orb + pip. S4 checks contrast; any colour that fails 4.5:1 is nudged, not replaced |
| D10 | Pill names | **`Here · Recent · Shots · Tools`** (short, one word each, fit the header beside the app icon) |
| D11 | Removing from Bansho (§5) | **yes to every row** |
