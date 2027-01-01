# Lens GUI tests in a macOS VM

```bash
Tests/vm/lens-vm sync                     # make app, copy Lens.app + fixtures + stubs into the VM (boots it headless)
Tests/vm/lens-vm ssh '. ~/lens/bin/g.sh; relaunch; serve; owa reply; focusbody; L dev-run grammar-fast; waitlog "grammar: polished in"; shot r1'
Tests/vm/lens-vm pull /Users/admin/lens/shots/r1.png /tmp/r1.png
```

- VM `lens-test`: the one shared VM (bansho uses it too; macOS 26.6, admin/admin). Lens started from ssh inherits sshd's
  Accessibility + Screen Recording, so nothing has to be granted and nothing appears on the host.
- Chrome is installed in the VM; `owa reply|new|notes` opens the Outlook Web copy as an app window.
- `guest/mdgen` is a deterministic stand-in (fixes the fixture's known typos, keeps line breaks; `email` writes simple
  HTML), so GUI tests need no AI agent. Real agent quality is checked on the host with `mdgen polish` on a file.
- ssh / scp tests: `utm` inside the VM, never real hosts. It is `testbox` (CT104 on the media server, always on,
  no outbound; `~/src/home_server/testbox/README.md`) through the node's tailnet forward `100.101.90.90:2222`, user
  `tester`, passphrase key `~/.ssh/utm_pass` (passphrase `lens-pass`). Key login only: no password accounts there.
