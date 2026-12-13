# Hyper+S Usability & Resistance Report (2026-12-13)

End-to-end live usability testing of **Hyper+S** (all five tabs and sub-steps, excluding Outlook/Jira/Webex) plus the new unified **`Format Text`** panel (`Pretty Print · Table · To Grep · To SQL`), driven with real keyboard & mouse events inside the headless macOS VM (`lens-test`) by sequential Claude Sonnet 5.5 Medium workers and independently reviewed, merged, and verified on `main`.

Granular per-wave logs & evidence:
- [Wave 1 — Tools & Hyper+S Navigation](hyper-s-audit/01-tools-and-nav.md)
- [Wave 2 — Recent Files, Recent Screenshots & Floating Preview](hyper-s-audit/02-recent-and-shots.md)
- [Wave 3 — SSH Tab & Non-Outlook/Jira Here Tab](hyper-s-audit/03-ssh-and-here.md)

---

## 1. The Resistance Metric: Usability Resistance Index (URI)

Anchored to **Hyper+X** (instant lightweight overlay, zero nagging prompts, 1-Esc dismissible, clean focus return = **0.0**):

$$\text{URI} = \max(0, K - 2) + 1.5M + 2R + 2W + 3F$$

- **$K$ — Keystroke / Action Count:** distinct human actions from hotkey to completion (excluding free-form text).
- **$M$ — Mode / Focus Switches:** tab hops, sub-steps, field switches, modal dialogs, or hidden filter↔list focus transitions.
- **$R$ (0–3) — Shortcut Recall Burden:** `0` universal/self-evident (`Tab`, `↑↓`, `⏎`, `Esc`, `1`–`9`), `1` footer-labeled & consistent, `2` inconsistent across tabs/steps or tucked inside `⌘K`, `3` undocumented / trap.
- **$W$ (0–3) — Intrusiveness / Weight:** `0` Hyper+X-grade lightweight popup, `1` clean palette step, `2` heavy form / jarring window resize / extra prompt, `3` blocking modal / external app hijack / trapped focus.
- **$F$ (0–3) — Failure / Recovery Penalty:** `0` reliable & clean Esc recovery, `1` confusing quirk/silent failure, `2` breaks in realistic edge cases or loses state on Esc, `3` broken / dead end / hang.

**Bands:** `0–2` Effortless (Hyper+X tier) · `3–6` Smooth · `7–11` Noticeable Friction · `12+` High Resistance / Awkward.

---

## 2. Master URI Scoreboard (Before → After Today's Fixes)

