# Hyper+S audit 02: Recent Files, Recent Screenshots, floating preview (2026-12-13)

Driven live in the `lens-test` VM with real keys (`keytap`, `typekeys`, `click`) against builds in `~/lens/Lens.app`, Finder in front.
Out of scope as briefed: Outlook, Jira, Webex. URI = `max(0,K-2) + 1.5·M + 2·R + 2·W + 3·F`. Scores are my estimates from what I saw, K counts the hotkey and each key or click (typed text not counted). Hyper+X = 0.0.

## Executive summary

Recent Files and Recent Screenshots are in good shape: FSEvents entries for created and renamed files showed up within a few seconds (edit and delete were not checked one by one), the preview opens in lens-shot's popup and never in Preview.app, Tab leaves every state in one press, and `⌘M` with 0 or 1 marked says why it did nothing. Four real defects found and fixed (re-verified live; `make test`, VM `recent` `shots` `pills` `keys` `screenshot` green):

1. **After the preview closed (Esc), the next letter replaced the whole filter.** Refocusing the filter selected its text: `pic` → ⏎ → Esc → `1` showed `1`, not `pic1`. The docs and the VM case promised "same filter" but only tested ⏎, never a keystroke. Same for the Rename dialog.
2. **Marks hidden by the filter were counted as if ⏎ would use them.** Mark `pic1`, type a filter that hides it: banner said `1 marked … ⏎ Reveal them` and the footer `⏎ Copy 2`, while ⏎ acted on the cursor row only. Banner and footer now count what the filter shows and name the rest (`1 marked, hidden by the filter · clear it to see them`). The banner verb also follows the footer (`Preview it` on one picture).
3. **`⌘K` / right-click listed `Reveal` and `Reveal in Finder` twice** whenever Finder was in front (the "Use in App in Front" row is named by ⏎'s verb, which is Reveal there). The duplicate is left out.
4. **Rename… failed silently** on an empty name or one with `/`. It now says why in the banner. (Copy as Markdown's toast also showed the raw path while the clipboard holds the escaped one; the toast now shows what was copied.)

Test fixes: `screenshot.sh` "keeps it in the history folder" counted files, but the history is capped (`history.max`), so a full folder never grew: it failed on any VM that had run the cases before. It now looks for a newer file. `shots.sh` got the filter-after-preview assertion.

## URI scoreboard

| Journey | K | M | R | W | F | URI before | URI after |
|---|---|---|---|---|---|---|---|
| Hyper+X region capture (anchor) | 2 | 0 | 0 | 0 | 0 | 0.0 | 0.0 |
| Hyper+S → Tab → find a file by word → ⏎ (Finder: Reveal) | 4 + typing | 0 | 0 | 1 | 0 | 4.0 | 4.0 |
| Recent Files: filter, ⏎ preview a picture, Esc, keep typing the filter | 5 | 1 | 1 | 1 | 2 (keystroke wiped the filter) | 17.5 | 11.5 (F 0) |
| Recent Files: filter, ↓, Space, type more, ⏎ on the marked row | 6 | 1 | 1 | 1 | 1 (hidden mark: banner/footer lied) | 16.5 | 13.5 |
| Recent Files: Space typed into the filter without ↓ (types a space) | 3 | 1 | 1 | 1 | 1 | 11.5 | 11.5 (documented, not changed) |
| Recent Files: click outside the preview (popup stays; Esc closes it, palette keeps its place) | 4 | 1 | 0 | 1 | 0 | 8.5 | 8.5 |
| Recent Files: ⌘K → Reveal in Finder (Finder in front, two Reveal rows) | 4 | 1 | 1 | 1 | 0 | 9.5 | 8.5 (R 0) |
| Recent Files: ⌘R rename (NSAlert) | 4 | 1 | 0 | 2 | 1 (silent on `/` or empty) | 13.5 | 10.5 |
| Recent Screenshots: Tab Tab, ⏎ preview, Esc | 5 | 1 | 0 | 1 | 0 | 8.5 | 8.5 |
| Recent Screenshots: mark 2, ⌘M (editor opens with both), Esc | 6 | 1 | 0 | 2 | 0 | 11.5 | 11.5 |
| Recent Screenshots: ⌘M with 0 or 1 marked | 3 | 0 | 0 | 1 | 0 | 3.0 | 3.0 (clear banner already) |
| Recent Screenshots: ⌘T Copy Text (OCR on the clipboard, toast) | 3 | 0 | 0 | 1 | 0 | 3.0 | 3.0 |
| Recent Screenshots: ⌘⇧M Copy as Markdown | 3 | 0 | 0 | 1 | 0 | 3.0 | 3.0 |
| Recent Screenshots: ⌘E editor, Esc (focus back on Finder) | 4 | 1 | 0 | 2 | 0 | 9.5 | 9.5 |

## Shortcut consistency

`✓` works the same, `–` does nothing, `×` differs.

| Key | Hyper+X | Tools tab | Recent Files | Recent Screenshots |
|---|---|---|---|---|
| Tab / ⇧Tab | – | next / previous tab | ✓ one press, filter and marks kept | ✓ |
| Esc | cancels | clear filter → close | clear filter → close; marks stay | ✓ |
| ⏎ | confirm | run row | one picture: Preview; else the app's verb | one picture: Preview; several: verb |
| bare 1–9 / ⌘1–⌘9 | – | run row | row on empty filter / always | ✓ |
| Space | – | – | mark (after ↓ when a filter is typed; else a space in the filter) | ✓ |
| ⇧Space | – | – | Quick Look (palette closes) | ✓ (not in the footer) |
| ⌘K | – | ⚙ menu | row menu (14 for a picture) | row menu (no Forget) |
| ⌃C / ⌘C | – | – | path (⌘C only on an empty filter) | ✓ |
| ⌘⇧C, ⌘⇧R, ⌘R, ⌘O | – | – | ✓ | ✓ |
| ⌘⌫ Forget | – | – | ✓ | × absent by design |
| ⌘F Search today | – | – | ✓ | × absent by design (footer omits it too) |
| ⌘E, ⌘T, ⌘M, ⌘⇧M | – | – | work on pictures, **not in the footer** | ✓ in the footer (⌘M after two marks) |
| ⌃U | – | – | terminal only | terminal only |

## What was exercised live

Fixtures: PNG, JPG, TXT, PDF, a name with spaces, a file deleted after it appeared, plus real PNGs in the history folder.
- Created and renamed files (`note.txt`→`note2.txt`, entry kept its place) appeared in `recent.json` within 3 s (a deleted file and an edit were not checked separately); the coverage line read `Watching ~, /tmp · no gap since 03:13 · sshfs … not covered`, legible and green.
- Filter: words, `pic1`, no-match gives only the `Not here?` row. Esc clears the filter first, a second Esc closes.
- ⏎ on one picture: popup (`lens-shot` window count 1), Preview.app never; Esc closes it, palette is back on the tab (before fix: filter selected). Click outside on another window: the popup stays, Esc closes it, `previewing` is reset (`preview closed: ok`), the next ⏎ previews again. Clicking the wallpaper triggers macOS "Click Wallpaper to Show Desktop" and slides every window away, so that is not a Lens state.
- ⌘K menu (14 rows on a picture): Preview, Open, Reveal, Reveal in Finder, Copy Path, Copy File, Quick Look, Add to a Set…, Upload to Server…, Copy as Markdown, Open in Screenshot Editor, Copy Text from Picture, Rename…, Forget. Keys in the hints match.
- Recent Screenshots: thumbnails drawn on first paint, newest first, size and age correct. ⌘M with nothing marked: banner `Mark two or more pictures to merge them`. Two marked: `shot: merge: ok`, editor window opened with both (1338×1926), Esc closed it, focus went back to Finder. ⌘T: OCR text on the clipboard + `copy text from picture: ok`. ⌘⇧M: `![](/Users/admin/Library/Application%20Support/Lens/screenshots/shot-….png)` (spaces escaped on purpose, valid Markdown) + toast.
- VM cases `recent`, `shots`, `pills`, `keys`, `screenshot` all PASS; `recent` skips Outlook Web (no Chrome). Helper kill and restart: covered by `screenshot.sh` (kill -9, new pid, same parent).
- `screencapture` does not capture lens-shot's windows or the Rename NSAlert in this VM (I confirmed both exist through System Events), so those two are verified by window count and log, not by a picture.

**Not tested live:** Add to a Set… and Upload to Server… from the Recent menus, ⌃U from Terminal on marked files, drag-out of a row, `⌘-click` / `⇧-click`, the empty-folder states. Those paths were only read (and `upload-sets`, `filesets` cases cover the sets / SCP steps behind them).

## Bugs found and fixed

| # | Symptom | Root cause | Fix | Verification |
|---|---|---|---|---|
| 1 | `pic` ⏎ Esc `1` → filter `1` | `focusTick` refocus selects the field's text; the next key replaces it | `keepFilterAfterRefocus` puts the caret at the end (after the preview and after Rename) | live screenshot (`pic1`); `shots.sh` "typing after the preview extends the filter" |
| 2 | `1 marked … ⏎ Reveal them`, footer `⏎ Copy 2`, but ⏎ acts on one row | counts used `recent.marks.count`, targets use only shown rows | `PaletteModel.markedShown` / `markedHidden`; banner names hidden marks | live screenshot (`1 marked, hidden by the filter`) |
| 3 | `Reveal` and `Reveal in Finder` both in the menu | "Use in App in Front" is titled by ⏎'s verb = Reveal | skipped when verb is Reveal | live screenshot: 13 rows, one Reveal (the log line still counts 14, it is written before the skip) |
| 4 | Rename with `/` or empty: nothing happens | silent `guard` | banner text | code; dialog itself not capturable |
| 5 | `screenshot.sh` fails on a full history folder | counted files in a capped folder | `find -newer` marker | case PASS |

## Remaining high-resistance or awkward paths (ranked)

1. **Space in the filter is a typed space unless you pressed ↓ first.** `pic` Space gives `pic ` and a looser word search (more rows, nothing marked). Nothing on screen says "press ↓ to mark". Proposal: show `↓ then Space marks` in the footer while a filter is typed, or let Space mark when the filter is a single word with no trailing space.
2. **Rename is a modal NSAlert** (W 2): it takes the keyboard from the palette and is a different look from everything else. Proposal: an inline step like Create File's Name field, Esc back to the list.
3. **Quick Look (⇧Space) closes the palette** (qlmanage takes the keyboard); the floating preview does not. Two previews with two behaviours. Proposal: ⇧Space on a picture uses the same lens-shot popup.
4. **Footers disagree**: Recent Files omits ⌘E ⌘T ⌘⇧M for pictures though they work; Recent Screenshots omits ⇧Space and ⌘⇧C. Proposal: one verb strip per tab chosen by the row under the cursor (picture or not).
5. **Click outside the preview leaves it up** (the docs say it closes). It is harmless and Esc closes it, but the sentence in `UI-SURFACES.md` and the user's expectation differ. Needs a decision: close on resign, or fix the sentence.
6. **Marks are invisible while filtered out** and Esc never clears them; the new banner names them but there is no "unmark hidden" key. Proposal: ⌃A twice, or Esc on an empty filter clears marks first.
7. **⌘M editor and ⌘E editor open without a palette cue** (palette closes, window appears 1–3 s later on a big merge). A toast `Opening 2 pictures…` would remove the dead second.
8. **`⌘C` copies the path only on an empty filter** (⌃C always). Keep, but the key sheet could say so on the same line.
9. **The 200-entry cap evicts everything after a bulk change.** Copying 28 case scripts and a build into `~` made the Spotlight cross-check add them all (`recent: MISS …`), and my `pic*` fixtures fell off the list within minutes. `[recent] limit` is the knob, but a user who runs a build or `git checkout` loses yesterday's files from the tab. Proposal: group a burst from one folder into one row (`+28 files in ~/lens/cases`) instead of 28.
