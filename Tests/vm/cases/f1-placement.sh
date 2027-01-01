# f1-placement: a set opened over Outlook Web sits beside the compose body, never over it, and a row drags into the
# body (UI audit F1). Usage: Tests/vm/lens-vm run f1-placement 120
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
export LENS_SETS=~/lens/sets-f1.json
D=~/lens/f1set; rm -rf $D $LENS_SETS; mkdir -p $D
for f in a.txt b.txt; do echo "dropped $f" > $D/$f; done
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
killall Finder 2>/dev/null; sleep 2
open -R $D/a.txt; sleep 2; ~/lens/bin/keytap 0 cmd; sleep 0.5
L dev-run tool-file-sets; waitlog "mark: Finder folder" 6; ~/lens/bin/keytap 36; sleep 1; ~/lens/bin/keytap 36; sleep 1; ~/lens/bin/keytap 36; sleep 0.5   # set "f1set"
check "set made" 'L sets | grep -q "^f1set$"'

serve; owa new; focusbody; sleep 1
L dev-run tool-file-sets; sleep 1.5; ~/lens/bin/keytap 36; sleep 1.5   # ⏎ opens the set in the palette
shot f1-1-set-beside-mail
H=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.mainScreen.frame.size.height')   # no Finder automation prompt
T=$(new | grep "drag-out target:" | tail -1 | sed -E 's/.*target: (-?[0-9]+),(-?[0-9]+) ([0-9]+)×([0-9]+).*/\1 \2 \3 \4/')
read tx ty tw th <<< "$T"; ty=$((H - ty - th))   # Cocoa → top-left coordinates, like wins
read px py pw ph <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=260 && $6<=480 {print $4,$5,$6,$7; exit}')"
echo "target $tx,$ty ${tw}x$th · palette $px,$py ${pw}x$ph"
check "the drop target was found" '[ -n "$tw" ] && [ "$tw" -gt 160 ]'
check "palette is compact (≤ 480 pt wide)" '[ -n "$pw" ] && [ "$pw" -le 480 ]'
check "palette never over the compose body" '[ $((px + pw)) -le $tx ] || [ $px -ge $((tx + tw)) ] || [ $((py + ph)) -le $ty ] || [ $py -ge $((ty + th)) ]'

# drag the first row into the body: the page has no drop handler, so Chrome opens the dropped file
~/lens/bin/drag $((px + 120)) $((py + 140)) $((tx + tw / 2)) $((ty + th / 2)); sleep 2.5
shot f1-2-dropped
U=$(osascript -e 'tell application "Google Chrome" to get URL of active tab of front window' 2>/dev/null)
echo "chrome now at: $U"
check "a row dragged into the body reaches it" 'echo "$U" | grep -q "f1set/a.txt"'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
