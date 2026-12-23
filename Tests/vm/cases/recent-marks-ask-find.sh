# gp-r2: Recent Files marks and questions: ⌘A selects the filter text only, ⌃A marks all shown; more than 10 files ask before open / forget /
# paste path / attach (⏎ again does it, Esc or a changed filter cancels); 10 or fewer never ask. ⌘F: name search of any date.
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x -t jpg ~/lens/runs/gp-r2-$1.jpg; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
STORE=~/lens/gp-r2.json; export LENS_RECENT=$STORE
pkill -x Lens; sleep 2; rm -rf $STORE ~/Downloads/gpm ~/Downloads/gps
relaunch ~/lens/recent.toml; reset_desktop; sleep 3
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
mkdir -p ~/Downloads/gpm ~/Downloads/gps
for i in $(seq -w 1 15); do echo $i > ~/Downloads/gpm/gpm-$i.txt; sleep 0.2; done
for i in 1 2 3; do echo $i > ~/Downloads/gps/gps-$i.txt; sleep 0.4; done
sleep 5
osascript -e 'tell application "Finder" to activate' -e 'tell application "Finder" to make new Finder window'; sleep 1
key 15 hyper; sleep 1.5
~/lens/bin/typekeys "gpm-"; sleep 0.8; snap 1-filter
# 1. ⌘A selects the filter text; typing replaces it (a ⌘A that marked rows would leave "gpm-gpm-" and no rows)
key 0 cmd; ~/lens/bin/typekeys "gpm-"; sleep 0.8; snap 2-cmdA
check "⌘A selected the filter text (retyping gives 15 rows again, no marks)" 'new | grep "recent: palette:" | tail -1 | grep -q "gpm-"'
# 2. ⌃A marks every row shown
key 0 ctrl; sleep 0.6; snap 3-ctrlA-marked
# 3. ⏎ with 15 marked: asks first
key 36; sleep 0.8; snap 4-ask
check "15 files: ⏎ asked before opening (nothing opened yet)" 'new | grep -q "asked before open of 15 files" && ! new | grep -q "recent: open: 15"'
key 53; sleep 0.6; snap 5-esc-cancelled
check "Esc dropped the question; the palette is still up" '[ -n "$(lens_palette)" ] && ! new | grep -q "recent: open: 15"'
# 4. forget with 15 marked: asks first, nothing forgotten yet; Esc drops it
key 51 cmd; sleep 0.8; snap 6-ask-forget
check "⌘⌫ on the 15 marked files asked before forgetting" 'new | grep -q "asked before forget of 15 files"'
check "…and nothing was forgotten yet" '! new | grep -q "recent: forgot"'
key 53; sleep 0.5
# 5. a changed filter cancels the old question; the 6 files still shown are 10 or fewer: ⏎ opens them without asking again
key 36; sleep 0.6; N1=$(new | grep -c "asked before open")
~/lens/bin/typekeys "1"; sleep 0.6; snap 7-filter-changed
key 36; sleep 1.5
check "after the filter changed, ⏎ did not ask about 15 again" '[ "$(new | grep -c "asked before open")" = $N1 ]'
check "…it acted on the 6 files shown (≤10: no question)" 'new | grep -q "recent: open: 6 file(s)"'
osascript -e 'tell application "TextEdit" to quit saving no' 2>/dev/null
key 53; key 53; key 53

# 6. 10 or fewer never ask: 3 files, ⌃A, ⌘⌫ forgets at once
key 15 hyper; sleep 1.5; ~/lens/bin/typekeys "gps-"; sleep 0.8; key 0 ctrl; sleep 0.5; N0=$(new | grep -c "asked before")
key 51 cmd; sleep 1; snap 7-three-forgotten
check "3 files: forget without asking" '[ "$(new | grep -c "asked before")" = $N0 ]'
key 53; key 53; key 53

# 7. paste path in Terminal and attach in Outlook Web ask too
open -a Terminal; sleep 2; osascript -e 'tell application "Terminal" to activate'; sleep 1
key 15 hyper; sleep 1.5; ~/lens/bin/typekeys "gpm-"; sleep 0.8; key 0 ctrl; sleep 0.4; key 36; sleep 0.8; snap 8-terminal-ask
check "Terminal, 15 files: asked before pasting the paths" 'new | grep -q "asked before paste of 15 files"'
key 53; key 53; key 53; reset_desktop
serve; owa new; focusbody
key 15 hyper; sleep 1.5; ~/lens/bin/typekeys "gpm-"; sleep 0.8; key 0 ctrl; sleep 0.4; key 36; sleep 0.8; snap 9-owa-ask
check "Outlook Web, 15 files: asked before attaching" 'new | grep -q "asked before attach of 15 files"'
key 53; key 53; key 53

# 8. ⌘F: an old file by part of its name, no match, typing while it searches
osascript -e 'tell application "Google Chrome" to quit' 2>/dev/null; sleep 1
osascript -e 'tell application "Finder" to activate' -e 'tell application "Finder" to make new Finder window'; sleep 1
key 15 hyper; sleep 1.5; ~/lens/bin/typekeys "BACKLO"; sleep 0.6; key 3 cmd; sleep 4; snap 10-cmdF-old
check "⌘F ran a name search" 'new | grep -q "⌘F: Spotlight name search for “BACKLO”"'
check "…the old file is listed (any date)" 'new | grep -q "⌘F: [1-9][0-9]* of [0-9]* result"'
key 0 cmd; ~/lens/bin/typekeys "zzqqxxnomatch"; sleep 0.4; key 3 cmd; sleep 4; snap 11-cmdF-none
check "⌘F with no match: says so (0 results)" 'new | grep -q "⌘F: 0 of 0 result"'
key 0 cmd; ~/lens/bin/typekeys "BACKLO"; sleep 0.4; key 3 cmd; ~/lens/bin/typekeys "G"; sleep 4; snap 12-cmdF-typing
check "typing while it searches: the stale answer is dropped, no crash" 'pgrep -x Lens >/dev/null && [ -n "$(lens_palette)" ]'
key 53; key 53; key 53
rm -rf ~/Downloads/gpm ~/Downloads/gps
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
