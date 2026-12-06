# Lens: PRD (as built, 2026-12-05, v1.0.7)

## Problem

The user (a developer at a corporate employer: Outlook, Webex, Jira/Confluence Cloud, Chrome, Ghostty + herdr + nvim,
macOS, admin rights but possibly MDM) loses time switching apps to do small things: clean up an email's grammar,
grab a file someone shared in Webex, attach a file from the terminal to a chat, find a Chrome tab, scp a file.
Existing helpers were bound to one app each (nvim mappings, bansho's palette, a Ghostty command palette that types
into nvim), and none knew which app the user was in. Webex's own file handling is pop-up heavy.

## Product

A lean, Raycast-like popup (`hyper+space`) that appears over any app and shows **only actions that fit that app, or
the thing under the mouse / selected there**. A torn-down Raycast: no store, no extensions, no clipboard history, no
window management; actions are config (`~/external/lens/settings.toml`) running shell commands or built-ins.

## Principles (user-mandated, non-negotiable)

1. **App-aware only.** No generic rows (no "dotfiles check", "Refresh AeroSpace", "UPPERCASE" anywhere). "When I send
   an email, do I care what my dotfiles look like? No."
2. **Lean list.** Every default action was explicitly approved by the user (list below).
3. **Never send on the user's behalf.** Webex: attach only; the user presses Enter.
4. **Email edits touch only the user's own message**, never the quoted reply thread.
5. **Outlook-friendly output**: reuse the user's existing `mdgen` pipeline (herdr "email" agent = Claude Sonnet, low
   effort, for polish; `mdgen email` for Outlook HTML / .eml).
6. **Never tell the user to open System Settings.** Missing permissions: the app raises the macOS prompt itself.
7. **Transparent**: every step logged (`~/Library/Logs/lens/lens.log`): context, inputs, exact command, exit, timing.
8. Runs on the work Mac with no repo clones (installed from a GitHub release by `~/.dotfiles/setup.sh apps lens`).

## Approved actions (defaults)

| Context | Action | Behaviour |
|---|---|---|
| Outlook Web / Gmail (browser), Outlook, Mail | Polish this email | agent polish of your message only → diff preview → ⏎ replaces it as rich HTML (mdgen email); aborts to clipboard if field changed or reply split is unsure |
| same | Fix spelling and grammar | same, grammar-only, diff preview |
| Outlook / Mail desktop | Polish into an Outlook draft | polish → `mdgen email --open` |
| Webex | Polish this message | grammar + Webex-valid markdown, diff preview |
| Webex (connected) | Files in a chat… | pick chat → pick file (concurrent HEADs, cancellable) → download via Webex REST API to ~/Downloads/Webex/<chat>/ (no pop-ups, no overwrites); images open in Lens's viewer |
| Webex (connected) | Attach a recent file to a chat… | pick recent file → pick chat → `webexteams://` opens chat → verifies Webex compose focus via AX before pasting file URLs (falls back to clipboard; never sends) |
| Webex (not connected / 401 expired) | Connect Webex | paste a Webex token once → Keychain (includes Disconnect) |
| Chrome | Switch to a tab or bookmark… | multi-word fuzzy over open tabs + profile-labelled bookmarks; reuses open tab; error row if tab listing fails |
| Path selected / under mouse (incl. terminal) | Local: Open, Reveal, Copy, Attach to Webex…, Send via scp…; Remote: Copy, Download via scp…; UNC: Open, Copy | gated by local file existence; server picker = `~/.ssh/config` hosts + Lens Servers window |
| Link / Jira key / email address | Open / Download / Copy; Open Jira (when `jira_url` set) / Copy; New email / Copy | |
| Finder selection | Send selected files via scp…, Attach selected files to Webex…, Make Outlook draft from Markdown (`.md` only) | |
| Ghostty / Terminal / iTerm | SSH to a server… (new tab/window, no duplicate Ghostty), Download file via scp… (fast fail, no overwrites) | |

Removed after user review: Webex "jump to chat", chat polish/copy message, download-all, grammar outside email,
nvim/Quick Look, Finder copy paths/nvim, generic "polish selection", Jira worktree, file-card `press-download` default.
Grammar badge (Grammarly-style issue count + underlines, email contexts only, click = diff preview) exists but is **off by default**.

## How it works

Swift agent app (LSUIElement), Carbon `RegisterEventHotKey`, borderless NSPanel (Lens activates while open, hands
focus back on close), Accessibility for context (frontmost app, focused field, selection incl. web text markers,
page URL, element under mouse, nearby buttons), Vision OCR fallback under the mouse, ⌘A/⌘C/⌘V with clipboard
restore, Webex REST API (token in Keychain), osascript for Chrome tabs, `mdgen` for polish/HTML/eml.
Settings `~/external/lens/settings.toml`; servers `~/external/lens/ssh_config` (Included by `~/.ssh/config`).

## Test status (honest)

| Area | Status |
|---|---|
| Outlook Web compose polish + paste back | tested live (outlook.live.com, personal account) |
| Your-message-only on reply threads | tested on a test page textarea (Chrome); not in real Outlook desktop |
| Rich HTML paste into Outlook | HTML built (mdgen email, 2.4 s) and put on pasteboard; visual result in Outlook desktop untested |
| Webex: files/download/viewer, attach | tested against a local mock Webex API; real Webex never signed in (user won't provide an account) |
| Webex attach lands as an attachment in the compose box | unverified (needs signed-in Webex) |
| Webex polish markdown | agent tested on a sample (6 s); not in Webex compose |
| Chrome tab switcher | list tested; switching tested by CLI only |
| scp/ssh | tested against a local UTM VM |
| File-card "Download this file" | detection works; **press failed** in the last test (unresolved) |
| Desktop Outlook, work Mac (MDM), Webex screen capture | untested; Webex blocks screen capture (OCR gets nothing there) |

## Known issues / open questions

- Webex personal tokens expire after 12 h; no OAuth integration yet (401 now invalidates token and re-shows "Connect Webex").
- Chrome needs `AXEnhancedUserInterface` for web Accessibility; it stays on (can slow window animations).
- Popup activates Lens (needed because Webex steals key focus from floating panels); possible focus side effects.
- Agent latency 4–7 s per polish; no streaming/progress beyond a spinner (Esc now kills the child process immediately).
- During development the author broke things on the user's live machine (a debug script pressed every Chrome toolbar
  button and closed a window; restored). Testing discipline is a concern.
