# Hand-off: critical usability and cohesion audit of Lens

Paste everything below the line into a fresh agent (or hand it to the Claude worker in the `lens-test` VM).

---

You are auditing **Lens**, a macOS menu-bar app (`~/src/lens`) that pops up a palette over the app in front
(hyper+space) and offers actions tied to that app: grammar fixes and file sets in Outlook, marking / uploading /
downloading files in terminals, Finder actions, an Activity panel, a floating orb, a Review Drawer.

**Your job is not to find code bugs.** The owner's recurring complaints are about **usability and cohesion**: things
that work but are confusing, fragmented, hidden or inconsistent. Find the ones not yet addressed, justify every user
journey and every action logically, and deliver **one unified artifact**. Do not change app code.

## How to look at it (rules)

- Run and drive the app only in the headless macOS VM `lens-test` (`Tests/vm/lens-vm up | sync | ssh | run CASE`),
  never on the owner's screen. `Tests/vm/README.md` and `Tests/vm/cases/*.sh` show how to open Terminal, Outlook Web
  fixtures (`Tests/fixtures/`), Finder, and how to press keys (`keytap`, `typekeys`), click, drag and take screenshots
  (`shot NAME` → `~/lens/shots/`). Dev hooks: `Lens dev-run ACTION_ID`, `Lens dev-choose TEXT`, `Lens sets [open|attach|zip]`.
- Read first: `docs/UI-SURFACES.md` (every surface, menu, key and which surfaces must change together),
  `docs/SHOWCASE.md` (what users are told, with screenshots), `README.md`, `CLAUDE.md`, `~/.dotfiles/CONVENTIONS.md`.
- Walk every journey yourself with the keyboard **and** the mouse, in Light and Dark Mode, and capture a screenshot
  for every issue you report. An issue without evidence (a screenshot, or a file:line for a label / key) is a guess.

## What the owner has asked for so far (the principles to judge against)

Each was learned from a concrete complaint; the fix that followed is in brackets.

1. **Keep it simple: one way to do one thing.** Two upload entry points ("UPLOAD TO SERVER" per-file rows and
   "Upload a file set to server…") were "extra complexity I have to remember". [One row: *Upload files to server…*.]
2. **Never fragment the experience.** Opening a set used to open a separate window "somewhere else". Everything that
   continues a task happens in the same palette as the next step, with a breadcrumb and Esc = back one step.
   [Sets open inside the palette; the File Sets window is only in the menu bar.]
3. **Never cover the app the user is working in.** The attach window once reopened full screen over Outlook, so files
   could not be dragged into it ("when you attach a file in any app, is it ever full screen?").
   [Compact window beside the mouse, max 900 × 700; attaching happens in the small palette.]
4. **Act where the thing is.** Toolbar buttons on the far right (Zip, Show in Finder, Delete Set) were wrong; actions
   belong on right-click of the item. Dragging must start from the row the user sees, including the set row itself.
   [Right-click menus; drag from palette rows and set rows; the palette no longer moves while you drag a row.]
5. **No silent defaults; make the next step obvious.** ⏎ after marking silently added files to whatever set was used
   last, with no visible way to start a new set. [⏎ opens *Save to…*: New set first with its name filled in, then
   existing sets; then *Saved* with Done as the ⏎ default.]
6. **Say what will happen before it happens, and prevent duplicates.** [Each set shows "2 new · 1 already in it";
   a set that has them all says "nothing to add"; files are compared by full path and added once.]
7. **Keyboard first, but don't make the user memorise.** ⌃N/⌃P, Space marks, ⌃A marks only what the filter shows,
   globs (`*.png`, `**.png`) and `!rejects`, ⌘L focuses the filter, Space types a space while typing in the filter.
   Every step's footer shows its keys. Shortcuts that duplicate a visible path were removed (⌃G, ⌃O).
8. **State, not errors.** A file that disappears from a set is struck through with a ✕ (animated), kept, and skipped
   by drag and zip; no error dialog.
9. **Remove what isn't wanted, completely.** Harper (a grammar engine) was dropped from every surface, not hidden.
10. **Every row is tied to the app in front or to what is selected / under the mouse.** No generic rows.
11. **Permissions:** never send the user to System Settings; the app raises the macOS prompt itself.
12. **Show, then build.** Major flows were agreed through clickable prototypes first; a prototype must be obviously
    clickable (the next click pulses, a "do this now" line, real keys work).

## What changed in the UI recently (so you don't report fixed things)

