# Grammar fast: direct and stateless (report, 2027-01-01)

## What changed
- **Live checker removed**: WritingRules, WritingChecker, ProtectedText, ReviewDrawer, IssuePopover, UnderlinePanel and bounds measuring, PersonalDictionary, `review-issues`, the `writing-issues` need, `grammar_badge`, pause/resume, dismissals, drawer undo/batch fix, drawer/⚙ key scopes, their tests, VM cases (`review`, `review-row`, `grammar-protect`) and docs. An old config that says `grammar_badge` loads without error (unit test). Nothing watches text in other apps any more (no text-change notifications, typing timers, hover/scroll monitors). The orb stays (click opens Lens, polishing/done/failed, hide per app, drag); it reads only the compose frame. Kept: EmailSplit, Strip formatting, both Paste rows, the change toast. `FieldFrame` is the one survivor of UnderlineLayout.
- **Direct polish** (`GrammarAgent`, `GrammarDirect`): one fresh `claude -p` per polish (posix_spawn, own process group, no shell string), text on stdin in `<text>` tags, `--output-format json` (`is_error`, `result`), the fixed flag list, CLAUDE* env stripped except `CLAUDE_CODE_OAUTH_TOKEN` and `CLAUDE_CONFIG_DIR`, prompt plus a fixed output contract last, thread in `<thread>` tags (never returned), `</text>`/`</thread>` escaped, bare "done" refused. No req-/ctx- files, agent folder, settings.json, `~/.claude.json` write (`trustFolder` deleted) or transcript.
- **Never stuck**: timeout 30 s + 1 s per 100 chars, cap 120 s; one automatic retry for timeout/network/crash only; one plain sentence per error, text kept, Retry in the window and ⌘K; runs keyed by history entry, max 3 at once, others wait and say so; `notLoadedWhileRunning` and `grammarBusy` gone; the orb works while any run goes; cancel, quit, timeout and a killed claude leave no child and no "running" entry.
- **Clean history**: opening with the clipboard and closing saves nothing; the same text updates its entry and moves it to the top; cap 30 and 48 h expiry unchanged; `ConcealedType`/`TransientType` clipboards are not loaded.
- **Status**: window row (model, seconds, "attempt 2", Cancel); Grammar ⚙ and ⌘K: last-result line, Test Claude, Show Files; `Lens doctor`: last result and "no session: each polish starts its own Claude"; the "Haiku = mdgen + rex" line removed.
- Docs/parity updated: UI-SURFACES, README, FEATURES, ACTIONS, SHOWCASE, CLAUDE.md, SKILL.md, rules, Tests/vm/README; guard tests updated and a new `theLiveCheckerIsGone` / `grammarPolishIsDirectAndStateless`.

## Results
- `make test`: pass (939 Swift tests + cargo; baseline was 984, the drop is the deleted checker suites, new suites added in `GrammarDirectTests`).
- VM, run directly on this machine (`tart` not installed, so not through `lens-vm`), with the new `fake-claude` (`Tests/vm/guest/fake-claude`):
  - `grammar-direct` **all PASS**: fresh claude/args/stdin; clipboard open+close saves nothing; same text twice = one entry; hang → timeout → auto retry → plain error → Retry (⌘K) works; kill -9 (crash, retried, ends); cancel; quit mid-run (no child, entry not running, text still there after reopen); offline (retried once, plain sentence); not signed in (one attempt); missing claude; two runs at once each under its own text; typing in the Outlook Web fixture shows no Lens underline/popup/drawer; no new file under `~/.claude/projects`; no leftover process.
  - Passing: `grammar-fast`, `grammar-thread`, `popup`, `esc`, `darkmode`, `cmdk`, `keys`, `tools`, `pills`, `paste-table`.
  - Fixed during the pass (test, not product, problems): stale drawer steps; race in `waitlog`; the `popup` list-size checks assumed a shrinking list but the card is a fixed 800 × 592, so they were removed; `darkmode` orb-reset tolerance widened from 3 to 10 pt (the anchor moved 8 px because the orb no longer widens with an issue count).
  - Failures: none left. Honest note: during development the `grammar-direct` case failed 6 times in the first runs (test timing/timeouts, an orphan `sleep 600` from a fake claude that I SIGKILLed myself, the quit alert); each was a test issue, none a product bug.
- Not run: the other cases in `Tests/vm/cases` (activity, filesets, recent, screenshot, shots, smooth, ssh-*, scp-*, …), which do not touch grammar; desktop Outlook and WebEx (already listed as untested). Light/dark screenshots of the status row: light while running and dark after two runs (below); a dark *running* row was not captured separately. The thread-quality of the real Sonnet/Haiku replies was timed but not read.
- Not exercised: a real `claude` killed mid-run from the GUI (covered with fake-claude only).

## Real claude timings (this VM, seconds, 3 runs each)
| text | Sonnet | Haiku |
|---|---|---|
| short (80 chars) | 1.7, 1.6, 1.5 | 1.5, 1.5, 1.6 |
| 2144 chars | 5.2, 5.0, 6.3 | 5.0, 1.9, 5.5 |
| with thread (short notes + thread) | 1.8, 1.7, 1.7 | 1.6, 1.4, 1.5 |

All `is_error=false`. `~/.claude/projects` unchanged (709 entries before and after); no claude or sleep process left.

## Screenshots
`docs/review/shots/grammar-direct-running.jpg` and `grammar-direct-error.jpg`.

## Host review (2027-01-01): found and fixed before landing
- The same short note under two different emails counted as one text, so the second could show the first one's reply. A run is now keyed by text and thread (`threadKey`).
- Polishing a text again deleted the earlier result at once; it now stays until the new run succeeds.
- A process outside claude's group holding the pipe open could block a polish for ever (2 s limit now); a run started while Lens quits is killed at once.
- claude gets Homebrew on PATH again (an app opened from Finder has a bare one); Bedrock / Vertex / Foundry sign-in variables are kept.
- Three tests deleted by mistake are back (unseen results, old history files, new messages have no thread).

## Left in place
The old folder `~/Library/Application Support/Lens/grammar-agent/` is not deleted; Lens no longer uses it.
