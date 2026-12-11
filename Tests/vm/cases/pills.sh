# pills: the palette's pill strip (Here · Recent · Shots · Tools), the Hyper keys, and the rows that forward to Bansho's
# quick agent ($TMPDIR/ks-quick.sock, here a python3 stub that logs request lines and answers ok / pong).
# Hyper+S opens on Recent, ← → switch (⌃Tab is eaten by macOS for synthetic keys in the VM: unit-tested only), Hyper+S while open = next pill; Find Recent Files sends `open<TAB>paths` (the Tools steps are native: tools.sh);
# Hyper+X goes to lens-shot now (screenshot.sh covers it); with the stub stopped the Bansho rows say Needs Bansho.
# Screenshots of each pill: ~/lens/runs/pills-*.png.  Usage: Tests/vm/lens-vm run pills 150
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
STUB_LOG=/tmp/ks-quick-stub.log; SOCK="${TMPDIR:-/tmp}/ks-quick.sock"
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
snap() { screencapture -x ~/lens/runs/pills-$1.png; }
hyper() { ~/lens/bin/keytap "$1" hyper; sleep 1; }
start_stub() { rm -f $STUB_LOG; (nohup python3 ~/lens/bin/ks-quick-stub.py "$SOCK" $STUB_LOG >/tmp/ks-stub.out 2>&1 &); for i in $(seq 1 20); do [ -S "$SOCK" ] && return 0; sleep 0.25; done; }
stop_stub() { pkill -f ks-quick-stub.py; sleep 0.5; rm -f "$SOCK"; }
stop_stub; start_stub
relaunch; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }
since() { tail -n +$((START+1)) $LOG | grep -c "$1"; }

# 1. Hyper+S opens on Recent
hyper 1                                       # S
check "Hyper+S opens the palette on Recent" 'new | grep -q "pill: opened on recent" && [ -n "$(lens_palette)" ]'
snap 1-recent
# 2. ⌃Tab: Recent → Shots → Tools; → wraps to Here; ← back to Tools
~/lens/bin/keytap 124; sleep 0.8; snap 2-shots
check "→ goes to Shots" 'new | grep -q "pill: → shots"'
~/lens/bin/keytap 124; sleep 0.8; snap 3-tools
check "→ again goes to Tools" 'new | grep -q "pill: → tools"'
~/lens/bin/keytap 124; sleep 0.8; snap 4-here
check "→ on an empty filter wraps Tools → Here" 'new | grep -q "pill: → here"'
~/lens/bin/keytap 123; sleep 0.8
check "← goes back to Tools" '[ "$(new | grep "pill: →" | tail -1)" != "" ] && new | grep "pill: →" | tail -1 | grep -q tools'
# 3. Hyper+S while open = next pill (Tools → Here), the palette stays open
hyper 1
check "Hyper+S while open moves to the next pill" 'new | grep "pill: →" | tail -1 | grep -q here && [ -n "$(lens_palette)" ]'
# 4. back to Tools; the filter is kept per pill: type "create" on Tools, leave, come back
~/lens/bin/keytap 123; sleep 0.6              # Here → Tools
~/lens/bin/typetext "create"; sleep 0.6
snap 5-tools-filtered
hyper 1; hyper 1; hyper 1; hyper 1                    # Hyper+S ×4 with a filter typed: Tools → Here → Recent → Shots → Tools
snap 6-tools-kept
# 5. ⏎ on Find Recent Files (the one row left that forwards; Create File & co are native since Phase 3c): the palette closes, the stub gets open<TAB>paths
hyper 1; hyper 1                              # Tools → Here → Recent
rm -f $STUB_LOG
~/lens/bin/keytap 36; sleep 1.5
check "Find Recent Files forwards open<TAB>paths" 'grep -q "^open<TAB>paths$" $STUB_LOG'
check "the palette closed before forwarding" '[ -z "$(lens_palette)" ]'
# 6. Hyper+X no longer goes to Bansho's agent (Phase 2: lens-shot); the stub sees nothing
rm -f $STUB_LOG
hyper 7                                       # X
check "Hyper+X does not reach Bansho's agent" '! grep -q "^screenshot" $STUB_LOG'
check "Hyper+X goes to lens-shot" 'new | grep -qE "shot: screenshot: (ok|no answer)"'
~/lens/bin/keytap 53; sleep 0.5
# 7. no Bansho: rows say Needs Bansho, Hyper+X warns
stop_stub
hyper 1                                       # opens on Recent
snap 7-needs-bansho
~/lens/bin/keytap 36; sleep 1
check "Find Recent Files is disabled without Bansho" 'new | grep -q "disabled: Needs Bansho"'
~/lens/bin/keytap 53; sleep 0.6               # close
stop_stub
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
