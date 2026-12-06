# Fix brief: docs/review/CODE-REVIEW.md (2026-12-05)

Fix every finding in `docs/review/CODE-REVIEW.md` except **#7** (obsolete: `Servers.installInclude` now runs the
app's own `setup.sh install`, commit 5d68eb4). Same hard constraints as `docs/review/IMPLEMENT-BRIEF.md`
(no push/release/install/run, never touch the live desktop or anything outside `~/src/lens`, PRD principles,
no `BatchMode=yes`, one-line comments). Notes from live testing by Claude:

- #3 matters most for the user: the popup must stay visible with the spinner while a job runs, and Esc must reach Lens.
- #12: also keep "Fix spelling and grammar" quick: when `EmailSplit` is certain and the field is a fresh draft
  (no quoted thread), the preview is fine but must open already focused so a single ⏎ replaces.
- Add unit tests for #5 (UniquePath/filename sanitising), #12 (CRLF, Webex polish without mine_only), #18.

Verify with `make test` and `make app` (use your sandbox workaround if needed). You cannot commit: leave the
changes in the working tree. Last step: write `docs/review/FIX-HANDOFF.md` (finding → fixed / partial / skipped,
files, test results, what needs live testing, risks).
