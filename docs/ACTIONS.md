# Lens actions: per app (proposal v2, 2026-12-05)

```bash
hyper+space      # over any app below: shows only that app's rows, in this order; ⏎ runs the top one
```

Goal: what integrated AI (Copilot in Outlook/Excel, Apple Writing Tools, Webex AI Assistant, Gemini in Chrome,
Rovo in Jira) gives a user, for the apps this user lives in: **draft and fix my text in place, and do the app's tedious
job without switching apps** (no summaries or explanations: rejected). Triggered where you are; the result lands back there.
No row may repeat a native gesture (right-click, ⌘C, a click). Status: **have** = built, **new** = needs approval.

## Outlook (Outlook Web in Chrome, Outlook desktop)

| When | Row | Does | Output | Status |
|---|---|---|---|---|
| Typing in a message | Fix spelling and grammar | your part only (never the quoted thread), wording kept | replaced in place, Outlook formatting | have |
| Typing in a message | Polish | rewrites your part: clear, professional, same meaning | preview, ⏎ replaces | have |
| Typing in a message | Rewrite as… | asks how to change it (shorter, more direct, decline politely, push back on the date) → rewrites your part only | preview, ⏎ replaces, Outlook formatting | have |
| Typing in a reply | Draft reply from my notes | reads the thread + your rough notes ("yes, friday, ask for budget") → full reply in your voice | preview, ⏎ replaces your notes | have |
| Typing (clipboard holds Markdown) | Paste Markdown as Outlook formatting | converts clipboard Markdown via `mdgen email` (no agent) and pastes Outlook HTML at the cursor; clipboard restored | pasted in place, no preview | have |
| Typing (desktop) | Polish into an Outlook draft | polish → new .eml draft opened in Outlook | Outlook draft window | have |

## Webex

| When | Row | Does | Output | Status |
|---|---|---|---|---|
| Typing a message | Polish this message | grammar + tone, Webex markdown kept valid | preview, ⏎ replaces | have |
| Typing a message | Rewrite as… | asks how to change it → rewrites keeping Webex markdown valid | preview, ⏎ replaces | have |
| In a chat | Files in this chat… | pick a file → ~/Downloads/Webex/<chat>/, no Webex pop-ups; images open in Lens | file saved / viewer | have |

## Chrome

| When | Row | Does | Output | Status |
|---|---|---|---|---|
| Anywhere in Chrome | Switch to a tab or bookmark… | fuzzy over open tabs + bookmarks | tab in front | have |

## Terminal (Ghostty)

| When | Row | Does | Output | Status |
|---|---|---|---|---|
| Path selected / under mouse | Attach to a Webex chat… | file waits in the chat's message box, never sent | Webex | have |
| Path selected / under mouse | Attach to Outlook | local file attached to frontmost/new Outlook draft (desktop AppleScript or Outlook Web verified ⌘V), never sent | Outlook | have |
| Path selected / under mouse | Send to server (scp)… / Download from server (scp)… | server picker (~/.ssh/config + Lens servers) | file moved | have |
| Text selected | Share to Webex as code… | selection waits in the chat's message box as a fenced code block (```), never sent | Webex | have |
| Anywhere | Download a file from a server (scp)… | server → path → ~/Downloads, never overwrites | file saved | have |

## Finder (files selected)

| Row | Does | Status |
|---|---|---|
| Attach to a Webex chat… | files wait in the chat's message box, never sent | have |
| Attach to Outlook | files attached to frontmost/new Outlook draft (desktop AppleScript or Outlook Web verified ⌘V), never sent | have |
| Send to server (scp)… | server picker → folder | have |
| Make Outlook draft from Markdown | .md → .eml draft opened in Outlook | have |

## How Lens reads each app (so every row is buildable)

- Outlook Web / Chrome pages: Accessibility text of the focused field and the page (Chrome web accessibility on).
- Outlook desktop: Accessibility text of the compose body / reading pane.
- Webex: REST API with your token (Webex blocks screen capture, so no OCR there).
- Ghostty: Accessibility text of the selection / visible screen.
- Agent: the existing `mdgen` / herdr "email" agent (Claude); one prompt per row, logged in `lens.log`.

## Not doing

Summarize thread/ticket/page, catch me up, explain error, ask about page (rejected 2026-12-05).

Copy link/address/key/path, open link, new email, SSH, UPPERCASE and other text tricks, anything a right-click or
⌘C already does, rows for apps you don't use.
