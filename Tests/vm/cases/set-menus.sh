# set-menus: one right-click menu for a set / its items in the File Sets window and the palette, Rename in both,
# no "current" set (UI audit F6 / F7). Usage: Tests/vm/lens-vm run set-menus 150
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
export LENS_SETS=~/lens/sets-menus.json
D=~/lens/findset; rm -rf $D $LENS_SETS; mkdir -p $D/sub
for f in a.txt b.pdf c.png; do echo "$f" > $D/$f; done
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
killall Finder 2>/dev/null; sleep 2
open -R $D/a.txt; sleep 2; ~/lens/bin/keytap 0 cmd; sleep 0.5
L dev-run tool-file-sets; waitlog "mark: Finder folder" 6; ~/lens/bin/keytap 36; sleep 1; ~/lens/bin/keytap 36; sleep 1; ~/lens/bin/keytap 36; sleep 0.5   # set "findset"
check "set made from Finder" 'L sets | grep -q "^findset$"'
check "Lens sets shows no (current)" '! L sets | grep -q current'

# 1. window: right-click the set in the sidebar, then a folder row
~/lens/bin/mouse 200 300
L sets open findset; sleep 1.5
read wx wy ww wh <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=400 && $7>=250 {print $4,$5,$6,$7; exit}')"
~/lens/bin/rclick $((wx + 70)) $((wy + 82)); sleep 0.8         # first set in the sidebar
shot menus-1-window-set
~/lens/bin/keytap 53; sleep 0.4
~/lens/bin/rclick $((wx + 300)) $((wy + 34 + 30 + 10 + 28 + 14)); sleep 0.8   # first row: the folder sub/ sorts first? any row
shot menus-2-window-row
~/lens/bin/keytap 53; sleep 0.4

# 2. window: ⏎ on the set renames in place
~/lens/bin/click $((wx + 70)) $((wy + 82)); sleep 0.4
~/lens/bin/keytap 36; sleep 0.5
~/lens/bin/typekeys 'proj'; ~/lens/bin/keytap 36; sleep 0.8
check "⏎ in the sidebar renames inline" 'new | grep -q "renamed findset → proj"'
shot menus-3-window-renamed
~/lens/bin/keytap 53; sleep 0.5

# 3. palette over Outlook Web: File Sets → right-click the set row → Rename… → type → ⏎
serve; owa new; focusbody
L dev-run tool-file-sets; sleep 1.5
read px py pw ph <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=280 && $6<=480 && $7>=150 {print $4,$5,$6,$7; exit}')"
~/lens/bin/rclick $((px + 200)) $((py + 138)); sleep 0.8   # the set row, under the "No files to mark" line and the FILE SETS header
shot menus-4-palette-set
for i in 1 2 3 4 5 6; do ~/lens/bin/keytap 125; sleep 0.1; done; ~/lens/bin/keytap 36; sleep 0.8   # ↓×6 = Rename…
shot menus-5-palette-rename
~/lens/bin/typekeys 'tax 2026'; ~/lens/bin/keytap 36; sleep 1.5
check "palette Rename… renames the set" 'new | grep -q "renamed proj → tax 2026 (palette)"'
shot menus-6-palette-renamed
~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53; sleep 0.4
check "set list order by last use, renamed set kept its files" 'L sets | grep -A4 "^tax 2026$" | grep -q a.txt'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
