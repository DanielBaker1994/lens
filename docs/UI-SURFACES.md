# UI Surfaces, Events & Cross-Surface Parity

The one map of every Lens screen, menu, shortcut and setting, and of which surfaces must change together.
**Before you change any UI, action, engine, shortcut or setting: find its row in §2 and touch every surface in it.**
`make test` runs `Tests/LensCoreTests/UIConsistencyGuardTests.swift`, which fails when this file and the code drift.
Procedure: `.agents/skills/ui-parity-check/SKILL.md`. Rule: `.agents/rules/ui-surface-parity.md`.

Why it exists: an engine once became the default in `WritingChecker` and the Review Drawer, but the palette, the menu
bar and the orb menu kept showing only Apple FM. One change, six surfaces; this file lists the six.

## 0. Glossary (one name per concept; the guard greps it)

<!-- guard:glossary:begin -->
| Term | Means | Never call it |
|---|---|---|
| `set` | a named list of files and folders you keep (File Sets window, `Attach a file set…`, `Save to…`) | group, collection, “current set” |
| `mark` | choose rows to act on: a square checkbox, `Space`, `⌃A` = every row shown (a folder row is left out when rows inside it are shown too: it would send everything twice; Space still marks it), in `.mark`, `.fileSet` and the window (UI audit F5) | pick (for files), choose, select (in footers) |
| `item` | one entry of a set or a selection, when folders are among them (`FileSetMenu.noun`: file / folder / item) | “file” for a folder |
| `folder` | a directory, on this Mac or a server (`Folders & Paths ▸`, `Pin Local Folder…`, `Pinned Folders`) | directory |
| `server` | an ssh host from `ssh.ini` / `~/.ssh/config` (`Edit Servers & Folders…`, `Use this server`) | host (in UI text), remote |
| app display name | how every surface names the app in front: `AppContext.displayAppName` (`Outlook Web`, `Gmail`, `Webex`, else the app's name), in the palette header, Activity, the orb menu | the browser's name for a webmail tab (`Google Chrome`) |
| `tab` | one tab of the palette's header strip, in Tab order `Tools · Recent Files · Recent Screenshots` (code: `Pill`, `PillState`, `pillStrip`); Tab / ⇧Tab / ⌃Tab / ← → / click switch. One name per tab on every surface (strip, menus, footer, key sheet, doctor, docs) | pill (in UI text), mode, view |
<!-- guard:glossary:end -->

Menus keep macOS Title Case with the palette's words (`SCP Remote → Local…` = `SCP remote → local`).
The marking list's path strip reads `Full path: …`; a drafted reply's toast reads `Reply drafted` (with Undo).

---

## 1. Surface Inventory

Machine-checked: every `.swift` file in `Sources/Lens/UI/` must have a row here (and every row must exist).

<!-- guard:surface-files:begin -->
| File | Surfaces | Window class | Drag | Glass | Keys / events | ⚙ menu |
|---|---|---|---|---|---|---|
| `Sources/Lens/App/LensApp.swift` | Top menu bar (`NSStatusItem` + 6 submenus), header ⚙ menus (`showActionSettingsMenu`), palette key handler (`handle(_:)`), global hotkey | `NSStatusItem`, `NSMenu` | — | native menu | `hyper+space` (`hotkey`), menu `⌘Y` `⌘,` `⌘R` `⌘Z` `⌘Q`, hidden main menu (`hiddenMainMenu`: Edit + `⌘W` + `⌘/`) | builds them |
| `Sources/Lens/UI/Palette.swift` | Actions Palette: `.list`, `.pick`, `.ask`, `.result` (diff / final), `.running`, `.message`, `.mark` (Mark files on screen), `.saveTo`, `.saved`, `.fileSet` (a set's files: drag out, right-click `fileSetMenu`), `.sshForm` (SSH to server…: Server · Panes · Then run · Password boxes, 3 × 46 pt rows + Password), `.scpLine` (SCP remote → local / SCP local → remote: one line in scp's order, inside the one 800 pt card: Send 210 · Server 160 · Save to 200, Remote path takes the rest), `.grammarFast` (Grammar fast…: one 768 pt paste box, ⌘⏎ polishes headless (on an empty box: `Nothing to polish: the box is empty` under the box), footer `⌘⏎ Polish → clipboard   ⌘V Paste   Esc`; Tab does nothing, never types a tab over the pasted text), `.tool(ToolSession)` (Tools tab: Create File · Format Text · Find Window, drawn by `PasteToolsView`, keys `LensApp.handleTool`) | `LensPanel: LensMovablePanel` (key) | `.windowDragArea()` + `isMovableByWindowBackground` (off while draggable file rows show: `FileDragNSView`) | opaque Bansho card (`lensCard`, `LensInk`) | `NavigationKey` (see §2.3) via `LensApp.handle` | yes, header ⚙ / `⌘K` |
| `Sources/Lens/UI/PasteToolsView.swift` | The Tools steps inside the palette (`.tool`): Create File (Name field + 16-line paste box, `Saves to <dir>/yyyy_MM_dd`), Format Text (one fixed panel (800 × 592 card like every step), never resized by Tab; opens in the mode the clipboard suggests when the filter names none (`FormatTextMode.autoDetect`: JSON / XML → Pretty Print, table → Table, 2+ numbers → To SQL, 2+ short lines → To Grep, else Pretty Print): a mode strip `Pretty Print · Table · To Grep · To SQL` in a `LensInk` card with the active mode in the accent, `.focusable(false)`; Pretty Print = box + highlighted JSON / XML preview side by side, Table = box above a table grid with delimiter and warnings line, To Grep / To SQL = box + monospace selectable result; chip row `⌘G` `grep -E '…'` / `Pattern only`, `⌘I` `IN (…)` / `(…)`, `⌘'` `Quotes: Auto / Quoted / Unquoted`; count + duplicates line), Find Window (`Point at the window: 2 s` countdown → candidate rows 36 pt: app icon, app — title, `under the pointer · pid · size · note` → `Kill X (pid N)?`) | the palette's `LensPanel` (no window of its own) | the palette's | the palette's | `LensApp.handleTool` via `NavigationKey`: ⌘⏎ main action, ⌘S save, ⌘⇧C copy, ⌘⇧⏎ save Markdown (Table), Tab Name ↔ Text (Create File), Tab / ⇧Tab next / previous mode wrapping + ⌘1–⌘4 + ⌘G / ⌘I / ⌘' chips (Format Text; never ⌘Q), ↑↓ ⏎ ⌘R (Find Window), ⌘V ⌘A, Esc back; `⌘/` shows the keys of the tool in front (`PasteTool.keyScope`: scopes `createFile`, `tool` = Format Text, `findWindow`); a mode switch refocuses the new box (`PasteToolsView.refocusAfterModeSwitch`) | — (settings are `settings.toml` `[filefast]` / `[prettyprint]` / `[text-table]` `save-dir`) |
| `Sources/Lens/UI/ReviewDrawer.swift` | Review Drawer: issue list, batch CTA, engine bar (Apple FM · Haiku · Strip) | `ReviewDrawerPanel: LensMovablePanel` (key), 392 pt wide | `.windowDragArea()` + `isMovableByWindowBackground` | opaque Bansho card (`lensCard`, `LensInk`) | `NavigationKey` + `⏎` fix, `⇧⏎` fix all safe, `d`/`⌫` dismiss, `a` add word, `Tab` → palette | yes, `.writing` / `⌘K` |
| `Sources/Lens/UI/ActivityPanel.swift` | Activity Panel: jobs list + detail | private `Panel: NSPanel` (key) | `.windowDragArea()` + `isMovableByWindowBackground` | opaque Bansho card (`lensCard`, `LensInk`) | `NavigationKey` (bare `j`/`k`), `⌘.` cancel, `c` copy, `r` retry, `z` undo, `⌘,` settings | — |
| `Sources/Lens/UI/ChangeToast.swift` | Post-apply diff toast with Undo, 316 pt wide; `warning:` variant (orange triangle, no Undo) for SSH to server…'s `Didn't see a prompt on HOST: nothing typed` (`LensApp.typeAfterLogin`) | private `ToastPanel: NSPanel` (key) | — (auto-hides; hover pauses) | opaque Bansho card (`lensCard`, `LensInk`) | `NavigationKey` Esc, `⌘Z` undo | — |
| `Sources/Lens/UI/AppButton.swift` | Floating Orb controller + orb right-click menu (`buildContextMenu`) | drives `BadgePanel` | drag-to-move orb (per-app offset, `Reset Orb Position`) | — | click = palette / review, right-click = menu | — |
| `Sources/Lens/UI/GrammarBadge.swift` | Orb capsule (`BadgePanel`, `WidgetPillView`) and hover underlines (`UnderlinePanel`) | `NSPanel`, never key | orb only | interactive (`lensGlassCapsule`) | hover, click, `rightMouseDown` | — |
| `Sources/Lens/UI/ActivityPip.swift` | Activity pip next to the orb (running / unseen jobs; pulses once when a job starts; collapsed it shows the outcome glyph `JobStore.unseenGlyph` ↑✓ ↓✓ ✓ ✕ ◉, never colour alone; clears when Activity opens) | private `PipPanel: NSPanel`, never key | — | interactive capsule | click → Activity Panel | — |
| `Sources/Lens/UI/IssuePopover.swift` | Hover micro-popover over an underlined word (fix / dismiss / add word) | private `IssuePopoverPanel: NSPanel`, never key, 272 pt wide | — | opaque Bansho card (`lensCard`, `LensInk`) | hover in / out, button clicks only | — |
| `Sources/Lens/UI/LensSurface.swift` | Shared chrome: `LensGlass`, `lensGlass` / `lensGlassCapsule`, `windowDragArea`, `LensMovablePanel`, close / icon chips | — | defines it | defines it | — | — |
| `Sources/Lens/UI/FileDragArea.swift` | Drag source over palette rows (`FileDragArea` / `FileDragNSView`: many files, copy only, click + right-click pass-through) and `ClosureMenuItem` | — (lives in the palette) | turns the window's `isMovableByWindowBackground` off while any row is on screen (AppKit decides before the row sees the press), so rows drag files and the panel stays put; header / footer still move it | — | mouse only (keys stay with `LensApp.handleFileSet`) | — |
| `Sources/Lens/UI/FileSetWindow.swift` | File Sets window: sets sidebar, a set's items (name · folder · size); right-click a set or rows: the one `FileSetMenu` (shared with the palette); sidebar: double-click / ⏎ renames in place (`beginRename`), New Set… makes `Untitled set` in edit mode | titled `NSWindow`, `.floating` only while Lens or a drop target is in front (`FileSetWindowLevel`), 560 × 360 by default (Name · Folder · Size fit), `maxSize` 900 × 700 (never full screen), opens beside the mouse | title bar (native) | opaque Bansho colours (dark window, header-colour sidebar, no vibrancy; `LensInk.nsColor`): a document window you drag files out of | `FileSetTableView.keyDown` → `NavigationKey.classify` (`⌃N`/`⌃P`, `⏎` reveal, `Esc` close), `⌫` remove, `⌘Z` undo, `⌘A` / `⌘C` handled there (a table: the Edit menu does not reach it); `acceptsFirstMouse`: first click selects or drags | — |
| `Sources/Lens/UI/RecentPillView.swift` | Recent Files and Recent Screenshots lists (`RecentListView` in the palette's list step; model `RecentPillState`, rows `RecentList` / `ShotList`): name · folder · why · age, square checkbox marks (Recent Screenshots: an 84 × 48 pt thumbnail instead of the icon, 60 pt rows, `ShotThumbView`); 800 pt wide, 44 pt rows, ≤ 10 rows tall; **`filename | preview` split** (432 pt list, 1 pt hairline, ~367 pt `RecentPreviewPane`, same fixed 800 × 592 card; `⌘⇧P` hides it and the list takes the full width; loader `Sources/Lens/Core/FilePreviewLoader.swift`, pure rules `FilePreview`); empty state names the watcher / the screenshot folder | none of its own (inside `LensPanel`) | `FileDragArea` per row: a marked row drags every marked file, any other row alone; ⌘ / ⇧-click marks; double-click = ⏎; right-click = the row menu | the palette's card | `RecentKey.classify` via `LensApp.handleRecent` (§2.7) | ⌘K is the row menu here, not ⚙ |
| `Sources/Lens/UI/KeySheet.swift` | The key sheet (§2.8): `⌘/` = this step's keys, `Hyper+/` = every key; `LensKeys` rows grouped by scope, 560 pt | private `SheetPanel: NSPanel` (key), `.statusBar` level | `isMovableByWindowBackground` + `.windowDragArea()` on the header | opaque Bansho card (`lensCard`, `LensInk`) | Esc `⌘/` `⌘W` ⏎ close | — |
| `Sources/Lens/UI/QuickMenuView.swift` | The `⌘K` action menu (`QuickMenuCard`, 330 × ≤320 pt, bottom-right of the palette card above the footer, `LensInk` dark card + hairline border + soft shadow, never glass / `Color.accentColor`; rows = symbol · title · keycaps (`Keycaps`), search field `Search actions…` under the list) and the Apple FM `ⓘ` card (`AppleFMInfoCard`, Grammar fast…) | views inside `PaletteView` (no window of their own) | — | no | `⌘K` / footer `⌘K Actions` toggles; `↑ ↓ ⌃P ⌃N` move (disabled rows skipped), `⏎` runs, `Esc` / `⌘K` / click outside closes (`LensApp.handleQuick`) | — (the header `⚙` chip stays the settings menu) |
| `Sources/Lens/UI/KeyStroke+NSEvent.swift` | Adapter: `NSEvent` → `KeyStroke` for `NavigationKey.classify` | — | — | — | every panel key monitor | — |
<!-- guard:surface-files:end -->

Top menu bar groups (fixed order, empty groups drop out, ≤ 20 rows): A health · B Open Lens · C front-app actions
(`addFrontApp`; first `Review N Issues…` when the orb found issues in the app in front, counted in the 20 rows; in a
terminal `SCP Remote → Local…` + `SCP Local → Remote…`, in Finder `SCP Local → Remote…`: `menuSCPDownload` /
`menuSCPUpload` → `runActionDirectly`) · D last edit · E activity · F submenus `Writing & AI ▸` (`buildWritingAI`), `Floating Orb ▸`,
`Folders & Paths ▸` (`buildDirectories`), `File Sets ▸` (`buildFileSets`), `Recent History ▸`,
`Settings & Files ▸` (`buildSettingsFiles`) · G Quit.

Header ⚙ menus (`showActionSettingsMenu`, scope from `ActionSettingsScope`) = settings for this app's rows only, no
history copies (UI audit F13), plus `Edit Servers & Folders…` (ssh.ini) in every scope (owner, 2026-12-11): `.scp` Terminal / Finder → `buildFolderSettings` (Edit Servers & Folders… · Edit SSH
Config… · Open File Sets…); `.writing` Email / Webex / Review Drawer → `buildWritingSettings` (+ Open File Sets… in
email, + Edit Servers & Folders…); `.general` → `addSettingsFile` + `addServersINI`. ssh.ini has one name everywhere: `Edit Servers & Folders…` (`addServersINI`;
the pick row: `Edit servers & folders…`).

---

## 2. Cross-Surface Parity Matrix

"If you change X, check every surface in its row." Intentional exceptions are written in the row.

### 2.1 Writing / Grammar Engines — order is always **Apple FM → Haiku** (Harper was removed)

Haiku = `mdgen polish` (the email agent runs Haiku at medium effort, set in the dotfiles). Renamed from Sonnet on
2026-12-09 on every surface below at once: palette titles + `rewritePlaceholder`, menu bar rows and the `Haiku:` readout,
the drawer chip, `Lens doctor`, `setup.sh`.

| Surface | Where (anchor) | Apple FM | Haiku | Guarded |
|---|---|---|---|---|
| Review Drawer entry | palette row 1 `review-issues` (“Review N issues”, `writing-issues` capability: the orb found issues in the field in front) · menu bar group C `Review N Issues…` · orb click / orb menu `Review N Issues…` | — | — | yes |
| Palette · Email | `DefaultActions.swift` `fix-grammar-email` → `rewrite-email` (below `email-file-set`, row 1 once a set exists) | #1 of the engines | #2 | yes |
| Palette · Webex | `webex-fix-grammar` → `webex-rewrite` | #1 | #2 | yes |
| Menu bar group C | `LensApp.addFrontApp` | #1 (`— Unavailable`; dropped first when over 20 rows) | #2 (`— Not Set Up`) | yes |
| Menu bar `Writing & AI ▸` | `LensApp.buildWritingAI` toggle + status rows | `Use Apple Intelligence` / `Apple FM:` | `Haiku:` | yes |
| Orb right-click menu | `AppButton.buildContextMenu` (compose email / Webex) | #1 (greyed when unusable) | — *exception: orb menu is quick fixes only* | — |
| Review Drawer engine bar | `ReviewDrawer.swift` engine chips | chip #1 | chip #2 | — |
| Header ⚙ `.writing` | `LensApp.buildWritingSettings` | `Use Apple Intelligence` | — | — |
| `Lens doctor` | `DoctorReport.formatText` | `Apple AI` | `Haiku` | yes |
| Live checking | `WritingChecker.check` in `AppButton`, `LensApp` (Lens rules + macOS grammar; no live spelling: the mail app underlines misspellings). Grammar skips never-prose text (`ProtectedText.grammarRanges`: links, emails, code, @mentions incl. `@First Last`, Markdown links / tags / tables) | — | — | — |
| Protected text (AI fix) | `Fix grammar & spelling · Apple FM` may change only plain words; `ProtectedText.restore` undoes anything else, by rule, not by list: (1) shape: a word that isn't plain letters (lowercase, or capitalised at a sentence start) is someone's identifier (camelCase, kebab-case, `config.yaml`, ALL CAPS, digits, `@handle`, emails, links, Markdown symbols); (2) context: a capitalised word mid-sentence, or one that also appears in the quoted thread / elsewhere in the message, is a name; (3) inside protected text only a Markdown repair is kept (same letters and spacing, no symbol lost). Structural spans: code, `~~ ~~` / `** **`, `[text](link)`, `<tags>`, tables, `@First Last` | — | — | — |

Adding an engine: add its action(s) to `DefaultActions.swift`, then every row above, then the guard's marker lists.

### 2.2 SCP / SSH lines and Folders & Paths

| Feature | Palette | Menu bar | Header ⚙ `.scp` | Other |
|---|---|---|---|---|
| SCP line (`terminal-scp-up`, `terminal-scp-down`: the old rows behind SSH & SCP, §2.7; approved design A 2026-12-11) | `.scpLine` (`LensApp.openSCPLine`, keys `handleSCPLine`, logic `SCPLine.swift`): remote → local `[Server] : [Remote path] → [Save to (this Mac)]`, local → remote `[Send (this Mac)] → [Server] : [Remote path]`; labels above each part, accent border on the active one, the command under it (`SCPCommand.preview`). Server rows `SCPServers.choices` (this pane, ssh.ini, recent, ~/.ssh/config, each saying which; `password` for `[pam]`); Remote path rows `HistoryStore.remotePathChoices` (copied paths only, never a server listing; direction + age + count, then older history, then ssh.ini folders); Save to rows `LocalFolders.choices` (default `~/Downloads/`). ⏎ → `runSCPLine` → `SCPLineCheck` → `[pam]` Password box (`.sshForm` transfer) when no shared connection → `startSCPCopy` (`Executor.download(to:)` / `Executor.upload`) | group C `SCP Remote → Local…` (terminal) · `SCP Local → Remote…` (terminal, Finder) | — (settings only, F13) | `Lens doctor` `SCP lines` (copied paths, sshpass for `[pam]`); every success recorded both ways (`History.recordTransfer`); Clear Recent Folders & Paths also clears them |
| Local → remote: Send | Terminal: the row → `.mark` in upload mode (Space / ⌃A / filter, ⏎ or ⌃U = marks or the row) → the line with the marks in Send (`startUpload`); `⌃Y` in Send goes back to marking (`markFilesToSend`) and ⏎ there refills it. Finder: the selection is Send; any other app: Send starts empty: `⌃O` or the `Pick files…` chip (active Send, upload) opens a file dialog (files and folders, several; added to Send without duplicates; an empty Send then moves on to Server, `pickUploadFiles`). FILE SETS section in Pick files (only when a set exists; each set with `N files · m missing`): Space marks a whole set, → opens it (`SCP local → remote › Pick files › NAME`), a folder on screen opens the same way (one level), ← / Esc back with the marks kept; marks from every source make one Send (`UploadBasket`); a whole set alone → Remote path offers `<folder>/NAME` (`suggestSetSubfolder`, `mkdir -p` first); `.fileSet` / set-row right-click `Upload … to Server…` → the line | `File Sets ▸ NAME ▸ Upload to Server…` (`menuUploadFileSet` → `startUpload`) | — | File Sets window right-click (`onUpload` → `startUpload`); set menus keep `Upload … to Server…` (the verb on the set); missing / server files left out |
| Remote → local | `SSH & SCP` in ↓ mode (or the old row `SCP remote → local`, any app) → the line; in an ssh pane Server = that server, Remote path = the prompt's folder + `/` | `Folders & Paths ▸` server rows click → the line at that folder (`openRemoteDownload`) | — | set menus: `Download Server Files…` for `host:path` items (`downloadServerItems`, to ~/Downloads) |
| SSH to server (`terminal-ssh-space`, Tools row 3 `SSH & SCP` in SSH mode, any app; terminals only until 2026-12-13, approved 2026-12-09) | Tools row 3 `SSH & SCP` (typing `ssh` or a server's name finds it: `PaletteModel.sshHostKeywords`; no Rex → badge `Needs Rex`, does nothing) → `.sshForm`: Server (completions recent first: `History.sshTargets`, free text) · Panes (1–8, empty = 2) · Then run (hint `typed after login · | = per pane`; prefilled `SSHRun.prefill`: the last value typed for that server within 24 hours (`HistoryStore.sshRun` + `sshRunAt`, `SSHRun.rememberedTTL`; older, or from an older file: ignored), else its `[run]` line; a carried-over value shows a `remembered ×` chip beside the box (× forgets it, `HistoryStore.forgetSSHRun`); a new Server refills it until edited, `sshRefreshRun`; empty = nothing typed) · Password (only for a `[pam]` server, `SecureField`, ⌘V pastes) → ⏎ `connectSSH`: when a Rex session labelled the server is already open (`SSHSpaces.openSessions`: `rex --autostart=false ls --json`, read when the form opens and when the target changes, `ssh.openSessions` label → id) the form shows the banner `Session “HOST” is open · ⏎ Switch · ⌘⏎ Replace` and ⏎ only shows it (`switchToOpenSession` → `SSHSpaces.switchTo`: `session.select` + `bringToFront`; nothing is closed, same session id; a session closed meanwhile is opened fresh); ⌘⏎ (or no session open) → `SSHSpaces.open`: kills the Rex session labelled the server, makes a new one (`rex new`), blocks stacked (`rex split --split=below`, `Rex.splitPercents`), each runs `Lens ssh HOST [--handoff ID]` (ssh argv: `[pam]` options, `[ssh]` flags, host); then Rex.app asked to show the session (`session.select`, needs Remote Control on in Rex) and its window in front (`SSHSpaces.bringToFront`: AeroSpace `focus --window-id`, else activate); then `typeAfterLogin` → `SSHSpaces.typeRun` off the main thread, panes in parallel (`SSHRun.commands`: ` \| ` = per pane): ssh in front (`Rex.foregroundIsSSH`: `rex block call process` + `ps`), polling `rex capture --trim` for PROMPT on the last line (`Rex.promptShows`, 60 s), ssh still in front, `rex send` + `rex send-key enter`; none in 60 s → nothing typed, `ChangeToast` warning `Didn't see a prompt on HOST: nothing typed` | — (group C is email / Webex only) | `Edit Servers & Folders…` (ssh.ini holds `[rc]` / `[pam]`) | CLI `Lens ssh-space HOST [PANES] [--run "CMD \| CMD"]` (password from stdin, no echo; `--run` = the Then run box, without it the `[run]` line, never the remembered value; a pane with nothing typed → the toast's words, exit 3), `Lens ssh HOST [--handoff ID]` (`[ssh]` flags; a refused line: a note in the pane, ssh without it); `Lens doctor` line `SSH spaces` (Rex, missing rc files, sshpass, `[run]` / `[ssh]` counts, custom `prompt`, each refused `[ssh]` line under it); SCP transfers never use `[ssh]` (`~/.ssh/config`); password: memory only, `HandoffServer` socket in `~/Library/Caches/lens/handoff/` (0700), PANES fetches, 60 s, zeroed; logs say `password: (given)` |
| Terminal context (Rex) | `ContextCapture.enrichTerminal`: the front terminal's cwd, ssh host and recent output come from `rex` (the focused block of each session's front window, the session named in the window title first, then checked against the terminal's text; a block with no text on it never passes for the terminal in front unless the window title names its session: `Rex.isFrontBlock`); Rex.app is a terminal for every rule that lists terminals (`Rex.bundleID`, in `DefaultActions.terminalIDs`) | — | — | `Lens probe` (`terminal cwd=… ssh=…`), `Lens doctor` line `Rex` (path found, server answering) |
| Folder sections | — | `Folders & Paths ▸` → `addDirectorySections(8, 8)` | — (no history copies, F13) | `DirectoryHistory` |
| Pin / edit (`addFolderManagement`) | pick rows `Edit servers & folders…` | `Pin Local Folder…`, `Pin Server Folder…`, `Edit Servers & Folders…` | `Edit Servers & Folders…`, `Edit SSH Config…`, `Open File Sets…` (`buildFolderSettings`) | `Settings & Files ▸` `Edit Servers & Folders…`, `Edit SSH Config…` |
| Clear (`addClearDirectories`) | — | only when something to clear | — | — |
| Copy path | `⌃C` (or `⌘C` on empty search) on a path row | `Recent File Paths` row click | — | — |
| Started transfer (UI audit F11) | the palette closes at once: no “Started…” panel (`Executor.transfer` → `.done(nil)`); already running → a step that stays | group E row titled by the payload (`JobTitles.clip`: the path loses its middle, never the host) | — | a failed transfer also shows a warning `ChangeToast` `Upload failed` / `Download failed` + the first line of why (`JobCenter.transferFailed`, `TransferFailure.toast`); job title `JobTitles.upload` / `.download` (“Upload proj (2 files) → selftest:/tmp/x”, “Download a.png from media → ~/Downloads”); app = `AppContext.displayAppName` (“Outlook Web”); pip + menu bar icon pulse once |

