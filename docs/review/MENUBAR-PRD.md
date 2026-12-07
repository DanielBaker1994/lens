# PRD: Lens menu bar menu, reorganized

Status: ready to implement · Branch: `feat/menubar-prd` · Scope: `Sources/Lens/App/LensApp.swift` (`populate(menu:)` +
`menu*` handlers), `Sources/Lens/UI/AppButton.swift` (`buildContextMenu()`), README/SHOWCASE wording, screenshot
`docs/images/01-menubar.png`.

This document is the whole spec. If something here conflicts with the current code, this document wins. If the
code can't do something described here, stop and ask; don't invent a workaround feature.

---

## 1. Diagnosis: what is wrong with today's menu

Today's `populate(menu:)` (`LensApp.swift:1281-1468`) builds, top to bottom:

| # | Row(s) today | Problem |
|---|---|---|
| 1 | `Open Lens (⌃⌥⇧⌘Space)` | Hotkey is part of the title instead of right-aligned like every other macOS shortcut. |
| 2 | `Hotkey error: …`, up to 5× `Settings error: …`, `Missing optional CLI tools: mdgen, herdr` | Raw error text in disabled rows. Nothing to click. The CLI-tools row stays on screen **forever** for anyone without Sonnet, so a normal setup looks broken. |
| 3 | `Quick Actions (front app)` + 5 rows | Says "front app" but **ignores the front app**: the five email actions show in Ghostty and Finder too and fail with "isn't available in Ghostty". The heading is a disabled row that looks like a broken item, not a header. The engine is written three ways: `(Apple FM — unavailable)`, `(Sonnet — not set up)`, `(Sonnet not set up)`. |
| 4 | `All Features by App ▸ Email ▸ …` | **Nested sub-submenus** (2 levels). Grey, disabled rows of `name — long hint` text: a cheat sheet built from menu items. |
| 5 | `Writing & Checking ▸` | Mixes settings (live checking, Apple AI) with **actions on the last edit** (Undo, Diff, Copy), which you only find by digging. It also carries grey placeholder rows (`Show Last Diff Card (none yet)`, `Copy Last Pre-Edit Text (none yet)`). |
| 6 | `Floating Orb In ▸`, `Recent History ▸` | The label `Floating Orb In` is grammatically dangling. History rows are indented with leading spaces and sit under disabled pseudo-headers. |
| 7 | `Activity…` / `Activity (2 running)…` + rows | The running rows are `    Title · 42% · Cancel`. **One click cancels the transfer**, so a stray click destroys work. Unseen rows use text glyphs `✓ ● ✗` instead of symbols. Indentation is done with spaces. |
| 8 | `Show over front app in 3 s (dev)` | Developer item at top level, between Activity and config. |
| 9 | `Edit ~/external/lens/ssh.ini…`, `Edit ~/.ssh/config…`, `Open Settings…`, `Reload Settings ⌘R`, `Accessibility: ✓`, `Open Log` | **Six config and diagnostic rows at top level**, labelled with file paths. When Accessibility is missing, the warning sits buried in row 9 of this group and reads `Accessibility: ✗`, which isn't an action. |
| 10 | `Quit Lens ⌘Q` | Fine. |

Structural causes:

1. **Vertical sprawl.** In a healthy, idle state the menu has ~20 visible rows. With two config errors and one
   running job it has ~27.
2. **Mixed abstraction levels.** Commands (Fix Grammar), settings (Live Checking), reference text (the feature
   map), file paths and diagnostics all sit at the same level.
3. **Static where it should be contextual, and contextual where it should be static.** Quick actions ignore the
   front app. Settings items appear and vanish depending on state.
4. **Wrong place for problems.** Real problems (Accessibility off, hotkey not registered) are disabled text in the
   middle of the menu. A non-problem (missing optional tools) is shown first.
5. **Inconsistent labels.** Sentence case (`Strip formatting`) next to title case (`Reload Settings`). Engines
   written three ways. `✓ ● ✗` glyphs next to SF Symbols. Symbols on some rows of a group and not others. Leading
   spaces used as indentation. File paths used as labels.

---

## 2. Design principles (enforceable rules)

Sources: Apple HIG *Menus* and *The menu bar*; native apps (§8). Each rule is checkable in code review.

**P1. Short and scannable.** In the healthy idle state, the top level has **≤ 14 visible rows**, counting section
headers and not counting separators. In any state the hard limit is **20**. Every top-level title is **≤ 40
characters**, with no prose and no file paths.

**P2. One fixed order of groups.** Groups always appear in this order, separated by `NSMenuItem.separator()`. A
group with no rows is left out together with its separator:

```
A  Health banner          (only when something is broken or paused)
B  Primary action         Open Lens
C  Front-app actions      (only when the front app is an email app or Webex; section header = app name)
D  Last edit              (only after Lens edited text this session)
E  Activity               (one "Activity…" row, or a live block when jobs are running or unseen)
F  Submenus               Writing & AI ▸, Floating Orb ▸, Directories & Paths ▸, Recent History ▸, Features by App ▸, Settings & Files ▸
G  Quit                   Quit Lens ⌘Q
```

