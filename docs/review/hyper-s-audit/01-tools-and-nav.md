# Hyper+S audit 01: navigation, shortcuts and the Tools tab (2026-12-13)

Driven live in the `lens-test` VM with real keys (`keytap`, `typekeys`, `click`) against a fresh build in `~/lens/Lens.app`, Finder in front.
Out of scope as briefed: Outlook, Jira, Webex. URI = `K_excess + 1.5·M + 2·R + 2·W + 3·F` (scores are my estimates from what I saw; K counts hotkey + each key/click, not typed text).

## Executive summary

Fixed (all re-verified live, VM `tools`, `pills` and `keys` cases green, `make test` green):

1. **Typing after a Format Text mode switch was silently dropped.** Tab, ⇧Tab, ⌘1–⌘4 and clicking a mode chip all replaced the text box, which never got focus back. Keys vanished until you clicked the box.
2. **Tab in Grammar fast replaced the pasted text with a tab character.** The clipboard text is pre-selected, so one stray Tab (the Hyper+S "advance" reflex) destroyed it.
3. **`⌘/` inside tools showed the wrong keys.** Create File showed Format Text's `⌘1–⌘4`, `⌘G`, `⌘I`; Find Window had no sheet of its own; the Tools-tab sheet listed rows 1–3 only ("3 Format Text …"). Each tool now has its own scope (`createFile`, `tool` = Format Text, `findWindow`).
4. **Pane Shot with 2+ Rex sessions from a non-Rex app** ended in a toast telling you to "run Pane Shot from the terminal" (wrong: Hyper+S is the way). The text now says what to do.

Not changed, logged below: the palette changes size and position for every tool (720×592 → 800×412 / 800×560 / 600×262), To Grep never escapes regex characters (deliberate), `⌘⏎` on an empty Grammar fast box does nothing visible.

Hyper+X baseline: no palette, the overlay opens at once, Esc cancels, and focus stayed on Finder.

## URI scoreboard

