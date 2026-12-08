# review-row: the palette's row 1 "Review N issues" opens the Review Drawer (UI audit F12); Tab → palette, Esc → drawer.
# Usage: Tests/vm/lens-vm run review-row 90
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
relaunch; serve; owa reply; focusbody; sleep 3
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
~/lens/bin/keytap 49 hyper; sleep 1.5
check "Review N issues is row 1 in email" 'new | grep "show:" | tail -1 | grep -q "→ review-issues "'
shot review-row-1-palette
~/lens/bin/keytap 36; sleep 2
check "⏎ opens the Review Drawer" 'new | grep -q "palette → Review Drawer" && new | grep -q "review: opened drawer"'
shot review-row-2-drawer
~/lens/bin/keytap 48; sleep 1.5; ~/lens/bin/keytap 53; sleep 1.5
check "Tab → palette, Esc → drawer again" 'new | grep -q "Esc: back to the Review Drawer"'
~/lens/bin/keytap 53; sleep 0.5
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
