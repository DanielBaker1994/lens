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
- 2026-12-09 (SSH to server…): the first box is labelled **Server**, not Host (GLOSSARY: "server" in UI text); the
  CLI keeps `HOST` (ssh's word).
- 2026-12-09: `Lens ssh` spawns sshpass and waits (not `exec`) so it can print "Wrong password for HOST…" on exit 5
  and fall back to interactive ssh. sshpass runs with `-v`; its "SSHPASS:" lines are filtered and tell the monitor
  when the password went out. After that, a read line that is neither the password prompt nor output we expect
  counts as an extra prompt (OTP), so `Lens ssh` re-runs plain interactive ssh.
- 2026-12-09: pane commands start 0.4 s apart. utm's port forward resets several logins that open in the same instant
  (kex reset); real servers don't, but the delay is short.
- 2026-12-09: panes inherit herdr's environment, not Lens's, so `LENS_SSH_INI` (the test override) goes through
  `--env` on the space and on every split, the same way `HERDR_ENV=1` does. In normal use it isn't set.
- 2026-12-09: for Upload / Download to a [pam] server, the Password box shows right after the Server step. The shared
  connection opens with the password via `Lens pam-run --handoff ID -- ssh …` (sshpass -e, SSHPASS only in that
  process). If the connection is already open (10 min), nothing is asked.
- 2026-12-09: the password box is a SwiftUI `SecureField`, and its String can't be zeroed. On ⏎ it is copied to bytes
  for the handoff, and the String is cleared. The handoff bytes are zeroed (`memset_s`) after the last fetch or 60 s.
- 2026-12-09: the [rc] remote command needs bash with `<( )` on the server. A server without bash fails the login with
  a visible error; leave it out of [rc].
- 2026-12-09: sshpass sits between the pane and ssh, so a window resize reaches ssh through sshpass's pty (sshpass
  ≥1.06 forwards SIGWINCH). Ctrl-C goes to the remote shell; `Lens ssh` ignores SIGINT/SIGQUIT while sshpass runs.
- 2026-12-09: VM `g.sh install_stubs` no longer overwrites a real herdr binary with the stub (`herdr` is now in
  ~/.local/bin).
- 2026-12-09: utm-ubuntu test setup: a `pamtest` user (password set by the case, random each run, special
  characters), and a `Match User pamtest` block in sshd_config allowing password + keyboard-interactive logins for
  that user only.
- 2026-12-09: the `[rc]` command stays exactly as approved (`exec bash --rcfile <(echo B64 | base64 -d) -i`). Measured
  limit: bash 3.2 (macOS as the *server*) sizes the rc read with `fstat`, and a pipe's size is only what is buffered,
  so when `base64 -d` hasn't written yet it loads an empty rc (VM sshd: about 1 pane in 3). bash ≥4 (every Linux
  server, utm-ubuntu) reads to EOF. Not worth a different command for macOS servers.
- 2026-12-09: VM cases ssh-space / upload-sets: `check` runs its test in a subshell (an `exit 1` inside a check used
  to end the whole case without a FAIL line); ssh-space wipes its own herdr session folder first (herdr restores a
  session's workspaces on restart, so an old "utm" space came back with bare shells); a 0.6 s pause after a step
  opens before typing into it (the log line comes before the box is on screen and focused).
- 2026-12-09: utm-ubuntu's port forward (192.168.64.1:2222) refused connections all through this run (the host
  answers, nothing listens on 2222; it is outside this VM). While waiting, both cases ran against the VM's own sshd
  (`selftest`, 127.0.0.1, the existing test alias; a temporary `selftest-pam` alias with the VM login password) by
  swapping the host name in a /tmp copy: upload-sets fully PASS; ssh-space CLI + palette, [pam] login, wrong password,
  stacked panes, replace, HERDR_ENV all PASS (rc prompt checks limited by bash 3.2, above). These runs don't replace
  the utm runs.