| Journey | K | M | R | W | F | URI before | URI after |
|---|---|---|---|---|---|---|---|
| Hyper+X region capture (anchor) | 2 | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| Hyper+S open → Esc (focus back to Finder) | 2 | 0 | 0 | 1 | 0 | 2.0 | 2.0 |
| Hyper+S → Tab through 5 tabs → back (empty filter) | 7 | 0 | 0 | 1 | 0 | 7.0 | 7.0 |
| Same with text typed in the filter (Tab carries to the next tab) | 3 | 0 | 0 | 1 | 0 | 3.0 | 3.0 |
| Click a tab chip, keep typing | 2 | 0 | 0 | 1 | 0 | 2.0 | 2.0 |
| `⌘/` on Tools → Esc (back to the exact step) | 4 | 0 | 1 | 1 | 0 | 6.0 | 6.0 |
| Create File from clipboard: Hyper+S, 1, name, ⏎ | 3 | 1 | 0 | 2 | 0 | 6.5 | 6.5 |
| Create File: `⌘/` for help (sheet showed Format Text keys) | 4 | 1 | 2 → 1 | 2 | 1 | 14.0 | 12.0 |
| Grammar fast: Hyper+S, 2, ⌘⏎ | 3 | 1 | 1 | 2 | 0 | 8.5 | 8.5 |
| Grammar fast after a stray Tab | 4 | 1 | 2 | 2 | 2 | 16.5 | 10.5 |
| Format Text → To Grep copy via Tab Tab ⌘⏎, then edit text | 5 | 2 | 1 | 2 | 2 | 18.0 | 12.0 |
| Format Text via filter `grep` ⏎ ⌘⏎ | 4 | 1 | 1 | 2 | 0 | 9.5 | 9.5 |
| To SQL with chips (⌘I, ⌘', ⌘⏎) | 6 | 1 | 1 | 2 | 0 | 12.5 | 12.5 |
| Table ⌘⏎ (Outlook HTML) | 4 | 1 | 1 | 2 | 0 | 9.5 | 9.5 |
| Find Window: 4, wait, ↓, ⏎, ⏎ (kill) | 5 | 2 | 0 | 2 | 0 | 10.0 | 10.0 |
| Pane Shot, one Rex session, Rex in front | 2 | 0 | 0 | 1 | 0 | 2.0 | 2.0 |
| Pane Shot, 2+ sessions, Rex in front (terminal session) | 2 | 0 | 0 | 1 | 0 | 2.0 | 2.0 |
| Pane Shot, 2+ sessions, Finder in front | 2 | 0 | 1 | 1 | 3 | 13.0 | 10.0 (still a dead end, clearer text) |

## Shortcut and interaction consistency

`✓` works as labelled, `–` does nothing, `×` differs from the rest.

| Key | Hyper+X | Tools list | Create File | Grammar fast | Format Text | Find Window | Pane Shot |
|---|---|---|---|---|---|---|---|
| Tab | – | next tab | Name ↔ Text | – (fixed: was a typed tab) | next mode | – | row 5 runs it |
| Esc | cancels | clear filter → close | back to Tools (one press even with a name typed) | back to Tools | back to Tools | Kill? → list → Tools | n/a (palette closes) |
| ⏎ | confirm capture | run row | save (Name) / new line (Text) | new line | new line | pick → kill | runs it |
| ⌘⏎ | – | – | save | polish | copy + close | – | – |
| ⌘S | – | – | save | – | save to file, stay open | – | – |
| ⌘C / ⌘⇧C | – | – | text edit | text edit | ⌘⇧C copies result, stay open | – | – |
| ⌘K | – | ⚙ menu | ⚙ menu | ⚙ menu | ⚙ menu | ⚙ menu | – |
| ⌘/ | – | Tools keys | Create File keys (fixed) | Grammar fast keys | Format Text keys (fixed) | Find Window keys (fixed) | – |
| ⌘W | – | closes | closes | closes | closes | closes | – |
| click | drag region | row | fields | box | mode + chips (fixed focus) | candidate row | – |

Verified also: Hyper+S while open advances the tab; ←/→ switch tabs only on an empty filter and move the cursor otherwise; `Esc` (filter, then step, then close) and double-Esc leave no stray window, click outside closes, `⌘W` and `⌃W` work; bare 1–5 and filter-to-mode (`grep`, `sql`, `table`, `pretty`, `json` + ⏎) open the right mode; every one of Pretty Print (JSON, bad JSON, XML, text, empty), Table (TSV, CSV, pipe, space-aligned, non-table), To Grep and To SQL (numbers, `00123`, `O'Brien`, quoted CSV, dups, ⌘G/⌘I/⌘') produced the expected clipboard output.

## Bugs found and fixed

| # | Symptom | Root cause | Fix | Verification |
|---|---|---|---|---|
| 1 | Type after Tab / ⌘n / mode-chip click in Format Text: nothing appears | The mode `switch` builds a new `TextEditor`; `focus` already equals `.box`, so SwiftUI never focuses it | `PasteToolsView.refocusAfterModeSwitch` clears focus then re-asks at 30 / 120 / 300 ms | Live: `AA`, `BB`, `CC` land. VM `tools.sh` §3e (Tab and chip click) |
| 2 | Grammar fast: Tab wipes the pasted text | Pre-selected text + the NSTextView's tab insertion | `handleGrammarFast` swallows bare Tab | Live screenshot; VM `tools.sh` §3e |
| 3 | `⌘/` lists Format Text keys inside Create File, nothing for Find Window, Tools sheet stops at "3 Format Text …" | One shared `tool` scope; stale row text | New scopes `createFile`, `findWindow`, `tool` titled Format Text; `PasteTool.keyScope`; Tools row text and ⌘K row updated; `docs/UI-SURFACES.md` | Live sheets; `PasteToolsTests.eachToolSheetShowsItsOwnKeys`, `UIConsistencyGuardTests` |
| 4 | Pane Shot, several sessions, not over Rex: "run Pane Shot from the terminal" | Message predates Hyper+S | `several_sessions_message` | Live toast path; Rust unit test |

Pane Shot `-s` check (`pane_shot.rs`): with two live Rex sessions, `rex block inspect | call | capture -b <block>` without `-s` resolved a block of the second session correctly (block ids are global in this Rex), and Pane Shot over the second session (`silent-narrows`) saved a picture. Swift callers already pass `-s` (d240658). The first session here is Rex's onboarding session, whose block is not a terminal: the toast says so ("block … is …onboarding, not a terminal").

## Remaining high-resistance or awkward paths (ranked)

1. **Every tool resizes and moves the palette** (720×592 → Create File 800×412 → Format Text 800×560 → Find Window 600×262/310). Against the Hyper+X "no jumps" rule this is the biggest W cost (2 on every tool). Proposal: one fixed 800×560 panel for all tool steps, anchored where the list was.
2. **Pane Shot from a non-Rex app with 2+ sessions is a dead end.** `rex` exposes no "active session". Proposal: a small pick step listing sessions (label + focused block's title) instead of the error toast.
3. **Format Text needs 3–4 keys to reach a mode** unless you type the mode in the filter. Proposal: remember the last mode per clipboard shape, or show the four modes on the Tools row as `3` + `3a–3d` hints.
4. **Grammar fast: `⌘⏎` on an empty box does nothing visible.** Proposal: the same inline error line Create File shows.
5. **Esc in Create File discards a typed name and text in one press** (violates "Esc never discards work" in spirit). Proposal: keep the session while the palette is open until a second Esc.
6. **To Grep does not escape regex characters** (`a.b`, `x|y`). Intentional (people paste patterns), but the chip row should say `regex as typed`.
7. **Find Window ⌘R re-scan shows the same pre-countdown list silently** and first Hyper+S open was 456 ms before the first paint (167 ms warm). Worth a log-only watch.
8. **Pretty Print on invalid JSON copies the original text** without saying the JSON was invalid in the status line when copied with ⌘⇧C.
