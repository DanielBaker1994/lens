# Work plan: no prompts, then the Lens fixes (2026-12-06)

```bash
cat docs/review/WORK-PLAN.md      # this file: what I do, what is done, what I need from you
```

## 1. How you stop being asked (rules I follow from now on)

1. **No questions while you're away.** I decide, write the decision here (section 4), and keep going.
2. **One entry point for everything I run:** `Tests/vm/lens-vm` (`sync`, `run CASE`, `log`, `pull`, `ssh`). It is
   allowed in `.claude/settings.local.json`, so Claude never shows an approval prompt for it. No more ad-hoc
   `cd … && timeout N …` command lines, which fall outside the rules and trigger prompts.
3. **No command can hang:** each test case runs inside the VM under a watchdog (`lens-vm run CASE [seconds]`), writes
   its own log, and is killed when its time is up. You never need to press Stop.
4. **Nothing touches your Mac's screen or keychain:** VM builds go to `~/Library/Caches/LensBuild/vm/stage`, signed
   ad-hoc. Your `Lens.app`, its permissions and your keychain are never touched. All GUI tests run in the Tart VM
   `lens-test`; scp tests use `utm-ubuntu`.
5. **Dialogs inside the VM stay in the VM:** consent dialogs are killed (`UserNotificationCenter`), the Lens passphrase
   dialog is answered by typing. Never escalated to you.

## 2. What I need from you (once, when you're back)

- **Nothing is required to continue.** If any approval prompt still appears for a command, it means a rule is missing.
  Approve it with "always allow" once, or add it to `~/src/lens/.claude/settings.local.json`; I list any I hit below.
- Rules I could not set myself (the auto-mode classifier blocks an agent from granting its own permissions; agy wrote
  the current file on your instruction): none outstanding.

## 3. Work queue (in your order)

| # | Item | State |
|---|---|---|
| 1 | Empty ⏎ in Rewrite = polish | done, `86127c5` |
| 2 | Grammar fix edits only the changed words in place (formatting, signature, paragraphs kept; tested in the VM) | done, `86127c5` |
| 3 | scp: Lens's own passphrase / PIN dialog (takes the keyboard, no click), one shared connection per host (10 min), background transfers with menu-bar progress + notification, no 90 s cap | done `6a09e8a`, fixed + tested `db1315e` (panel now really gets the keyboard; scp-reuse.sh 3× PASS) |
| 4 | Popup on the active window, sized per mode; button on the left edge, a little above the middle, × only on hover, Liquid-Glass look | done `e4ccc2b`, fixed + tested `e097e04` (popup.sh PASS) |
| 5 | Webex: attach to the chat you're in, no token, no chat picker | done `73772b1` (untested) |
| 6 | Remembered remote folders per host + hosts ordered by the current ssh session and recency (your first ask) | in progress: the VM agent |

## 4. Decisions log

- 2026-12-06: worker commits are landed re-authored to the owner with the Claude trailers; `BRIEF.md` stays out of
  git (`.git/info/exclude` in the VM clone).
- 2026-12-06: the passphrase panel activates Lens (it steals focus while up, macOS gives it back on close): a
  non-activating key panel left the keystrokes in the terminal. Accepted over "click the panel first".
- 2026-12-06: the 5-20 s first transfer to `utm` is the test server's first session (also without Lens); not a Lens bug.
- 2026-12-06: work moves to Claude Code inside the VM (Opus 5.5 high, `--dangerously-skip-permissions`, signed in from
  the owner's phone via `claude setup-token`); the session on the Mac orchestrates and reviews (ORCHESTRATOR-HANDOFF.md).

- 2026-12-06: Webex personal token dropped in favour of an OAuth integration later (audit Appendix 3).
- 2026-12-06: VM `lens-test` cloned from bansho's `ks-test` (APFS clone, no disk cost; 18 GB free on the Mac).
- 2026-12-06: GUI tests use a deterministic `mdgen` stand-in in the VM (no AI agent, no credentials in the VM).