| Surface / Journey | $K$ | $M$ | $R$ | $W$ | $F$ | URI Before | URI After | Band (After) |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| **Hyper+X region capture (Gold Standard)** | 2 | 0 | 0 | 0 | 0 | **0.0** | **0.0** | Effortless |
| Hyper+S open → Esc (focus back to app) | 2 | 0 | 0 | 1 | 0 | 2.0 | **2.0** | Effortless |
| Pane Shot (Rex in front, 1 or 2+ sessions) | 2 | 0 | 0 | 1 | 0 | 2.0 | **2.0** | Effortless |
| Terminal context (Terminal.app beside blank Rex session) | 1 | 0 | 0 | 0 | 1→0 | 3.0 | **0.0** | Effortless |
| Recent Screenshots: `⌘T` Copy Text / `⌘⇧M` Copy Markdown | 3 | 0 | 0 | 1 | 0 | 3.0 | **3.0** | Smooth |
| Recent Files: Hyper+S → Tab → filter → `⏎` Reveal | 4 | 0 | 0 | 1 | 0 | 4.0 | **4.0** | Smooth |
| `⌘/` Key sheet on Tools → Esc back | 4 | 0 | 1 | 1 | 0 | 6.0 | **6.0** | Smooth |
| Create File from clipboard (`Hyper+S`, `1`, name, `⏎`) | 3 | 1 | 0 | 2 | 0 | 6.5 | **6.5** | Smooth |
| Recent Screenshots: Tab×2 → `⏎` Floating Preview → Esc | 5 | 1 | 0 | 1 | 0 | 8.5 | **8.5** | Noticeable |
| Recent Files: `⌘K` → Reveal in Finder (duplicate removed) | 4 | 1 | 1→0 | 1 | 0 | 9.5 | **8.5** | Noticeable |
| Format Text via filter (`grep`/`sql`/`table` + `⏎` + `⌘⏎`) | 4 | 1 | 1 | 2 | 0 | 9.5 | **9.5** | Noticeable |
| SSH to server (multi-session Rex + `$REX_BLOCK` fixed) | 5 | 2 | 1 | 1 | 3→0 | 19.0 | **10.0** | Noticeable |
| SCP remote → local from Rex SSH pane (server prefilled) | 5 | 2 | 1 | 1 | 0 | 10.0 | **10.0** | Noticeable |
| Pane Shot (2+ Rex sessions, Finder in front) | 2 | 0 | 1 | 1 | 3→2 | 13.0 | **10.0** | Noticeable (dead end) |
| Grammar fast after a stray `Tab` (no longer wipes text) | 4 | 1 | 2→1 | 2 | 2→0 | 16.5 | **10.5** | Noticeable |
| Recent Files: `⌘R` Rename (`NSAlert` modal) | 4 | 1 | 0 | 2 | 1→0 | 13.5 | **10.5** | Noticeable |
| Recent Files: filter → `⏎` Preview → Esc → keep typing | 5 | 1 | 1 | 1 | 2→0 | 17.5 | **11.5** | Noticeable |
| Format Text: `Tab` switch mode → edit text → `⌘⏎` | 5 | 2 | 1 | 2 | 2→0 | 18.0 | **12.0** | High |
| Here (Terminal): Mark → `⌃A` → Save to… → Saved | 6 | 3 | 1 | 1 | 0 | 12.5 | **12.5** | High |
| To SQL with chips (`⌘I`, `⌘'`, `⌘⏎`) | 6 | 1 | 1 | 2 | 0 | 12.5 | **12.5** | High |
| SSH to server with stale remembered `Then run` prefilled | 5 | 2 | 1 | 1 | 1 | 13.0 | **13.0** | High |
| Recent Files: filter → `↓` → `Space` → re-filter (hidden marks) | 6 | 1 | 1 | 1 | 1→0 | 16.5 | **13.5** | High |
| SCP local → remote (Terminal `ls` → `⌃A` → line → `⏎`) | 9 | 3 | 2 | 1 | 1→0 | 20.5 | **17.5** | High |
| SCP local → remote from neutral app (Send empty) | 7+ | 3 | 2 | 1 | 1 | 18.5 | **18.5** | High |

---

## 3. What Was Built, Caught & Merged Today

### New Feature
- **Unified `Format Text` Panel** (`770f945`): Replaced separate `Pretty Print` and `Text to Table` rows with one Tools row **`3 Format Text`** (`Pretty Print · Table · To Grep · To SQL`) in a single fixed `800×440` panel:
  - `Tab` / `⇧Tab` and `⌘1`–`⌘4` switch modes while preserving the input text; typing `grep`, `sql`, `table`, `pretty`, `json`, or `xml` on Tools opens directly into that mode.
  - **`To Grep`**: splits on spaces/newlines, deduplicates preserving order, joins with `|` into `grep -E '...'` (shell-safe single quotes), with `⌘G` / chip toggle to bare pattern.
  - **`To SQL`**: splits on newlines/spaces/commas (stripping stray outer quotes), deduplicates, auto-detects clean numbers vs strings (preserving leading-zero IDs like `00123` as text, escaping `'` as `''`), with `⌘I` (`IN (...)` ↔ `(...)`) and `⌘'` (Quotes: Auto / Quoted / Unquoted; intentionally avoiding `⌘Q`).

