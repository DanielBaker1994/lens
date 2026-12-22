# Lens: every feature and flow (as built, 2026-12-05)

```bash
hyper+space                      # open Lens over the app in front (or click the Lens button in the window's corner)
~/.dotfiles/setup.sh apps lens   # install / update on a Mac
Lens items                       # from a terminal: the rows Lens would offer for the app in front
```

Lens is a small popup that appears over the app you are in and offers only the actions that fit that app and what
you are doing in it: fixing or rewriting your email text in place, drafting a reply from notes, pasting Markdown as
Outlook formatting, getting files in and out of Webex, attaching files to Outlook or Webex, and moving files to
servers. It never sends anything on your behalf, never edits the quoted thread of an email, and logs every step.

Screenshots of these flows: the "Lens in action" artifact. Spec of the rows: `docs/ACTIONS.md`.

---

## 0. Pills, Tools home and Recent (2026-12-12)

`hyper+s` opens on the tab you last ran something from (**Tools** at first) (rows 1–5: Create File, Grammar fast…, SSH & SCP, Format Text, Find Window; then the app in front's rows under `IN <APP>`, numbered on from 6; Pane Shot is one of a terminal's rows there, never a global one). `⌘K` opens a searchable, Raycast-style action menu for the highlighted row or open panel; bare `1`–`9` / `⌘1`–`⌘9` run a row; `hyper+space` always opens on Tools. Tabs: Tools · Recent Files · Recent Screenshots, one fixed size, centred on the screen with the mouse. Tab / ⇧Tab = next / previous pill; Space marks; Esc = clear filter, back, close. **Recent** replays the FSEvents journal from the saved event id, fills gaps and cross-checks (every 5 minutes) from Spotlight, covers `~`, OneDrive / Dropbox / Google Drive (not iCloud Drive), git-repo dot folders and `[recent] include`, Lens's screenshot folder and `$TMPDIR` documents, shows a coverage line, and ends a filtered list with `Not here? Search all files changed today (⌘F)`. Screenshot: `docs/images/tools-pill.png`.

---

## 1. Opening Lens

### 1.1 The hotkey

- **hyper+space** (⌘⌃⌥⇧ + Space; set by `hotkey` in settings) opens Lens over the app in front. Pressing it again,
  or Esc, closes it.
- Lens reads where you are **before** it opens (app, focused field, selection, page URL, thing under the mouse), so
  the rows match that exact spot.

### 1.2 The Lens button

- A small Liquid-Glass lens button sits on the **left edge of the window, a little above the middle** (half outside the
  window when the screen has room, 70 % opacity at rest) of: Outlook desktop,
  Outlook Web in Chrome (only when the page is Outlook Web), Webex, Ghostty, Finder.
- **Click it** = exactly the same as hyper+space. It never takes focus away from your message, so the field you
  were typing in is still the one Lens works on. It takes the first click even though Lens is not the active app.
- **× on its corner** (shown only while the mouse is over the button) hides it until you leave that app and come back (switching to another app and back brings it
  back). It is not a permanent off switch.
- **Menu bar → Lens button in ▸** has one tick per app (Outlook, Outlook Web (Chrome), Webex, Ghostty, Finder). All
  on by default. Stored by Lens itself (not in settings.toml). That is the only setting for the button.
- It hides while the Lens popup is open, and moves with the window (checked about twice a second).

### 1.3 The popup

- Opens over the app you're in, beside the Lens button, sized to what it shows: the list fits its rows (no scrolling up
  to 10), the preview of a rewrite takes most of the window (85 % of it, kept inside it) so the whole reply and its diff
  fit. The search field shows only where typing does something (list, pickers, ask steps).

- **Header line:** the app and what Lens sees there, e.g. `Google Chrome · outlook.office.com · field, 1415 chars`,
  `· 54 chars selected`, `· path …/report.pdf`, `· jira PAY-1234`.
- **Search field:** type to filter the rows (fuzzy, words in any order).
- **Rows:** only what fits here, best first; ⏎ runs the highlighted row; ↑↓ move; Esc steps back one level (from a
  preview to the list, from a second picker to the first) and closes from the list.
