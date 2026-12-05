# Lens

@~/.dotfiles/CONVENTIONS.md

```bash
make test        # LensCore unit tests (TOML, entities, matching, templates, hotkey specs)
make run         # build + open the bundle;  make install = what other Macs get
Lens probe       # from a terminal: what Lens sees in the app in front
```

- `Sources/LensCore`: pure logic, tested. `Sources/Lens`: AppKit app + CLI (`main.swift`).
- Test against Chrome without touching `~/external`: `LENS_CONFIG=/tmp/x.toml Lens run ID --apply`.
- Built-in actions live in `Sources/LensCore/DefaultActions.swift`; user ones in `~/external/lens.toml`.
- After a change: `make test`, then `make run` and press the hotkey over Chrome. README "Known limits" lists what is
  untested (desktop Outlook, WebEx).
