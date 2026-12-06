# Implementation brief (2026-12-05, unattended until 19:00)

The user accepted **all** of `docs/review/REVIEW.md`. Implement it in this repo (`~/src/lens`). Nobody is at the
machine until 19:00 and nobody can grant permissions or answer questions: decide sensibly, keep going, and write
down every decision in the hand-off.

## Read first

`CLAUDE.md`, `~/.dotfiles/CONVENTIONS.md`, `docs/review/PRD.md`, `docs/review/REVIEW.md`.

## Do

- Every concern, gap, principle violation and "next 5" item in `REVIEW.md` (sections 1, 2, 3, 6). Highlights:
  email safety (diff preview for grammar fixes, abort to clipboard if the field/focused element changed while the
  agent ran, fix the partial-selection `mineOnly` bug so quoted lines are never pasted over, no whole-field paste
  when the reply split is unsure), remove/narrow `press-download` (never match generic "Save"), gate `jira-open`
  on `jira_url`, local-vs-remote path actions by file existence, `finder-eml` only for `.md`, `ssh` without a
  forced new Ghostty instance, Esc kills the child process and cancels picker loads (track them in `runTask`),
  Esc steps back one level in two-step pickers, concurrent bounded Webex HEAD requests with timeouts and logged
  failures, Webex 401 → show "Connect Webex" again (token treated as invalid), disconnect button, Webex attach:
  verify via Accessibility that Webex is in front with the chat's message box focused before ⌘V (otherwise leave
  the files on the clipboard and say so), real fuzzy matching in pickers, scp downloads never overwrite (suffix
  like `Webex.download`), scp fail fast (`-o ConnectTimeout=10`, clear error), shorter scp timeout, row titles
  short (no parenthetical instructions), "Connect Webex" copy must not mention sending, delete dead built-ins
  (`webex-open`, `webex-download-all`, `view`, anything else unused), grammar badge limited to email contexts,
  badge multi-monitor coordinates, request both permissions at launch, clickable "Accessibility off" badge that
  runs the permission request, a useful empty state, settings template must not point at a repo path, Chrome log
  lines without full URLs (host only), log HEAD failures/timeouts/paste verification, Chrome picker shows an error
  row when tab listing fails, profile label on bookmarks, README/PRD/Palette comments match behaviour.
- Also (found by Claude): the Outlook Web URL match must include `outlook.cloud.microsoft` (new corporate URL)
  and `outlook.office365.us`.
- Health check: `Resources/setup.sh check` reports `mdgen`, `herdr`, Webex token present; Lens shows a clear
  message when `mdgen`/`herdr` is missing.
- Unit tests in `Tests/` for everything testable in `LensCore` (EmailSplit cases incl. Outlook/Gmail/forward
  headers and selections crossing a header, matching gates, fuzzy filter, title lengths).

## Constraints (hard)

- **Do not** run `make run`, `make install`, `make release`, `git push`, `gh`, or `~/.dotfiles/setup.sh`.
  Allowed checks: `make test` and `make app` (build only, do not open the bundle).
- **Never touch the live desktop**: no osascript/AppleScript against Chrome/Webex/Outlook, no AXPress, no posting
  key events, no opening or quitting apps, no clicking anything. Do not start or kill Lens.
- Do not edit anything outside `~/src/lens`: not `~/external`, `~/.ssh`, Keychain, `~/Downloads`, `~/.dotfiles`.
- Principles in the PRD stay: app-aware only, no generic rows, never send, edit only the user's own message,
  never tell the user to open System Settings (the app raises the macOS prompt itself; opening the exact pane
  brought to the front is allowed only after the prompt), everything logged.
- scp/ssh: do **not** add `BatchMode=yes` (the user's YubiKey FIDO2 keys may need a PIN/touch).
- Things that need the user or an outside account (Webex OAuth integration, a real Webex account, corporate
  AI/DLP approval, live Outlook testing): do not fake them; list them in the hand-off.
- **Skip these review items (the user rejected them):** Confluence support (no new Confluence actions: lean
  list), scanning `~/src` or other dev folders in "Attach a recent file" (terminal paths already cover it),
  creating `~/external/lens/settings.toml` on first run (defaults work without it), and corporate AI/DLP approval
  (the user's call, not a Lens change). Mark them "skipped: user decision" in the hand-off.
- System Settings: the current "prompt, then open the exact pane brought to the front" is allowed by the user's
  rule; only fix asking for both permissions at launch and not opening the pane when the prompt alone suffices.
- Comments: one line + usage. Commit locally in small logical commits on `main` as you go (`make test` green
  before each commit). Do not commit secrets.

## Hand-off (required, last step)

Write `docs/review/IMPLEMENT-HANDOFF.md` and commit it:

1. Where you stopped (last commit, anything half-done).
2. Table: every REVIEW.md item → done / partial / skipped, with file(s) and one-line reason.
3. `make test` and `make app` results (paste the summary lines).
4. What must be tested live by a human (exact steps), and what needs a user decision.
5. Any risk you introduced.
