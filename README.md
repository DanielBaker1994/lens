# Lens

```bash
hyper+space                     # anywhere: popup with actions for the active app, field, selection, or item under the mouse
make install                    # build, sign, install to /Applications via ~/.dotfiles/setup.sh apps
Lens probe                      # inspect what Lens sees in the app in front (--json, --delay 2)
```

An app-aware macOS command palette: press `⌃⌥⇧⌘Space` (`hyper+space`) or click the high-contrast right-edge Lens button, and Lens detects **which app** (and browser URL), **what you selected or are typing in**, and **what file path or Jira key is under your mouse** (via Accessibility + `herdr` terminal context — no OCR or Screen Recording permission required).

Every action belongs to the app in front. Nothing generic. See **[docs/SHOWCASE.md](docs/SHOWCASE.md)** for a full visual product walkthrough with screenshots and the current roadmap.

| Where you are | What you get |
|---|---|
| **Outlook desktop, Outlook Web, Gmail** | **Fix spelling & grammar** (uses Apple's on-device Foundation Models in ~0.7 s offline with zero Markdown when available, transparently reported by `setup.sh check`, falling back to `mdgen polish`; protects signatures and quoted threads; instant on new drafts, diff preview on replies), **Polish or rewrite…** (`⏎` alone polishes; remembers recent instructions), **Draft reply from notes** (replies only), **Paste Markdown as formatted email** (Outlook desktop & Outlook Web when clipboard holds Markdown; ranked #1), **Strip formatting** (instantly clears bold, underlines, shadows, and foreign fonts/sizes back to the email's default body font) |
| **Webex** *(token-free)* | **Fix spelling & grammar**, **Polish or rewrite…** (keeps valid Webex Markdown), **Attach recent file to this chat…** (pastes into the open chat box; never sends) |
| **Ghostty / Terminal / iTerm2** | **Upload `{entity}` to server…** (local paths, including relative filenames resolved against `herdr` cwd) and **Download `{entity}` from server…** (remote paths), using `~/.ssh/config` directly with active `ssh` host + MRU ordering and per-host remote folder history |
| **Finder** *(files selected)* | **Upload selected files to server…**, **Open Markdown as Outlook draft** (when `.md`/`.markdown` files are selected) |
| **Anywhere** | **Open Jira `{entity}`** when `jira_url` is set in settings |

Keys in the popup: type to filter, `↑`/`↓`, `⏎` run, `Esc` close (in preview: `⏎` replace, `⌘C` copy, `⌘D` toggle Diff/Final, `Esc` back).

## Settings and custom prompts: `~/external/lens/settings.toml`

Open from the menu bar (**Open Settings…**). Top-level keys: `hotkey` (`hyper+space`), `grammar_badge` (`false`), and any `name = "value"` exposed as `$LENS_NAME` (e.g. `jira_url`). Add custom `[[action]]` entries with `prompt = "..."` (or `run = "..."`), override any built-in by `id`, or set `enabled = false` to hide it.
