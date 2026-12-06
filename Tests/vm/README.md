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
- scp tests: the UTM VM `utm-ubuntu`, never real hosts.
