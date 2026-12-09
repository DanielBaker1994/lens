# Lens GUI tests in a macOS VM

```bash
Tests/vm/lens-vm sync                     # make app, copy Lens.app + fixtures + stubs into the VM (boots it headless)
Tests/vm/lens-vm ssh '. ~/lens/bin/g.sh; relaunch; serve; owa reply; focusbody; L dev-run fix-grammar-email; waitlog "paste: done"; shot r1'
Tests/vm/lens-vm pull /Users/admin/lens/shots/r1.png /tmp/r1.png
```

- VM `lens-test`: an APFS clone of bansho's `ks-test` (macOS 26.6, admin/admin). Lens started from ssh inherits sshd's
  Accessibility + Screen Recording, so nothing has to be granted and nothing appears on the host.
- Chrome is installed in the VM; `owa reply|new|notes` opens the Outlook Web copy as an app window.
- `guest/mdgen` is a deterministic stand-in (fixes the fixture's known typos, keeps line breaks; `email` writes simple
  HTML), so GUI tests need no AI agent. Real agent quality is checked on the host with `mdgen polish` on a file.
- scp tests: the UTM VM `utm-ubuntu`, never real hosts. Start it with `utmctl start ubuntu-usb`
  (`open -g -a UTM` first if UTM isn't running). macOS quits a windowless UTM after ~5 min and the VM dies with it
  (port 2222 then refuses); `defaults write com.utmapp.UTM NSDisableAutomaticTermination -bool YES` stops that
  (set on the owner's Mac 2026-12-09).
- Another VM for parallel work: `tart clone ks-test lens-jobs`, then `LENS_VM=lens-jobs Tests/vm/lens-vm sync|run|ssh …`
  (its build, key and log live in `~/Library/Caches/LensBuild/vm-lens-jobs`, apart from `lens-test`'s).
- `cases/activity.sh` needs the ssh alias `selftest` (the VM's own sshd, a test-only key), set up once in the VM:
  `ssh-keygen -q -t ed25519 -N "" -f ~/.ssh/selftest; cat ~/.ssh/selftest.pub >> ~/.ssh/authorized_keys;`
  `printf 'Host selftest\n HostName 127.0.0.1\n User admin\n IdentityFile ~/.ssh/selftest\n IdentitiesOnly yes\n StrictHostKeyChecking accept-new\n' >> ~/.ssh/config`.
  Uploads go to `/dev/null` from sparse files: no disk used.
