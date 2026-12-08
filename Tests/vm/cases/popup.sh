# popup: the unified adaptive Liquid Glass Lens pill on the window's right edge (~38% down, showing the iris icon + live
# spelling/grammar issue count pill when typing in email; never covers left-edge herdr tabs); clicking opens the list to its
# left sized to its rows; ⏎ on row 0 (Harper) shows the preview over most of the window without a search field.
# Usage: Tests/vm/lens-vm run popup 120
. ~/lens/bin/g.sh
printf '' | pbcopy
relaunch; serve; owa reply; focusbody
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
win() { ~/lens/bin/wins "Google Chrome" | awk -F'\t' '$3==0 && $6>300 {print $4,$5,$6,$7; exit}'; }    # x y w h, top-left coords
lens() { ~/lens/bin/wins Lens | awk -F'\t' -v big=$1 '(big && $6>=300) || (!big && $6>=30 && $6<=100 && $7>=28 && $7<=56) {print $4,$5,$6,$7; exit}'; }

read wx wy ww wh <<< "$(win)"
~/lens/bin/mouse 600 700; sleep 1.5
read bx by bw bh <<< "$(lens 0)"
echo "window $wx,$wy ${ww}x$wh  pill $bx,$by ${bw}x$bh"
[ -n "$bx" ] || { echo "FAIL no Lens pill"; exit 1; }
cy=$((by + bh / 2)); cx=$((bx + bw / 2))
check "pill inside compose area right under Subject (x=$cx, y=$cy)" '[ $cx -ge $((wx + 250)) ] && [ $cx -le $((wx + ww - 80)) ] && [ $(( (cy - wy) * 100 / wh )) -ge 35 ] && [ $(( (cy - wy) * 100 / wh )) -le 60 ]'
check "pill expanded to show live issue count (width ${bw} pt)" '[ $bw -ge 48 ]'
shot popup-pill

focusbody; ~/lens/bin/click $((bx + bw / 2)) $((by + bh / 2)); sleep 1.5
read dx dy dw dh <<< "$(lens 1)"; shot popup-review
echo "review drawer $dx,$dy ${dw}x$dh"
check "review drawer opens on pill click" '[ -n "$dx" ] && [ $dw -ge 340 ] && [ $dw -le 420 ]'
check "review drawer anchored below the pill" '[ $dy -ge $((by + bh - 20)) ] && [ $dy -le $((by + bh + 40)) ]'

# Tab switches from Review Drawer -> full Actions Palette
~/lens/bin/keytap 48; sleep 1.5
n=$(grep "show: " $LOG | tail -1 | sed 's/.*→ //' | wc -w | tr -d ' ')
read px py pw ph <<< "$(lens 1)"; shot popup-list
echo "list $px,$py ${pw}x$ph, $n rows"
check "list opens via Tab from review drawer" '[ -n "$px" ] && [ $n -ge 4 ]'
check "list fits its rows (${ph} pt for $n)" '[ $ph -le $((120 + n * 33 + 4)) ]'
check "list anchored below the pill" '[ $py -ge $((by + bh - 14)) ] && [ $py -le $((by + bh + 40)) ]'
check "list over the app" '[ $px -ge $wx ] && [ $py -ge $wy ] && [ $((px + pw)) -le $((wx + ww)) ] && [ $((py + ph)) -le $((wy + wh)) ]'
check "list covers under a third of the window" '[ $((pw * ph * 3)) -le $((ww * wh)) ]'
check "list has its search field" '[ $(~/lens/bin/axcount $(pgrep -x Lens) AXTextField) -ge 1 ]'

# Row 0 is Fix spelling & grammar · Apple FM (offline, no ask step): on this OWA reply one ⏎ opens the word-level diff preview
check "Harper is row 0 of the list" 'grep "show: " $LOG | tail -1 | grep -q "→ fix-grammar-harper-email "'
~/lens/bin/keytap 36; waitlog "harper-grammar completed|word edits|result in|failed" 15; sleep 1.5
check "Harper ran from one Enter" 'tail -20 $LOG | grep -q "fix-grammar-harper-email harper-grammar completed"'
read px py pw ph <<< "$(lens 1)"; shot popup-preview
echo "preview $px,$py ${pw}x$ph"
check "preview over most of the window ($(( pw * ph * 100 / (ww * wh) )) %)" '[ $((pw * ph * 100 / (ww * wh))) -ge 60 ] && [ $px -ge $wx ] && [ $py -ge $wy ] && [ $((px + pw)) -le $((wx + ww)) ] && [ $((py + ph)) -le $((wy + wh)) ]'
check "preview has no search field" '[ $(~/lens/bin/axcount $(pgrep -x Lens) AXTextField) = 0 ]'
~/lens/bin/keytap 36; waitlog "toast: shown beside orb" 15; sleep 1
read tx ty tw th <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=260 && $6<=340 {print $4,$5,$6,$7; exit}')"
shot popup-toast
echo "toast $tx,$ty ${tw}x$th"
check "change diff toast appears beside the orb" '[ -n "$tx" ] && grep -q "toast: shown beside orb" $LOG'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
