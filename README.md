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

Every action belongs to the app in front, or to what is selected / under the mouse there. Nothing generic.

| Where you are | What you get |
|---|---|
| Outlook Web / Gmail compose, Outlook, Mail | Polish this email (diff preview), Fix spelling and grammar (diff preview), Rewrite as… (asks how it should change, diff preview), Draft reply from my notes (when replying, diff preview vs notes), Paste Markdown as Outlook formatting (Outlook Web / Outlook / Mail when the clipboard holds Markdown: `mdgen email` HTML pasted at the cursor without preview, clipboard restored), Polish into an Outlook draft (.eml). Matches `outlook.live.com`, `outlook.office.com`, `outlook.office365.com`, `outlook.office365.us`, `outlook.cloud.microsoft`, and `mail.google.com`. Only your message changes; the quoted thread is never touched; aborts to clipboard if the field changes while running; pasted with Outlook formatting (`mdgen email`) |
| Chrome | Switch to a tab or bookmark… (multi-word fuzzy match; bookmarks show their Chrome profile and reuse an open tab if already open; shows a warning row if Chrome Automation fails) |
| Webex | Polish this message (Webex markdown kept correct, diff preview), Rewrite as… (asks how it should change, Webex markdown kept correct, diff preview), Files in a chat… (concurrent metadata fetch, download straight to `~/Downloads/Webex/<chat>` without overwrites; photos open in Lens's viewer), Attach a recent file to a chat…. Attach verifies Webex is in front with its message box focused before pasting file URLs (otherwise leaves them on the clipboard); **it never sends**, you press Enter. First time (or after 401 expiry): Connect Webex (includes Disconnect) |
| Hovering or selecting a path (also in the terminal) | Local files: Open, Reveal in Finder, Attach to Outlook (in terminals: Outlook desktop frontmost/new draft via AppleScript, or Outlook Web in Chrome via verified ⌘V; never sends), Attach to Webex…, Send via scp…. Remote paths: Download via scp…. UNC paths (`\\server\share`): Open |
| Hovering a link, ticket key, address | Open Jira (when `jira_url` is set) |
| Finder with files selected | Send selected files via scp…, Attach selected files to Webex…, Attach selected files to Outlook (desktop AppleScript or Outlook Web verified ⌘V; never sends), Make Outlook draft from Markdown (only when `.md` files are selected) |
| Ghostty / Terminal / iTerm | Share to Webex as code… (when text is selected and Webex is connected: pick a chat, pastes selection as a fenced code block after Accessibility verification; never sends), Download file via scp… (fails fast with `ConnectTimeout=10`, never overwrites `~/Downloads`) |

Optional: `grammar_badge = true` in settings (off by default) shows a mistake count + underlines on the email you are typing (email apps & webmail only; click opens the diff preview).

Server pickers list your Lens servers plus every `Host` in `~/.ssh/config` (and its Includes); the last row,
**Manage servers…**, opens the Servers window (add / edit / remove, Save). Those servers are written to
`~/external/lens/ssh_config`, which `~/.ssh/config` Includes, so `ssh NAME` / `scp NAME:…` work in any terminal.

Keys in the popup: type to filter, ↑↓, ⏎ run, esc close (in a preview: ⏎ replace, ⌘C copy, esc back).

## Settings and your own actions: `~/external/lens/settings.toml`

Created with commented examples from the menu bar icon ("Edit settings"). Top-level keys: `hotkey`
(`hyper+space`, same syntax as bansho), `ocr` (true), `grammar_badge` (false), and any `name = "value"` (actions
see `$LENS_NAME`, e.g. `jira_url`).
Actions are `[[action]]` tables; the same `id` as a built-in replaces it, `enabled = false` hides it. Run `Lens items`
to see active actions for the app in front.

```toml
[[action]]
id = "worktree"
title = "Worktree for {entity}"
entity = "jira"                       # path | url | jira | email: one row per match
run = "~/.dotfiles/bash/worktree.sh {entity}"
output = "show"                       # replace | clipboard | show | none

[[action]]
id = "status-update"
title = "Turn into a status update"
apps = ["com.microsoft.Outlook", "com.apple.mail"]
prompt = "turn this into a status update"   # expands to mdgen polish replace + preview (mine_only + Outlook HTML for email apps)
```

`input`: `selection`, `field`, `selection-or-field`, `clipboard`, `under-mouse`, `files` (Finder), `none`.
`apps`: bundle ids. `pick`: a second step listing choices (`lens:ssh-hosts`, or a command printing lines) → `{pick}`.
`ask` / `ask_default` / `ask_placeholder`: a step where you type a value → `{input}`. `preview = false`: replace instantly.
`prompt`: shorthand instead of `run` that turns an instruction into the `mdgen polish` replace flow with diff preview (`mine_only` and Outlook HTML automatically enabled when `apps`/`url` target email).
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
2. A menu bar agent (`LSUIElement`) with a borderless floating `NSPanel`: it joins every Space and floats over
   full-screen apps. Lens activates while the popup is visible (so apps like Webex don't steal keyboard focus) and
   hands focus back to the previous app on close.
3. `NSWorkspace.frontmostApplication` + Accessibility (`AXUIElement`): focused element, selection (web pages:
   `AXSelectedTextMarkerRange`), page URL (`AXWebArea`'s `AXURL`), `AXUIElementCopyElementAtPosition` for the mouse.
   Chrome builds its web tree only after `AXEnhancedUserInterface` is set (Lens sets it once; Electron apps take
   `AXManualAccessibility`).
4. Fallbacks: ⌘A/⌘C/⌘V with the clipboard saved and restored; Vision OCR of a 1200×120 pt strip at the mouse.

## Permissions (once per Mac; kept across updates by the stable signature)

- **Accessibility**: read apps, post ⌘A/⌘C/⌘V. **Screen Recording**: OCR under the mouse.
- Lens raises the macOS prompts itself at launch for both missing permissions (without forcing System Settings open
  when the prompt alone suffices); clicking "Accessibility off", the menu bar item, or running `Lens permissions`
  re-prompts and brings the exact Settings pane to the front. Nobody navigates System Settings (CONVENTIONS "Permissions").

## Paths

| What | Where |
|---|---|
| Settings + your actions | `~/external/lens/settings.toml` (moved there from `~/external/lens.toml` on first launch) |
| Your servers | `~/external/lens/ssh_config` (Servers window); `~/.ssh/config` gets `Include ~/external/lens/ssh_config` as its first line (backup `~/.ssh/config.bak-lens`) |
| Webex token | macOS Keychain generic password item `lens-webex` (account `webex`) |
| Chrome bookmarks & profiles (read) | `~/Library/Application Support/Google/Chrome/Local State`, `.../Default/Bookmarks`, `.../Profile */Bookmarks` |
| Recent files picker (read) | `~/Downloads`, `~/Desktop`, `~/Documents` |
| Webex downloads | `~/Downloads/Webex/<chat>/` |
| scp downloads | `~/Downloads/` |
| Log | `~/Library/Logs/lens/lens.log` (1 MB, then `.1`): every popup's context, each step of an action (input size, the exact command, exit code, seconds), pastes, server edits, OCR, permissions |
| Action input & HTML cache | `~/Library/Caches/lens/<action>.md`, `~/Library/Caches/lens/html/` |
| Login item | `~/Library/LaunchAgents/dev.danielbaker.lens.plist` (`open -g /Applications/Lens.app`) |
| Build | `~/Library/Caches/LensBuild/` |
| Calls | `mdgen` (`~/.local/bin`, dotfiles), `herdr` (via mdgen), `open`, `scp` |

## Known limits

- New Outlook for Mac has no AppleScript (Microsoft dropped it), so desktop Outlook works through Accessibility +
  ⌘A/⌘C/⌘V like everything else. Not tested yet (Outlook isn't on the dev Mac).
- OCR misreads backslashes (`\\fs01` → `Nfs01`); Accessibility text is used first whenever the app exposes it.
- `AXEnhancedUserInterface` stays on in Chrome once set; window managers can animate Chrome windows more slowly.
