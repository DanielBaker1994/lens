# Lens

@~/.dotfiles/CONVENTIONS.md

```bash
make test        # LensCore unit tests (TOML, entities, matching, templates, hotkey specs)
make run         # build + open the bundle;  make install = what other Macs get
Lens probe       # from a terminal: what Lens sees in the app in front
```

- `Sources/LensCore`: pure logic, tested. `Sources/Lens`: AppKit app + CLI (`main.swift`).
- Test against Chrome without touching `~/external`: `LENS_CONFIG=/tmp/x.toml Lens run ID --apply`.
- Built-in actions live in `Sources/LensCore/DefaultActions.swift`; user ones in `~/external/lens/settings.toml`; servers in `~/external/lens/ssh_config`.
- After a change: `make test`, then `make run` and press the hotkey over Chrome. README "Known limits" lists what is
  untested (desktop Outlook, WebEx).
- Every action must be tied to the app in front or to what is selected / under the mouse. Never add generic rows
  (the user: "when I send an email, do I care what my dotfiles look like? No.").
- Missing permission: run `Lens permissions` yourself; never tell the user to open System Settings.
