# Lens Actions (Per App)

```bash
⌃⌥⇧⌘Space (hyper+space)    # over any supported app: shows only the rows that fit right now
```

Goal: **draft and polish text, and handle app-specific file chores without switching apps or fighting native tools**.

## Email (Outlook desktop, Outlook Web, and Gmail)

| When | Row | Does | Output |
|---|---|---|---|
| Writing in a message body | **Grammar fast…** | Polishes your part only (signatures and quoted threads untouched) with Sonnet or Haiku: one fresh `claude -p`, about 1.3 s | Written in the window; the copy buttons put it on the clipboard |
| Typing in a reply | **Grammar fast…** + Thread context | Reads your rough notes + the quoted thread (or the reading pane) as read-only context → full reply in your voice | Written in the window; `⌃C` copies it |
| Clipboard holds Markdown *(Outlook only)* | **Paste Markdown as formatted email** | Converts clipboard Markdown via `mdgen email` (no AI) and pastes formatted HTML at the cursor | Instant at cursor, ranked #1 |
| Messy bold/underlined/shadowed text | **Strip formatting** | Removes bold, underline, shadows, and foreign fonts/sizes (selection or your message; signature & quoted thread untouched) via Paste and Match Style (`⌥⇧⌘V`), resetting to default email font/size | Instant, no AI |

## Webex (100% token-free)

| When | Row | Does | Output |
|---|---|---|---|
| Writing a message | **Grammar fast…** | Polishes your text; **Copy for Webex** keeps Webex Markdown and line breaks intact | Written in the window; copy on request |
| In any chat | **Attach recent file to this chat…** | Pick a file modified in the last 14 days (Downloads/Desktop/Documents) → pasted into open chat box, never sent | Webex message box |

## Terminal (Ghostty, Terminal, iTerm2)

| When | Row | Does | Output |
|---|---|---|---|
| Local path selected, under mouse (AX line), or cwd-resolved via `rex` | **Upload `{entity}` to server…** | Pick SSH host (active `ssh` host + MRU first from `~/.ssh/config`) → destination folder (MRU pre-filled) | Background `scp` upload |
| Remote path selected or under mouse | **Download `{entity}` from server…** | Pick SSH host (active `ssh` host + MRU first) → `~/Downloads` (never overwrites) | Background `scp` download |

## Finder (files selected)

| When | Row | Does | Output |
|---|---|---|---|
| Any files selected | **Upload selected files to server…** | Pick SSH host (MRU first) → destination folder (MRU pre-filled) | Background `scp` upload |
| Only `.md` / `.markdown` selected | **Open Markdown as Outlook draft** | Converts Markdown via `mdgen email --open` into an `.eml` draft opened in Outlook | Outlook draft |

## Anywhere

| When | Row | Does | Output |
|---|---|---|---|

## grammar-fast (Grammar fast…)

Apps: email, Webex, browsers, Slack, Teams, Notes, TextEdit, Messages, terminals. `run = "lens:grammar-fast"`: opens the
paste box (`.grammarFast`); ⌘⏎ runs one fresh, stateless `claude -p` with Sonnet (or Haiku) (`GrammarAgent` → `GrammarDirect`: text on stdin, answer as JSON on stdout, no session, no request file), `GrammarFast.check` guards the answer, the result is saved as a file and
the copy buttons put it on the clipboard. While it runs the window shows `Polishing · <model> · N s` and Cancel; an error shows one sentence and Retry. (The live checker and `review-issues` were removed 2026-12-31.) Not a `{file}` command, so it has no `mdgen` template.
