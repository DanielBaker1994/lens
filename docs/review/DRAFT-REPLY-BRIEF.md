# Brief: "Draft reply from my notes" (Outlook Web + Outlook desktop + Mail)

Row spec in docs/ACTIONS.md. While replying, the user types rough notes at the top of the message ("yes friday,
ask for budget, cc Sam") and runs the row: Lens sends the notes (your part, via EmailSplit) **and** the quoted thread
below them (context only) to the existing `mdgen polish` agent with a note telling it to write the full reply in the
user's voice from the notes, using the thread for names/facts, body only. Output: preview (diff vs notes), ⏎ replaces
**only the notes** (same range logic as polish: the quoted thread is never touched), Outlook HTML via `mdgen email`.

- New default row `draft-reply` (and `draft-reply-desktop`), same apps/url/role gating as `polish-email*`; only offered
  when EmailSplit finds a quoted thread (a reply), otherwise hidden.
- The agent input must clearly separate MY NOTES from THREAD (context, do not rewrite); if mdgen polish can't take
  extra context, write both into the temp file with headings and say so in --note.
- Unit tests in LensCore for the gating (reply vs new message) and the prompt file layout.
- Test against Tests/fixtures/outlook-web-compose.html (reply + #new) only by reading code paths; do not drive the
  live desktop. Same hard constraints as IMPLEMENT-BRIEF.md; `make test` + `make app` green; you cannot commit.
- Last step: docs/review/DRAFT-REPLY-HANDOFF.md (what changed, test results, what Claude should test live).
