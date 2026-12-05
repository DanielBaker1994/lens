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
| Outlook Web / Gmail (browser), Outlook, Mail | Polish this email | agent polish of your message only → preview → ⏎ replaces it as rich HTML (mdgen email) |
| same | Fix spelling and grammar now | same, grammar-only, no preview |
| Outlook / Mail desktop | Polish into a new Outlook draft (.eml) | polish → `mdgen email --open` |
| Webex | Polish this message | grammar + Webex-valid markdown, preview |
| Webex (connected) | Files in a chat… | pick chat → pick file → download via Webex REST API to ~/Downloads/Webex/<chat>/ (no Webex pop-ups); images open in Lens's viewer |
| Webex (connected) | Attach a recent file to a chat… | pick recent file → pick chat → `webexteams://` opens chat → file pasted into message box (never sent) |
| Webex (not connected) | Connect Webex | paste a Webex token once → Keychain |
| Chrome | Switch to a tab or bookmark… | fuzzy over open tabs + bookmarks; open bookmark reuses tab |
| Any app, file card under mouse | Download this file | presses the card's own Download button via Accessibility |
| Path selected / under mouse (incl. terminal) | Open, Reveal, Copy path, Attach to a Webex chat…, Download from server (scp)…, Send to server (scp)… | server picker = `~/.ssh/config` hosts + Lens Servers window |
| Link / Jira key / email address | Open / Download / Copy; Open Jira; New email / Copy | |
| Finder selection | Send to server (scp)…, Attach to Webex chat…, Markdown → Outlook draft (.eml) | |
| Ghostty / Terminal / iTerm | SSH to a server…, Download a file from a server (scp)… | |

Removed after user review: Webex "jump to chat", chat polish/copy message, download-all, grammar outside email,
nvim/Quick Look, Finder copy paths/nvim, generic "polish selection", Jira worktree. Grammar badge (Grammarly-style
issue count + underlines, click = fix) exists but is **off by default** (user did not tick it).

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

- Webex personal tokens expire after 12 h; no OAuth integration yet.
- Chrome needs `AXEnhancedUserInterface` for web Accessibility; it stays on (can slow window animations).
- Popup activates Lens (needed because Webex steals key focus from floating panels); possible focus side effects.
- Picker rows for Webex files need one HEAD request per file (slow for big chats).
- Agent latency 4–7 s per polish; no streaming/progress beyond a spinner.
- During development the author broke things on the user's live machine (a debug script pressed every Chrome toolbar
  button and closed a window; restored). Testing discipline is a concern.
