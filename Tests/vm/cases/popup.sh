# popup: the unified adaptive Liquid Glass Lens pill on the window's right edge (~38% down, showing the iris icon + live
# spelling/grammar issue count pill when typing in email; never covers left-edge Rex tabs); clicking opens the list to its
# left sized to its rows; the list's `Fix Writing…` row (typed in the filter, ⏎) opens the one Grammar fast window over the app and
# polishes in it (claude stub; grammar never writes into the app, so there is no diff preview and no Replace any more).
# Usage: Tests/vm/lens-vm run popup 120
. ~/lens/bin/g.sh
printf '' | pbcopy
export LENS_GRAMMAR_AGENT=stub LENS_GRAMMAR_HISTORY=/tmp/lens-popup-history.json LENS_GRAMMAR_RESULTS=/tmp/lens-popup-results; rm -rf $LENS_GRAMMAR_HISTORY $LENS_GRAMMAR_RESULTS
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
check "list is centred over the app (LensPanel.place centres every open)" '[ $(( (px + pw / 2) - (wx + ww / 2) )) -ge -40 ] && [ $(( (px + pw / 2) - (wx + ww / 2) )) -le 40 ] && [ $(( (py + ph / 2) - (wy + wh / 2) )) -ge -60 ] && [ $(( (py + ph / 2) - (wy + wh / 2) )) -le 60 ]'
check "list over the app" '[ $px -ge $wx ] && [ $py -ge $wy ] && [ $((px + pw)) -le $((wx + ww)) ] && [ $((py + ph)) -le $((wy + wh)) ]'
check "list covers under a third of the window" '[ $((pw * ph * 3)) -le $((ww * wh)) ]'
check "list has its search field" '[ $(~/lens/bin/axcount $(pgrep -x Lens) AXTextField) -ge 1 ]'

# The app's rows sit in the list (no Apple FM, no Haiku polish, no Harper: those rows are retired); `Fix Writing…` opens the Grammar window
check "the list has Fix Writing… and no retired grammar rows" 'grep "show: " $LOG | tail -1 | grep -q "fix-writing-email" && ! grep "show: " $LOG | tail -1 | grep -qiE "harper|rewrite-email|fix-grammar-email|apple"'
~/lens/bin/typekeys "fix writing"; sleep 0.5; ~/lens/bin/keytap 36; waitlog "grammar: polished in" 25; sleep 1.2
read px py pw ph <<< "$(lens 1)"; shot popup-grammar
echo "grammar window $px,$py ${pw}x$ph"
check "Fix Writing… polished in the Grammar window" 'tail -30 $LOG | grep -q "grammar: Fix Writing… from" && tail -30 $LOG | grep -q "grammar: polished in"'
check "the window opens over the app, inside it" '[ -n "$px" ] && [ $pw -ge 500 ] && [ $px -ge $wx ] && [ $((px + pw)) -le $((wx + ww)) ]'
check "grammar wrote nothing into the app (no paste)" '! tail -40 $LOG | grep -q "paste: done"'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
