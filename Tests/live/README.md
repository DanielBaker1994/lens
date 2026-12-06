Live-test helpers for driving the real Lens.app on this Mac (used by Claude; see CLAUDE.md "Live testing").

```bash
. Tests/live/cap.sh && build && serve && relaunch   # compile helpers, serve the Outlook Web copy on :8733, start Lens with LENS_DEV=1
nav reply; focusbody; $L dev-run fix-grammar-email; waitlog "html exit"; shot preview; $L dev-accept
python3 Tests/live/webexmock/mock.py &              # mock Webex API on 127.0.0.1:8732 (Bearer test-token)
```

- `click X Y`: a real click (with click count; plain CGEvent clicks are ignored by AppKit buttons). `axfocus PID LABEL`:
  focus a web text area by its label (when clicks are swallowed). `wins`: on-screen floating windows with owner and frame.
- `keytap`/`typetext`: synthetic keys; macOS drops keystrokes from terminal processes into other apps, so use `dev-run`.
