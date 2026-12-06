# Core-only brief (2026-12-05, replaces the rest of FIX-BRIEF.md)

The user cut every row that repeats right-click/⌘C (commit b310e28, which also contains your partial fixes). Work
**only** on the core jobs: (1) email polish / grammar in Outlook Web + Outlook desktop + Mail, (2) Outlook draft
.eml (`polish-draft-eml`, `finder-eml`), (3) Webex files out (`webex-files`) and attach in (`path-webex`,
`finder-webex`, `webex-attach`), (4) scp (`path-scp-*`, `finder-scp`, `scp-down`).

From docs/review/CODE-REVIEW.md finish, most important first: **#3** (popup stays up with spinner; Esc must reach
Lens, never Outlook), #1, #2, #4, #13, #12, #10, #15, #16, #8 (attach/toast parts), #17, #5, #18, #11, #9, #19.
Skip #6 (Chrome; the ssh row is gone), #7, #14. Delete code no remaining row uses (e.g. `lens:press` /
`pressNearby` if unused). Do not add rows. Same hard constraints as IMPLEMENT-BRIEF.md. `make test` + `make app`
green; you cannot commit. Last step: `docs/review/FIX-HANDOFF.md` (finding → fixed/partial/skipped, files,
results, live tests needed, risks).