Guarded: both `buildDirectories` and `buildFolderSettings` call `addFolderManagement` + `addClearDirectories`.

### 2.3 Navigation & Keyboard (`Sources/LensCore/NavigationKey.swift`)

Every interactive panel classifies keys with `NavigationKey.classify` — never ad-hoc arrow key codes.

**The one Esc rule** (`LensApp.escapeBack`): Esc first clears a typed filter, then goes back one step, then closes, and
nothing else. It never discards work: a preview (`.result` with Replace) left with Esc or by clicking away becomes a
ready job in Activity (`parkPreview`; Replace / Copy consume it), and in `.fileSet` it never clears the marks (⌃A or a
click does). Saved ends the task, so its stack is empty and Esc closes. The footer says which: `Esc Back` while
`navStack` has a step (or the drawer is behind the list), `Esc Close` only when it doesn't.

| Intent | Palette (`LensApp.handle`) | Review Drawer | Activity Panel | Diff Toast |
|---|---|---|---|---|
| move ↑↓ `⌃P`/`⌃N` | yes (`Tab` = next tab, §2.7) | yes + bare `j`/`k` (`Tab` = palette) | yes + bare `j`/`k`, `Tab` | — |
| page / jump | yes | yes | yes | — |
| accept `⏎ ⌤ ⌃M ⌃J` | run / choose / submit / apply | fix selected issue | primary action | — |
| escape `Esc ⌃[` | clear filter → back one step → close (only when no step is behind); footer `Esc Back` / `Esc Close` from `navStack` (`PaletteModel.escapeWord`) | close (Tab → palette puts the drawer behind it: Esc on the palette list reopens the drawer, header `Review › Actions`) | close | close |
| `⌘1`–`⌘9` | run row | select issue | select job | — |
| `⌘K` actionMenu | searchable action menu of the highlighted row / open panel (§2.9; the `⚙` chip is the settings menu) | ⚙ `.writing` (its own, unchanged: the drawer has no action menu) | — | — |
| `⌘,` openSettings | `settings.toml` | `settings.toml` | `settings.toml` | — |
| `⌘L` focusSearch | yes (`.mark`: starts typing mode) | — (no field) | — (no field) | — |
| `⌘Z` | — | — | `z` undo edit | Undo |
| header / footer | list: app icon + tab strip (§2.7) + (Here) context summary (`ctx.headerSummary`; `Review › Actions` from the drawer); every later step: a › breadcrumb of the task (`PaletteModel.breadcrumb` from `backModes` = navStack: `SCP local → remote › Pick files`, `Attach › proj 2`, `Add 9 Finder items › Save to…`), no breadcrumb in the body; footer `⏎ <verb>` (`PaletteModel.acceptVerb`: `Copy to this Mac`, `Use this server`, `Add to set`, `Create set`, `Open this set`, `Rename`; never `Run` / `Choose`) | title + issue count | `Activity` | — |

