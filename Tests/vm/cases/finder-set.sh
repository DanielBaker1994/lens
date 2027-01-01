# finder-set: File Sets over Finder lists the folder with the selection marked, ⏎ → Save to… (counts) → Saved (UI audit F4);
# the File Sets window's New Set… makes "Untitled set" with its name in edit mode.
# Usage: Tests/vm/lens-vm run finder-set 120
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
export LENS_SETS=~/lens/sets-finder.json
D=~/lens/findset; rm -rf $D $LENS_SETS; mkdir -p $D/sub
for f in a.txt b.pdf c.png; do echo "$f" > $D/$f; done
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
killall Finder 2>/dev/null; sleep 2
open -R $D/a.txt; sleep 2; ~/lens/bin/keytap 0 cmd; sleep 0.5     # select all 4 items in Finder (3 files + a folder)

# 1. File Sets: the 4 selected items are marked, ⏎ → Save to…
L dev-run tool-file-sets; waitlog "mark: Finder folder" 6; sleep 0.5; shot finder-set-0-door; ~/lens/bin/keytap 36; sleep 1
check "File Sets lists the folder, the selection marked" 'new | grep "mark: Finder folder" | tail -1 | grep -q "4 files (4 selected), folder $D"'
shot finder-set-1-saveto
~/lens/bin/keytap 36; waitlog "mark: saved" 6      # ⏎: new set "findset"
check "saved as a new set named after the folder" 'new | grep "mark: saved" | tail -1 | grep -q "saved 4 to findset: 4 new"'
shot finder-set-2-saved
~/lens/bin/keytap 36; sleep 0.6                      # ⏎ Done

# 2. again: Save to… shows the existing set with "all already in it"
open -R $D/a.txt; sleep 1.5; ~/lens/bin/keytap 0 cmd; sleep 0.5
L dev-run tool-file-sets; waitlog "mark: Finder folder" 6; sleep 0.5; shot finder-set-0-door; ~/lens/bin/keytap 36; sleep 1
~/lens/bin/keytap 125; sleep 0.4                    # ↓ to findset
shot finder-set-3-already
~/lens/bin/keytap 36; sleep 0.6
check "nothing added twice" '[ "$(new | grep -c "mark: saved")" = 1 ]'
~/lens/bin/keytap 53; sleep 0.3; ~/lens/bin/keytap 53; sleep 0.3; ~/lens/bin/keytap 53; sleep 0.3

# 3. the window: New Set… → "Untitled set" in edit mode; type a name, ⏎
~/lens/bin/mouse 300 400
L sets open findset; sleep 1.5
read wx wy ww wh <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=400 && $7>=250 {print $4,$5,$6,$7; exit}')"
~/lens/bin/click $((wx + 50)) $((wy + wh - 22)); sleep 1    # New Set… (bottom of the sidebar)
check "New Set… makes Untitled set" 'new | grep -q "window: new set Untitled set"'
shot finder-set-4-untitled
~/lens/bin/typekeys 'tax 2026'; ~/lens/bin/keytap 36; sleep 0.8
check "typed name renames it inline" 'new | grep -q "renamed Untitled set → tax 2026"'
shot finder-set-5-renamed
~/lens/bin/keytap 53; sleep 0.3
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
