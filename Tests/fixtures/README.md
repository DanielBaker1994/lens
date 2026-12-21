Self-contained local HTML fixtures for testing Lens browser integrations without logging into live web apps.

## Usage

Serve the fixtures locally:

```sh
python3 -m http.server 8731 -d Tests/fixtures
```

## Variants (`outlook-web-compose.html`)

- **Reply (`http://localhost:8731/outlook-web-compose.html` or `#reply`)**: Outlook on the web reply pane with a `contenteditable` `Message body` (`role="textbox"`, `aria-multiline="true"`), user reply text containing intentional spelling/grammar typos, Outlook's `<hr>` + `#divRplyFwdMsg` (`From:` / `Sent:` / `To:` / `Subject:`) separator, and a formatted quoted thread (paragraphs, bold text, bulleted list). Tests reply splitting, grammar detection on the user's reply only, and replacing only the user's message while keeping the quoted thread intact.
- **New message (`http://localhost:8731/outlook-web-compose.html#new`)**: Fresh Outlook on the web compose pane with intentional typos and no quoted thread. Tests whole-body grammar detection, polishing/rewriting, and full-field replacement when there is no reply separator.
- **Rough notes (`#notes`)**: the reply variant with rough notes above the quoted thread instead of a written reply. Tests the short-notes case of a reply (Grammar fast).
- **Thread (`#thread`)**: a reply whose compose body holds rough notes ("say yes to thursday, ask raj for the numbers") above a 4-message quoted Outlook chain: Anna Lee, Daniel Baker (the owner), Raj Patel, Anna Lee (newest first, `From:` / `Sent:` / `To:` / `Subject:` blocks). Tests Grammar fast's Thread context from the compose quote: `Thread: 4 messages · Anna Lee, you, Raj Patel`.
- **Reading pane (`#pane`)**: a conversation of 3 messages in a `Reading pane` region (sender line, `To:`, date, body) and an empty compose box. Tests Thread context from the reading pane: `Thread: 3 messages · Anna Lee, you, Raj Patel`. Both variants need `LENS_OWNER_NAME="Daniel Baker"` in Lens's environment so the owner shows as "you" (without it the VM user's name is used).