Mark files on screen (`.mark`, `LensApp.handleMark`) claims `Space` (unless typing in the filter), `Tab`/`⇧Tab` (mark and
step), `⌃A` (mark every row shown) and `⌃U` (send the marks with SCP local → remote): the text-editing keys Lens claims (`⌃A` also in
`.fileSet`). `⏎` opens Save to… (`.saveTo`, `LensApp.handleSaveTo`: typing names the new set, ↑↓ choose, ⏎ save, Esc back to the
marks); Saved (`.saved`, `handleSaved`): ⏎ Done (closes), ↑↓ Open here / Upload / Mark more, Esc closes.
Esc in `.mark` goes back to the action list (footer `Esc Back`), or closes when marking was opened with nothing behind it.
Marks are kept per folder for the session (UI audit F2, `KeptMarks` in `PaletteModel.keptMarks`, key `markKey` = the
terminal folder, or `host:/folder` in an ssh pane): leaving `.mark` any way (Esc, a click away, an upload) keeps them;
reopening `Mark files on screen…` or `SCP local → remote` in the same folder marks them again with the line
`N marked · kept from before · ⌃A clears` (⌃A then clears them; once they change, ⌃A is mark-all-shown again). Saving
them to a set (Saved) clears that folder. Memory only: never written to disk, gone after an app restart.
SSH to server… (`.sshForm`, `LensApp.handleSSHForm`, keys via `NavigationKey.classify`): `Tab` / `⇧Tab` move between
the boxes Server · Panes · Then run (· Password for a `[pam]` server; a transfer's form has only Password) (a highlighted completion fills Server first), `↑↓` / `⌃N` / `⌃P` pick a Server completion (the most recent
one is highlighted on open: ⏎ takes it), `⏎` connects (a missing box says so under the boxes and takes the cursor),
`⌘V` pastes into the box (the password too: Lens has no Edit menu), `⌘A` selects the box; Esc drops the highlight,
then clears Server, then goes back (the one Esc rule). Footer `⏎ Connect   Tab Next box   ↑↓ Server   ⌘V Paste   Esc Back`; with that server's Rex session open: banner `Session “HOST” is open · ⏎ Switch · ⌘⏎ Replace` and footer `⏎ Switch   ⌘⏎ Replace   Tab Next box …` (`⌘⏎` = `connectSSH(replace: true)`). SCP line keys: `↓` opens the completion list when closed (like Server here), `⌃Y` completes too, `⌃O` / `Pick files…` picks files in Send (upload); footer `⏎ Copy to HOST   ↓ List   ⌃Y Complete   Tab Next part   ⌘1–⌘3 Mode   ⌃R Swap   ⌃O Pick files   Esc Back`.
SCP local → remote › Pick files (`.mark` with `markUpload`) adds `→` / `←` (`NavigationKey.classify(…, allowHorizontal:)`, bare
arrows only and never while typing in the filter): → opens the FILE SETS row or folder row under the cursor
(`openMarkRow`, one `MarkLevel` deep for folders), ← and Esc go back a level (`closeMarkLevel`) before the one Esc rule.
`Space` on a set row marks or unmarks all its present files; `⌃A` marks only the file rows shown, never a set row or a
missing file. Footer `Space Mark   → Open   ⏎ Send marked (or this row)   ⌘L Filter   Esc Back`; the header counts
every mark (`markedCount`, `N marked in all` inside a level).
SCP line (`.scpLine`, `LensApp.handleSCPLine`, keys via `NavigationKey.classify`; state `SCPCompletion`): `⌃Y` takes the ghost
(the greyed rest of the first match starting with the text; none when the text already names a choice), else opens the
list, and each further `⌃Y` steps down and fills the part; `↑↓` step too; `→` at the end of the text takes the ghost;
`Tab` / `⇧Tab` next / previous part (the highlighted row stays; never completes; order `SCPDirection.parts`); `⏎` copies
(in Server: on to Remote path); `⌃R` swaps the direction (server and path kept); `⌫` on a highlighted history path forgets
it; `Esc` closes an open list and puts the typed text back, then the one Esc rule; `⌘V` / `⌘A` as in `.sshForm`. Typing
filters (`SCPMatch.filter`: starts, then contains), never reorders. Footer `⏎ Copy to this Mac   ⌃Y Complete   Tab Next part
⌃R Swap   Esc Back` (with the list: `⌃Y Next … ⌫ Forget   Esc Close list`).
File set in the palette (`.fileSet`, `LensApp.handleFileSet`): `Space` marks a row (square checkbox), `⌃A` marks every row shown (`⌘A` too, empty filter), `⏎` copies the files (terminal: types the quoted paths),
`⌘C` copies paths, `⌫` / `⌦` (empty filter) removes the marked rows or the cursor row from the set (`removeFromSetInPalette`,
files stay on disk), `⌘Z` puts them back (UI audit F5), typing filters (globs, `!rejects`), moves via `NavigationKey.classify`;
Esc clears the filter, then goes back (the marks stay). Going back is Esc only (`⌫` never navigates here). Footer
`Space Mark   ⌃A All shown   ⏎ Copy files   ⌫ Remove   ⌘Z Undo   Esc Back`; the header line says what ⌫ / ⌘Z did.
File Sets window (`FileSetTableView`): `⌃N`/`⌃P`, `⏎` reveal, `Esc` close via `NavigationKey.classify`; `⌫`, `⌘Z`, `⌃A` / `⌘A` (all), `⌘-click`, `⌘C`.
One undo store (`FileSetLibrary.remove` / `undoLast`): a remove made in the palette or the window (⌫, Remove from Set)
undoes with ⌘Z in either, and the window's Undo button follows it; Move to Trash is never undone here.

