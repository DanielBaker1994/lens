# Hand-off (2026-12-05 ~17:10)

## Running now
- Antigravity product-owner peer review (gemini-4-neon-high, effort high, plan mode = read-only), started from
  `~/src/lens` with `docs/review/REVIEW-BRIEF.md`. Output: `/private/tmp/claude-501/s/393477349706/scratchpad/agy-review.md`
  (errors in `agy-review.err` next to it). When done: copy it to `docs/review/REVIEW.md`, then summarise for the user,
  saying which points you agree or disagree with. Lead with concerns.

## State
- Lens 1.0.7 installed (`~/.dotfiles/setup.sh apps lens`, private repo, released via `make release`).
- Defaults = only the user-approved list (docs/review/PRD.md). Never re-add generic rows (dotfiles, AeroSpace…).
- Permissions granted (Accessibility + Screen Recording). Rule: never tell the user to open System Settings
  (`Lens permissions` raises the prompt).

## Open items
1. File-card "Download this file": detection works, AXPress fails (debug ONLY by inspecting; never press everything:
   see memory feedback_never_bulk_press_ui). Prefer testbox / a Lens-owned page.
2. Webex attach landing as a compose attachment: unverified (no signed-in Webex; the user won't give an email/account).
3. Act on the review's top findings after the user agrees.

## Test fixtures (scratchpad, may be cleared)
- Mock Webex API: `scratchpad/webexmock/mock.py` on 127.0.0.1:8732 (Bearer test-token);
  `LENS_CONFIG=scratchpad/webex-test.toml LENS_WEBEX_TOKEN=test-token`.
- Test page: `scratchpad/lens-test.html` served on 127.0.0.1:8731.
- Test server: `ssh testbox` (from the Mac; `utm` inside `lens-test`).