- **Steps an action can have:** a **picker** (choose a chat, a file, a server), an **ask** step (type an
  instruction or a path), a **spinner** while it works (Esc cancels and kills the running job), a **preview** with
  Diff / Final and Replace in app (⏎) / Copy (⌘C), or a short **message** when done.
- When nothing fits: "No actions for <app> here" with a one-line hint. If Accessibility is off, the header shows a
  button that raises the macOS prompt.

### 1.4 The menu bar

Show Lens · Show over the app in front in 3 s · Copy last pre-edit text (Undo) (after a replace) · Lens button in ▸ ·
Servers… · Connect Webex… / Webex (connected)… · Edit ~/external/lens/settings.toml · Reload settings (⌘R) ·
Permissions (Accessibility ✓/✗, Screen Recording ✓/✗) · Open log · Quit. It also lists problems: hotkey taken,
settings errors, `mdgen` or `rex` missing.

---

## 2. How Lens decides what to offer

Each row is tied to an app and a situation. Lens looks at:

| Signal | Read how | Used for |
|---|---|---|
| App in front | macOS | every row is limited to its apps |
| Page URL (Chrome) | Accessibility of the web page | Outlook Web rows only on `outlook.office.com`, `outlook.office365.com`, `outlook.live.com`, `outlook.cloud.microsoft`, `outlook.office365.us` (and Gmail for the writing rows) |
| Focused field | Accessibility role and value | writing rows only in a message body (`AXTextArea`), never a search box or subject line |
| Quoted thread in the field | reply-header detection (Outlook `From:/Sent:` block, `On … wrote:`, `-----Original Message-----`, forwards) | Thread context in Grammar fast reads it; "your part only" for every writing row |
| Selection | Accessibility (text fields and web text) | a selection narrows a writing row to just that text |
| Thing under the mouse / selected | Accessibility text near the pointer | local or remote file paths, Jira keys |
| Finder selection | Accessibility of Finder's list | Finder rows; the .eml row only for Markdown files |
| Clipboard | pasteboard text | Paste Markdown only when the clipboard holds Markdown |
| Webex connected | token present and not rejected | Webex file rows; otherwise Connect Webex |
| `jira_url` set | settings | Open Jira ticket |

---

## 3. How the writing rows behave (Outlook and Webex)

These rules apply to Fix spelling and grammar, Rewrite as… and your own prompts.

- **Your part only.** In a reply, Lens splits the message at the reply header. Only the text above it (your part)
  is sent to the agent and replaced. The quoted thread is never sent for rewriting and never pasted over.
- **The agent.** Lens runs `mdgen polish` (your existing pipeline; Claude via your mdgen email agent) with a
  per-row instruction. Then, for Outlook, `mdgen email` turns the result into Outlook formatting (HTML) so bold,
  lists, links and paragraphs survive the paste. Typical time: 6–9 s for a rewrite plus about 1–3 s for the HTML.
- **Paragraphs.** Web editors report each typed line as one line break; Lens sends them as paragraphs so the
  rewrite and the Outlook formatting keep your paragraph structure.
- **Preview.** Shows the result with Diff (red removed, green added) or Final. ⏎ = Replace in app, ⌘C = copy
  (with Outlook formatting), Esc = back. Fix spelling and grammar skips the preview on a fresh message (no quoted
  thread) and pastes straight away; on replies it shows the preview.
- **Fix spelling and grammar changes only the words that changed.** Lens selects each corrected word in place and
  types the fix (no clipboard), last first, so your paragraphs, fonts, links and signature stay exactly as they were.
  Each selection is confirmed against the expected word before typing; if one can't be confirmed, Lens stops and puts
  the fully fixed text on the clipboard.
- **Plain text stays plain.** Outlook HTML (`mdgen email`) is used only when your text or the result is Markdown
  (lists, **bold**, headings, links); otherwise the result is pasted as plain text in the app's own font.
