# pills: the palette's pill strip (Tools · Recent · Shots · Here) and the Hyper keys. Nothing in Lens talks to Bansho any more.
# Hyper+S opens on Tools, ← → switch (⌃Tab is eaten by macOS for synthetic keys in the VM: unit-tested only), Hyper+S while open = next pill; (Recent: recent.sh; Tools: tools.sh);
# Hyper+X goes to lens-shot now (screenshot.sh covers it).
# Screenshots of each pill: ~/lens/runs/pills-*.png.  Usage: Tests/vm/lens-vm run pills 150
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
snap() { screencapture -x ~/lens/runs/pills-$1.png; }
hyper() { ~/lens/bin/keytap "$1" hyper; sleep 1; }
relaunch; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }
since() { tail -n +$((START+1)) $LOG | grep -c "$1"; }

# 1. Hyper+S opens on Tools: the flat numbered list (docs/images/tools-pill.png is this screenshot)
hyper 1                                       # S
check "Hyper+S opens the palette on Tools" 'new | grep -q "pill: opened on tools" && [ -n "$(lens_palette)" ]'
check "Tools lists rows 1–9 in order, Recent Files first" 'new | grep "show:" | tail -1 | grep -q "→ tools-recent-files tools-recent-shots shot-screenshot tool-create-file grammar-fast tool-pretty-print tool-text-table tool-find-window"'
snap 1-tools
# 2. → walks Tools → Recent → Shots → Here (wraps); ← goes back
~/lens/bin/keytap 124; sleep 0.8; snap 2-recent
check "→ goes to Recent" 'new | grep -q "pill: → recent"'
~/lens/bin/keytap 124; sleep 0.8; snap 3-shots
check "→ again goes to Shots" 'new | grep -q "pill: → shots"'
~/lens/bin/keytap 124; sleep 0.8; snap 4-here
check "→ again goes to Here" 'new | grep -q "pill: → here"'
~/lens/bin/keytap 124; sleep 0.8
check "→ on an empty filter wraps Here → Tools" 'new | grep "pill: →" | tail -1 | grep -q tools'
~/lens/bin/keytap 123; sleep 0.8
check "← goes back to Here" 'new | grep "pill: →" | tail -1 | grep -q here'
# 3. Hyper+S while open = next pill (Here → Tools), the palette stays open
hyper 1
check "Hyper+S while open moves to the next pill" 'new | grep "pill: →" | tail -1 | grep -q tools && [ -n "$(lens_palette)" ]'
# 4. Tab = next control only; Tab on row 1 with the list focused opens Recent Files; Esc goes back to Tools
~/lens/bin/keytap 48; sleep 0.5
check "Tab moves the keyboard into the list" 'new | grep -q "keys: Tab → list"'
snap 5-tools-list-focus
~/lens/bin/keytap 48; sleep 0.8
check "Tab on row 1 of Tools opens Recent Files" 'new | grep -q "pill: Tools row opened recent"'
~/lens/bin/keytap 48; sleep 0.4; ~/lens/bin/keytap 48; sleep 0.4
check "Tab on Recent never marks (no marked line)" '! new | grep -q "marked"'
~/lens/bin/keytap 53; sleep 0.8
check "Esc from a list Tools opened goes back to Tools" 'new | grep "pill: →" | tail -1 | grep -q tools && [ -n "$(lens_palette)" ]'
# 5. bare 2 runs row 2 (Recent Screenshots → Shots); a filter keeps its text
~/lens/bin/typekeys "2"; sleep 0.8
check "bare 2 on an empty filter opens Recent Screenshots" 'new | grep -q "pill: Tools row opened shots"'
~/lens/bin/keytap 53; sleep 0.6
~/lens/bin/typetext "create"; sleep 0.6
snap 6-tools-filtered
~/lens/bin/keytap 18 cmd; sleep 0.8
check "⌘1 mid-filter runs row 1 of the filtered list (Create File)" 'new | grep -q "tool: open create-file"'
~/lens/bin/keytap 53; sleep 0.5; ~/lens/bin/keytap 53; sleep 0.5
# 6. Esc clears a typed filter first, then closes
[ -z "$(lens_palette)" ] || { ~/lens/bin/keytap 53; sleep 1; }
check "the palette closed" '[ -z "$(lens_palette)" ]'
# 7. Hyper+X goes to lens-shot
hyper 7                                       # X
check "Hyper+X goes to lens-shot" 'new | grep -qE "shot: screenshot: (ok|no answer)"'
~/lens/bin/keytap 53; sleep 0.5
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