- Another VM for parallel work: `tart clone lens-test lens-jobs` (delete it after), then `LENS_VM=lens-jobs Tests/vm/lens-vm sync|run|ssh …`
  (its build, key and log live in `~/Library/Caches/LensBuild/vm-lens-jobs`, apart from `lens-test`'s).
- `cases/activity.sh` needs the ssh alias `selftest` (the VM's own sshd, a test-only key), set up once in the VM:
  `ssh-keygen -q -t ed25519 -N "" -f ~/.ssh/selftest; cat ~/.ssh/selftest.pub >> ~/.ssh/authorized_keys;`
  `printf 'Host selftest\n HostName 127.0.0.1\n User admin\n IdentityFile ~/.ssh/selftest\n IdentitiesOnly yes\n StrictHostKeyChecking accept-new\n' >> ~/.ssh/config`.
  Uploads go to `/dev/null` from sparse files: no disk used.

## Worker jobs (a Claude agent in the VM)

```bash
Tests/vm/lens-vm job NAME BRIEF.md [REPO…]   # bundle REPOs (PATH or name=PATH; default: this repo as `lens`), clone as ~/NAME-<repo> in the VM,
                                             # copy the brief, start `claude -p … --dangerously-skip-permissions` detached (env: ~/.config/lens-agent/env), log ~/NAME.log
Tests/vm/lens-vm job-status NAME             # one-shot status: RUNNING / DONE (exit N), recent commits, dirty files, VM disk free
Tests/vm/lens-vm job-log NAME [LINES]        # tail the log (default 60 lines)
Tests/vm/lens-vm job-fetch NAME              # fetch each clone's main into its host repo as branch vm/NAME, then delete the clone in the VM (kept if dirty)
```

### VM worker rules (mandatory for every agent & orchestrator)

1. **Always reuse the persistent build cache — never build in `/tmp/stage`.**
   - `Makefile` defaults to `STAGE=~/Library/Caches/LensBuild` (which holds both Swift's `scratch/` and Cargo's `cargo/` target dir).
   - Inside the VM, build & install with `vm_build` (from `~/lens/bin/g.sh`) or:
     ```bash
     make app SIGN_ID=- && rsync -a --delete ~/Library/Caches/LensBuild/Lens.app/ ~/lens/Lens.app/
     ```
   - Never pass `STAGE=/tmp/stage` and delete it afterwards: that throws away the warm Swift + Rust build cache and adds 3–5 minutes of cold recompilation to every job.
   - **Batch builds, never skimp on tests.** Write the whole step's code first, then run one `make test` and one app build,
     then the full test + usability pass (VM cases, screenshots, flows) on that build. Rebuild only to fix what the tests
     found. No compile after each small edit: compiling is the bottleneck here, testing is what matters.
2. **Always reset the VM desktop before driving GUI tests.**
   - `cleanup` in `~/lens/bin/g.sh` calls `reset_desktop` (closes stray Finder/Terminal windows and dismisses notification banners) so stacked windows never trip `Quit a Stuck App`, `scp-line`, or screenshots. Call `reset_desktop` before ad-hoc interactive GUI runs too.
3. **Isolate test state.**
   - Pass temporary paths (`LENS_RECENT=/tmp/recent-test.json`, `LENS_SETS=/tmp/sets-test.json`, `LENS_CONFIG=/tmp/test.toml`) in new VM cases so test fixtures never pollute the VM's persistent ledgers across runs.
4. **Keep VM disk tidy & respect GUI concurrency.**
   - Only **one GUI-driving worker** may run per VM (shared window server, focus, clipboard, `~/lens/Lens.app`). Apple allows up to 2 concurrent macOS VMs (`tart clone lens-test lens-test-2` for 2× parallel GUI waves).
   - `lens-vm job` auto-prunes `/tmp/*.bundle`, `/tmp/stage`, and screenshots beyond the 40 newest in `~/lens/runs` and `~/lens/shots`. Orchestrators should delete `~/NAME-<repo>` in the VM once its branch is fetched and merged.

- `screenshot.sh` runs the real `lens-shot` (Lens starts it): parent pid, region capture + Return → PNG on the clipboard, Copy Text on a rendered image
  (`guest/text-image.swift`), `edit`, `kill -9` restart, Hyper+X overlay, exit with Lens. Socket helper: `guest/shot-sock.py`. `Tests/vm/lens-vm run screenshot 150`.
- Cases: `pills.sh` (Bansho's quick agent is gone, so no stub):
  `Tests/vm/lens-vm run pills 150`; screenshots of the three tabs (Tools over Finder and over Terminal, Recent Files, Recent Screenshots) land in `~/lens/runs/pills-*.png`. It uses Finder as the app in front
  (no Chrome needed). Synthetic ⌃Tab is swallowed by macOS in the VM (the app switcher opens), so the case switches with ← / →;
  ⌃Tab is covered by `PillTests.switchKeys` only.
- `shots.sh`: the Recent Screenshots tab and the floating picture preview (⏎ / ⌘O on a picture on either Recent tab opens lens-shot's popup,
  Esc closes it and the same tab, filter and selection are back; a text file keeps ⏎'s old action). Popup detector: System Events window count of
  `lens-shot`. `Tests/vm/lens-vm run shots 240`; screenshots in `~/lens/runs/shots-*.png`.
- `open-pictures.sh`: Open on pictures is never Preview.app: one → popup, 2+ marked → Screenshot Editor, mixed → editor + text viewer, helper killed → restarted. `OPC_APP=path` runs a private build copy. `Tests/vm/lens-vm run open-pictures 300`.
- `preview.sh`: the right-hand `filename | preview` pane of Recent Files / Recent Screenshots (JSON, long text, image, PDF, folder, binary; `⌘⇧P` hides / shows it with the card keeping `x y w h`; arrows keep working). Uses `LENS_RECENT=/tmp/recent-preview.json`; `keytap 35 cmd+shift` is the two-modifier syntax. `Tests/vm/lens-vm run preview 240`; screenshots in `~/lens/runs/preview-*.png`.
- `smooth.sh`: the Hyper+X smoothness pass: Tools → Create File / Grammar fast / Format Text / Quit a Stuck App / SSH & SCP / SCP line keep the exact palette `x y w h` (800 × 592),
  Format Text auto-detect (numbers → To SQL, ids → To Grep, prose → Pretty Print), `⇧Space` on a picture = floating preview (palette stays up), inline `⌘R` rename
  (stem selected, existing name refused in the box, Esc cancels, no dialog). `Tests/vm/lens-vm run smooth 240`; screenshots in `~/lens/runs/smooth-*.png`.
- `grammar-thread.sh`: Grammar fast's Thread context over the Outlook Web fixtures `#thread` (compose quote, 4 messages) and `#pane` (reading pane, 3 messages) with the stub agent (`last-message.txt` / `last-system.txt` in `LENS_GRAMMAR_STUB_DIR`, default `/tmp/lens-grammar-stub`; the thread is inside the message in `<thread>` tags); `LENS_OWNER_NAME="Daniel Baker"` makes the owner "you". Needs Chrome (`owa`). `Tests/vm/lens-vm run grammar-thread 300`; screenshots in `~/lens/runs/grammar-thread-*.png`. Run 2026-12-23 on the Chrome VM: passes. Cases that read the palette's remembered tab or the grammar engine (`lens.palette.lastPill`, `grammarEngineV2`) depend on the case before them: reset both (`defaults delete dev.danielbaker.lens …`) before a run.
- Added 2026-12-23 (one case = one topic, screenshots `~/lens/runs/gp-*.jpg`): `hyper-s-tools` (Hyper+S always Tools, rows 1–7 in four apps), `grammar-draft-sources` (Outlook Web draft / reply / selection;
  never a search box, To, Subject, reading pane; Finder = clipboard), `grammar-unseen-running` (running polish wins, unseen result only for no draft / same text; 22 s stub delay),
  `grammar-highlights-photos` (visual, brightest + darkest photo), `grammar-clipboard-types` (plain text only after every copy path), `recent-bulk-store` (600-file unzip = one row, MISS lines, big store),
  `recent-marks-ask-find` (⌘A / ⌃A, ask above 10 files, ⌘F), `saves-default-folder` (~/Downloads/Lens/<date>). Helper `axfocus2 PID LABEL` focuses To / Subject / Search. `hints-ink-accessibility` (hints on the brightest/darkest photo, Reduce Transparency, Increase Contrast, ⌘/ sheets; restores the defaults).
  These cases run in the VM itself (`/tmp/runcase.sh`-style: `. ~/lens/bin/g.sh; perl -e 'alarm 300; exec @ARGV' zsh ~/lens/cases/NAME.sh`) or through `lens-vm run`.
- Grammar fast direct (2026-12-31): `guest/fake-claude` is a fake `claude` executable whose mode comes from a file (run with `LENS_CLAUDE=path`); the cases `grammar-direct-*.sh` use it for timeout, retry, cancel, quit and Retry. The old `review.sh` / `review-row.sh` cases went with the Review Drawer.
