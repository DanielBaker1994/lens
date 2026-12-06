# Brief: two approved rows (2026-12-05)

1. **Attach to Outlook email** — from a path selected/under the mouse in Ghostty (`entity = "path"`, local files only)
   and from Finder's selected files. Outlook desktop running: attach to the frontmost draft if one is open, else a new
   draft, via Outlook's AppleScript (`make new attachment … with properties {file: POSIX file …}` on the outgoing
   message). Outlook Web in Chrome: open the compose tab (or leave the one in front), put the files on the pasteboard
   as file URLs, verify via Accessibility that the compose body is focused, then ⌘V (Outlook Web attaches pasted
   files); otherwise leave files on the clipboard and say so. Never send. Rows: `path-outlook`, `finder-outlook`.
2. **Share to Webex as code** — Ghostty with text selected (`input = "selection"`): pick a chat (existing
   `lens:webex-rooms` picker), then the selection waits in the chat's message box as a fenced code block (```), never
   sent; reuse the attach path (open chat via `webexteams://`, verify the compose box via Accessibility, paste text).
   Row: `terminal-webex-code`.

Rules: follow docs/ACTIONS.md conventions (short titles, app-gated, no generic rows), add both to docs/ACTIONS.md
and README, unit tests for gating and code-block formatting (trailing newline, existing ``` inside the text), reuse
TextIO/Webex code, one-line comments. Same hard constraints as IMPLEMENT-BRIEF.md (no live desktop driving, nothing
outside ~/src/lens, no push/release). `make test` + `make app` green; you cannot commit. Finish with
docs/review/ATTACH-SHARE-HANDOFF.md (changes, tests, what Claude should test live).
