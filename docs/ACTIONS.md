# Lens actions: per app (proposal v2, 2026-12-05)

```bash
hyper+space      # over any app below: shows only that app's rows, in this order; ⏎ runs the top one
```

Goal: what integrated AI (Copilot in Outlook/Excel, Apple Writing Tools, Webex AI Assistant, Gemini in Chrome,
Rovo in Jira) gives a user, for the apps this user lives in: **summarize what I'm looking at, draft from it, fix
my text in place, explain it, do the app's tedious job**. Triggered where you are; the result lands back there.
No row may repeat a native gesture (right-click, ⌘C, a click). Status: **have** = built, **new** = needs approval.

## Outlook (Outlook Web in Chrome, Outlook desktop)

| When | Row | Does | Output | Status |
|---|---|---|---|---|
| Typing in a message | Fix spelling and grammar | your part only (never the quoted thread), wording kept | replaced in place, Outlook formatting | have |
| Typing in a message | Polish | rewrites your part: clear, professional, same meaning | preview, ⏎ replaces | have |
| Typing a reply | Draft reply from my notes | reads the thread + your rough notes ("yes, friday, ask for budget") → full reply in your voice | preview, ⏎ replaces your notes | new |
| Reading a message or thread | Summarize this thread | key points, what's asked of **you**, dates/deadlines | popup; ⌘C copies | new |
| Typing (desktop) | Polish into an Outlook draft | polish → new .eml draft opened in Outlook | Outlook draft window | have |

## Webex

| When | Row | Does | Output | Status |
|---|---|---|---|---|
| Typing a message | Polish this message | grammar + tone, Webex markdown kept valid | preview, ⏎ replaces | have |
| In a chat | Catch me up | unread (or last day) of this chat via the Webex API: decisions, asks of you, links | popup; ⌘C copies | new |
| In a chat | Files in this chat… | pick a file → ~/Downloads/Webex/<chat>/, no Webex pop-ups; images open in Lens | file saved / viewer | have |

## Chrome (any page; Jira pages get the Jira row first)

| When | Row | Does | Output | Status |
|---|---|---|---|---|
| On a Jira ticket | Summarize this ticket | description + comments → where it's at, blockers, what's asked of you | popup; ⌘C copies | new |
| On any page | Ask about this page… | type a question; answers from the page text (docs, PRs, Confluence pages) | popup | new |
| Anywhere in Chrome | Switch to a tab or bookmark… | fuzzy over open tabs + bookmarks | tab in front | have |

## Terminal (Ghostty)

| When | Row | Does | Output | Status |
|---|---|---|---|---|
| Text selected (or last output) | Explain this error | what failed, likely cause, the command to fix it | popup; ⌘C copies the fix | new |
| Path selected / under mouse | Attach to a Webex chat… | file waits in the chat's message box, never sent | Webex | have |
| Path selected / under mouse | Send to server (scp)… / Download from server (scp)… | server picker (~/.ssh/config + Lens servers) | file moved | have |
| Anywhere | Download a file from a server (scp)… | server → path → ~/Downloads, never overwrites | file saved | have |

## Finder (files selected)

| Row | Does | Status |
|---|---|---|
| Attach to a Webex chat… | files wait in the chat's message box, never sent | have |
| Send to server (scp)… | server picker → folder | have |
| Make Outlook draft from Markdown | .md → .eml draft opened in Outlook | have |

## How Lens reads each app (so every row is buildable)

- Outlook Web / Chrome pages: Accessibility text of the focused field and the page (Chrome web accessibility on).
- Outlook desktop: Accessibility text of the compose body / reading pane.
- Webex: REST API with your token (Webex blocks screen capture, so no OCR there).
- Ghostty: Accessibility text of the selection / visible screen.
- Agent: the existing `mdgen` / herdr "email" agent (Claude); one prompt per row, logged in `lens.log`.

## Not doing

Copy link/address/key/path, open link, new email, SSH, UPPERCASE and other text tricks, anything a right-click or
⌘C already does, rows for apps you don't use.
