# set-remove: ⌫ in the palette's set view removes the marked rows (or the cursor row) from the set, ⌘Z puts them
# back, and the File Sets window's ⌘Z undoes a remove made in the palette (one undo store). ⌫ never navigates:
# going back is Esc only. (UI audit F5, Q8 = a.) Usage: Tests/vm/lens-vm run set-remove 120
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
export LENS_SETS=~/lens/sets-remove.json
D=~/lens/rmset; rm -rf $D; mkdir -p $D
for f in a.txt b.pdf c.png d.md; do echo "$f" > $D/$f; done
python3 - "$D" "$LENS_SETS" <<'P'
import json, sys
d, out = sys.argv[1], sys.argv[2]
t = "2026-12-01T10:00:00Z"
items = [{"path": f"{d}/{n}", "added": t, "isFolder": False} for n in ["a.txt", "b.pdf", "c.png", "d.md"]]
json.dump({"sets": [{"name": "rmset", "items": items, "created": t, "updated": t}]}, open(out, "w"))
P
count() { L sets | grep -c " $D/"; }
check "the set starts with 4 files" '[ "$(count)" = 4 ]'
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
killall Finder 2>/dev/null; sleep 2
open $D; sleep 2

# 1. the set in the palette over Finder; ⌫ on the cursor row (a.txt)
L sets attach rmset; waitlog "sets: palette: rmset" 6
sleep 0.6; ~/lens/bin/keytap 51; sleep 0.8   # ⌫
check "⌫ removed the cursor row from the set" 'new | grep -q "palette ⌫: removed 1 from rmset"'
check "3 left in the set, the file still on disk" '[ "$(count)" = 3 ] && [ -f $D/a.txt ]'
check "⌫ did not go back or close (palette still up)" '~/lens/bin/wins Lens | awk -F"\t" "\$6>=300 && \$7>=150" | grep -q .'
shot set-remove-1

# 2. ⌘Z puts it back
~/lens/bin/keytap 6 cmd; sleep 0.8
check "⌘Z put the row back" 'new | grep -q "undo: put back 1 in rmset" && [ "$(count)" = 4 ]'

# 3. Space marks two rows, ⌫ removes both
~/lens/bin/keytap 49; sleep 0.2; ~/lens/bin/keytap 49; sleep 0.3   # Space ×2: a.txt, b.pdf
~/lens/bin/keytap 51; sleep 0.8
check "⌫ removed the 2 marked rows" 'new | grep -q "palette ⌫: removed 2 from rmset" && [ "$(count)" = 2 ]'
shot set-remove-2
cp ~/lens/shots/set-remove-2.png ~/lens/shots/fix-F5.png

# 4. Esc goes back / closes; then the File Sets window's ⌘Z undoes the palette's remove (one store)
~/lens/bin/keytap 53; sleep 0.6
~/lens/bin/mouse 200 300
L sets open rmset; sleep 1.5
read wx wy ww wh <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=400 && $7>=250 {print $4,$5,$6,$7; exit}')"
~/lens/bin/click $((wx + 300)) $((wy + 34 + 30 + 10 + 28 + 14)); sleep 0.5   # a row: the window has the keyboard
~/lens/bin/keytap 6 cmd; sleep 0.8
check "window ⌘Z put back the palette's 2" 'new | grep -q "undo: put back 2 in rmset" && [ "$(count)" = 4 ]'
shot set-remove-3
~/lens/bin/keytap 53; sleep 0.4
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