User-facing table: `docs/SHOWCASE.md` "Keyboard Reference" — update it with this one.

### 2.4 Settings & Toggles

| Setting | Read by | UI that writes it |
|---|---|---|
| `apple_ai` | `LocalAI.status`, Apple FM rows (enable / `— Unavailable`) | `Writing & AI ▸` + ⚙ `.writing` `Use Apple Intelligence` |
| `grammar_badge` (live checking) + pause | orb, underlines, popover | `Live Grammar Checking`, `Pause for 1 Hour` / `Resume` (menu bar, ⚙ `.writing`, orb menu) |
| `PersonalDictionary` (`dictionary.txt`) + session dismissals | `WritingChecker`, drawer, popover | `Writing & AI ▸ Dictionary`, ⚙ `.writing ▸ Personal Dictionary`, drawer `a`, popover; `Reset Dismissed Suggestions` (`addResetDismissed`, only when > 0) |
| `ssh.ini`, `~/.ssh/config` (ssh.ini `[rc]`: server globs → rc file in `~/external/lens/rc/`; `[pam]`: servers that log in with a typed password, `prompt =`; `[run]`: typed into each pane after login, `prompt =` regex; `[ssh]`: extra ssh options, checked by `SSHFlags`) | `SSHServers`, `SSHRules`, `PickSources`, `SSHSpaces`, SSH to server…'s Then run prefill, `Lens doctor` | `Edit Servers & Folders…` (one name: menu bar, ⚙, Settings & Files ▸; pick row `Edit servers & folders…`), `Edit SSH Config…` |
| Then run per server (`history.json` `sshRun`, only when it differs from `[run]`) | `openSSHForm` → `SSHRun.prefill` | `connectSSH` (`History.recordSSHRun`); cleared by `Recent History ▸ Clear Recent History`; the CLI neither reads nor writes it |
| `settings.toml` (`[hotkeys]` palette / screenshot / here / recent (= Recent Files) / tools, old `hotkey` = `here`; an old `shots = …` line is ignored, `jira_url`, actions) | `ActionConfig`, `HotkeyPlan`, `Hotkey` | `Open Settings…` `⌘,`, `Reload Settings` `⌘R`, ⚙ `.general` |
| `AppVersion` | — | `Settings & Files ▸ Version …` (click copies) |
| File sets (`~/Library/Application Support/lens/sets.json`, `$LENS_SETS`), most recently used first; no “current” set is shown anywhere (guarded) | `FileSetLibrary` → palette `.mark` (`in <set>` badges), `.saveTo`, `.fileSet`, `lens:file-sets` picks, `File Sets ▸`, File Sets window, `Lens sets`, `file-sets` capability | `.saveTo` (`⏎` after marking, and `finder-add-to-set`), window drop / `⌫` / New Set… (inline `Untitled set`) / Delete Set…, palette and window right-click (Rename, Remove, Trash, Delete Set) |

No dead ends: a management menu row is either actionable or absent — never a greyed-out `Clear` / `Reset`.
Status rows (`Apple FM: Ready`) and unusable engines (`— Unavailable` with a tooltip) are the only disabled rows.

### 2.5 Visual & Accessibility Invariants

| Invariant | Applies to |
|---|---|
| Opaque Bansho card (`lensCard` → `LensInk.background`, header strip `lensHeaderStrip`, always dark; tokens from `settings.toml [theme]` via `LensTheme`) | Palette (all steps and tabs), Review Drawer, Activity Panel, Diff Toast, Issue Popover, File Sets window |
| Interactive Liquid Glass (`lensGlassCapsule`), follows the system appearance | Orb, Activity pip |
| Text colours: danger `C94F6D` only for icons / borders (3.6:1); red text is `DiffInk.removed(.dark)`; the selected row is `highlight` with `text`, never accent; every text / background pair ≥ 4.5:1 (`LensThemeTests`) | all cards |
| Header `WindowDragGesture` via `.windowDragArea()` + `isMovableByWindowBackground = true` (guarded) | Palette, Review Drawer, Activity Panel |
| Honour `accessibilityReduceMotion` | Orb, pip, Review Drawer, Activity Panel, missing-file strike (`FileNameCell`, `.fileSet` rows) |
| File drags are copy only (`.copy`, never `.move` / `.generic` / `.link`), and missing or server files never drag | `FileDragNSView`, `FileSetWindow` (`setDraggingSourceOperationMask`) |
| Never a full-screen window over the app you drag into | File Sets window: `maxSize` 900 × 700, a saved frame over 60 % × 70 % of the screen resets to 560 × 360, opens beside the mouse |
| Never over what you drop into (UI audit F1) | Palette steps you drag out of (`.fileSet`, `.mark`, `PaletteModel.isDragOutStep`): compact (`.fileSet` 360 pt wide, at most 8 rows; `.mark` 440 pt, at most 60 % of the screen tall) and placed by `WindowFrameMath.dragOutFrame` beside the focused compose field (else the window) on the freer side, shrinking to 280 pt before giving up; with no room it docks to the screen edge opposite the caret. A palette you moved yourself stays where you put it. VM: `Tests/vm/cases/f1-placement.sh` (palette never intersects the body; a row drags into it) |
| Never cover an app you can't drop into (UI audit F17) | File Sets window floats only while Lens or a drop target is in front (`FileSetWindowLevel.floats`: mail, browsers, Webex, Finder, terminals), normal level otherwise; at 560 pt Name · Folder · Size fit and the idle status reads `⌫ removes from the set · files stay on disk` |
| Click targets ≥ 24 pt | every chip, close ×, row |
| VM hit-test coordinates (`Tests/vm/cases/review.sh`) | drawer width `392`, batch CTA `dy + 69`, toast width `316`, Undo `tx + tw - 66, ty + 31` — change them with the layout |

### 2.6 File Sets (Mark files on screen → sets → File Sets window)