**P3. Show the same rows each time, and disable a row rather than remove it.** This follows the HIG ("disable the
action instead of hiding it"). Inside submenus every row is always present. If a row can't act right now, it is
**disabled with a reason** in its title suffix or tooltip. The only rows allowed to appear and disappear are whole
*state groups* (A, C, D, and the live rows of E). These work like the HIG's exception for dynamic lists, such as
Safari's History menu.

**P4. One level of submenus only.** No `NSMenuItem` inside a submenu may have its own `.submenu`. Group rows inside
a submenu with `NSMenuItem.sectionHeader(title:)` (macOS 14+; Lens targets macOS 26), never with disabled
pseudo-header rows or leading spaces.

**P5. Labels follow macOS title style.** Use title-style capitalization, start actions with a verb, and leave out
articles. Add a trailing `…` only when the item opens a window, panel, file or prompt that needs more input before
it finishes (HIG). Use the same words as the palette and the orb: one action has one name everywhere (§5). Write the
engine the same way every time: `· Apple FM` / `· Sonnet`. When an engine can't be used, the row is disabled and
ends with `— Unavailable` (Apple FM) or `— Not Set Up` (Sonnet), with the reason in `toolTip`.

**P6. Few symbols, used the same way.** Within a group, either every row has an SF Symbol or none does (HIG). Only
these rows get one: the banner (A), `Open Lens` (B), the front-app actions (C), the last-edit rows (D) and the live
job rows (E). Submenu parent rows (F), `Settings & Files` contents and `Quit` get none. Never use text glyphs
(`✓ ● ✗ ⚠︎`) in titles. Use `state = .on` checkmarks for toggles and `image` for status.

**P7. Standard key equivalents only.** `⌘,` Open Settings…, `⌘R` Reload Settings, `⌘Q` Quit Lens, `⌘Z` Undo Last
Edit, `⌘Y` Show All Activity (same as the palette's ⌘Y). Show the global hotkey **right-aligned** on `Open Lens`
(§3.2). No other shortcuts.

**P8. Native `NSMenu` only.** No SwiftUI popover, no custom views in menu items, no `NSMenuItem.view`. Lens's menu
bar extra stays a menu (HIG: "Display a menu — not a popover — when people click your menu bar extra").

---

## 3. Exact menu specification

### 3.1 Inputs read when the menu opens (`menuNeedsUpdate` → `populate`)

| Name | Source | Notes |
|---|---|---|
| `frontID`, `frontName` | `NSWorkspace.shared.frontmostApplication?.bundleIdentifier` / `.localizedName` | Lens is `.accessory`, so clicking the status item doesn't make Lens the front app. If the front app is Lens itself (palette open), treat it as **other**. Do **not** call `ContextCapture.capture` here: that costs AX calls on every menu open. |
| `frontKind` | `.email` if `frontID ∈ DefaultActions.mailAppIDs + DefaultActions.browserIDs`; `.webex` if `frontID == "Cisco-Systems.Spark"`; else `.other` | Add a private `enum FrontKind` in `LensApp.swift`. |
| `axOK` | `Permissions.accessibility` | |
| `paused` | `button.isCheckingPaused` | Add a read-only `var checkingPausedUntil: Date? { isCheckingPaused ? pausedUntil : nil }` to `AppButton` for the "until" time. `pausedUntil` stays `private`. |
| `liveOn` | `model.config.grammarBadge` | |
| `fm` | `LocalAI.status(config: model.config)` | |
| `sonnetReady` | `Executor.isSonnetAvailable` | |
| `missingTools` | `["mdgen","herdr"].filter { Executor.findExecutable($0) == nil }` | |
| `hotkeyError`, `model.config.errors` | existing | |
| `running` | `JobCenter.shared.backgroundActive` | |
| `unseen` | `jobs.store.records.filter { $0.state.isFinished && !$0.seen && $0.kind != .edit && !$0.foreground }` | Same filter as today. |
| `lastUndoSnapshot`, `lastToastInfo`, `lastOriginalText` | existing | |

### 3.2 Top level, group by group

Titles are exact strings. `⟨…⟩` marks a value filled in at runtime. "Handler" names an **existing** `@objc` method
unless marked NEW. NEW handlers are only thin wrappers around existing calls.

#### Group A: Health banner (only when one of these is true; rows in this order)

| Condition | Title | Symbol | Handler | Enabled |
|---|---|---|---|---|
| `!axOK` | `Allow Accessibility Access…` | `exclamationmark.triangle` | `menuPermissions` → `Permissions.request(openPane: true)` | yes |
| `hotkeyError != nil` | `Hotkey Not Registered` | `exclamationmark.triangle` | `menuEdit` (opens settings.toml) | yes; `toolTip` = full error |
| `model.config.errors.count == 1` | `Settings Error: ⟨first 32 chars⟩…` | `exclamationmark.triangle` | `menuEdit` | yes; `toolTip` = full error |
| `model.config.errors.count > 1` | `⟨n⟩ Settings Errors` ▸ submenu: one disabled row per error (max 5, each truncated to 60 chars, full text in `toolTip`), separator, `Open Settings…` → `menuEdit` | `exclamationmark.triangle` | — | yes |
| `liveOn && paused` | `Live Checking Paused Until ⟨HH:mm⟩ — Resume` | `pause.circle` | `menuResumeChecking` | yes |

Rules:

- The banner never says "System Settings", "Privacy & Security" or "drag". The Accessibility row calls
  `Permissions.request(openPane: true)` and nothing else. After it, `menuNeedsUpdate` rebuilds the menu, so the
  `status?.menu = menu()` in `menuPermissions` (and in `menuButtonApp`) can be deleted.
- `Missing optional CLI tools` is **not** a banner row any more. Missing mdgen/herdr only disables Sonnet rows; that
  status moves to `Writing & AI ▸` (§3.3).
- Format `HH:mm` with `DateFormatter` `timeStyle = .short` (follows the user's locale).

#### Group B: Primary action (always)

| Title | Symbol | Handler | Key |
|---|---|---|---|
| `Open Lens` | `sparkle.magnifyingglass` | `menuShow` | the global hotkey, right-aligned |

Right-aligned hotkey: add a pure helper `HotkeyFormat.keyEquivalent(_ spec: String) -> (key: String, mods:
UInt)?` in `LensCore/TextUtils.swift`, with unit tests. It uses the same token rules as `display`: `hyper` = ⌃⌥⇧⌘,
`ctrl|control`, `opt|option|alt`, `shift`, `cmd|command`. Key mapping: `space`→`" "`, `return|enter`→`"\r"`,
`tab`→`"\t"`, `escape|esc`→`"\u{1b}"`, one character → that character lowercased; anything else → `nil`. Set
`keyEquivalent` + `keyEquivalentModifierMask` from it. If it returns `nil`, use the title
`Open Lens (⟨HotkeyFormat.display⟩)` as today. (The mods are a raw `UInt` so LensCore needs no AppKit; convert with
`NSEvent.ModifierFlags(rawValue:)`.)

#### Group C: Front-app actions (only when `frontKind != .other`)

First row: `NSMenuItem.sectionHeader(title: frontName)` (e.g. `Microsoft Outlook`, `Google Chrome`, `Webex`).

`frontKind == .email`:

| Title (available) | Title (unavailable, disabled) | Symbol | Handler |
|---|---|---|---|
| `Fix Grammar & Spelling · Apple FM` | `Fix Grammar & Spelling · Apple FM — Unavailable` (tooltip `fm.summary`) | `checkmark.circle` | `menuQuickFixGrammar` |
| `Fix & Polish Writing · Sonnet` | `Fix & Polish Writing · Sonnet — Not Set Up` (tooltip `mdgen / herdr not installed on PATH`) | `sparkles` | `menuQuickRewrite` |
| `Draft Reply from Notes · Sonnet` | `Draft Reply from Notes · Sonnet — Not Set Up` (same tooltip) | `arrowshape.turn.up.left` | `menuQuickDraftReply` |
| `Paste Markdown as Formatted Email` | — | `doc.richtext` | `menuQuickPasteMarkdown` |
| `Strip Formatting` | — | `eraser` | `menuQuickStripFormatting` |

`frontKind == .webex`: only the first two rows above, with the same titles, symbols and handlers.
(`menuQuickFixGrammar` / `menuQuickRewrite` already try the `webex-*` ids.)

`frontKind == .other` (Ghostty, Terminal, iTerm2, Finder, anything else): **no group C**. Terminal and Finder
actions depend on a selected or hovered path, so they are only reachable through `Open Lens` (the palette ranks
them) and are listed in `Features by App ▸`. Do not add menu rows for them.

Note: in a browser, the menu only knows the bundle ID, not the URL. If the tab isn't webmail, the existing
`runActionDirectly` fallback ("… isn't available in Chrome right now. Click into an email or message body first.")
handles it. This is deliberate; don't add AX probing.

#### Group D: Last edit (only when `lastUndoSnapshot != nil || lastToastInfo != nil`)

| Title | Symbol | Handler | Key | Enabled |
|---|---|---|---|---|
| `Undo Last Edit` | `arrow.uturn.backward` | `menuUndoInPlace` | `⌘Z` | `lastUndoSnapshot != nil` |
| `Show Last Diff Card` | `list.bullet.rectangle` | `menuShowLastDiff` | — | `lastToastInfo != nil` |

`Copy Last Pre-Edit Text` moves to `Recent History ▸` (§3.3). The `(none yet)` placeholder rows are deleted.

#### Group E: Activity

- **Idle** (`running.isEmpty && unseen.isEmpty`): one row, `Activity…`, no symbol (it's in a group of one, which
  P6 allows), handler `menuActivity`, key `⌘Y`.
- **Live** (otherwise):
  1. `NSMenuItem.sectionHeader(title: "Activity")`
  2. Running jobs, newest first, **at most 3**. Title `⟨r.title⟩` + (` · ⟨progress.summary⟩` if not empty),
     truncated to 40 chars. Symbol `arrow.triangle.2.circlepath`. Handler `menuShowJob` (opens the Activity panel
     on that job; **the panel has Cancel**). Right after each one, an **Option-alternate** item:
     `isAlternate = true`, `keyEquivalentModifierMask = [.option]`, `keyEquivalent = ""`, title
     `Cancel ⟨r.title⟩`, symbol `xmark.circle`, handler `menuCancelJob`. Holding ⌥ turns the row into Cancel;
     a plain click never cancels.
  3. Unseen finished jobs, **at most `4 − shownRunning`** (live rows ≤ 4 in total). Title `⟨r.title⟩`. Symbol
     by state: `.done` → `checkmark.circle`, `.ready` → `circle.inset.filled` (ready to review), failed or
     cancelled → `xmark.octagon`. Handler `menuShowJob`. `toolTip = r.message`.
  4. `Show All Activity…` · no symbol · `menuActivity` · `⌘Y`. If any jobs were left out by the caps, the title is
     `Show All Activity (⟨n⟩ More)…`.

#### Group F: Submenus (always, in this order; parent rows have no symbol)

`Writing & AI ▸` · `Floating Orb ▸` · `Directories & Paths ▸` · `Recent History ▸` · `Features by App ▸` · `Settings & Files ▸`

#### Group G: Quit (always)

`Quit Lens` · `menuQuit` · `⌘Q`

### 3.3 Submenus: exact contents (every row always present; disabled when it can't act)

**`Writing & AI ▸`**

```
[header] Live Checking
  Live Grammar Checking                      ✓ when liveOn          menuToggleLiveChecking
  Pause for 1 Hour  |  Resume Live Checking  (Pause disabled when !liveOn; shows Resume when paused)
                                                                    menuPauseChecking | menuResumeChecking
[header] Engines
  Use Apple Intelligence (On-Device)         ✓ when config.appleAI  menuToggleAppleAI
  Apple FM: ⟨Ready | Off | Unavailable⟩      disabled readout; tooltip = fm.summary
  Sonnet: ⟨Ready | Not Set Up⟩               disabled readout; tooltip when not set up = "Missing on PATH: ⟨missingTools joined⟩"
[header] Dictionary
  Personal Dictionary… (⟨n⟩ Words)           menuOpenDictionary
  Reset Dismissed Suggestions (⟨n⟩)          menuClearDismissals; disabled and titled "Reset Dismissed Suggestions" when n == 0
```

Mapping for the readout: `.available` → `Ready`; `.disabledByConfig` → `Off`; `.unavailable` → `Unavailable`.
This is the one place that shows engine availability. It always shows both engines, so the user can see which
engine is in use and why one is greyed out in group C.

**`Floating Orb ▸`**

```
[header] Show Floating Orb In
  ⟨AppButton.apps[i].name⟩   ✓ when AppButton.isOn(id)   menuButtonApp(_:), representedObject = id
  … (one row per AppButton.apps entry, in that order: Outlook, Outlook Web / Gmail (Chrome), Webex, Ghostty, Finder)
```

Reset orb position stays on the orb's right-click menu (it applies to the app under the orb). Don't add it here.

**`Directories & Paths ▸`** (added after this PRD; folders and files Lens moved by scp, kept in history.json)

```
[header] Pinned Directories
  ⟨name⟩ (subtitle: parent folder)  |  ⟨host · name⟩ (subtitle: server path)
                                             local: menuRevealDirectory (disabled when the folder is gone);
                                             remote: menuDownloadFromDirectory (lists the folder in the popup)
  ⌥ alternate: Unpin ⟨label⟩                 menuTogglePin
[header] Frequent & Recent Directories
  same rows, max 8, ranked by use count halved every 2 weeks; ⌥ alternate: Pin ⟨label⟩
[header] Recent File Paths
  ⟨file name⟩ (subtitle: parent folder or host:folder)   menuCopyRecentPath (copies the full path); max 8
  ─────
  Clear Recent Directories & Paths           menuClearRecentDirectories; keeps pinned; disabled when nothing to clear
  Clear Pinned Directories                   menuClearPinnedDirectories; disabled when none are pinned
```

Every empty list shows `None Yet`. Tooltips hold the full path, the use count and the ⌥ hint. Titles never show a
raw `~/` path: remote rows read `host · name`, the path goes in the subtitle and tooltip.

**`Recent History ▸`**

```
  Copy Last Pre-Edit Text                    menuCopyOriginal; disabled when lastOriginalText == nil
[header] Rewrite Instructions
  ⟨instruction⟩                              disabled; max 5; truncated to 48 chars, full text in tooltip
[header] Servers
  ⟨host⟩ — ⟨first 2 dirs joined ", "⟩        disabled; max 5; truncated to 48 chars
  ─────
  Clear Recent History                       menuClearHistory; disabled when both lists are empty
```

When a list is empty, its header stays and is followed by a single disabled row `None Yet`. Remove the
leading-space indentation; section headers do that job.

**`Features by App ▸`** (static reference; flattened from today's two levels into one)

Each feature row is **disabled**. Its title is the feature name, and `subtitle` (macOS 14+ `NSMenuItem.subtitle`)
is the short "how to trigger" hint (≤ 44 chars). No `—` hint text goes in titles.

```
[header] Email (Outlook, Outlook Web, Gmail)
  Fix Grammar & Spelling            subtitle: On-device Apple FM; keeps Markdown
  Fix & Polish Writing…             subtitle: ⏎ alone polishes, or type an instruction
  Draft Reply from Notes            subtitle: Shown on reply threads
  Paste Markdown as Formatted Email subtitle: When the clipboard holds Markdown
  Strip Formatting                  subtitle: Clears bold, shadows, foreign fonts
[header] Webex
  Fix Grammar & Spelling            subtitle: Keeps Webex Markdown intact
  Fix & Polish Writing…             subtitle: ⏎ alone polishes; no email greetings
  Attach Recent File to Chat…       subtitle: Files changed in the last 14 days
[header] Terminal (Ghostty, Terminal, iTerm2)
  Upload File to Server…            subtitle: Select or hover a local path
  Download File from Server…        subtitle: Select or hover a remote path
  Download from Saved Folder…       subtitle: Lists a pinned or recent server folder
[header] Finder
  Upload Selected Files to Server…  subtitle: Select files in Finder
  Open Markdown as Outlook Draft    subtitle: Select .md files
[header] Anywhere
  Open Jira Ticket                  subtitle: Select or hover KEY-123 (needs jira_url)
```

This list must match `DefaultActions.swift`. If an action is added or removed there, update this list in the same
commit.

**`Settings & Files ▸`**

```
  Open Settings…                         ⌘,   menuEdit              tooltip: ~/external/lens/settings.toml
  Reload Settings                        ⌘R   menuReload
  ─────
  Edit Servers & Folders…                     menuServersINI        tooltip: ~/external/lens/ssh.ini
  Edit SSH Config…                            menuSSHConfig         tooltip: ~/.ssh/config
  ─────
  Accessibility: Allowed                      disabled              (when axOK)
  Allow Accessibility Access…                 menuPermissions       (when !axOK; same row position, replaces the above)
  Open Log                                    menuLog               tooltip: Log.url.path
[only when LENS_DEV=1]
  [header] Developer
  Show Over Front App in 3 s                  menuShowDelayed
```

Key equivalents in a submenu still fire while the status menu is open (NSMenu searches submenus), so ⌘, and ⌘R
keep working.

### 3.4 Each state, rendered (what the reviewer should see)

`──` = separator, `▸` = submenu, `[H]` = section header; `⟳ ✓ ● ⊗ ⚠ ⏸` in these sketches stand for the SF Symbols named in §3.2, never literal title text. Counts are visible rows (headers count, separators don't).

**S1 · Idle, healthy, Ghostty/Finder/other in front: 8 rows (the minimum)**
```
Open Lens                      ⌃⌥⇧⌘Space
──
Activity…                             ⌘Y
──
Writing & AI                           ▸
Floating Orb                           ▸
Directories & Paths                    ▸
Recent History                         ▸
Features by App                        ▸
Settings & Files                       ▸
──
Quit Lens                             ⌘Q
```
**S2 · Idle, healthy, Outlook (or webmail browser) in front: 14 rows, at the P1 limit**
```
Open Lens                      ⌃⌥⇧⌘Space
──
[H] Microsoft Outlook
Fix Grammar & Spelling · Apple FM
Fix & Polish Writing · Sonnet
Draft Reply from Notes · Sonnet
Paste Markdown as Formatted Email
Strip Formatting
──
Activity…                             ⌘Y
──
Writing & AI ▸ · Floating Orb ▸ · Directories & Paths ▸ · Recent History ▸ · Features by App ▸ · Settings & Files ▸
──
Quit Lens                             ⌘Q
```
Webex in front: the same with only the first two actions (11 rows).

**S3 · After an edit (Outlook in front): 16 rows.** S2 plus group D between C and E:
```
Undo Last Edit                        ⌘Z
Show Last Diff Card
```

**S4 · Running and unseen jobs (other app in front): up to 13 rows.** Group E becomes:
```
[H] Activity
⟳ Upload report.pdf · 42%            (⌥ → ⊗ Cancel Upload report.pdf)
✓ Download build.log
● Polish reply                        (ready to review)
Show All Activity…                    ⌘Y
```
The menu bar icon already mirrors job state (README); this block is the readable version.

**S5 · Accessibility missing:** group A at the very top:
```
⚠ Allow Accessibility Access…
──
Open Lens …
```
Clicking it runs `Permissions.request(openPane: true)`. macOS shows the prompt with Lens already listed; the user
only flips the switch. The same row appears in `Settings & Files ▸`.

**S6 · Live checking paused:**
```
⏸ Live Checking Paused Until 15:42 — Resume
──
Open Lens …
```

**S7 · Hotkey or settings errors:** one `⚠` row each (or `⟨n⟩ Settings Errors ▸`), clickable, opening
settings.toml.

**Hard ceiling check:** the worst real case (A with 3 rows + B + C email 6 + D 2 + E live 6 + F 5 + G 1) is 24 > 20.
Enforce 20 by dropping group C's header first and then the unseen job rows (keeping `Show All Activity (n More)…`).
Add an `assert(m.items.filter { !$0.isSeparatorItem && !$0.isAlternate }.count <= 20)` in DEBUG builds.

### 3.5 Orb right-click menu (`AppButton.buildContextMenu()`): alignment

Keep it about **this field in this app**, with at most 7 rows. Use the same words as the top menu.

```
Review ⟨n⟩ Issue(s)…                    (only when issues exist)      ctxOpenReview
Open Lens                    ⟨hotkey⟩   (same right-aligned helper)   ctxOpen
Fix Grammar & Spelling · Apple FM       (email compose or Webex; disabled with "— Unavailable" when Apple FM is unusable)  ctxFixGrammar
Strip Formatting                        (email compose only)          ctxStripFormatting
──
Pause for 1 Hour | Resume Live Checking                               ctxPauseChecking | ctxResumeChecking
Reset Orb Position                      (only when moved)             ctxResetOrbPosition
Hide Orb in ⟨currentAppName⟩                                          ctxHideInApp
```

Changes from today:

- Title case throughout.
- `Hide Lens button in X` becomes `Hide Orb in X`, matching `Floating Orb ▸`.
- `Pause live checking for 1 hour` becomes `Pause for 1 Hour`.
- `Personal Dictionary…` and `Open Settings…` are **removed** from the orb menu. They are global settings, both still
  reachable in the top menu (`Writing & AI ▸`, `Settings & Files ▸`), and removing them keeps the orb menu at ≤ 7
  rows.
- `Fix Grammar & Spelling` gets the `· Apple FM` engine suffix. `AppButton` needs the Apple FM status, so pass
  `LocalAI.status(config: configProvider()).isUsable` in through the existing `configProvider`, or add a
  `fmUsableProvider` closure. Don't import LocalAI logic into the orb.
- No symbols in the orb menu (it's a context menu; keep it plain).

### 3.6 Other text to update in the same change

- README line ~43: `menu bar **Edit ~/.ssh/config…**` → `menu bar **Settings & Files ▸ Edit SSH Config…**`.
  README line ~76: `**Open Settings…**` → `**Settings & Files ▸ Open Settings…** (⌘,)`.
- `docs/SHOWCASE.md` §1 (lines 31-42): rewrite the bullets to match §3. Remove the "All Features by App" and "Quick
  Actions (front app)" wording, list the 5 submenus, and describe the health banner and front-app section. In the
  §2.1 right-click bullet, use the §3.5 labels.
- `grep -rn "Floating Orb In\|All Features by App\|Quick Actions (front app)\|Writing & Checking" docs README.md Sources`
  must return nothing afterwards (except this PRD and older review docs).

---

## 4. Guardrails and non-goals

- **No invented features.** Every row calls an `@objc` handler that already exists. The only new code allowed:
  `FrontKind`, `AppButton.checkingPausedUntil`, `HotkeyFormat.keyEquivalent` (+ tests), a short-status mapping for
  `LocalAI.Status`, and the orb's Apple FM flag. No new actions, no menu rows for Terminal or Finder actions, no
  `Attach Recent File` shortcut, no "Reset Orb Position" in the top menu.
- **No tone or rewrite presets.** No `Shorter`, `More Direct`, `Warmer`, `Bullet Points` rows, and no submenu of
  saved rewrite instructions that runs them. The `Recent History` rewrite rows stay disabled and read-only.
- **No removed capabilities.** Everything reachable today stays reachable (traceability table in §6).
- **Apple FM vs Sonnet stays explicit.** Every AI row names its engine. An unavailable engine shows a disabled row
  with a reason; the row is never hidden and never silently falls back.
- **Permissions:** the only Accessibility affordance is a row that calls `Permissions.request(openPane: true)`. No
  text anywhere mentions System Settings, Privacy & Security, "+", or dragging.
- **Native `NSMenu` only.** No SwiftUI `MenuBarExtra(.window)`, no popover, no `NSMenuItem.view`.
- **One level of submenus.** The only submenu parents allowed are the 6 group-F rows and the conditional
  `⟨n⟩ Settings Errors` banner row. No row inside them has a `submenu`.
- **No generic rows** (project rule): every action row in group C is tied to the front app.
- Don't change the menu bar icon, `JobCenter`, the palette or the Activity panel.

---

## 5. One name for each action

| Action | Top menu / orb / Features by App | Palette title (`DefaultActions.swift`, unchanged) |
|---|---|---|
| fix-grammar-email / webex-fix-grammar | Fix Grammar & Spelling · Apple FM | Fix grammar & spelling · Apple FM |
| rewrite-email / webex-rewrite | Fix & Polish Writing · Sonnet | Fix & polish writing · Sonnet |
| draft-reply | Draft Reply from Notes · Sonnet | Draft reply from notes |
| paste-md-outlook | Paste Markdown as Formatted Email | Paste Markdown as formatted email |
| strip-formatting | Strip Formatting | Strip formatting |

The palette keeps sentence case; it's a list view, not a menu. The words must be identical; only capitalization
differs.

---

## 6. Traceability: every current item → its new home

| Today | New |
|---|---|
| Open Lens (hotkey) | B `Open Lens` (hotkey right-aligned) |
| Hotkey error | A `Hotkey Not Registered` (clickable → settings) |
| Settings error ×5 | A `Settings Error: …` / `⟨n⟩ Settings Errors ▸` |
| Missing optional CLI tools | `Writing & AI ▸ Sonnet: Not Set Up` (tooltip lists the missing tools) |
| Quick Actions: 5 rows | C, only for email apps / Webex in front |
| All Features by App ▸ (2 levels) | `Features by App ▸` (1 level, section headers + subtitles) |
| Live Grammar Checking / Pause / Resume | `Writing & AI ▸` (+ A banner when paused) |
| Apple Intelligence toggle + Status | `Writing & AI ▸ Use Apple Intelligence (On-Device)` + `Apple FM:` readout |
| Personal Dictionary… / Reset Dismissed | `Writing & AI ▸` |
| Show Last Diff Card / Undo Last Edit | D (top level, after an edit) |
| Copy Last Pre-Edit Text | `Recent History ▸` |
| Floating Orb In ▸ | `Floating Orb ▸` |
| Recent History ▸ | `Recent History ▸` (headers, caps, `None Yet`) |
| Activity… / running rows (click = cancel) / unseen rows | E (click = show; ⌥-click = cancel) |
| Show over front app in 3 s (dev) | `Settings & Files ▸ Developer` (LENS_DEV=1 only) |
| Edit ssh.ini / ~/.ssh/config | `Settings & Files ▸ Edit Servers & Folders… / Edit SSH Config…` |
| Open Settings… / Reload Settings ⌘R | `Settings & Files ▸` (⌘, / ⌘R) |
| Accessibility: ✓/✗ | `Settings & Files ▸ Accessibility: Allowed`, or A + `Settings & Files ▸ Allow Accessibility Access…` |
| Open Log | `Settings & Files ▸ Open Log` |
| Quit Lens ⌘Q | G |

---

## 7. Acceptance criteria

### Code review checklist

- [ ] `populate(menu:)` builds the groups in A→G order through small helpers: `addHealth`, `addFrontApp`,
      `addLastEdit`, `addActivity`, `addSubmenus`. No group helper is longer than ~40 lines.
- [ ] No `NSMenuItem` inside any submenu has `.submenu` set (one level only).
- [ ] No title starts with spaces. No title contains `✓`, `✗`, `●`, `⚠`, `~/`, or `(none yet)`.
- [ ] Every section heading uses `NSMenuItem.sectionHeader(title:)`; no disabled pseudo-header rows.
- [ ] All titles use title case per §3 (spot-check against the exact strings in this document).
- [ ] Key equivalents are exactly: hotkey on Open Lens, ⌘Z, ⌘Y, ⌘,, ⌘R, ⌘Q.
- [ ] Clicking a running-job row calls `menuShowJob`, never `menuCancelJob`. Cancel exists only as the ⌥ alternate.
- [ ] Group C is absent when Finder, Ghostty or Terminal is in front. Sonnet rows are disabled with `— Not Set Up`
      when `!Executor.isSonnetAvailable`, and Apple FM rows are disabled with `— Unavailable` when `!fm.isUsable`.
- [ ] Nothing mentions System Settings, Privacy & Security or dragging. Accessibility rows call only
      `menuPermissions`.
- [ ] `HotkeyFormat.keyEquivalent` has unit tests in `make test`: `hyper+space`, `cmd+shift+k`, `ctrl+return`,
      and an unknown key → `nil`.
- [ ] DEBUG assert: ≤ 20 visible rows. S1/S2 idle states: ≤ 14.
- [ ] The orb menu has ≤ 7 rows and uses the labels from §3.5.
- [ ] README + SHOWCASE wording updated (§3.6). The grep in §3.6 is clean.
- [ ] `make test` passes.

### VM visual verification (lens-test; never the host screen)

Run in the VM via `Tests/vm/lens-vm ssh '. ~/lens/bin/g.sh; relaunch; …'`. Open the menu with System Events (Lens's
status item is the only item in its menu bar 2). `click` blocks while the menu is open, so start it in the
background:

```bash
osascript -e 'tell application "System Events" to tell process "Lens" to click menu bar item 1 of menu bar 2' &
sleep 1; shot menubar-<state>            # g.sh helper → ~/lens/shots/menubar-<state>.png
osascript -e 'tell application "System Events" to key code 53'   # Esc closes the menu
```

To open a submenu for a shot, add
`… to click menu item "Writing & AI" of menu 1 of menu bar item 1 of menu bar 2` before `shot`.

Capture and check:

| Shot | Setup | Must show |
|---|---|---|
| `menubar-idle-other` | Finder in front | S1: 8 rows, no group C, no banner |
| `menubar-idle-email` | `owa reply; focusbody` (Chrome webmail) | S2: header `Google Chrome` + 5 actions, ≤ 14 rows. **Copy to `docs/images/01-menubar.png`** |
| `menubar-after-edit` | then `L dev-run fix-grammar-email; waitlog "paste: done"` | Undo Last Edit ⌘Z + Show Last Diff Card enabled |
| `menubar-activity` | `cases/activity.sh` setup (selftest upload) | `[H] Activity`, running row with progress, `Show All Activity…`; with ⌥ held the row reads `Cancel …` |
| `menubar-paused` | right-click orb → Pause for 1 Hour | top banner `Live Checking Paused Until … — Resume` |
| `menubar-writing-ai` | open `Writing & AI` | both engine readouts; the stub has no herdr, so `Sonnet: Not Set Up` |
| `menubar-features` | open `Features by App` | 5 section headers, one level, subtitles, nothing nested |
| `menubar-orb` | right-click orb in webmail compose | ≤ 7 rows, §3.5 labels |

The Accessibility-missing state can't be shown in the VM (sshd's grant is inherited). Cover it in code review: the
row exists, calls `menuPermissions`, and has the exact title. Light and dark: take `menubar-idle-email` in both (the
`darkmode.sh` case shows how to switch).

`docs/images/01-menubar.png`: Tahoe Liquid Glass, the menu fully visible, cropped to the menu plus ~40 pt around
it, @2x, no host content.

---

## 8. Research notes (why these rules)

- **Apple HIG, Menus:** "Use submenus sparingly" and "restrict them to a single level". Consider a separate menu
  above ~5 items in a submenu. Put frequent items first and group them with separators. Use title-style
  capitalization and leave out articles. Add `…` only when more input is needed. Use icons "sparingly and with
  purpose", with a uniform treatment within a group. Use checkmarks for attributes in effect. Disable unavailable
  items rather than hide them. Never make a dynamic (⌥) item the only way to do something, which is why Cancel also
  lives in the Activity panel.
- **Apple HIG, The menu bar:** menu bar extras show a menu, not a popover, unless the content is too complex. Let the
  user decide whether the extra is shown.
- **AppKit:** `NSMenuItem.sectionHeader(title:)` (macOS 14, WWDC23 "What's new in AppKit") groups commands without
  fake disabled rows. `NSMenuItem.subtitle` (macOS 14) gives secondary text without em-dash prose in titles.
- **Tailscale:** status and connection state first, then a few top-level controls, with complex choices (Exit Nodes)
  as one-level submenus; debug items behind ⌥. → Lens: health banner first, developer items tucked away.
- **OrbStack:** contextual live objects (running containers) in the middle, then Open / Settings / Quit. → Lens:
  live Activity block in the middle, config at the bottom.
- **CleanShot X:** primary capture commands at top, secondary items (history, settings) below. → Lens: Open Lens +
  front-app actions first.
- **1Password 8:** a very small menu (Open, Quick Access, Lock, Quit), with the real UI behind a global shortcut.
  Users complained when it went too sparse. → Lens keeps its global hotkey as the main path and the menu short, but
  every capability stays reachable.
- **Grammarly / Superhuman Go for Mac:** per-app disable and "Turn off for 1 hour" sit directly on the status menu.
  → Lens: pause/resume is one click, and appears as a banner while paused.
- **Raycast:** the menu bar icon is optional; the hotkey is the product. → `Open Lens` shows the hotkey right-aligned
  so users learn it.

Sources: [HIG Menus](https://developer.apple.com/design/human-interface-guidelines/menus) ·
[HIG The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar) ·
[NSMenuItem](https://developer.apple.com/documentation/appkit/nsmenuitem) ·
[AppKit release notes macOS 14](https://developer.apple.com/documentation/macos-release-notes/appkit-release-notes-for-macos-14) ·
[WWDC23 What's new in AppKit](https://developer.apple.com/videos/play/wwdc2023/10054) ·
[Tailscale exit nodes (macOS)](https://tailscale.com/kb/1103/exit-nodes?tab=macos) ·
[Tailscale debug menu](https://www.tailscale.com/docs/reference/debug-menu.md) ·
[OrbStack menu bar](https://docs.orbstack.dev/menu-bar) ·
[CleanShot X (Setapp)](https://setapp.com/apps/cleanshotx) ·
[1Password community: menu bar in v8](https://1password.community/discussion/comment/610605) ·
[Superhuman Go: choose where it works](https://help.superhuman.com/hc/en-us/articles/46507676070669-Choose-where-Superhuman-Go-for-Windows-and-Mac-works) ·
[Raycast 1.1.0 hide menu bar icon](https://www.raycast.com/changelog/macos-v1/1-1-0.md)
