# Lens

```bash
hyper+space                     # anywhere: the popup, with actions for the app / selection / thing under the mouse
make install                    # build, sign, install to /Applications via ~/.dotfiles/setup.sh apps
Lens probe                      # what Lens can see in the app in front (run from a terminal; --json, --ocr, --delay 2)
```

An app-aware popup, Raycast stripped down to one job: press the hotkey over any app, and Lens knows
**which app** (bundle id, window, page URL), **what you selected or are typing in**, and **what is under the
mouse** (file path, URL, Jira key, email address; via Accessibility, OCR when the app hides its text), and
offers the actions that fit. Results that rewrite text are previewed, then pasted back into the app.

| Where you are | What you get first |
|---|---|
| Outlook Web compose (Chrome) | Polish email (your `mdgen polish` herdr agent) → preview → ⏎ replaces the body |
| Any text field / any selection | Polish this text field / Polish selected text |
| Hovering a path in WebEx, Chrome, anywhere | Open, Reveal in Finder, Copy, Open in nvim, Quick Look (UNC `\\server\share` → smb://) |
| Hovering a link, ticket key, address | Open / Download / Copy; Open Jira KEY (`jira_url`) |
| Anywhere | Inspect context, setup.sh check, Refresh AeroSpace, edit settings |

Keys in the popup: type to filter, ↑↓, ⏎ run, esc close (in a preview: ⏎ replace, ⌘C copy, esc back).

## Settings and your own actions: `~/external/lens.toml`

Created with commented examples by "Lens: edit ~/external/lens.toml". Top-level keys: `hotkey`
(`hyper+space`, same syntax as bansho), `ocr` (true), and any `name = "value"` (actions see `$LENS_NAME`).
Actions are `[[action]]` tables; the same `id` as a built-in replaces it, `enabled = false` hides it.
Built-ins: `Sources/LensCore/DefaultActions.swift`.

```toml
[[action]]
id = "worktree"
title = "Worktree for {entity}"
entity = "jira"                       # path | url | jira | email: one row per match
run = "~/.dotfiles/bash/worktree.sh {entity}"
output = "show"                       # replace | clipboard | show | none
```

`input`: `selection`, `field`, `selection-or-field`, `clipboard`, `under-mouse`, `none`. `apps`: bundle ids.
`url`: regex on the browser URL. `run`: `bash -c`, placeholders `{file}` (the input as a `.md` file, read back
as the result) `{text}` `{entity}` `{target}` `{url}` `{app}`, shell-quoted. `ok_exit = [0, 4]` for mdgen.

## CLI (for testing without the popup)

```bash
Lens probe [--delay N] [--no-mouse] [--ocr] [--json]   # context of the app in front
Lens items [--delay N]                                 # the rows the popup would show there
Lens run ID [--entity VALUE] [--apply]                 # run one action; --apply pastes a replace result back
Lens show                                              # toggle the running app's popup
LENS_CONFIG=/tmp/test.toml Lens …                      # another settings file
```

Run from a terminal, the CLI uses the terminal's Accessibility/Screen Recording grants, not Lens.app's.

## How it pops up anywhere (no AeroSpace, no Karabiner)

1. Carbon `RegisterEventHotKey`: a system-wide hotkey owned by the app. Needs no permission.
2. A menu bar agent (`LSUIElement`) with a borderless **non-activating `NSPanel`**: it takes the keyboard without
   activating Lens, joins every Space and floats over full-screen apps; the app underneath stays active.
3. `NSWorkspace.frontmostApplication` + Accessibility (`AXUIElement`): focused element, selection (web pages:
   `AXSelectedTextMarkerRange`), page URL (`AXWebArea`'s `AXURL`), `AXUIElementCopyElementAtPosition` for the mouse.
   Chrome builds its web tree only after `AXEnhancedUserInterface` is set (Lens sets it once; Electron apps take
   `AXManualAccessibility`).
4. Fallbacks: ⌘A/⌘C/⌘V with the clipboard saved and restored; Vision OCR of a 1200×120 pt strip at the mouse.

## Permissions (once per Mac; kept across updates by the stable signature)

- **Accessibility**: read apps, post ⌘A/⌘C/⌘V. Without it Lens only knows the app name.
- **Screen Recording**: OCR under the mouse. Optional.
- `~/.dotfiles/setup.sh apps` opens both panes on first install; the menu bar icon shows ✓/✗ for each.

## Paths

| What | Where |
|---|---|
| Settings + your actions | `~/external/lens.toml` |
| Log | `~/Library/Logs/lens/lens.log` (1 MB, then `.1`) |
| Action input files | `~/Library/Caches/lens/<action>.md` |
| Login item | `~/Library/LaunchAgents/dev.danielbaker.lens.plist` (`open -g /Applications/Lens.app`) |
| Build | `~/Library/Caches/LensBuild/` |
| Calls | `mdgen` (`~/.local/bin`, dotfiles), `herdr` (via mdgen), `open`, `qlmanage`, `curl` |

## Known limits

- New Outlook for Mac has no AppleScript (Microsoft dropped it), so desktop Outlook works through Accessibility +
  ⌘A/⌘C/⌘V like everything else. Not tested yet (Outlook isn't on the dev Mac).
- OCR misreads backslashes (`\\fs01` → `Nfs01`); Accessibility text is used first whenever the app exposes it.
- `AXEnhancedUserInterface` stays on in Chrome once set; window managers can animate Chrome windows more slowly.
