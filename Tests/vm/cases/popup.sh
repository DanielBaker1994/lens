# popup: the unified adaptive Liquid Glass Lens pill on the window's right edge (~38% down, showing the iris icon + live
# spelling/grammar issue count pill when typing in email; never covers left-edge herdr tabs); clicking opens the list to its
# left sized to its rows; ⏎ shows the preview over most of the window without a search field.
# Usage: Tests/vm/lens-vm run popup 120
. ~/lens/bin/g.sh
relaunch; serve; owa reply; focusbody
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
win() { ~/lens/bin/wins "Google Chrome" | awk -F'\t' '$3==0 && $6>300 {print $4,$5,$6,$7; exit}'; }    # x y w h, top-left coords
lens() { ~/lens/bin/wins Lens | awk -F'\t' -v big=$1 '(big && $6>=300) || (!big && $6>=30 && $6<=90 && $7>=28 && $7<=44) {print $4,$5,$6,$7; exit}'; }

read wx wy ww wh <<< "$(win)"
~/lens/bin/mouse 600 700; sleep 1.5
read bx by bw bh <<< "$(lens 0)"
echo "window $wx,$wy ${ww}x$wh  pill $bx,$by ${bw}x$bh"
[ -n "$bx" ] || { echo "FAIL no Lens pill"; exit 1; }
cy=$((by + bh / 2)); right=$((wx + ww)); cx=$((bx + bw / 2)); dx=$((cx - right))
check "pill on the window's right edge (center offset $dx pt from right edge)" '[ $dx -ge -44 ] && [ $dx -le 12 ]'
check "pill upper-middle ($(( (cy - wy) * 100 / wh )) % down)" '[ $(( (cy - wy) * 100 / wh )) -ge 33 ] && [ $(( (cy - wy) * 100 / wh )) -le 44 ]'
check "pill expanded to show live issue count (width ${bw} pt)" '[ $bw -ge 48 ]'
shot popup-pill

focusbody; ~/lens/bin/click $((bx + bw / 2)) $((by + bh / 2)); sleep 1.5
n=$(grep "show: " $LOG | tail -1 | sed 's/.*→ //' | wc -w | tr -d ' ')
read px py pw ph <<< "$(lens 1)"; shot popup-list
echo "list $px,$py ${pw}x$ph, $n rows"
check "list opens on a click" '[ -n "$px" ] && [ $n -ge 4 ]'
check "list fits its rows (${ph} pt for $n)" '[ $ph -le $((120 + n * 33 + 4)) ]'
check "list to the left of the pill" '[ $((px + pw)) -le $((bx + 12)) ] && [ $((bx - (px + pw))) -le 80 ] && [ $py -le $cy ] && [ $((py + ph)) -ge $cy ]'
check "list over the app" '[ $px -ge $wx ] && [ $py -ge $wy ] && [ $((px + pw)) -le $((wx + ww)) ] && [ $((py + ph)) -le $((wy + wh)) ]'
check "list covers under a third of the window" '[ $((pw * ph * 3)) -le $((ww * wh)) ]'
check "list has its search field" '[ $(~/lens/bin/axcount $(pgrep -x Lens) AXTextField) -ge 1 ]'

~/lens/bin/keytap 36; waitlog "word edits|result in|failed" 30; sleep 1.5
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
