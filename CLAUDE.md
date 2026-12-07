# Lens

@~/.dotfiles/CONVENTIONS.md

```bash
make test        # LensCore unit tests (TOML, entities, matching, templates, hotkey specs)
make run         # build + open the bundle;  make install = what other Macs get
Lens probe       # from a terminal: what Lens sees in the app in front (--app com.apple.finder, --at X,Y: no focus change)
```

- `Sources/LensCore`: pure logic, tested. `Sources/Lens`: AppKit app + CLI (`main.swift`).
- `rust/lens-harper`: Harper grammar (harper-core) as a static lib, built by `make harper` (cargo) and linked into
  LensCore through `Sources/CLensHarper`; `HarperEngine.swift` wraps it. Plain `swift build` won't link: use `make`.
- Test against Chrome without touching `~/external`: `LENS_CONFIG=/tmp/x.toml Lens run ID --apply`.
- Built-in actions live in `Sources/LensCore/DefaultActions.swift`; user ones in `~/external/lens/settings.toml`; common servers + folders in `~/external/lens/ssh.ini` (hosts also from `~/.ssh/config`).
- After a change: `make test`, then `make run` and press the hotkey over Chrome. README "Known limits" lists what is
  untested (desktop Outlook, WebEx).
- Every action must be tied to the app in front or to what is selected / under the mouse. Never add generic rows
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
