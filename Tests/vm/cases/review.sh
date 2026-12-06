# review: Milestone 2 inline Grammarly experience — Chrome underlines, Anchored Review Drawer,
# single-issue keyboard fix, session dismiss, batch "Fix all safe issues", and true atomic in-place Undo.
# Usage: Tests/vm/lens-vm run review 120
. ~/lens/bin/g.sh
relaunch; serve; owa reply; focusbody
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
lens_pill() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=30 && $6<=100 && $7>=28 && $7<=56 {print $4,$5,$6,$7; exit}'; }
lens_drawer() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=340 && $6<=430 && $7>=140 {print $4,$5,$6,$7; exit}'; }
lens_toast() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=260 && $6<=340 && $7>=60 {print $4,$5,$6,$7; exit}'; }

~/lens/bin/mouse 600 700; sleep 2.0
read bx by bw bh <<< "$(lens_pill)"
echo "pill $bx,$by ${bw}x$bh"
check "pill visible with issues" '[ -n "$bx" ] && [ $bw -ge 48 ]'
shot review-01-underlines

# 1. Click pill -> Anchored Review Drawer opens directly beneath orb
focusbody; ~/lens/bin/click $((bx + bw / 2)) $((by + bh / 2)); sleep 1.5
read dx dy dw dh <<< "$(lens_drawer)"
echo "drawer $dx,$dy ${dw}x$dh"
check "review drawer opens" '[ -n "$dx" ] && grep -q "review: opened drawer" $LOG'
shot review-02-drawer

# 2. Press Return -> fixes first issue in-place without closing drawer
~/lens/bin/keytap 36; waitlog "review: inline fix applied" 10; sleep 1.2
check "single inline fix applied via keyboard" 'grep -q "review: inline fix applied" $LOG'
shot review-03-after-single

# 3. Press 'd' (keycode 2) -> dismisses next issue for this session
~/lens/bin/keytap 2; waitlog "dict: dismissed" 8; sleep 0.8
check "session dismiss works via keyboard" 'grep -q "dict: dismissed" $LOG'

# 4. Click "Fix N spelling & grammar issues" batch button (top banner inside drawer: dy + 69)
read dx dy dw dh <<< "$(lens_drawer)"
~/lens/bin/click $((dx + dw / 2)) $((dy + 69)); waitlog "review: batch fix applied" 20; sleep 1.5
read tx ty tw th <<< "$(lens_toast)"
echo "toast $tx,$ty ${tw}x$th"
check "batch fix applied and diff toast shown" '[ -n "$tx" ] && grep -q "review: batch fix applied" $LOG'
shot review-04-batch-toast

# 5. Click Undo button on the diff toast (top-right inside toast: tx + tw - 66, ty + 31) -> true in-place Undo!
~/lens/bin/click $((tx + tw - 66)) $((ty + 31)); waitlog "undo: restored pre-edit text in-place" 15; sleep 1.2
check "true atomic in-place Undo restored text" 'grep -q "undo: restored pre-edit text in-place" $LOG'
shot review-05-undo

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