### 11 Real Usability & Functional Bugs Caught and Fixed Across Waves 0–3
| # | Commit | Surface | What Broke | Fix & Verification |
|---|---|---|---|---|
| 1 | `d240658` | `SSHSpaces`, `RexCLI`, `ContextCapture` | `rex split/send/send-key/capture/block call -b` omitted `-s <session>`, failing with `block target not found` whenever `$REX_BLOCK` or another Rex session was active | Pass `-s <session>` on every block call; guard test in `UIConsistencyGuardTests`; live multi-session proof in `Tests/vm/cases/ssh-multi.sh` (11 PASS) |
| 2 | `bab53a2` | `PasteToolsView` | First `Format Text` build left ~150 px empty space below panes | Stretched panes to fill the fixed `800×440` card; verified visually across all 4 screenshots |
| 3 | `722db2e` | `Format Text` | Switching modes (`Tab`, `⇧Tab`, `⌘1`–`⌘4`, or chip click) rebuilt the `TextEditor` without refocusing it — all subsequent typing vanished | Added `refocusAfterModeSwitch()`; verified live + regression check in `tools.sh` |
| 4 | `722db2e` | `Grammar fast…` | Clipboard text opens pre-selected, so a reflexive `Tab` wiped the entire pasted text with a tab character | Swallow bare `Tab` in `handleGrammarFast`; regression check in `tools.sh` |
| 5 | `722db2e` | `⌘/` Key Sheet | `Create File` showed `Format Text`'s `⌘1–⌘4`, `⌘G`, `⌘I`; `Find Window` had no scope; Tools sheet truncated at row 3 | Split `KeyScope` into `.createFile`, `.tool` (Format Text), `.findWindow`; updated `LensKeys`, `UI-SURFACES.md`, unit tests |
| 6 | `9018ab9` | `Pane Shot` | Multi-session error from non-Rex app told user to "run Pane Shot from the terminal" instead of Hyper+S over Rex | Updated `several_sessions_message` + Rust unit test |
| 7 | `b736a4b` | `Recent Files` / `Screenshots` | Closing the floating preview with `Esc` (or Rename dialog) selected the whole filter text, so the next typed letter replaced the entire filter (`pic` → `1`) | Added `keepFilterAfterRefocus()` to place caret at end; regression check in `shots.sh` |
| 8 | `b736a4b` | `Recent Files` / `Screenshots` | Marks hidden by a filter were still counted in the banner & footer (`⏎ Reveal them`, `⏎ Copy 2`) while `⏎` only acted on visible rows | Added `markedShown` / `markedHidden`; banner now names hidden marks and matches `recentEnterVerb` |
| 9 | `9870e63` | `Recent Files` (`⌘K` / right-click) | Listed both `Reveal` and `Reveal in Finder` side-by-side when Finder was in front | Skip duplicate `.useHere` when verb is `"Reveal"` |
| 10 | `9870e63` / `b736a4b` | `Recent` Rename & Markdown toast | Rename with empty text or `/` failed silently; Markdown toast printed raw unescaped path instead of copied Markdown | Surface inline banner message on invalid Rename; toast prints `RecentList.markdown(paths)` |
| 11 | `4049773` | `Pick files` (`⌃A`) & `Rex` context | (a) `⌃A` in Pick files marked a folder row together with its own files, uploading every file twice; (b) a blank Rex session (`Onboarding`) matched `onScreen()` when Terminal.app was in front, leaking its paths into Terminal's context | (a) `FileMarks.toggleAllShown` skips folders whose children are also shown (`FileSetsTests`); (b) `Rex.isFrontBlock` rejects empty blocks unless window title names the session (`TerminalSSHTests` + `ssh-multi.sh`) |

---

## 4. Cross-Surface Shortcut & Interaction Consistency Matrix

`✓` consistent · `–` inactive · `⚠️` inconsistency / friction to watch

| Key | Hyper+X | List Tabs (5) | Create File | Format Text | Grammar fast | Recent Files | Recent Shots | `.sshForm` | `.scpLine` | `.mark` / `.fileSet` |
|---|---|---|---|---|---|---|---|---|---|---|
| **`Tab` / `⇧Tab`** | – | Next/prev tab (wraps) | Name ↔ Text | Next/prev mode (wraps) | – *(fixed)* | Next/prev tab | Next/prev tab | Next/prev box | Next/prev part | Mark & step (`.mark`) / – (`.fileSet`) |
| **`Esc`** | Cancel (1 press) | Clear filter → close | ⚠️ 1 press discards typed name/text | Back to Tools | Back to Tools | Clear filter → close (marks stay) | Clear filter → close (marks stay) | ⚠️ Up to 3 presses (highlight → text → back) | Close list → back | Back (marks kept) |
| **`⏎`** | Confirm | Run row | Save (Name) / newline (Text) | Newline | Newline | 1 picture: Preview; else app verb | 1 picture: Preview; multi: verb | ⚠️ Empty Server takes highlighted host & kills running session | Copy / advance from Server | Send / Save / Copy or Type paths |
| **`⌘⏎`** | – | – | Save + close | Copy + close | Polish + close | – | – | – | – | – |
| **`Space`** | – | – | Space | Space | Space | ⚠️ Types space in filter unless `↓` pressed first | ⚠️ Same | Space | Space | Mark row |
| **`⇧Space`** | – | – | – | – | – | ⚠️ Quick Look (closes palette!) | ⚠️ Quick Look (closes palette, omitted from footer) | – | – | – |
| **`⌘K`** | – | ⚙ menu (Tools/SSH/Here) | ⚙ menu | ⚙ menu | ⚙ menu | Row menu (13 items) | Row menu (no Forget) | ⚙ menu | ⚙ menu | – |
| **`⌘S`** | Save | – | Save + close | Save, stays open | – | – | – | – | – | – |
| **`⌘E`** | – | – | – | Outlook draft (Table) | Outlook draft | Works on pics (not in footer) | Edit screenshot | – | – | – |
| **`⌘R`** | Recents grid (overlay) | – | – | – | – | Rename (`NSAlert`) | Rename (`NSAlert`) | – | – | – (`⌘R` = re-scan in Find Window) |
| **`⌃Y`** | – | – | – | – | – | – | – | – | ⚠️ 3 meanings (ghost / list / back to mark in Send) | – |
| **`⌘/`** | – | Tab keys | Create File keys | Format Text keys | Grammar fast keys | Recent keys | Shots keys | SSH/SCP keys | SSH/SCP keys | Mark / FileSet keys |
| **`⌘W`** | – | Close at once | Close at once | Close at once | Close at once | Close at once | Close at once | Close at once | Close at once | Close at once |

