# Lens Actions (Per App)

```bash
⌃⌥⇧⌘Space (hyper+space)    # over any supported app: shows only the rows that fit right now
```

Goal: **draft and fix text in place, and handle app-specific file chores without switching apps or fighting native tools**.

## Email (Outlook desktop, Outlook Web, and Gmail)

| When | Row | Does | Output |
|---|---|---|---|
| Typing in a message body | **Fix spelling & grammar** | Fixes spelling/grammar in your part only (signatures and quoted threads untouched); uses Apple's on-device Foundation Models (~0.7 s warm, zero Markdown) when available, else `mdgen polish` | Instant in new drafts, diff preview in replies |
| Typing in a message body | **Polish or rewrite…** | Empty `⏎` polishes; or pick a recent instruction / type a custom one (`shorter`, `more direct`, `decline politely`) | Diff preview, `⏎` replaces |
| Typing in a reply | **Grammar fast…** + Thread context | Reads your rough notes + the quoted thread (or the reading pane) as read-only context → full reply in your voice | Written in the window; `⌃C` copies it |
| Clipboard holds Markdown *(Outlook only)* | **Paste Markdown as formatted email** | Converts clipboard Markdown via `mdgen email` (no AI) and pastes formatted HTML at the cursor | Instant at cursor, ranked #1 |
| Messy bold/underlined/shadowed text | **Strip formatting** | Removes bold, underline, shadows, and foreign fonts/sizes (selection or your message; signature & quoted thread untouched) via Paste and Match Style (`⌥⇧⌘V`), resetting to default email font/size | Instant, no AI |

## Webex (100% token-free)

| When | Row | Does | Output |
|---|---|---|---|
| Typing a message | **Fix spelling & grammar** | Fixes spelling/grammar keeping Webex Markdown and line breaks intact | Instant or diff preview |
| Typing a message | **Polish or rewrite…** | Empty `⏎` polishes; or rewrites keeping valid Webex Markdown, no email greeting/sign-off | Diff preview, `⏎` replaces |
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
| Jira key selected or under mouse (`jira_url` set) | **Open Jira `{entity}`** | Opens `$LENS_JIRA_URL/browse/{entity}` | Default browser |

## grammar-fast (Grammar fast…)

Apps: email, Webex, browsers, Slack, Teams, Notes, TextEdit, Messages, terminals. `run = "lens:grammar-fast"`: opens the
paste box (`.grammarFast`); ⌘⏎ runs the Haiku agent headless (`GrammarAgent`), `GrammarFast.check` guards its file, the
clipboard gets the text. Not a `{file}` command, so it has no `mdgen` template.
