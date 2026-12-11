# Hand-off: orchestrate the VM agent (2026-12-06)

```bash
Tests/vm/lens-vm status                       # VM lens-test (Tart, macOS 26.6): boot with `up`
Tests/vm/lens-vm ssh '. ~/.config/lens-agent/env; ~/.local/bin/claude -p "say ready" --dangerously-skip-permissions'
```

You are the orchestrator on the owner's Mac. The worker is Claude Code **inside the VM** (Sonnet 5.5, medium effort,
`--dangerously-skip-permissions`), so it can't harm the Mac and never prompts anyone. You brief it, pull its commits back,
review them, and land them on `main` in `~/src/lens`. Read first: `docs/review/WORK-PLAN.md`, `docs/review/FRICTION-AUDIT.md`
(sections C2, E), `docs/FEATURES.md`, `Tests/vm/README.md`, `~/.claude/CLAUDE.md` ("Testing: the macOS VM, always").

## Owner's rules (hard)

- Never ask the owner anything while they're away; decide, log the decision in `WORK-PLAN.md` §4, keep going.
- Never run GUI tests or drive apps on the Mac's own screen; never ssh to the owner's real hosts. GUI tests: VM.
  scp tests: `utm` inside the VM (= `utm-ubuntu` through the host port forward 192.168.64.1:2222, passphrase key,
  passphrase `lens-pass`).
- Run everything on the Mac through `Tests/vm/lens-vm` (allowed in `.claude/settings.local.json`: no approval prompts).
- A blocker: lead with the complete fix; dialogs inside the VM are killed (`pkill -x UserNotificationCenter`) or typed
  into, never escalated. Short, plain reports; commit locally, never push.

## The VM

| What | Where / how |
|---|---|
| ssh | `Tests/vm/lens-vm ssh 'cmd'` (key `~/Library/Caches/LensBuild/vm/id_ed25519`, user admin/admin, `/usr/bin/ssh` only) |
| Worker login | `~/.config/lens-agent/env` (CLAUDE_CODE_OAUTH_TOKEN, 1 year, 0600; revocable at claude.ai/settings/claude-code). Never print it |
| Worker model | `~/.claude/settings.json` in the VM: claude-sonnet-5-5, effortLevel medium (Opus / high only when the owner asks or the job is very complex; say why in the brief) |
| Build tools | Command Line Tools for Xcode 26.6 were installing on 2026-12-06 (`/tmp/clt.log`; done when `xcode-select -p` answers). Until then build on the Mac with `Tests/vm/lens-vm sync` |
| GUI | Lens started from ssh inherits sshd's Accessibility + Screen Recording; `screencapture` shows the VM screen; Chrome installed; `~/lens/bin/g.sh` helpers (`relaunch`, `owa reply`, `focusbody`, `waitlog`, `shot`, `answer_askpass`, `cleanup`) |
| Test cases | `Tests/vm/cases/*.sh`, run with `Tests/vm/lens-vm run CASE SECONDS` (watchdog, log in `~/lens/runs/`) |
| AI stand-in | `~/.local/bin/mdgen` in the VM is a deterministic stub (no agent, no credentials) |

## Driving the worker

1. Give it a repo: `git bundle create /tmp/lens.bundle main` on the Mac, copy it in (`rsync` with the VM key, as in
   `lens-vm`), then in the VM `git clone /tmp/lens.bundle ~/lens-src`.
2. Brief: write `~/lens-src/BRIEF.md` (one item, the rules above, "commit each step, don't push, test in this VM").
3. Run detached so nothing hangs:
   `Tests/vm/lens-vm ssh '. ~/.config/lens-agent/env; cd ~/lens-src; nohup ~/.local/bin/claude -p "$(cat BRIEF.md)" --dangerously-skip-permissions --output-format stream-json --verbose > ~/agent.log 2>&1 </dev/null &'`
4. Watch: `Tests/vm/lens-vm ssh 'tail -c 2000 ~/agent.log'`; done when the process is gone.
5. Bring it back: `GIT_SSH_COMMAND="/usr/bin/ssh -i ~/Library/Caches/LensBuild/vm/id_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null" git fetch ssh://admin@$(Tests/vm/lens-vm ip)/Users/admin/lens-src main:vm-work`,
   review `git diff main...vm-work`, then merge or cherry-pick onto `main`, and run `make test` on the Mac.

## State (`main`, local only, not pushed)

| Commit | What | Tested |
|---|---|---|
| `86127c5` | Grammar fix edits only changed words in place; plain text stays plain; empty ⏎ in Rewrite polishes; VM harness | VM: reply + new message on the Outlook Web copy |
| `6a09e8a` | scp: Lens askpass panel (keyboard-ready), shared connection per host via `ssh -fN`, background transfers (menu bar, Cancel, notification), no 90 s cap | panel + one download verified in the VM; the shared connection fix (`prepareConnection`) is untested |
| `e4ccc2b` | Popup over the app beside the button, sized per step; button left edge ~42 % down, Liquid Glass, × on hover | untested |
| `73772b1` | Webex "Attach a file to this chat…": no token, no chat picker; recent files off main thread | untested (needs a signed-in Webex) |

## Queue (in order)

1. Verify in the VM: `Tests/vm/lens-vm run scp-reuse 150` (second download must ask nothing and be fast), popup size
   and placement over the Outlook Web copy (screenshots), button position + hover ×. Fix what fails.
2. Remembered remote folders per host (audit C2): MRU in `~/Library/Application Support/lens/transfers.json`, the folder
   step becomes a picker (last folder first, typed text accepted), remote Tab completion over the shared connection,
   hosts ordered by the current ssh session then recency.
3. Terminal context from herdr (`herdr pane list`: focused pane `foreground_cwd`; `herdr pane process-info --pane ID`:
   foreground argv such as `ssh pihole`): resolve bare file names, preselect the ssh host and remote folder.
4. Retire the Servers window (`~/.ssh/config` is the only host list; audit D1). Update `FEATURES.md`, `WORK-PLAN.md`.
