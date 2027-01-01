# Lens

@~/.dotfiles/CONVENTIONS.md

```bash
make test        # LensCore unit tests (TOML, entities, matching, templates, hotkey specs)
make run         # build + open the bundle;  make install = what other Macs get
Lens probe       # from a terminal: what Lens sees in the app in front (--app com.apple.finder, --at X,Y: no focus change)
```

- `Sources/LensCore`: pure logic, tested. `Sources/Lens`: AppKit app + CLI (`main.swift`).
- Test against Chrome without touching `~/external`: `LENS_CONFIG=/tmp/x.toml Lens run ID --apply`.
- Built-in actions live in `Sources/LensCore/DefaultActions.swift`; common servers + folders in `~/external/lens/ssh.ini` (hosts also from `~/.ssh/config`).
- Ship every finished change without asking: `make test` → commit → push → `make install` → `make release`
  (`.agents/rules/install-and-release.md`).
- After a change: `make test`, then `make run` and press the hotkey over Chrome. README "Known limits" lists what is
  untested (desktop Outlook, WebEx).
- **Here** rows must be tied to the app in front or to what is selected / under the mouse. The everywhere tools live only in `ToolRows.rows` (Tools has seven fixed rows, File Sets is row 4, the only way into file sets: never an app row) and `SSHRows.actions`, never `DefaultActions`; the palette has three tabs: Tools, Recent Files, Recent Screenshots. The app in front's rows (the old Here list) sit on Tools under the seven, below an `IN <APP>` divider. Never add generic rows there
  (the user: "when I send an email, do I care what my dotfiles look like? No.").
- **UI Parity Rule (mandatory):** Before any UI, action, writing engine, shortcut, or setting change, read
  `docs/UI-SURFACES.md` (and follow `.agents/skills/ui-parity-check/SKILL.md`) to update **every** sibling surface
  (Palette, Review Drawer, Top Menu Bar, Orb Menu, Header `⚙` Menu, `Lens doctor`) in lockstep. Keep
  `docs/UI-SURFACES.md` updated in the same commit; `make test` enforces parity via `UIConsistencyGuardTests.swift`.
- Missing permission: run `Lens permissions` yourself; never tell the user to open System Settings.

## Live testing (no human needed)

```bash
osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click button "Allow" of window 1'   # macOS screen-capture dialog for Lens: click Allow (user-approved)
open --env LENS_DEV=1 --env LENS_CONFIG=/path/test.toml ~/Library/Caches/LensBuild/Lens.app && Lens dev-run ID --accept    # app runs a row itself
```

- The dialog ("Lens is requesting to bypass the system private window picker…") blocks every test until dismissed;
  synthetic mouse clicks on it are ignored, the Accessibility press above works.
- Keystrokes posted from a terminal process (incl. `Lens run --apply`) are dropped by macOS; only Lens.app's own
  keystrokes land, so test pastes with `dev-run`. Outlook Web without a login: `Tests/fixtures/` (see its README).
- **VM worker rules (`Tests/vm/README.md`):** inside `lens-test`, always reuse the persistent build cache (`make app SIGN_ID=- && rsync -a --delete ~/Library/Caches/LensBuild/Lens.app/ ~/lens/Lens.app/`, or `vm_build` from `~/lens/bin/g.sh` — never cold-build in `/tmp/stage`), call `reset_desktop` before GUI runs so stacked Finder/Terminal windows never interfere, and isolate test ledgers (`LENS_RECENT`, `LENS_SETS`) under `/tmp/`.