---

## 5. Highest-Resistance / Awkward Paths for Humans (Ranked for Owner Decision)

These are product/UX design friction points that we intentionally logged rather than unilaterally redesigning:

1. **Silent destructive `SSH to server…` on double-`⏎` (URI 10–13, high hazard)**
   - Opening `SSH to server…` highlights the most-recently-used server; pressing `⏎` with an empty box takes it and `rex kill`s the running session of that label (and anything running inside its panes).
   - **Proposal:** If a Rex session with that label is already open, jump to it (`session.select`) on `⏎` and require `⌘⏎` (or an explicit `Replace` toggle) to kill & recreate — or at minimum warn `Replaces running session` in the footer.
2. **Every tool resizes and jumps the palette window (URI +2 $W$ across all Tools)**
   - Switching between the 5 list tabs is rock-solid (`720×592`), but entering `Create File` (`800×412`), `Format Text` (`800×560`), or `Find Window` (`600×262`) visibly jumps and resizes the window — the #1 perceptual gap vs Hyper+X.
   - **Proposal:** Standardize paste/tool steps on one fixed panel footprint (e.g., `800×560` or `760×560`) centered on the same origin.
3. **`⌘R` Rename uses a blocking modal `NSAlert` (URI 10.5, clashes with Hyper+X ethos)**
   - Unlike the rest of Lens's lightweight dark cards, Rename pops a native system modal alert that breaks the visual rhythm and steals focus.
   - **Proposal:** Replace with an inline palette step (just like `Create File`'s Name field), `⏎` saves, `Esc` returns cleanly to the list.
4. **Hidden `↓` required before `Space` marks a filtered Recent row (URI 11.5–13.5)**
   - Typing a filter on `Recent Files` / `Recent Screenshots` and hitting `Space` types a space into the filter instead of marking row 1, with no visual cue on screen that `↓` switches focus to the list.
   - **Proposal:** Show `↓ Space Mark` in the footer whenever a filter string is non-empty.
5. **Two incompatible preview models: `⏎` Floating Preview vs `⇧Space` Quick Look**
   - `⏎` / `⌘O` opens `lens-shot`'s lightweight popup and keeps the palette open behind it; `⇧Space` opens `qlmanage` and **closes the palette**.
   - **Proposal:** Route `⇧Space` on pictures through the same floating `lens-shot` popup (keeping `qlmanage` only for non-picture files like PDFs).
6. **Stale `Then run` command auto-prefilled on `SSH to server…` (URI 13.0)**
   - Custom `Then run` commands are remembered indefinitely per server and silently re-execute on the next login.
   - **Proposal:** Expire remembered one-off `Then run` overrides after 24 hours (falling back to `ssh.ini [run]`) or show a dimmed pill badge (`remembered`) with `⌫` to clear.
7. **`SCP local → remote` from a neutral app has no file picker (URI 18.5)**
   - Outside Terminal (screen files) and Finder (selection), Send starts empty and only accepts manually typed file paths.
   - **Proposal:** Add a lightweight `⌃O` / `Choose…` picker or let Send browse `Recent Files` / `File Sets` directly.
8. **`Pane Shot` from a non-Rex app with 2+ Rex sessions is a dead end (URI 10.0)**
   - Currently shows an error toast telling you to focus Rex first.
   - **Proposal:** Show a compact pick step listing the open terminal sessions (`label` + focused block title) instead of failing.
9. **Other minor friction to polish later:**
   - **Recent 200-entry eviction burst:** A `git checkout` or bulk copy pushes older working files off the 200-item list; collapsing bursts (`+28 files in …`) would protect working history.
   - **Recent Files vs Recent Screenshots footer drift:** `⌘E`/`⌘T`/`⌘⇧M` work on pictures in `Recent Files` but aren't in its footer; `⇧Space`/`⌘⇧C` work in `Recent Screenshots` but aren't in its footer.
   - **`Create File` single-Esc discard:** Esc discards a typed filename/text immediately; consider a 2-step Esc or session recall while open.
   - **Pre-existing VM test note:** `Tests/vm/cases/filesets.sh` had 1 failure on synthetic Finder drop (`a palette row dragged into Finder`); worth checking independently on a clean Finder window.

---

## 6. Post-Redesign Resolution (Follow-Up Waves Landed on `main`)

Following the initial audit above, four targeted implementation waves landed and were verified live in `lens-test` (`make test`: **802 Swift tests**, **256 Rust tests**):

| Wave | Merge Commit | What Shipped | Resistance Impact |
|---|---|---|---|
| **3-Tab Collapse + Unified `SSH & SCP` Panel** | `3853ce9` | Collapsed 5 tabs → **3 tabs** (`Tools · Recent Files · Recent Screenshots`). Front-app contextual rows sit inline on `Tools` under `IN <APP>` (numbered `7–9`, zero duplicate `Grammar fast…`). Row **`6 SSH & SCP`** opens one unified 3-mode panel (`SSH ⌘1 · SCP ↓ Download ⌘2 · SCP ↑ Upload ⌘3`) with filter-to-mode routing and server carry-over. | Recent Screenshots now **1 `⇧Tab`** away; SSH to server **10.0 → ~5.5**; SCP ↓ **10.0 → ~6.0** |
| **Hyper+X Smoothness Pass** | `0514a99` | One fixed centered **`800 × 592`** card across all 3 tabs + Create File, Grammar fast, Format Text, Find Window, SSH, and SCP (zero window jump). Replaced modal `NSAlert` Rename with an **inline rename bar** (filename stem pre-selected). `⇧Space` on a picture opens the **floating `lens-shot` preview** without closing the palette. Added `↓ Space Mark` filtered footer cue + `⌘E`/`⌘T` on Recent Files + `⇧Space Look` on Screenshots. Smart `Format Text` auto-detect for numeric lists (`To SQL`) and short-line lists (`To Grep`), plus empty `Grammar fast…` error feedback. | **−2.0 $W$** across every tool; Rename **10.5 → ~5.0**; To Grep/SQL **12.5 → ~5.5**; Recent filter **13.5 → ~7.5** |
| **SSH, SCP & Pane Shot Polish** | `93827d3` | Safe `SSH to server…`: detects open Rex sessions, shows `Session “HOST” is open · ⏎ Switch · ⌘⏎ Replace`, making `⏎` non-destructive. `Then run` overrides expire after 24h with a `remembered ×` chip. `⌃U` upload works from Recent Files & Screenshots in **any app**; `⌃O` / `Pick files…` in empty SCP Send; `↓ List` in SCP footer; warning toast with real `scp` stderr on failed transfers. `Pane Shot` from non-Rex apps with 2+ sessions opens an inline **`Pane Shot › Pick Rex session`** picker. | SSH stale/destructive **13.0 → ~5.5**; neutral-app SCP upload **18.5 → ~8.5**; Pane Shot multi-session **10.0 → ~4.5** |
| **Recent Files / Screenshots Preview Pane** | `ac9dc79` | Restored Bansho's **`filename \| preview`** split (`432 pt` list \| `1 pt` divider \| `367 pt` preview) inside the same fixed `800 × 592` card. Async, cached (`path@mtime`) preview of syntax-highlighted JSON/XML, UTF-8 text/code, scaled images (`W × H`), PDF first page + page count, sorted folder listings, and binary/missing cards. Toggled with **`⌘⇧P`** or the `sidebar.right` button (persisted in `UserDefaults`). | Eliminates opening external apps/popups just to inspect files (**URI ~2–4** for browse-and-check) |
| **VM Worker Hygiene** | `0e302a2` | Reuses persistent `~/Library/Caches/LensBuild` Swift+Rust cache (`vm_build`), resets Finder/Terminal/banners via `reset_desktop`, auto-prunes stale bundles/screenshots on `lens-vm job`, adds `lens-vm job-status`, and documents all rules in `Tests/vm/README.md` and `CLAUDE.md`. | Saves ~3–5 min per VM worker & eliminates stacked-window flakes |