- File sets: *Mark files on screen…* (terminal) → *Save to…* → *Saved* → open the set in the palette / upload / mark
  more. Finder: *Add selected files to a set…*. Outlook / Outlook Web / Gmail: *Attach a file set…* is row 1 once a set
  exists; the Outlook Web inbox without a readable URL is detected from the window title.
- Upload: one terminal row, *Upload files to server…*, = the marking picker in upload mode → host → folder (recent
  folders only, first highlighted, any typed path wins). ⌃U from marking does the same. Folders go `scp -r`.
- Right-click menus (palette rows, set rows, File Sets window); File Sets window compact and menu-bar only.
- Harper removed: Apple FM → Sonnet are the grammar engines; the Review Drawer has no Harper chip.

## Known gaps the owner has not decided on (verify each, then add your own)

- **Inconsistent "add to a set" flows:** Finder's *Add selected files to a set…* still uses the older pick step
  ("New set…" row → separate name step) instead of the new *Save to…* step with counts.
- **No way to rename a set** anywhere in the UI (the store supports it), and no keyboard removal (⌫) in the palette's
  set view; the File Sets window has its own patterns (a *New Set…* button, an *Undo* button) unlike the palette.
- **Download is still the old model** (per-path rows under DOWNLOAD FROM SERVER, saved folders) while upload now uses
  the marking picker; server files kept in a set (`host:path`) cannot be downloaded, dragged or zipped.
- **Header text mismatch:** in the upload folder step the header reads "Terminal · report.pdf" (whatever was under
  the mouse), not the task; footers of generic steps say "⏎ Run".
- **Settings live in several places** (menu bar submenus, header ⚙, drawer chips); the menu bar has 7 submenus under
  a 20-row ceiling. Is each discoverable, and does each have one obvious home?
- **Messages that close by themselves** (short confirmations) vs persistent results: is it predictable which is which?
- Outlook desktop drag-and-drop and Ghostty have never been tested in the VM (Outlook Web fixture and Terminal.app
  stood in).

## What to assess

1. **Every journey ("stream")**: list each one end to end (start → each step → end), e.g. *attach files to an email*,
   *mark files and keep them*, *upload files to a server*, *download a file*, *fix grammar in a reply*, *review live
   issues*, *see background jobs*, *change a setting*. For each: who starts it, from which app, how they discover it,
   every step and key, how they back out, and how they know it worked. **Justify it**: why does this journey exist,
   and why is each step necessary? A step you cannot justify is a finding.
2. **Every action / row / menu item**: why it exists, what it is tied to (app in front, selection, mouse), whether
   another surface does the same thing differently (name it), and whether it can be reached by keyboard and mouse.
   Duplicates, orphans (reachable from nowhere obvious) and dead ends (no way back, greyed-out rows) are findings.
3. **Cohesion across surfaces**: palette, Review Drawer, Activity panel, orb menu, menu bar, ⚙ menus, File Sets
   window, toasts. Compare: titles / breadcrumbs, how Esc behaves, footers, right-click availability, wording for the
   same thing ("set", "group", "folder"), confirmation styles, window placement and size, light / dark contrast.
4. **Usability heuristics**: discoverability, no silent actions, visible state, error prevention, recognition over
   recall, consistent defaults, never covering the target app, not losing work (marks, typed names) on Esc.

## Deliverable: one unified artifact

A single self-contained page (publish it as an artifact if you have the tool; otherwise write
`docs/review/UI-AUDIT.html` with screenshots under `docs/review/ui-audit/` on a branch `ui-audit`, and do not touch
app code). It must contain:

1. **Summary**: the five most important problems, in one screen.
2. **Journey map**: every stream as a row of steps (screenshots), each step with its justification; unjustified or
   redundant steps marked.
3. **Findings**, one card each: journey · surface · what the user expects vs what happens · evidence (screenshot or
   file:line) · principle broken (from the list above, or a named heuristic) · severity (blocks a task / slows it /
   cosmetic) · proposed change · why that change, and which other surfaces must change with it
   (`docs/UI-SURFACES.md` §2 rows).
4. **Cohesion table**: the same concept across surfaces (rows) × how each surface handles it (columns), with the
   inconsistencies highlighted.
5. **Action inventory**: every action / row / menu item with "why it exists" and "keep / merge / remove".
6. **Prioritised plan**: what to fix first, grouped so each group is one coherent change, plus the questions only the
   owner can answer (written out in full, each with the options).

Be blunt and specific. Prefer fewer, well-evidenced findings to a long list of guesses, and do not report things the
"recently changed" section says are fixed unless you can show they are still broken.
