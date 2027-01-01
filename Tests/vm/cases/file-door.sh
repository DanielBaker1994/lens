# file-door: File Sets (Tools row 4) is the one door: over Finder with nothing selected it lists the folder, a set row opens
# (typed name + ⏎, also →), Esc comes back to the list, and an app without files shows the sets. Usage: Tests/vm/lens-vm run file-door 100
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
export LENS_SETS=/tmp/sets-door.json
D=~/lens/doorset; rm -rf $D $LENS_SETS; mkdir -p $D
for f in norikoyam note-131533.txt; do echo "$f" > $D/$f; done
printf '{"sets":[{"name":"kept","created":"2026-12-08T15:45:09Z","updated":"2026-12-08T15:45:09Z","items":[{"added":"2026-12-08T15:45:09Z","isFolder":false,"path":"%s/note-131533.txt"}]}]}' $D > $LENS_SETS
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
killall Finder 2>/dev/null; sleep 2
open $D; sleep 2                                   # a folder open, nothing selected (the owner's screenshot, 2026-12-31)

# 1. Finder, nothing selected: both files are there, none marked; ⌃A marks them (never the set row), ⏎ ⏎ saves
L dev-run tool-file-sets; waitlog "mark: Finder folder" 6; sleep 0.6
shot door-1-finder
check "the folder's 2 files are listed, nothing selected" 'new | grep "mark: Finder folder" | tail -1 | grep -q "2 files (0 selected), folder $D"'
~/lens/bin/keytap 0 ctrl; sleep 0.4
check "⌃A marks the files, not the set" 'new | grep "⌃A:" | tail -1 | grep -q "2 marked, 3 shown"'
~/lens/bin/keytap 36; sleep 1; ~/lens/bin/keytap 36; waitlog "mark: saved" 6
check "⏎ ⏎ saves a set named after the folder" 'new | grep "mark: saved" | tail -1 | grep -q "saved 2 to doorset: 2 new"'
~/lens/bin/keytap 36; sleep 0.6

# 1b. list and column view give the folder too
for v in 19:list 20:column; do
  open $D; sleep 0.8; ~/lens/bin/keytap ${v%%:*} cmd; sleep 1
  L dev-run tool-file-sets; sleep 1.2
  check "${v#*:} view: the folder's 2 files" 'new | grep "mark: Finder folder" | tail -1 | grep -q "2 files (0 selected), folder $D"; r=$?; [ "$(new | grep -c "mark: Finder folder")" = $((${v%%:*} - 17)) ] && [ $r = 0 ]'
  for i in 1 2 3; do ~/lens/bin/keytap 53; sleep 0.2; done
done
open $D; sleep 0.5; ~/lens/bin/keytap 18 cmd; sleep 0.5

# 2. type a set's name, ⏎ opens it; Esc is back in the list; → opens it too
open $D; sleep 1
L dev-run tool-file-sets; waitlog "mark: Finder folder" 6; sleep 0.5
~/lens/bin/typekeys 'kept'; sleep 0.5; shot door-2-filter
~/lens/bin/keytap 36; waitlog "sets: palette: kept" 6; sleep 0.5; shot door-3-set
check "typing a set's name and ⏎ opens it" 'new | grep -q "sets: palette: kept, 1 files, 0 missing"'
~/lens/bin/keytap 53; sleep 0.6; shot door-4-back
~/lens/bin/keytap 126; sleep 0.3; ~/lens/bin/keytap 124; sleep 0.8       # ↑ wraps to the last set, → opens it
check "Esc is back in the whole list, → opens the last set" '[ "$(new | grep -c "sets: palette:")" = 2 ]'
for i in 1 2 3 4; do ~/lens/bin/keytap 53; sleep 0.3; done

# 3. an app with no files to offer: the sets are there, ⏎ opens the first
open -a TextEdit; sleep 2
L dev-run tool-file-sets; sleep 1.2; shot door-5-no-files
n=$(new | grep -c "sets: palette:")
~/lens/bin/keytap 36; sleep 1
check "no files in this app: ⏎ opens the first set" '[ "$(new | grep -c "sets: palette:")" = $((n+1)) ]'
for i in 1 2 3; do ~/lens/bin/keytap 53; sleep 0.3; done
pkill -x TextEdit
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
