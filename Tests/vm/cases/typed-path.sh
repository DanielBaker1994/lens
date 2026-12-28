# typed-path: an absolute path typed after Hyper+S. Real → ⏎ opens it (text viewer), also with Terminal in front; wrong → ⏎ closes
# and does nothing; ⏎ before the disk answers still acts.  Usage: Tests/vm/lens-vm run typed-path 120
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
export LENS_RECENT=/tmp/recent-typed-path.json
D=/tmp/lens-typed-path; rm -rf $D $LENS_RECENT; mkdir -p $D; echo hello > $D/note.txt
cleanup; relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print; exit}'; }
open_palette() { osascript -e "tell application \"$1\" to activate"; sleep 1; ~/lens/bin/keytap 1 hyper; sleep 1.2; START=$(wc -l < $LOG); }
for app in TextEdit Terminal; do
  open_palette $app
  ~/lens/bin/typekeys "$D/note.txt"; sleep 1; ~/lens/bin/keytap 36; sleep 2
  check "$app: ⏎ on a real path opens it" 'new | grep -q "recent: open: 1 file(s) → text 1"'
  check "$app: …and only the text viewer is left" '[ "$(~/lens/bin/wins Lens | awk -F"\t" "{print \$8}")" = note.txt ]'
  ~/lens/bin/keytap 53; sleep 0.5; ~/lens/bin/keytap 53; sleep 0.8
  open_palette $app
  ~/lens/bin/typekeys "$D/nope/nothing.txt"; sleep 1; ~/lens/bin/keytap 36; sleep 1.5
  check "$app: ⏎ on a wrong path closes" '[ -z "$(palette)" ] && new | grep -q "nothing there: closed"'
  check "$app: …and opens nothing" '! new | grep -qE "recent: (open|use)"'
done
open_palette TextEdit
~/lens/bin/typekeys "$D/note.txt"; ~/lens/bin/keytap 36; sleep 2.5
check "⏎ straight after typing still opens it" 'new | grep -q "recent: open: 1 file(s) → text 1"'
pkill -x Lens; echo "fails: $fails"
