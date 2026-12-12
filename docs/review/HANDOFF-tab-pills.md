# Hand-off: Tab cycles pills, fixed centred popup, no Shots (2026-12-12)

Worker: VM job `tabpills` (lens-test, Sonnet 5.5 medium), queued to start by itself at 15:00 on 2026-12-12.

## For the host session: check and land

```bash
cd ~/src/lens
Tests/vm/lens-vm job-log tabpills          # empty before 15:00; ends with the worker's report
Tests/vm/lens-vm job-fetch tabpills        # -> branch vm/tabpills
git diff main...vm/tabpills                # review, then merge, make test, git push, make release
```

Never `make install` (the owner does). If the log is empty after 15:05, or the VM was rebooted, start it now:
`Tests/vm/lens-vm job tabpills docs/review/HANDOFF-tab-pills.md`. Delete this file once landed.

## Brief (worker: do this part)

You are in the VM. Read `CLAUDE.md`, `docs/UI-SURFACES.md`, `Tests/vm/README.md`. Commit each step, don't push,
don't ask questions (decide and say what you decided). Only the "Brief" section is yours.

Owner's words: "I wanted tab to cycle through Tools, Recents, Shots, Here … on the second, you have to tab through a
bunch of other items … I want Tab to jump to each new tabbed item. I also want this pop up to be in the centre of the
screen … the size of the window changes, it's jarring, it should be fixed to the size of the largest window. Also,
let's remove shots altogether, … we already have this using the hyper key X."

1. **Tab / ⇧Tab = next / previous pill**, wrapping: Tools → Recent → Here → Tools. One press, one pill, from every
   pill, with an empty or typed filter, rows marked or not. Reproduce the Recent bug first (Tab walks through controls
   instead of leaving) and fix the cause: nothing else may take Tab focus on the palette list. Tab no longer opens a
   Tools row (⏎ / click / number still do). Space-to-mark on Recent must stay reachable (e.g. ↑/↓ give the list the
   keyboard, typing returns it to the filter). Tab keeps its current meaning in forms and steps (SSH, SCP, mark, ask,
   Create File) and in the palette opened from the Review Drawer.
2. **One fixed size** for the palette list on every pill: width and height of the largest (Recent with 10 rows),
   whatever the row count, filter or empty state. Switching pills must not move or resize the window at all.
3. **Centred** on the screen that has the mouse (its visibleFrame), however it was opened (hotkey or Lens button),
   and for later steps too. Exceptions: drag-out steps (mark, file set) stay beside the drop target; once the owner
   drags the popup, it stays where they put it.
4. **Remove the Shots pill**: the pill, the "Recent Screenshots" Tools row, the `shots` hotkey slot, its keys in the
   key sheet, code and VM cases used only by it, docs. Keep Hyper+X (screenshot tool and its Recents grid) and keep
   screenshots appearing in Recent. An old `shots = …` line in settings.toml must not raise an error.
5. Update every sibling surface and `docs/UI-SURFACES.md` (UI Parity Rule), `make test`, update and run
   `Tests/vm/cases/pills.sh`, `tools.sh`, `recent.sh` here; look at the screenshots to confirm same size + centred.
6. **Recent ignores iCloud Drive** (owner: "nothing is used from iCloud"): drop `~/Library/Mobile Documents` from
   `cloudRoots`, the scan, the Spotlight cross-check and the coverage line. FSEvents watches `~`, so also discard its
   events early and cheaply (or exclude the path on the stream), and drop iCloud rows already in the ledger. OneDrive,
   Dropbox, Google Drive, `~/Desktop` and `~/Documents` stay. Update the tests, log line, README and UI-SURFACES.

End with a short report: what changed, what was tested, what was not.
