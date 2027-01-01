# file-door-upload: File Sets over Finder: ⌃U on marked files, then ⌃U on a set row, each fills the SCP line's Send; a set row drags out.
# Usage: Tests/vm/lens-vm run file-door-upload 60
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
export LENS_SETS=/tmp/sets-door-up.json
D=~/lens/doorup; rm -rf $D $LENS_SETS; mkdir -p $D
for f in a.png b.png c.txt; do echo "$f" > $D/$f; done
printf '{"sets":[{"name":"kept","created":"2026-12-08T15:45:09Z","updated":"2026-12-08T15:45:09Z","items":[{"added":"2026-12-08T15:45:09Z","isFolder":false,"path":"%s/c.txt"}]}]}' $D > $LENS_SETS
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
killall Finder 2>/dev/null; sleep 2; open $D; sleep 2
L dev-run tool-file-sets; waitlog "mark: Finder folder" 6; sleep 0.5
~/lens/bin/typekeys '*.png'; sleep 0.5; ~/lens/bin/keytap 0 ctrl; sleep 0.3
~/lens/bin/keytap 32 ctrl; sleep 1.2; shot door-up-1
check "⌃U sends the 2 marked files to the SCP line" 'new | grep -q "scp: upload 2 marked files"'
for i in 1 2 3 4; do ~/lens/bin/keytap 53; sleep 0.3; done
open $D; sleep 1
L dev-run tool-file-sets; sleep 1.5
~/lens/bin/typekeys 'kept'; sleep 0.5; ~/lens/bin/keytap 32 ctrl; sleep 1.2; shot door-up-2
check "⌃U on a set row sends the set" 'new | grep -q "scp: upload 1 files of kept"'
for i in 1 2 3 4; do ~/lens/bin/keytap 53; sleep 0.3; done
# a set row dragged straight from the list into a Finder folder drops all its files
DROP=~/lens/doordrop; rm -rf $DROP; mkdir -p $DROP; killall Finder; sleep 2; open $DROP; sleep 2
L dev-run tool-file-sets; sleep 1.5; shot door-up-3
read px py pw ph <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=280 && $6<=480 && $7>=150 {print $4,$5,$6,$7; exit}')"
read fx fy fw fh <<< "$(~/lens/bin/wins Finder | awk -F'\t' '$3==0 && $6>=300 {print $4,$5,$6,$7; exit}')"
~/lens/bin/drag $((px + 120)) $((py + 138)) $((fx + 300)) $((fy + 150)); sleep 2.5; shot door-up-4
check "a set row dragged into Finder drops its file" '[ -f $DROP/c.txt ]'
check "…and the original stays" '[ -f $D/c.txt ]'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
