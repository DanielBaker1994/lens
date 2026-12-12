# Hand-off: resume the Bansho → Lens merge (orchestrator, no user present)

```bash
cat ~/src/lens/docs/review/MERGE-HANDOFF.md   # this file; the plan is docs/BANSHO-MERGE-PLAN.md
```

You are resuming earlier work. The owner is asleep: never ask anything; decide, log decisions in
`docs/review/WORK-PLAN.md` §4, keep going. You run on the owner's Mac: only orchestrate (hand off, review, land,
release). All building, coding and testing happens in the VM worker (`Tests/vm/lens-vm job …`). Never run GUI tests
or drive apps on this Mac, never `make install`, never delete VMs.

## State (2026-12-11, 23:30 UTC)

- Landed and released: Phases 0–3 (Lens `r306` dcb44d6, Bansho `r652`). Hyper+S pills, Hyper+X → `lens-shot`
  inside Lens.app, native Recent pill, paste-box tools, Find Window. Nothing forwards to Bansho any more.
- VM: **use `export LENS_VM=lens-jobs`** (`lens-test` has a corrupt disk; leave it). Worker login works.
- In flight in the VM, stopped by the org spend limit, resumed by `~/retry2.sh` in the VM (tries every 15 min, then
  restarts both from their commits):
  - `p4` (Phase 4, the look) in `~/p4-lens`: 2 commits so far (LensTheme, opaque panels + S4 fixes).
  - `p6` (Phase 6, Bansho shrink) in `~/p6-bansho` (4 removal commits) + `~/p6-lens` (plan §5.1 AI-view parity table).
- First: `Tests/vm/lens-vm up` (the VM may have stopped; booting is safe), then
  check: `Tests/vm/lens-vm ssh 'tail -3 ~/retry.log; pgrep -fl "claude -p" | cut -c1-30'`. If retry2.sh is not
  running and the jobs did not finish, start it again: `Tests/vm/lens-vm ssh '(nohup ~/retry2.sh </dev/null >/dev/null 2>&1 &)'`.

## Your steps

1. Wait for p4 and p6 to finish: loop `Tests/vm/lens-vm ssh 'pgrep -f "claude -p"'` every 4 min (in the background).
   Read each summary: `Tests/vm/lens-vm ssh 'tail -c 2500 ~/p4.log; tail -c 2500 ~/p6.log'`.
2. Fetch: `Tests/vm/lens-vm job-fetch p4` (lens → branch `vm/p4`), `job-fetch p6` (bansho → `vm/p6`, lens → `vm/p6`
   in the lens repo). Review `git diff --stat main...vm/X` then the logic diffs (not whole files).
3. Land each branch in its repo: re-author only the worker's commits (author `Managed via Tart`), trailers only on them:

   ```bash
   export FILTER_BRANCH_SQUELCH_WARNING=1; git filter-branch -f --env-filter '
   unset LENS_VM_COMMIT; if [ "$GIT_AUTHOR_EMAIL" = "admin@Manageds-Virtual-Machine.local" ]; then
   export LENS_VM_COMMIT=1 GIT_AUTHOR_NAME="Daniel Baker" GIT_AUTHOR_EMAIL="$(git config user.email)" GIT_COMMITTER_NAME="Daniel Baker" GIT_COMMITTER_EMAIL="$(git config user.email)"; fi' \
   --msg-filter 'if [ -n "$LENS_VM_COMMIT" ]; then git interpret-trailers --if-exists doNothing --trailer "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"; else cat; fi' main..vm/X
   git merge --no-ff vm/X; git branch -D vm/X; rm -rf .git/refs/original
   ```
   Conflicts between vm/p4 and vm/p6 (both touch the lens plan / WORK-PLAN): keep both sides.
4. `make release` in each repo that changed (lens and bansho). Bansho and Lens ship together.
5. Next jobs (one `lens-vm job NAME BRIEF.md lens=$HOME/src/lens [bansho=$HOME/src/bansho]` each; Sonnet; brief =
   the plan section + "never ask, commit each step, don't push, test in this VM, 10-line summary"; at most two at once;
   free VM space first: `rm -rf ~/p4-* ~/p6-*` after landing):
   - **3b** Shots pill: thumbnails (CGImageSource, off main, cached), ⌘E editor / ⌘M merge / ⌘T Copy Text via lens-shot
     verbs, context ⏎ like Recent (plan §4.2, §4.3).
   - **Phase 5** shortcuts K1–K11 + §6.3 decisions (Edit menu, bare 1–9, ⌘/ key sheet + Hyper+/ + `Lens keys --json`,
     ⌃W, ⌘W, latency log, guard).
   - then **Phase 7** docs (plan §7 Phase 7 + the §5.1 follow-ups p6 added).
   Land and release each as in steps 2–4.
6. A worker that stops at a usage limit: start a retry loop like `~/retry2.sh` for it and stop; don't burn tokens polling.
7. At the end, append a short report to `docs/review/WORK-PLAN.md` (what landed, releases, what is untested, what is
   left), commit, push.
