# UI audit progress

Tracks `docs/review/UI-AUDIT.html` (published: https://claude.ai/artifact/8QYK6uDvXAQfYMuHgiTANs).
`python3 docs/review/audit_progress.py` stamps this table onto the page (crossed-out cards, status lines, progress strip).
Status: `todo`, `doing`, `partial`, `done`, `waiting` (blocked on an owner question).

| F | Status | Commit | Note |
|---|---|---|---|
| F1 | waiting | | Q1: where a set's files appear over an email |
| F2 | partial | 09e7543 | Footer now says Esc Back / Esc Close truthfully; keeping marks after Esc waits on Q2 |
| F3 | done | 09e7543 | One Esc rule: Esc returns to the drawer, a left preview waits in Activity, picks are never cleared by Esc |
| F4 | done | 7201dee | Finder add → Save to… (counts) → Saved; window New Set… names the set inline |
| F5 | partial | 37a4455 | One marking grammar (square box, Space Mark, ⌃A) in palette set view and window; ⌫ in the palette waits on Q8 |
| F6 | done | 93da5dd | One right-click menu for sets in palette and window; Rename in both (inline in the window) |
| F7 | done | 93da5dd | "current" gone from picks, menu bar, window and Lens sets; sets ordered by last use |
| F8 | done | 5618c18 | Headers show a › breadcrumb of the task after the first step; footers name the verb |
| F9 | done | 28289fc | Every action has its own icon; never a Terminal glyph in Outlook or Finder |
| F10 | done | 5618c18 | Set view hint follows the app; in a terminal ⏎ types the quoted paths at the prompt |
| F11 | done | 92cf998 | No timed messages: palette work ends in a step that stays, transfers close at once; job titles name the payload. Checked in the VM (results, activity cases) |
| F12 | done | 12bdeef | "Review N issues" is row 1 in email / Webex when there are issues, and leads menu bar group C |
| F13 | partial | 263404c | Done: one name "Edit Servers & Folders…", ⚙ = this app's settings (Terminal / Finder: servers, SSH config, File Sets; email gains File Sets). Waiting: Features by App (Q5), Apple FM rows (Q6) |
| F14 | waiting | | Q4: where downloads land (whole download redesign) |
| F15 | done | 92cf998 | Pip shows ↑✓ ↓✓ ✕ instead of colour alone; clears when Activity opens. Checked in the VM |
| F16 | done | 37a4455 | Glossary in UI-SURFACES §0 (guarded); menus use the palette's words; folders count as items; "Full path:", "Reply drafted" |
| F17 | done | 6889d2a, 831b09b | Status line and columns fit at 560 pt (Size no longer cut off); floats only while Lens or a drop target is in front. Checked in the VM |
| F18 | done | c4657b8 | SHOWCASE / README use the real action titles; guard fails on a SHOWCASE title that isn't an action |

## Also done (not audit findings)

- a59d37c + 5078cb3 Strip formatting: every line Aptos 12 pt, black, no styling (Outlook's default), instead of Paste and Match Style. Verified on the Outlook Web copy in the VM (blank lines kept, the next line no longer merged in).

VM run 2026-12-08 after all fixes: results, activity, esc, finder-set, set-menus, crumbs, review-row, filesets all PASS (review-row passed on the second run).