- **Putting it back** (Rewrite). Lens brings the app back to the front and selects exactly your part:
  - plain text fields: by character range;
  - Outlook Web / web editors: Chrome only accepts its own text markers, so Lens finds your part in the page text
    by its first and last words and selects that, then checks the selection is exactly your text before pasting;
  - a selection you made: Lens restores that selection (Chrome's own marker) before pasting.
- **Safety checks before every paste.** Lens refuses to paste, leaves your text alone and puts the result on the
  clipboard (with a plain message) when: the app is no longer in front; the focused element changed or is not
  editable; your text changed while the agent ran; your selection reaches into the quoted thread; the reply
  boundary is unclear; or your part could not be selected exactly.
- **Undo.** After a replace, menu bar → Copy last pre-edit text puts your original text on the clipboard. ⌘Z in the
  app also undoes the paste.
- **Clipboard.** Lens saves your clipboard before it pastes and restores it afterwards (except where it says the
  result is on the clipboard).

---

## 4. Flows by app

Each flow: when it is offered, what you do, what Lens does, what you get, what can go wrong, and how far it is
tested. "Copy" = the Outlook Web copy in `Tests/fixtures/` (real Outlook Web markup, no login).

### 4.1 Outlook (Outlook Web in Chrome, Outlook desktop)

#### Fix spelling and grammar
- **Offered:** typing in a message body. Top row, so hyper+space then ⏎ runs it.
- **You:** hyper+space (or the Lens button) → ⏎. On a reply: look at the preview → ⏎.
- **Lens:** reads your part (or your selection) → grammar-only instruction ("fix spelling, grammar and punctuation
  only; keep the wording, tone, length and every line break") → changes only the corrected words in place.
- **Result:** fresh message: fixed straight away, no preview. Reply: diff preview, then the words are fixed in place;
  formatting, signature and quoted thread untouched.
- **Fails safe:** see section 3 (result on clipboard, your text untouched).
- **Tested:** on the copy, reply and new message, through the real app.

#### Rewrite as…
- **Offered:** typing in a message body (second row).
- **You:** pick it → type how it should change (shorter, more direct, decline politely, push back on the date) or
  press ⏎ with nothing typed to polish (clear, professional, same meaning; fixed 2026-12-06: an empty ⏎ used to do
  nothing) → preview → ⏎.
- **Lens:** your part + your instruction → `mdgen polish` → Outlook formatting → replaces your part.
- **Result:** the rewritten text in place; quoted thread untouched.
- **Tested:** on the copy: "shorter, more direct" and an empty instruction on a reply.

#### Grammar fast with Thread context (Outlook)
- **Offered:** Grammar fast… with Outlook (desktop) or Outlook Web in front. Replaces the old "Draft reply from my notes" row.
- **Lens reads (when the window opens):** the quoted chain under your text in the reply body, else the text of the message
  or conversation open in the reading pane (Accessibility, ≤ 0.4 s, newest ~40 000 characters, never attachments).
- **You:** a chip **Thread context ⌘T** (on by default) and `Thread: 4 messages · Anna, Raj, you · 1.2k words`; click the line
  to see exactly what is sent. Type a finished draft, rough notes ("say yes to thursday, ask raj for the numbers") or nothing,
  then ⌘⏎.
- **Lens:** writes the thread to a temporary file next to the request (`polish FILE with context CTXFILE`; the agent also reads
  the bundled `thread-context.md`); only your text may be edited, the thread file must come back unchanged; the file is deleted
  after the run. Apple FM cannot use it: Sonnet runs and the summary says so.
- **Result:** the reply body under the box (`Replied with thread · 2.4s · Sonnet · 4 messages`); never the quoted thread (a
  reply that repeats it is refused). ⌃C copies it, ⌘E opens it as an Outlook draft.
- **Tested:** Outlook Web fixtures `#thread` and `#pane` with the stub agent; desktop Outlook untested.

#### Paste Markdown as Outlook formatting
- **Offered:** typing in a message body **and** the clipboard holds Markdown (headings, `**bold**`, lists, links,
  code fences).
- **You:** copy Markdown (from an AI chat, nvim, the terminal) → click where it should go → hyper+space → the row.
- **Lens:** `mdgen email` on the clipboard text (no agent) → pastes the formatted HTML at the cursor → restores
  your clipboard.
- **Result:** formatted text at the cursor in under a second; no preview.
- **Tested:** on the copy.

### 4.2 Webex

#### Rewrite as…
- **Offered:** typing a Webex message.
- **You:** pick it → type an instruction, or ⏎ alone to polish → preview → ⏎.
- **Lens:** rewrites the message keeping Webex markdown valid (lists, bold, code, links); no greeting or sign-off
  added. The whole message is replaced; nothing is sent.
- **Tested:** not in a signed-in Webex.

#### Files in a chat…
- **Offered:** in Webex, connected.
- **You:** pick the chat → pick the file (name, size, sender, date; up to the last 40 files).
- **Lens:** lists files through the Webex API (metadata fetched 6 at a time, 5 s timeout each), downloads the file
  directly: no Webex pop-ups or save dialogs.
- **Result:** saved to `~/Downloads/Webex/<chat>/`, adding " (2)" instead of overwriting. Images open in Lens's
  viewer; other files open in their app. Esc during loading cancels; Esc in the file list goes back to chats.
- **Fails safe:** an expired token (401) shows Connect Webex again instead of an error.
- **Tested:** against a mock Webex API only.

#### Attach a file to this chat…
- **Offered:** in Webex, always (no token needed). **You:** pick a recent file. **Lens:** back to Webex, checks the
  message box of the chat you're in has focus, pastes the file; you press Enter. No chat picker.

#### (old) Attach a recent file to a chat…
- **Offered:** replaced by "Attach a file to this chat…" (2026-12-06).
- **You:** pick a file changed in the last 14 days (Downloads, Desktop, Documents) → pick the chat.
- **Lens:** opens the chat (`webexteams://`), waits until Webex's message box has focus (checked through
  Accessibility, up to 2.5 s), pastes the file.
- **Result:** the file waits in the message box as an attachment. **You** press Enter to send.
- **Fails safe:** if the message box isn't focused (or is a search box), Lens does not paste; the file stays on the
  clipboard and Lens says so.
- **Tested:** the refusal path against the real (signed-out) Webex app; the attach itself needs a signed-in Webex.

#### Connect Webex
- **Offered:** in Webex when not connected, or after the token expired.
- **You:** paste a Webex personal token once. Stored in the macOS Keychain (`lens-webex`). Disconnect is in the
  same window.
- **Note:** personal tokens last 12 hours; when one is rejected, this row comes back.

### 4.3 Ghostty (terminal)

#### Attach <path> to Outlook
- **Offered:** a local file path selected or under the mouse in the terminal.
- **Lens:** Outlook desktop running → adds the file to the draft in front, or a new draft (AppleScript). Otherwise
  Outlook Web in Chrome → brings the compose tab to the front (your `outlook_url`, else
  `https://outlook.cloud.microsoft/mail/deeplink/compose`), checks the message body has focus, pastes the file.
- **Result:** attached, nothing sent; clipboard restored. If the body isn't focused: file on the clipboard + message.
- **Tested:** the Outlook Web path on the copy (from Finder); Outlook desktop untested.

#### Attach <path> to Webex…
- **Offered:** a local file path selected or under the mouse in the terminal; Webex connected.
- **You:** pick the chat. **Lens:** same attach as above (message box checked, never sent).

#### Share to Webex as code…
- **Offered:** text selected in the terminal; Webex connected.
- **You:** pick the chat. **Lens:** wraps the selection in a Markdown code block (the fence widens if the text
  already contains ```), opens the chat, checks the message box, pastes it.
- **Result:** the code block waits in the message box; you press Enter.
- **Tested:** formatting by unit tests; Webex paste needs a signed-in Webex.

#### Send <path> via scp…
- **Offered:** a local path selected or under the mouse in the terminal.
- **You:** pick the server → type the folder (default `~`).
- **Lens:** first opens one shared ssh connection to the server (`ssh -fN`, kept 10 min), then
  `scp -r -o ConnectTimeout=10` over it. A key passphrase / PIN is asked in Lens's own panel: it comes up in front
  with the keyboard (just type, ⏎ = OK, Esc = Cancel) and cancels itself after 2 min unanswered; a touch prompt shows
  a notice. Later transfers to that server within 10 min ask nothing. No time cap on the copy; it runs in the
  background (menu bar shows it, Cancel there, a notification when done).
- **If the connection can't be opened** (cancelled, wrong passphrase, no login within 2.5 min) ssh is stopped and the
  error says why; the log line has the exact `ssh … -fN` command to try in a terminal.
- **Result:** "Sent to server:folder" or a clear error (can't connect, auth, path).
- **Servers offered:** your Lens servers (menu bar → Servers…, stored in `~/external/lens/ssh_config`) first, then
  the hosts in `~/.ssh/config` and its Includes.

#### SCP remote → local / SCP local → remote (one scp line, approved 2026-12-11; replaced Upload files to server… / Download files from server…)
- **Offered:** SCP remote → local in an `ssh` pane or once Lens knows server folders (`download-ready`); SCP local →
  remote in local panes with files on screen (`local-screen-files`) and in Finder with files selected. Old words still
  find them (`upload`, `download`, `send`, `fetch`, `scp`). Menu bar group C has both (**SCP Remote → Local…**, **SCP
  Local → Remote…**; Finder only the second).
- **The line** (920 pt, the one step wider than the palette), in scp's order, small labels above each part:
  `[Server] : [Remote path] → [Save to (this Mac)]` and `[Send (this Mac)] → [Server] : [Remote path]`; the command it
  runs shows underneath. Send = the marks from the Mark-files picker (opened first in a terminal), a set, or Finder's
  selection.
- **Keys:** `⌃Y` completes: the rest of the first match is greyed after the caret, `⌃Y` (or `→` at the end) takes it;
  on an empty part (or no ghost; also when the typed text already names a choice) `⌃Y` opens the list and each further
  `⌃Y` steps down and fills the part, `↑↓` too. `Tab` / `⇧Tab` next / previous part (never completes). `⏎` copies (in
  Server: takes the ghost / row and goes to Remote path). `⌃R` swaps direction (server and path kept). `Esc` closes an
  open list (the typed text comes back), then goes back. `⌫` on a highlighted path forgets it. `⌃Y` in Send goes back
  to marking. Typing filters only: starts first, then contains.
- **Server rows:** this pane's server, ssh.ini, recent, `~/.ssh/config`, each saying where it comes from;
  `password` for a `[pam]` server (its Password box shows after ⏎, skipped while a shared connection is open).
- **Remote path rows:** only Lens's history, never a server listing: every path copied to or from that server (files
  and folders), newest first, `↓ downloaded · 2 h ago` / `↑ uploaded · last week` / `↑↓ both` and `· N×`; then what
  older Lens versions remembered (`used · …`), then the server's ssh.ini folders. Stored as `remoteTransfers` in
  `history.json`; every successful copy, both directions, is recorded.
- **Save to:** completes folders on this Mac (the typed folder's subfolders, recent local folders, Downloads / Desktop
  / Documents); default `~/Downloads/`; made when missing; nothing is overwritten (`name (2).ext`).
- **A whole set on its own:** entering Remote path fills `<recent folder>/NAME`; Lens runs `mkdir -p` on the server first.
- **Also:** File Sets window right-click **Upload…**, menu bar **File Sets ▸ NAME ▸ Upload to Server…**, palette set
  menus: the same line with the set in Send. Menu bar **Folders & Paths ▸** a server folder: SCP remote → local at
  that folder. `Lens sets upload NAME --to HOST:/path` (makes the folder; a `[pam]` password from stdin).
- **Engine:** unchanged underneath (shared connection, askpass panel, background jobs, Activity, Retry).
- **Tested:** in the lens-test VM against `selftest` (utm's port forward was down): a download and a two-file upload,
  screenshots in `docs/review/scp-line/`.

#### Drag a file set into this page… (Chrome, Edge, Safari, Brave; added 2026-12-09)
- **Offered:** any web page except webmail (Outlook Web and Gmail keep **Attach a file set…**), once a file set exists.
- **You:** pick a set; its files appear beside the page. Drag a row (or several marked rows) into an upload box, a chat,
  a ticket, a form. ⏎ copies the files, ⌘C their paths.
- **Also:** the browser's ⚙ menu has **Open File Sets…**; the File Sets window drags into the page the same way.

#### Download <path> via scp…
- **Offered:** a path under the mouse in the terminal that does not exist on this Mac (e.g. in remote logs).
- **You:** pick the server. **Result:** saved to `~/Downloads`, adding " (2)" instead of overwriting.

#### Download a file via scp…
- **Offered:** anywhere in the terminal.
- **You:** pick the server → type the path on the server. **Result:** as above.
- **Tested:** against the UTM test VM: second copy became " (2)", unreachable host failed after 10 s.

#### SSH to server… (added 2026-12-09)
- **Offered:** in every terminal (Ghostty, Terminal, iTerm, Rex). Typing `ssh` or a server's name finds
  it. Not global: it belongs to the terminal. Without Rex the row says **Needs Rex** and does nothing.
- **You:** Server (completions from `~/.ssh/config` + Includes and ssh.ini, recently used first, any name allowed;
  the most recent one is highlighted, ⏎ takes it) → `Tab` → Panes (1–8, empty = 2) → `Tab` → `Log in with a password`
  (checkbox for any server that is not `[pam]`; `Space` toggles, off on every open, never remembered; CLI `--password`) →
  Password (a server matching a `[pam]` line in ssh.ini, or with the box on; hidden, `⌘V` pastes, one trailing line
  break is dropped) → `⏎`.
- **Lens:** kills the Rex session labelled with the server (always a new session), makes one with `rex new SERVER`
  (`--env LENS_SSH_INI` / `SSH_AUTH_SOCK` on the session and every split), splits it down with `rex split --split=below`
  into equal rows (whole percents), types `Lens ssh SERVER` into each block (`rex send` + `send-key enter`, 0.4 s apart:
  servers and port forwards that drop simultaneous logins), asks Rex.app to show the session (`session.select`; needs
  Remote Control turned on in Rex's settings, else open it yourself) and brings Rex's window to the front (AeroSpace
  `focus --window-id` when it runs, else the app is activated).
- **`Lens ssh SERVER`:** with an `[rc]` match `ssh -t SERVER 'exec bash --rcfile <(echo BASE64 | base64 -d) -i'`,
  else plain `ssh SERVER`. `[pam]` servers: the password from the app's handoff socket (memory only, one fetch per
  pane, 60 s, zeroed), then `sshpass -e [-P prompt] ssh -o PubkeyAuthentication=no -o
  PreferredAuthentications=keyboard-interactive,password …` with SSHPASS in that process only. Wrong password: "Wrong
  password for SERVER: run SSH to server again". A further prompt after the password (OTP) or a new host key: plain
  interactive ssh takes over.
- **SCP to or from a `[pam]` server:** after ⏎ on the SCP line, the same Password box once (skipped while a
  shared connection is open); the connection opens with it through `Lens pam-run` (sshpass), the copy reuses it.
- **CLI:** `Lens ssh-space SERVER [PANES]` (password from stdin, no echo).
- **Tested:** `Tests/vm/cases/ssh-space.sh` against utm-ubuntu (CLI and palette, rc file, a password-only user with a
  random password full of shell characters, wrong password).

### 4.4 Finder (files selected)

#### Attach selected files to Outlook
- Same as the terminal attach, for every selected file. **Tested:** on the Outlook Web copy.

#### Attach selected files to Webex…
- Pick the chat; files wait in the message box; you press Enter.

#### SCP local → remote
- The selection is Send on the SCP line (§4.3): type or `⌃Y` the server and remote folder, ⏎ copies.

#### Make Outlook draft from Markdown
- **Offered:** one or more `.md` / `.markdown` files selected (also when Finder's selection can't be read; the
  command then skips anything that isn't Markdown).
- **Lens:** `mdgen email` per file → an unsent `.eml` draft (`X-Unsent: 1`, subject from the first heading, HTML
  body) next to the file, opened in Outlook.
- **Tested:** produced a valid draft with bold and lists; Outlook desktop on this Mac isn't signed in, so the draft
  window itself is unchecked.

### 4.5 Anywhere

#### Open Jira <KEY>
- **Offered:** a bare ticket key (PAY-1234) under the mouse or selected, in any app, when `jira_url` is set.
  Common false positives (HTTP-2, S3-1, Q3-2026 …) are ignored.
- **Result:** `<jira_url>/browse/<KEY>` opens in your browser.

---

### 4.5b Grammar fast… (email, Webex, browsers, Slack, Teams, Notes, TextEdit, Messages, terminals)

- **Grammar fast…** (Tools row 2; keywords grammar, fast, polish, fix, spelling, paste, clipboard, haiku, sonnet, apple, fm) opens
  the one 800 × 592 card: an engine strip **Haiku ⌘1 · Sonnet ⌘2 · Apple FM ⌘3** (remembered; Apple FM is dimmed with the
  reason when it can't run on this Mac), a **Prompt ⌘P** pill, the text box (prefilled with the clipboard, all selected),
  **⌘⏎ polishes in the window**: a spinner with the engine's name, then the result under the text with
  `Polished · 1.2s · Haiku · 3 changes` (or the refusal inline). **The clipboard stays as it is until you copy**:
  the **Copy** button, `⌃C` / `⌘⇧C` (always), `⌘C` while the result has the keyboard → `Copied ✓`. Tab moves text ↔ result,
  `⌘E` opens the polished text as an Outlook draft, Esc closes the prompt view, then goes back.
- `⌘P` shows the prompt the engine follows (Haiku / Sonnet: `grammar-agent/CLAUDE.md`; Apple FM: `LocalAI`'s instructions), read-only.
- `⌘H` opens a slim history rail on the left (30 newest polishes, `~/Library/Application Support/lens/grammar-history.json`):
  click one to get its text, result and engine back (copy it, or re-polish with another engine); `+ New` (`⌘N`) starts afresh.
- The orb (and the pip) show working, then a **green ✓** (red ✕ on failure) until you next use Lens or 2 minutes. A polish that
  lands after you closed the window shows a toast and waits in the history.
- The agent: headless Haiku (low effort) with its own rules, `Contents/Resources/grammar-agent/CLAUDE.md` +
  `.claude/settings.json`, copied to `~/Library/Application Support/Lens/grammar-agent/` (rebuilt whenever the bundle's
  copy differs). Run with `claude -p` in that folder (no warm agent).
  Per request: a new file `req-*.md` there, `polish FILE`, Lens reads the file back; `/clear` before each.
- Guard before the clipboard changes: one wrapping ``` fence or pair of quotes is stripped; a preface ("Here's",
  "Sure", "I've", "Polished") the text did not have, front matter, or a result under 50 % / over 150 % of the length
  (texts over 40 characters) is refused: the clipboard keeps the original, the orb turns red, Activity says why and
  names the agent's file.
- Test stub: `LENS_GRAMMAR_AGENT=stub` (fixes "teh") or `stub-preface` (writes a preface: the guard refuses it).

## 5. Your own prompts

Add an action to `~/external/lens/settings.toml` with `prompt` instead of `run`; it shows up as a row in the apps
you list and behaves like Rewrite as… (your part only in email, preview, ⏎ replaces):

```toml
[[action]]
id = "status-update"
title = "Turn into a status update"
apps = ["com.microsoft.Outlook", "com.google.Chrome"]
prompt = "turn this into a short status update: done, next, blocked"
```

Any built-in row can be replaced by an action with the same `id`, or hidden with `enabled = false`.

---

## 6. Settings (`~/external/lens/settings.toml`)

| Key | Default | Does |
|---|---|---|
| `hotkey` | `"hyper+space"` | the shortcut |
| `jira_url` | none | turns on Open Jira ticket |
| `outlook_url` | `https://outlook.cloud.microsoft/mail/deeplink/compose` | where Outlook Web attach opens compose |
| `ocr` | `true` | read text under the mouse by OCR when Accessibility has none (needs Screen Recording; macOS re-asks periodically) |
| `grammar_badge` | `false` | Grammarly-style issue badge and underlines in email bodies |
| `webex_api` | Webex's API | only for testing against a mock |
| `[[action]]` | | your own rows (section 5) |

Menu bar → Reload settings applies changes.

---

## 7. Permissions

- **Accessibility** (read the app in front, select, paste) and **Screen Recording** (OCR only). Lens raises the
  macOS prompts itself at launch; `Lens permissions` walks the missing ones again (Accessibility, Screen Recording, Chrome Automation, Full Disk Access), one at a time. It never sends you into System Settings.

---

## 8. Logs and files

| What | Where |
|---|---|
| Log | `~/Library/Logs/lens/lens.log`: every popup (app, what Lens saw, rows offered), every step of an action (input size, exact command, exit code, seconds), each paste and why one was refused |
| Settings and your actions | `~/external/lens/settings.toml` |
| Your servers | `~/external/lens/ssh_config` (included from `~/.ssh/config`) |
| Webex token | Keychain item `lens-webex` |
| SSH to server… rc files | `~/external/lens/rc/` (named by ssh.ini `[rc]`) |
| Password handoff sockets | `~/Library/Caches/lens/handoff/` (0700; passwords only in memory) |
| Downloads | `~/Downloads/Webex/<chat>/`, `~/Downloads/` |
| Agent input / Outlook HTML | `~/Library/Caches/lens/` |

---

## 9. Command line and test hooks

```bash
Lens probe [--json]          # what Lens sees in the app in front
Lens items                   # the rows it would offer
Lens run ID [--pick V] [--input V] [--apply]   # run a row from the terminal (pasting needs the app: see dev-run)
Lens servers                 # the hosts the server pickers offer
Lens sets upload NAME --to HOST:/path   # a file set's files into a server folder (made first)
Lens ssh-space HOST [PANES]  # SSH to server…: a Rex session of PANES stacked ssh blocks
Lens permissions             # raise the macOS prompts
# with the app launched as LENS_DEV=1 (tests only):
Lens dev-run ID [--input TEXT] [--accept]   # the running app runs a row itself, so its keystrokes land
Lens dev-choose TEXT         # pick the matching option / answer the ask step
Lens dev-accept              # press Replace on the preview showing
```

Live-testing notes (dismissing the macOS screen-capture dialog, why terminal keystrokes are dropped): `CLAUDE.md`.

---

## 10. Not included (decided 2026-12-05)

Copy link/address/key/path, open link, new email, separate Polish rows (Rewrite with ⏎ alone polishes),
Polish into an Outlook draft from inside Outlook, Chrome tab switcher (⌘⇧A), Open/Reveal path, Apple Mail,
summaries of any kind (thread, ticket, page, chat catch-up), explain error, "Download this file" button presser,
clipboard history, window management, Confluence.

---

## 11. Test status

| Area | Status |
|---|---|
| Outlook Web writing rows (grammar, rewrite, paste Markdown) | tested through the real app on the Outlook Web copy |
| Grammar fast Thread context (Outlook Web fixtures) | tested in the VM (compose quote, reading pane, stub agent); desktop Outlook untested; a real Sonnet round trip checked by hand only |
| Real Outlook Web (signed in), Outlook desktop | untested |
| Webex rows | mock API only; refusal path on the real (signed-out) app |
| scp | tested against the UTM VM; passphrase panel + shared connection: `Tests/vm/cases/scp-reuse.sh` (3 runs in a row) |
| Lens button, popup size / place | `Tests/vm/cases/popup.sh` over the Outlook Web copy: edge, 42 % down, × on hover, list beside it, preview; Finder: click, ×, comes back |
| Work Mac (fresh install from the release) | untested |

## 12. Known issues

- Each AI row takes about 6–9 s.
- Webex personal tokens expire after 12 hours.
- With OCR on, macOS periodically re-asks for screen access ("bypass the system private window picker").
- Chrome's web Accessibility is switched on by Lens and stays on (it can make Chrome's window animations slower).
