# download: "Download files from server…" (UI audit F14): server → folder → the folder's files in the marking picker →
# a glob + ⌃A → ⏎ downloads only the marked files to ~/Downloads, the palette closes, job titles name each file.
# Needs the ssh alias `selftest` (this VM's own sshd). Usage: Tests/vm/lens-vm run download 150
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
SRC=~/lens-dl-src; DL=~/Downloads
for f in dl-a.txt dl-b.txt dl-c.png; do
  [ -e "$DL/$f" ] && { echo "FAIL ~/Downloads already has $f (cleanup would delete it); move it away"; echo "FAIL (1)"; exit 1; }
done
cleanup() { rm -rf $SRC "$DL/dl-a.txt" "$DL/dl-b.txt" "$DL/dl-c.png"; }
trap cleanup EXIT
rm -rf $SRC; mkdir -p $SRC; echo a > $SRC/dl-a.txt; echo b > $SRC/dl-b.txt; echo c > $SRC/dl-c.png
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
open -a Terminal; sleep 1.5

L dev-run terminal-scp-down; waitlog "pick: terminal-scp-down-pick lens:ssh-hosts" 8
check "the row is offered and starts at the server" 'new | grep -q "pick: terminal-scp-down-pick lens:ssh-hosts"'
L dev-choose selftest; sleep 1.2
shot dl-0-folder
~/lens/bin/typekeys "${SRC%-src}-s"; sleep 0.3; ~/lens/bin/keytap 48; sleep 3   # Tab completes the folder from the server
check "Tab completes the folder from the server" 'new | grep -q "Tab selftest:${SRC%-src}-s → $SRC/"'
shot dl-0b-tab
~/lens/bin/keytap 36; sleep 4                                                    # a typed folder wins over the recent ones
check "the folder's files open in the marking picker" 'new | grep -q "download: 3 files in selftest:$SRC"'
shot dl-1-listing
~/lens/bin/typekeys '*.txt'; sleep 0.5; ~/lens/bin/keytap 0 ctrl; sleep 0.4    # ⌃A marks only the 2 shown
shot dl-2-marked
~/lens/bin/keytap 36; sleep 6                                                    # ⏎ downloads the marks
check "the marked files are in ~/Downloads" '[ "$(cat $DL/dl-a.txt 2>/dev/null)" = a ] && [ "$(cat $DL/dl-b.txt 2>/dev/null)" = b ]'
check "the file the filter hid was not downloaded" '[ ! -e "$DL/dl-c.png" ]'
check "the palette closed at once (background work)" 'new | grep -q "download 2 file(s) from selftest:$SRC → ~/Downloads"'
L jobs 2>/dev/null | grep -v IOService > /tmp/dl-jobs.txt
check "job titles name each file" 'grep -q "dl-a.txt" /tmp/dl-jobs.txt && grep -q "dl-b.txt" /tmp/dl-jobs.txt'
rm -f /tmp/dl-jobs.txt
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