| Feature | Palette | Menu bar | Header ⚙ `.scp` | Other |
|---|---|---|---|---|
| Upload (`terminal-scp-up`, `⌃U`) | `SCP local → remote` = this picker in upload mode (⏎ fills the SCP line's Send), with FILE SETS rows (Space marks a set, → opens it; §2.2 Upload marks / sets); `⌃U` in `.mark`; `.fileSet` right-click | `File Sets ▸ NAME ▸ Upload to Server…` | — | window right-click `Upload … to Server…`; `Lens sets upload NAME --to HOST:/path` (mkdir -p; a [pam] password from stdin); `Lens doctor`: no row; same transfer as §2.2 Upload |
| Mark files on screen (`terminal-mark-files`) | row 1 in terminals when the screen shows files (`screen-files` capability, `priority = 10`) → `.mark` |  | — | `AppContext.screenFiles` (`ScreenFiles.find`), keys `LensApp.handleMark` |
| Save marks to a set | `⏎` → `.saveTo`: row 1 = new set named by the field (the folder to start; an existing name turns it into “Add to existing”), then every set with `n new · m already in it` (`FileSetStore.preview`); a set that has them all says so and saves nothing → `.saved` (⏎ Done · Open here · Upload · Mark more) | — | — | `FileSetLibrary.add` (each file once, by full path) |
| Add Finder files (`finder-add-to-set`) | yes (files selected) → `.saveTo` with the selection as the marks (`openFinderSaveTo`, header `Add N Finder items › Save to…`, counts as above) → `.saved` (Done · Open here · Upload; no Mark more) |  | — | File Sets window: drop files in; **New Set…** makes `Untitled set` (`FileSetStore.untitledName`) with its name in edit mode in the sidebar (`beginRename`: ⏎ keeps, Esc reverts) |
| Attach a set (`email-file-set`) | email, once a set exists (`file-sets` capability) → pick (a set row drags all its files) → `.fileSet` in the palette, compact and beside the compose body (never over it, §2.5): drag rows into the mail. The hint follows the app (`PaletteModel.dropTargetPhrase`: email / Webex “into your message”, Finder “into a folder”, else “into any app”); in a terminal ⏎ types the quoted paths at the prompt (`insertPathsAtPrompt`), Copy stays in the menu |  | — | not in group C: the 20-row ceiling; `File Sets ▸` is one level away |
| Drag a set into a web page (`browser-file-set`) | Chrome / Edge / Safari / Brave on any page except webmail (`not_url` = the webmail pattern, which `email-file-set` covers), once a set exists → pick → `.fileSet` beside the page; hint “Drag a row into the page” (`dropTargetPhrase`); crumb task “Drag files” | `File Sets ▸` | `Open File Sets…` in the browser's ⚙ | File Sets window: drag rows into the page the same way |
| Open File Sets window | — (sets open in the palette: `.saved` Open here, Attach a file set…) | `File Sets ▸ NAME ▸ Open in File Sets Window` (each set is a submenu) + `Open File Sets…` (`addFileSetsShortcut`) | `Open File Sets…` (`addFileSetsShortcut`) in Terminal / Finder, email and browser ⚙ | — |
| Copy / reveal / zip / rename / remove / trash / delete | set rows of `lens:file-sets` picks and `.fileSet` rows right-click (`LensApp.fileSetMenu`); `⏎` copies files, `⌘C` paths, `⌫` removes (⌘Z puts back, the window's undo store); Rename… = the name step (`renameInPalette`, the name selected) | `File Sets ▸ Undo Delete “x”` (30 s) | — | File Sets window right-click on a set or rows (`menuNeedsUpdate`). Both build it with `FileSetActions.menu` → `FileSetMenu.entries`: Copy · Copy Paths · Show in Finder · Upload… · Zip ▸ Flat / Keep Folders · Rename… (whole set) · Remove from Set · Move to Trash… (items) · Delete Set… (whole set); folders are “folder” / “item”, never “file” (guarded) |
| Missing files | `.fileSet`: struck through + ✕, `missing` | `File Sets ▸` subtitle `n missing` | — | window: struck through + ✕, animated (`FileNameCell.setMissing`), skipped by drag and zip |
| CLI | — | — | — | `Lens sets` (list, ✕ = missing), `sets open NAME` (window), `sets attach NAME` (`.fileSet` over the app in front), `sets zip NAME [--folders] [--to FILE]` |
| Outlook Web inbox (no `AXURL`) | the email rows still match: `DefaultActions.webmailURL(fromTitle:)` in `ContextCapture` | — | — | — |

`Lens doctor`: no row (sets are user data, not setup). Keys of `.mark`, `.fileSet` and the window: §2.3. VM test: `Tests/vm/cases/filesets.sh`.

No timed messages (UI audit F11): work that ends inside the palette ends in a step that stays (`.saved`, or `.message` via
`LensApp.flash`: copied files / paths, zip, nothing to upload; footer `⏎ Done · Esc Back`, Esc returns to the step it
came from); work sent to the background closes the palette at once (pip + menu bar icon pulse). VM case `results`.

### 2.7 Tabs, Tools rows and global hotkeys (Bansho merge, Phase 1; three tabs 2026-12-13)

Palette tab strip `Tools · Recent Files · Recent Screenshots` (`PaletteView.pillStrip`, model `PillState` in `Pills.swift`; Hyper+S and Hyper+Space open on Tools). **Tools** lists rows 1–6 in a
fixed order (`ToolRows.rows`), then the rows for the app in front under an `IN <APP>` divider (the old Here list: `PaletteSections.tools`, `PaletteModel.appItems`; rule: every one of those rows is tied to the app in front or to what is
selected / under the mouse). The everywhere tools are `ToolRows.rows` (which includes `Grammar fast…` and `SSH & SCP`) and `SSHRows.actions`, never in `DefaultActions`; Recent Files and Recent Screenshots are native file lists.
The one exception is `paste-table-outlook` (an app row, Outlook only): it is tied to the app in front and to the clipboard.

| Feature | Palette | Menu bar | Orb menu | Header ⚙ | `Lens doctor` |
|---|---|---|---|---|---|
| Tab strip (list step only; not from the drawer) | `pillStrip` in the header; **`Tab` / `⇧Tab` = next / previous tab, wrapping Tools → Recent Files → Recent Screenshots → Tools**: one press, one pill, from every tab, with an empty or typed filter, marks or not (`PillKeys.move`, in `LensApp.handle` before any tab's own keys; nothing in the list takes Tab focus: the strip's buttons are `.focusable(false)`); also `⌃Tab` / `⌃⇧Tab`, bare `←` `→` on an empty filter, click; each tab keeps filter + selection until the palette closes; footer `Tab Next tab`. `↑` `↓` with a filter typed give a Recent list the keyboard (`listFocus = .list`, so `Space` marks; typing returns it to the filter). Tab keeps its own meaning in forms and steps (SSH / SCP boxes, mark, ask, Create File Name ↔ Text) and in the palette opened from the Review Drawer (no tabs there: `handleDrawerTab`, filter ↔ list). Tab never opens a Tools row (⏎ / click / number do). **One size**: `LensPanel.standardSize` (= `listSize`, 800 × 592 pt, the Recent list with 10 rows) on every pill and on every Tools / form step (Create File, Grammar fast…, Format Text, Find Window, SSH to server…, SCP line, pick / ask / Save to…), whatever the row count, filter or empty state, so switching pills or stepping into a tool never moves or resizes the window (drag-out steps `.mark` / `.fileSet`, results, and the drawer's palette keep their own size). **Centred**: `LensPanel.place(size:)` centres every open on the `visibleFrame` of the screen that has the mouse, hotkey or Lens button alike, and later steps (`resize`) stay centred on that screen; exceptions: drag-out steps (`.mark`, `.fileSet`) sit beside the drop target, and a popup the owner dragged keeps its top-right corner | `Open Lens (Hyper+S)` opens on Tools | `Open Lens (Hyper+Space)` opens on Tools | — | — |
| Hotkeys (`[hotkeys]`: `palette` `hyper+s` → Tools, `screenshot` `hyper+x` (→ lens-shot), `here` `hyper+space` (opens on Tools too; old top-level `hotkey` = `here`), `recent` (opens on Recent Files) / `tools` off; no key for the other tabs) | Hyper+S while open = next tab (all three, wrapping); Hyper+Space opens on Tools and closes when already on Tools; a tab's own key on its own tab closes | group B `Open Lens (Hyper+S)`, `Screenshot (Hyper+X)`; group A one `Hotkey Not Registered: KEY` row per failing key | tooltip names the `here` key | — | `Hotkeys` line + one `Hotkey` line per bad / duplicate key |
| Forwarding to Bansho | none (Phase 7 deleted the socket client, `ping`, the `Needs Bansho` text and the `Bansho quick agent` doctor line; `BanshoQuick` is `ToolRows`, row ids unchanged; Bansho keeps only Jira + Confluence) | — | — | — | — |
| Tools steps (`PasteTool`, `lens:tool:*` runs; Phase 3c / 3d; Format Text 2026-12-13): Create File · Format Text · Find Window, all in the Tools tab, `Grammar fast…`'s box reused. Create File: Name + paste box prefilled from the clipboard; ⌘⏎ (or ⏎ in Name) saves `[filefast] save-dir` (default `/tmp/filefast`) `/yyyy_MM_dd/NAME` (empty = `note-HHmmss.txt`, never over a different file: `NAME-2`), copies the path, posts `lens.recent.add` (why `filefast`) for Recent. Format Text (`lens:tool:format-text`, row `tool-format-text`, keywords format pretty json xml table grep sql in; `FormatTextMode`, `FormatText`): one panel, four modes, Tab / ⇧Tab cycle `Pretty Print → Table → To Grep → To SQL` wrapping, ⌘1–⌘4 jump, the text stays. Opens in the mode the Tools filter names (`grep` → To Grep, `sql` → To SQL, `table` → Table, `pretty` / `json` / `xml` → Pretty Print), else by the clipboard (JSON / XML → Pretty Print, `TextTable.looksLikeTable` → Table, anything else → Pretty Print). Pretty Print: JSON via `jq` (Foundation when missing), XML via `xmllint`, highlighted; ⌘⏎ copy + close, ⌘S save `[prettyprint] save-dir` (default `/tmp`) `/prettyprint-STAMP.EXT` + copy the path, ⌘⇧C copy. Table mode (`TextTable`, port of `pylib/text_table`): ⌘⏎ HTML + Markdown twin on the clipboard, closes; ⌘S / ⌘⇧⏎ save `[text-table] save-dir` (default `/tmp/text-table`) `/table-STAMP.md` + copy the Markdown; ⌘⇧C copy Markdown. To Grep (`FormatText.toGrep`): whitespace / newline tokens, first-seen dedupe, `grep -E 'a|b|c'` (single quotes `'\''`-escaped) or `Pattern only` (⌘G), raw (no regex escaping); ⌘⏎ copy + close, ⌘⇧C copy, ⌘S save `[prettyprint] save-dir` `/to-grep-STAMP.txt`. To SQL (`FormatText.toSQL`): split on lines, spaces and commas, outer quotes dropped, dedupe; Auto quotes only unless every token is a clean number (`00123` stays text); `IN (…)` / `(…)` (⌘I), Auto / Quoted / Unquoted (⌘'), `'` doubled; ⌘S `/to-sql-STAMP.sql`. Find Window (`FindWindow`, `WindowSnapshot`, Bansho's `winwatch --pids2`): 2 s countdown, then candidates (pointer, focused, front app, small windows; Lens itself never), ⏎ asks, ⏎ again SIGTERM then SIGKILL after 1.5 s | Tools tab rows `Create File`, `Format Text`, `Find Window` ; footer per step | — | — | — | `Tools` line: built in, `jq` / `xmllint` found or not |
| Open as Outlook draft (`OutlookDraft`, `⌘E`; Phase 7) | Grammar fast… (the polished text when there is one, else the box; empty = the clipboard) and Format Text ▸ Table (the table's Markdown): temp `.md` → `mdgen email --open --no-clipboard`, palette closes, toast; footers and the key sheet list `⌘E` | — | — | — | — |
| Here row `Paste clipboard as table` (`paste-table-outlook`) | Outlook desktop / Outlook Web compose box, clipboard is a table | — | — | — | — |
| Screenshot helper rows (`ShotHelper`, `lens:shot:*` runs; Phase 2) | Pane Shot (terminal-only app row under `IN <TERMINAL>`, Rex only, `pane-shot`; captures the Rex block that was in front, `--pane BLOCK`, else the only session's focused block); the palette closes first; the helper gave up → rows `Needs the screenshot helper` | `Screenshot (Hyper+X)` | — | — | `Screenshot helper` line: running, pid, started by pid, socket, same Lens build |
| Screenshot helper (`ShotHelperService`: `lens-shot` in `Lens.app/Contents/MacOS`, started with `Process` by Lens, restarted after 1 s then 5 s, then given up; socket `$TMPDIR/lens-shot.sock`; config `~/Library/Application Support/Lens/lens-shot.toml` written from `settings.toml` `[screenshot]` / `[pane-shot]` at start and Reload; history `~/Library/Application Support/Lens/screenshots`; log `~/Library/Logs/lens/lens-shot.log`) | Hyper+X also while recording (stops it) | — | — | — | `Screenshot helper`: `ok` running · `--` not started by this Lens · `!!` not answering / wrong Lens build / missing from the bundle |
| Hyper+X while the helper is down | — | toast `Screenshot helper isn't running: no screenshot` (or the give-up text; orange, `ChangeToast` warning) | — | — | `Screenshot helper` `!!` not answering |

| Tools tab, fixed rows + the app's rows (2026-12-13) | **rows 1–5 never move**: 1 `Create File`, 2 `Grammar fast…` (detail `polish text · Haiku · Sonnet · Apple FM`), 3 `SSH & SCP`, 4 `Format Text` (detail `Pretty Print · Table · To Grep · To SQL`), 5 `Find Window` (Pane Shot is NOT a global row: it is offered only under `IN <TERMINAL>` when a terminal is in front and Rex is found, right after `Mark files on screen…`, `ToolRows.paneShotAction`; never in Chrome, Outlook, Finder). Under them, when the app in front has rows (`ActionMatcher.items`, never `grammar-fast`: it is row 2), a quiet divider `IN <APP>` (`ctx.displayAppName`, e.g. `IN TERMINAL`, `IN FINDER`; `PaletteSection.divider`) and the rows numbered on (6, 7, 8…: bare `6`–`9` / `⌘6`–`⌘9` run them); no rows → no divider. The filter spans both lists (`PaletteSections.tools`). Opened from the Review Drawer (`fromDrawer`): only the app's rows, no strip, no numbers (unchanged). Key sheet scope `Tools tab`; the drawer's palette keeps scope `Actions (from the Review Drawer)` (`.here`) | `Open Lens (Hyper+S)` | `Open Lens (Hyper+Space)` | — | ⚙ per app (unchanged) | — |
| SSH & SCP (Tools row 3 `tool-ssh-scp`, run `lens:ssh-scp`, icon `terminal`, detail `SSH · SCP ↓ Download · SCP ↑ Upload`; keywords ssh scp connect login server shell panes rex download fetch pull get upload send put remote local + every known server name, `sshHostKeywords`; 2026-12-13) | ⏎ / `3` / `⌘3` → one panel, three modes `SSH ⌘1 · SCP ↓ Download ⌘2 · SCP ↑ Upload ⌘3` (`SSHPanelMode`, strip `sshPanelStrip` = Format Text's `modeStrip`: accent pill, `.focusable(false)`, clickable) at the top of `.sshForm` (not the `[pam]` password step, `ssh.transfer`) and `.scpLine`. The mode it opens in comes from the Tools filter (`SSHPanelMode.initial`: `upload` / `up` / `send` / `put` → ↑, `download` / `down` / `fetch` / `pull` / `get` → ↓, a server's name → SSH with Server filled when exact or unique, `scp` → ↓ in an ssh pane, ↑ with local files (Finder selection / files on screen), else ↓; empty / `ssh` → SSH). Keys in both steps: `⌘1`–`⌘3` and `⌃Tab` / `⌃⇧Tab` switch mode in place (`switchSSHPanel`, no step added to Esc's way back); Tab / ⇧Tab still move between the fields; `⌃R` still swaps ↓ ↔ ↑; Server carries across modes (SSH → SCP: `sshTarget` → Server; SCP → SSH: Server → host); ↑ fills Send from Finder's selection or the files already chosen, `⌃Y` in Send still opens `.mark` in a terminal; opened straight in ↑ from a terminal (`upload`, `dev-run terminal-scp-up`) it goes to `.mark` as before. Footers `… Tab Next box   ⌘1–⌘3 Mode …` / `… Tab Next part   ⌘1–⌘3 Mode   ⌃R Swap …`; key sheet scope `SSH & SCP panel` (`.form`). The three old rows live on in `SSHRows.actions` (ids `terminal-ssh-space`, `terminal-scp-down`, `terminal-scp-up`) for `dev-run`, `runActionDirectly` and the menu bar; none is ever an app row (guard: `LensCoreTests.hereHasNoSSHOrSCPRowInAnyApp`) | group C `SCP Remote → Local…` / `SCP Local → Remote…` (terminals, Finder; `menuSCPDownload` / `menuSCPUpload` → `runActionDirectly`) | — | ⚙ `.scp` keeps `Edit Servers & Folders…`, `Edit SSH Config…`, `Open File Sets…` | `SSH spaces`, `SCP lines` lines |

VM cases: `Tests/vm/cases/pills.sh` (the three tabs), `Tests/vm/cases/screenshot.sh` (the real lens-shot), `Tests/vm/cases/tools.sh` (the Tools rows), `Tests/vm/cases/ssh-panel.sh` (Tools over Finder / Terminal, the SSH & SCP panel's three modes), `Tests/vm/cases/recent.sh` (Recent Files, the preview), `Tests/vm/cases/shots.sh` (Recent Screenshots, the preview).

#### Recent Files tab (Phase 3a) and the picture preview (2026-12-13)

Not a forwarded row: `Recent Files` is its own list (`RecentListView`, `PaletteModel.showsRecentList`) over `RecentService.shared.entries`
(the watcher, `RecentFilesWatch`: FSEvents on `~` and `/private/tmp` with `FileEvents` · `IgnoreSelf` · `UseExtendedData`, rename pairing by inode, a
why per entry: `created` · `modified` · `downloaded` · `copied` · `screenshot` · `filefast`; saved to `~/Library/Application Support/lens/recent.json`,
`$LENS_RECENT` for tests). Rules: `RecentLedger` (in scope: `~` without `~/Library` and `~/Files`, `/private/tmp`; hidden / noise folders, packages, partial
downloads and Bansho's `paths.ignore` defaults never show; `settings.toml [recent] ignore = [...]` adds more, `days = 14`, `limit = 200`). Marked rows act together. The banner and the footer count only the marks the filter shows (`PaletteModel.markedShown`), because ⏎ and the menu act on those; marks the filter hides stay and are named (`N more marked, hidden by the filter`). After the preview closes (or the inline rename ends) the filter gets its caret at the end (`keepFilterAfterRefocus`), so the next letter extends it. **Rename is inline** (`RecentPillState.rename`, `RenameField`, rules `RecentRename`; never a dialog): ⌘R / Rename… turns the banner into a name box with the stem (before the last `.ext`) selected; ⏎ renames, an empty name / a `/` / an existing name says why under the box and keeps the text; Esc closes it and returns to the same filter, selection and marks (caret at the end of the filter). Footer `⏎ Rename   Esc Cancel`.

| Feature | Palette | Menu bar | Orb menu | Header ⚙ | `Lens doctor` |
|---|---|---|---|---|---|
| Recent list (name · folder (`PathDisplay`) · why · age; filter = Lens globs `*.png` `**.pdf` `!draft`; `FileDragArea` rows) | Recent Files tab (second in Tab order, or Hyper+R when `[hotkeys] recent` is set) | `Open Lens (Hyper+S)` opens on Tools | — | — | `Recent Files` line: entries in `recent.json`, own ignore rules, `[recent] include`, days, the Spotlight cross-check miss count (`!!` when > 0); in the app also whether the watcher runs |
| Keys (`RecentKey`: D7 / D8 / K2–K5) | `Space` mark (with a filter typed: after `↑` / `↓` gave the list the keyboard) · `Tab` = next tab, never a mark · `↑` `↓` with a filter typed give the list the keyboard · `⌘F` / ⏎ on the last row `Not here? Search all files changed today (⌘F)` (Spotlight, same filter, same rows) · `⌃A` / `⌘A` mark all shown · `⇧Space` Look (one picture with lens-shot running: the floating preview, palette stays up; other files / several marked: Quick Look) · `⌘K` the row menu · `⌘⇧C` copy file · `⌃C` / `⌘C` (empty filter) copy path · `⌘O` / ⏎ / double-click on one picture = the floating preview, else open · `⌘⇧R` reveal · `⌘⇧P` show / hide the preview pane · `⌘R` rename · `⌘⌫` forget · bare `1`–`9` on an empty filter (`⌘1`–`⌘9` always, also mid-filter) · `⌃U` SCP with the files in Send (every app, Recent Files and Recent Screenshots; footer `⌃U SCP`) · footer (`RecentList.filesFooter`) `⏎ VERB   Space Mark (↓ Space Mark with a filter typed and focused)   ⇧Space Look   [⌘E Edit   ⌘T Text on one picture]   ⌘K Actions   ⌘F Search today   ⌃U SCP   Tab Next tab` (VERB = `Preview` on one picture, else the context verb) | — | — | `⌘K` is the row menu on the Recent tabs, ⚙ stays on Here (D8) | — |
| Row menu (`RecentCommand`, ⌘K and right-click: one list for both): Preview (one picture, ⏎) · Use in App in Front (one picture: ⏎'s old action, named by its verb) (left out when that verb is `Reveal`: Finder in front, it would repeat Reveal in Finder) · Open · Reveal in Finder · Copy Path · Copy File · Quick Look · Add to a Set… (`.saveTo`) · Upload to Server… (`.scpLine`, Send filled) · Copy as Markdown (`![](/abs/path)`) · on pictures (by the file's bytes, helper running) Open in Screenshot Editor (`edit`) · Copy Text from Picture (`copy-text`) · Rename… (one file) · Forget | `recentMenu()` | — | — | — | — |
| Context ⏎ (`RecentEnter`, the footer verb names it; **not** on exactly one picture, where ⏎ is the preview; several marked rows, non-pictures and the Recent row `Not here?` keep it): Outlook / Outlook Web / Gmail `Attach` (files pasted into the verified compose, never sent) · Webex `Attach to this chat` · terminals `Paste path` (shell-quoted, space after) · Finder `Reveal` · anywhere else `Copy` (file URLs + toast) | `recentEnter()` → `recentUseHere()` | — | — | — | — |
| **Floating picture preview** (2026-12-13): ⏎, ⌘O and a double click on exactly one picture (by its bytes) on Recent Files or Recent Screenshots open lens-shot's popup (`file_popup::show_picture`, ported from Bansho; request `preview\tPATH` on `lens-shot.sock`, `ShotHelper.Request.preview`), **never the Preview app**. The palette stays up behind it (`LensApp.previewing` keeps `onResignKey` from closing it) with the same tab, filter, marks and selection; lens-shot answers `closed` when the popup closes (Esc, a click elsewhere) and `recentPreview` / `previewClosed` give the palette the keyboard back. Helper down → note `Needs the screenshot helper`. ⌃C still copies the path, ⌘⇧C the file | `recentEnter()` · `recentPreview()` · `RecentList.opensPreview` · `PaletteModel.recentOpensPreview` | — | — | — | `Screenshot helper` line |

VM case: `Tests/vm/cases/recent.sh`.

#### Preview pane: `filename | preview` (Recent Files and Recent Screenshots, 2026-12-13)

Inside the same fixed 800 × 592 card (no resize) the list is the left ~54 % (432 pt) and a live preview of the highlighted row is the right ~46 % (`RecentPreviewPane`, hairline `primary 8 %` between). Header: name + meta line (`FilePreview.metaSummary`: `1920 × 1080 · 248 KB`, `4 pages · 1.2 MB`, `14 items`, `2.4 KB · UTF-8`); body by kind (`FilePreview.classify`, by bytes, never the name): **image** (ImageIO thumbnail ≤ 720 px, EXIF applied, fit on a dark frame), **PDF** (PDFKit page 1 at ~640 px on white), **text / code / JSON / XML / Markdown** (11.5 pt monospace, selectable, `PrettyPrint` colours for JSON / XML, first 16 KB / 120 lines, then `… truncated`), **folder** (≤ 40 entries, folders first, icon · name · size, no `.DS_Store`), **binary / missing** (icon, name, type, size, path; `File moved or deleted`); bottom strip = the full `~` path. The `Not here? Search all files changed today (⌘F)` row and an empty list show `Select a file to preview`. Loads run off the main thread (`FilePreviewLoader`: cache by path + mtime, 70 ms settle so ↑ ↓ never waits, stale loads cancelled). **`⌘⇧P`** (`RecentKey.togglePreview`, also with a filter typed) or the `sidebar.right` button under the list (`.focusable(false)`, tooltip names the key) hides / shows the pane; default on, kept in `UserDefaults` `lens.recent.showPreview`. On Recent Screenshots the pane is the large picture while `⏎` / `⌘O` / `⇧Space` still open lens-shot's floating preview. Clicking or scrolling in the pane never takes Tab / Esc / arrows (keys are handled by the palette, not the pane). Key sheet rows `⌘⇧P` in scopes `Recent Files tab` and `Recent Screenshots tab`. VM case `Tests/vm/cases/preview.sh`.

#### Recent Screenshots tab (the Shots pill of 2026-12-11, back as a tab on 2026-12-13)

Third tab. The same list as Recent Files (`RecentListView`, `RecentList.Row`) over lens-shot's history folder (`[screenshot] history-dir`, default `~/Library/Application Support/Lens/screenshots`; `ShotsService`, `ShotList.scan`, newest first, 200 at most), with a thumbnail per row (`ShotThumbs`: ImageIO, off the main thread, cached by path + mtime) and the file size as the why. Filter as in Recent Files (`*.png`, words, `!draft`; placeholder `Filter screenshots:`); no Spotlight row; no Forget (the list is the folder). **The overlay's Recents grid is not reachable from here** (no `⌘G`, no `Screenshot Recents` row; Hyper+X still opens the overlay). Keys: `Space` mark · `⇧Space` Look (the floating preview) · `⏎` / `⌘O` / double-click on one picture = the floating preview (see Recent Files) · `⌘E` editor · `⌘M` merge (2+ marked) · `⌘T` Copy Text · `⌘⇧M` Copy as Markdown · `⌘K` the row menu (`RecentCommand.menu(…, shots: true)`) · `⌘⇧R` · `⌘R` · `⌘⇧C` · `⌃C`. Footer (`ShotList.footer`): `⏎ Preview   Space Mark (↓ Space Mark with a filter typed)   ⇧Space Look   ⌘E Edit   ⌘T Text   ⌘K Actions   Tab Next tab   Esc …` (`⌘M Merge` once two are marked). Key sheet scope `Recent Screenshots tab`. `Lens doctor` line `Recent Screenshots` (folder, picture count; `--` before the first screenshot). The `shots = …` hotkey line stays ignored (no key opens this tab directly). VM case `Tests/vm/cases/shots.sh`.

#### Tools home and Recent coverage (option A, "Recent that never misses")

**Tools** is one flat numbered list (`ToolRows.rows`, `PaletteView.row(number:)`): 1 Create File, 2 Grammar fast…, 3 SSH & SCP, 4 Format Text, 5 Find Window (Pane Shot is terminal-only, under `IN <TERMINAL>`, not a Tools row). `Recent Files`, `Screenshot` (Hyper+X does it) and `Screenshot Recents` are no rows any more: Recent Files and Recent Screenshots are tabs, and the overlay's grid is reached from Hyper+X only. Footer `⏎ VERB   1–9 Run   Tab Next tab   ⌘/ Keys` (VERB = the row's first word). Key sheet scope `Tools tab` (`KeyScope.tools`).
Recent coverage: `RecentFilesWatch` starts the stream `sinceWhen` the event id saved in `recent.json` (`RecentReplay`), fills any gap (`MustScanSubDirs`, `EventIdsWrapped`, `RootChanged`, dropped events, reset journal, other volume) from Spotlight (`RecentSpotlight`, `mdfind` on content-change / creation date),
cross-checks Spotlight every 5 minutes (misses added, logged `recent: MISS` in `lens.log`, counted in `Lens doctor`), scope adds `~/Library/CloudStorage` (OneDrive, Dropbox, Google Drive; provider scratch / conflict copies ignored), dot folders that are git repos or in `[recent] include` (never `.git`, caches),
Lens's screenshot history folder (why `screenshot`) and `$TMPDIR` documents only. The coverage line under the Recent Files list (`RecentCoverage`): green `Watching ~, /tmp, OneDrive · no gap since HH:MM`, orange `Gap HH:MM–HH:MM, filled from Spotlight`, always `sshfs (~/Files) and external drives are not covered`.
**iCloud Drive is ignored** (owner, 2026-12-12: nothing is used from it): `~/Library/Mobile Documents` is not in `cloudRoots`, the start-up scan, the Spotlight cross-check roots or the coverage line; the FSEvents stream excludes it (`FSEventStreamSetExclusionPaths`) and the callback drops any event under it before anything else looks at it; ledger rows from it are dropped on load (`keep`). `~/Desktop` and `~/Documents` stay (they are under `~`).
| Surface | Palette | Menu bar | Orb | Header ⚙ | `Lens doctor` |
|---|---|---|---|---|---|
| Tools home, numbered rows, `Tab` rule | `Tools` tab (Hyper+S and Hyper+Space open on it) | `Open Lens (Hyper+S)` opens on Tools | — (the orb opens Tools) | — | — |
| Recent completeness | coverage line, `⌘F` row | — | — | — | `Recent Files`: include count, cross-check misses |

### 2.8 Keys: one table, the key sheet, Edit keys (Bansho merge, Phase 5)

`LensKeys.table` (`Sources/LensCore/LensKeys.swift`) is the one list of Lens's keys by scope (`KeyScope`: global, palette, tools, recent, screenshots, ssh, here,
mark, fileSet, form, grammarFast, createFile, tool (= Format Text), findWindow, review, activity, toast, overlay; the five tab scopes are `tools`, `recent`, `screenshots`, `ssh`, `here`). It feeds the sheet, `Lens keys [--json]` and the guard
(`UIConsistencyGuardTests.keysStayInStep`). A key added to a handler without a row here is a bug; a row without a key is too.

| Feature | Palette | Menu bar | Orb menu | Header ⚙ | `Lens doctor` / CLI |
|---|---|---|---|---|---|
| Key sheet: `⌘/` = keys of the step in front (own scope, then every palette step's, then the global ones), `Hyper+/` = every scope (`[hotkeys] keys`, default `hyper+/`; again closes) | `⌘/` in every step (`LensApp.handle`, `currentKeyScope`); Review Drawer / Activity: `⌘/` through the hidden main menu | `Settings & Files ▸ Keyboard Shortcuts…` | `Keyboard Shortcuts…` | `Keyboard Shortcuts…` (last row, every scope) | `Lens keys [--json]`; `Keys` line (how many) |
| Edit keys `⌘C ⌘X ⌘V ⌘A ⌘Z ⇧⌘Z` in every field (K1): the hidden main menu's Edit menu, no per-box patches | every step with a field | — | — | — | — |
| `1`–`9` run row 1–9 while the filter is empty (K2: Tools, SSH, Here, pick lists, the two Recent tabs; not Ask, where digits are text); `⌘1`–`⌘9` always | yes | — | — | — | — |
| `⌃W` deletes the word before the cursor (K8); `⌘W` closes the palette at once, whatever is on the stack (K9; Activity, drawer, sheet through the main menu) | yes | — | — | — | — |
| Latency (K10): `hotkey: SLOT recv->shown N ms` per Hyper+S / Hyper+X / Hyper+/ press | log | — | — | — | `Open Log` |
| Clashes (K7): every `[hotkeys]` key checked against `SystemShortcuts.table` (Spotlight, screenshots, Mission Control, …) | — | health group lists a failed registration | — | — | `Hotkey` line per clash |

VM case: `Tests/vm/cases/keys.sh`.

---

## 3. Action Registry

Machine-checked: every built-in action id in `DefaultActions.swift` must have a row here (and every row must exist),
and its `icon` (SF Symbol on the palette row) must match the Icon column. No row uses `terminal`: a row must not claim an
app it isn't for. User actions without `icon` fall back to their kind (`Action.symbol(for:)`: entity, files, output).

<!-- guard:actions:begin -->
| Action id | Icon | App | Palette | Menu bar | Orb menu | Other surfaces |
|---|---|---|---|---|---|---|
| `review-issues` | `text.badge.checkmark` | Email, Webex (orb found issues: `writing-issues`) | row 1, “Review N issues” (`priority = 20`) → Review Drawer; Tab there → palette, Esc → drawer | group C first row `Review N Issues…` | `Review N Issues…` | orb click |
| `fix-grammar-email` | `checkmark.circle` | Email | #2 (row 1 without sets) | group C #1 | #1 | drawer Apple FM chip |
| `rewrite-email` | `sparkles` | Email | #3 (#2 without sets; ask, optional note) | group C `· Haiku` | — | drawer Haiku chip |
| `draft-reply` | `arrowshape.turn.up.left` | Email reply | reply threads only | group C | — | — |
| `paste-md-outlook` | `doc.on.clipboard` | Outlook | Markdown clipboard only (ranks #1) | group C | — | — |
| `paste-table-outlook` | `tablecells` | Outlook desktop + Outlook Web (not Gmail), compose box | `Paste clipboard as table` only when the clipboard text splits into a table (`TextTable.looksLikeTable`, `clipboard_table`); pastes the inline-styled HTML table at the cursor (`lens:paste-table-outlook`, the Paste Markdown path) | — | — | the Text to Table tool is the same engine (§2.7) |
| `strip-formatting` | `eraser` | Email | last | group C | yes | drawer Strip chip (email) |
| `webex-fix-grammar` | `checkmark.circle` | Webex | #1 | group C #1 | #1 | drawer Apple FM chip |
| `webex-rewrite` | `sparkles` | Webex | #2 | group C `· Haiku` | — | drawer Haiku chip |
| `webex-attach` | `paperclip` | Webex | yes (`lens:recent-files`) | — | — | — |
| `finder-eml` | `envelope.badge` | Finder (`.md`) | yes | — | — | — |
| `jira-open` | `ticket` | Anywhere (Jira key) | yes (`jira_url`) | — | — | — |
| `terminal-mark-files` | `checklist` | Terminals | row 1 when files are on screen (`screen-files`) | — | — | `.mark`, File Sets window (§2.6) |
| `finder-add-to-set` | `folder.badge.plus` | Finder | yes (files selected), last → `.saveTo` → `.saved` | — | — | §2.6 |
| `email-file-set` | `paperclip` | Email | row 1 once a set exists (`file-sets`, `priority = 10`) | `File Sets ▸` | — | File Sets window (§2.6) |
| `browser-file-set` | `paperclip` | Browsers (not webmail) | yes once a set exists (`file-sets`) | `File Sets ▸` | — | File Sets window (§2.6) |
| `grammar-fast` | `wand.and.sparkles` | Email, Webex, browsers (any page), Slack, Teams, Notes, TextEdit, Messages, terminals (`GrammarFast.appIDs`) | `Grammar fast…` (Tools row 2) → `.grammarFast` in the one 800 × 592 card (2026-12-13 upgrade): engine strip `Haiku ⌘1 · Sonnet ⌘2 · Apple FM ⌘3` (`GrammarEngine`, kept in UserDefaults `grammarFastEngine`, default Haiku; Apple FM dimmed with the reason + hover when `LocalAI.status` is not usable), `Prompt ⌘P` pill (read-only Markdown: `grammar-agent/CLAUDE.md` for Haiku / Sonnet, `LocalAI.emailGrammarInstructions` for Apple FM; Esc / ⌘P back to the text), input box prefilled with the clipboard; ⌘⏎ polishes **in the window** (spinner + engine name, then the result under the input with `Polished · 1.2s · Haiku · 3 changes`, or an inline refusal) and **never touches the clipboard**: `Copy` button, `⌃C` / `⌘⇧C` always (`Copied ✓`), `⌘C` while the result has the keyboard; Tab = text ↔ result; `⌘H` history rail (~168 pt, `GrammarHistory`: 30 newest-first in `~/Library/Application Support/lens/grammar-history.json`, click recalls original + result + engine) with `+ New ⌘N`; `⌘E` Outlook draft uses the polished text; ⌘V paste, Esc (prompt view → text; else back to Tools / closes) | front-app group C `Grammar Fast…` (email, Webex, terminals, chat apps) | `Grammar Fast…` where the orb shows | header ⚙ `.writing` `Grammar Fast…`; `Lens doctor` `Grammar fast` (`claude -p` / stub; engines Haiku · Sonnet · Apple FM); orb working → green ✓ / red ✕ (2 min or until Lens is used); no Activity job and no clipboard toast any more (the polish lives in the window and its history; a polish that lands after the window closed shows a toast pointing at the history). VM case: `Tests/vm/cases/grammar-fast.sh` |
<!-- guard:actions:end -->

Screens and actions shown to people: `docs/SHOWCASE.md` (every `images/*.png` it links must exist — guarded).


### Pane Shot outside Rex (2026-12-13)

`Pane Shot` (under `IN <TERMINAL>` only, Rex found) from a terminal that is not Rex (`LensApp.startPaneShotPicker`): `rex --autostart=false ls --json` +
`session inspect` per session (`SSHSpaces.focusedBlocks`). 0 sessions → warning toast `No Rex session is open`; 1 → `pane-shot
--pane BLOCK` at once; 2+ → the inline `.pick` step `Pane Shot › Pick Rex session` (rows `LABEL · block:…`, footer `⏎ Capture this pane`,
Esc back to Tools), ⏎ captures that block. In Rex itself the focused block is used, no picker.

### User-Intent Equivalence & Mode-Scoped `⚙` Contracts (2026-12-13)

To prevent *cross-surface mental-model drift* (local-pass, global-fail), equivalent user intents across surfaces must invoke the same capability, and dedicated tool panels own their own `⚙` scope (`CrossSurfaceCohesionGuardTests`):

| User Intent | Entry Points | Shared Capability / Invariant |
|---|---|---|
| Open 1 or N selected screenshots in Screenshot Editor | Hyper+X Recents · Hyper+S `Recent Screenshots` (`⌘E` / `⌘K`) · Hyper+S `Recent Files` (`⌘E` / `⌘K` on images) | `lens-shot` `open_images_in_editor(&paths)`: 1 image opens single editor; **2+ images open stacked & numbered (`1, 2, 3…`) on the left**. Never silently truncate `paths` to `paths.first`. |
| Open header `⚙` menu inside `Grammar fast…` | Palette `⚙` chip (`⌘K` opens the searchable action menu instead, §2.9) | `ActionSettingsScope.grammar` (`buildGrammarSettings`): Show/Hide Prompt (`⌘P`), Edit Grammar Prompt (`CLAUDE.md`), Use Apple Intelligence, Personal Dictionary, Clear Grammar History (hidden when empty), Open Settings, Keyboard Shortcuts. **Never** SSH config, `ssh.ini`, or File Sets even when opened over Terminal. |
| Open header `⚙` menu inside `SSH & SCP` | Palette `⚙` chip (`⌘K` opens the searchable action menu instead, §2.9) | `ActionSettingsScope.scp` (`buildFolderSettings`): `ssh.ini`, `~/.ssh/config`, File Sets — even when opened over Mail/Chrome. |

## 2.9 `⌘K` Action Menu (2026-12-13)

One Raycast-style, searchable menu for **every** key surface of the palette (`QuickAction` / `QuickActionFilter` / `QuickCatalog` in `Sources/LensCore/QuickActions.swift`, card `QuickMenuCard`, keys `LensApp.handleQuick`, rows run by `LensApp.runQuick`).
It is scoped to the focused item or panel and **never** opens the `⚙` menu: the header `⚙` chip stays the clickable settings menu (mode-scoped as before). The footer shows a clickable `⌘K Actions` cue on every step that has the menu.

- Card: bottom-right inside the card above the footer, 330 pt wide, ≤ 320 pt tall, `LensInk` surface, 0.75 pt border, soft shadow; list on top (symbol · title · right-aligned keycaps, optional section label, disabled rows dimmed with their reason), search field `Search actions…` under it with the keyboard from the first frame.
- Keys while open: typing filters (title, subtitle, keywords, shortcut; letters in order as a fallback) and resets the highlight to the first enabled row; `↑ ↓ ⌃P ⌃N` move (disabled rows skipped); `⏎` runs and closes; `Esc`, `⌘K` or a click outside closes; `Tab` is swallowed (never switches the tab behind the menu).
- Every row runs the code of its key or chip (no second implementation).

| Where | Rows (shortcut) |
|---|---|
| Tools, `SSH & SCP` highlighted | Open SSH & SCP (`⏎`) · SSH — Connect to Server (`⌘1`) · SCP ↓ Download from Server (`⌘2`) · SCP ↑ Upload to Server (`⌘3`) (each drills straight into that mode) · Edit Servers & Folders… · Edit SSH Config… |
| Tools, `Grammar fast…` highlighted | Open Grammar fast… (`⏎`) · Open with Haiku · Open with Sonnet · Open with Apple FM (dimmed with its reason when unavailable) · Edit Grammar Prompt… · Keyboard Shortcuts… (`⌘/`) · Open Settings… (`⌘,`) |
| Tools, `Format Text` highlighted | Pretty Print (`⌘1`) · Text to Table (`⌘2`) · To Grep (`⌘3`) · To SQL (`⌘4`) (open the tool in that mode) · Keyboard Shortcuts… · Open Settings… |
| Tools, any other row (`Create File`, `Find Window`, app row, `Pane Shot`, path row) | Run <Title> (`⏎`) · path row: Copy Full Path (`⌃C`), Reveal in Finder (local path only) · Keyboard Shortcuts… (`⌘/`) · Open Settings… (`⌘,`) |
| Recent Files / Recent Screenshots | exactly `RecentCommand.menu(...)` for the marked / selected files (Preview `⏎`, Open in Screenshot Editor `⌘E`, Merge into One Screenshot `⌘M`, Copy Text from Picture `⌘T`, Reveal in Finder `⌘⇧R`, Copy Path `⌃C`, Copy File `⌘⇧C`, Copy as Markdown `⌘⇧M`, Upload to Server… `⌃U`, Add to a Set…, Rename… `⌘R`, Forget `⌘⌫`), then Keyboard Shortcuts / Open Settings. The right-click `NSMenu` is unchanged. |
| `Grammar fast…` | Polish Now (`⌘⏎`) · Copy Polished Result (`⌃C`, only with a result) · Engine: Haiku / Sonnet / Apple FM (`⌘1` `⌘2` `⌘3`; Apple FM dimmed with `grammarFMReason`) · Show / Hide Prompt Markdown (`⌘P`) · Show / Hide History Rail (`⌘H`) · New Polish (`⌘N`) · Open as Outlook Draft (`⌘E`) · Edit Grammar Prompt… · Clear Grammar History (only with history) |
| `SSH & SCP` (`.sshForm` / `.scpLine`) | SSH — Connect (`⌘1`) · SCP ↓ Download (`⌘2`) · SCP ↑ Upload (`⌘3`) · Pick Files… (`⌃O`, Upload) · Swap Direction (`⌃R`, SCP) · Edit Servers & Folders… · Edit SSH Config… |
| `Format Text` (`.tool`) | Pretty Print / Text to Table / To Grep / To SQL (`⌘1`–`⌘4`) · Copy & Close (`⌘⏎`) · Save to File (`⌘S`) · Copy Result (`⌘⇧C`) (Table: HTML for Outlook / Markdown) |
| `Create File` (`.tool`) | Save File (`⌘S`) · Keyboard Shortcuts… · Open Settings… |
| Any other step (pick, ask, result, message) | Keyboard Shortcuts… (`⌘/`) · Open Settings… (`⌘,`) |

Exceptions: Review Drawer keeps `⌘K` = its own `⚙` writing menu (no action menu there); `.running`, `.mark`, `.fileSet`, `.saveTo`, `.saved` have no `⌘K` menu (their keys are in the footer); `⌘K` is off while a Recent row is being renamed.

### Grammar fast… `Tab` and the Apple FM `ⓘ` (2026-12-13)

`Tab` / `⇧Tab` in `Grammar fast…` cycle the engine (`GrammarEngine.cycled`): Haiku → Sonnet → Apple FM → Haiku (backwards for `⇧Tab`); while Apple FM can't run only Haiku ↔ Sonnet. It is logged (`grammar: Tab: Haiku → Sonnet`) and never types a tab over the text (the old Tab "text ↔ result" focus swap is gone; click a pane to focus it, `⌃C` copies the result anyway).
When `grammarFMReason != nil` the `Apple FM` segment is dimmed and a small `ⓘ` (`info.circle`) sits beside it. Clicking `ⓘ` or the dimmed segment opens `AppleFMInfoCard`: **Status** (the reason, e.g. `Apple Intelligence is turned off in System Settings`, `disabled (apple_ai = false in settings.toml)`) and **Where Lens checks** (`QuickText.appleFMChecks`). `Esc` or a click elsewhere closes it first (the palette stays).
