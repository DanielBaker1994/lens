# kept-marks: marks are kept per folder for the session (UI audit F2, Q2 = a). Mark 2 → Esc → reopen in the same
# folder: "2 marked · kept from before"; ⌃A clears them; SCP local → remote in the same folder gets them too;
# another folder starts empty; saving to a set clears them for that folder. Usage: Tests/vm/lens-vm run kept-marks 150
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
M=~/lens/keptmarks; O=~/lens/keptother
export LENS_SETS=~/lens/sets-kept.json
rm -rf $M $O $LENS_SETS; mkdir -p $M $O
for f in a.txt b.pdf c.png d.md; do echo "$f" > $M/$f; echo "$f" > $O/o-$f; done
tidy() { pkill -x Terminal 2>/dev/null; true; }
trap tidy EXIT
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
pkill -x Terminal; sleep 1
mkdir -p ~/lens/zdot
printf "PROMPT='%%~ ❯ '\ncd %s\nclear\n" "$M" > ~/lens/zdot/.zshrc
printf '#!/bin/zsh\nexport ZDOTDIR=%s/lens/zdot\nexec zsh -i\n' "$HOME" > ~/lens/marktest.command; chmod +x ~/lens/marktest.command
open -a Terminal ~/lens/marktest.command; sleep 7   # Terminal's first window is slow in the VM
~/lens/bin/typekeys $'ls\n'; sleep 1
mark() { open -a Terminal; sleep 0.8; L dev-run ${1:-tool-file-sets}; waitlog "mark: [0-9]+ files on screen" 10; sleep 0.5; }

# 1. mark 2, Esc (back to the list), Esc (close)
mark
~/lens/bin/keytap 49; sleep 0.2; ~/lens/bin/keytap 49; sleep 0.3
~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53; sleep 0.6
# 2. reopen in the same folder: both come back
mark
check "same folder: 2 marked · kept from before" 'new | grep "files on screen" | tail -1 | grep -q "2 marked · kept from before"'
shot kept-1; cp ~/lens/shots/kept-1.png ~/lens/shots/fix-F2.png
# 3. ⌃A clears the kept marks
~/lens/bin/keytap 0 ctrl; sleep 0.4
check "⌃A clears the kept marks" 'new | grep "⌃A:" | tail -1 | grep -q "mark: ⌃A: 0 marked"'
~/lens/bin/keytap 49; sleep 0.3              # mark 1 (a.txt)
~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53; sleep 0.6
# 4. SCP local → remote in the same folder: the 1 mark is there
mark terminal-scp-up
check "SCP local → remote restores the folder's mark" 'new | grep "files on screen" | tail -1 | grep -q "1 marked · kept from before"'
~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53; sleep 0.6
# 5. another folder starts empty
~/lens/bin/typekeys "cd $O"$'\n'; sleep 0.4; ~/lens/bin/typekeys $'clear; ls\n'; sleep 1
mark
check "another folder: nothing kept" 'new | grep "files on screen" | tail -1 | grep -vq "kept from before"'
~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53; sleep 0.6
# 6. back in the first folder: save the mark to a set → next time it starts empty
~/lens/bin/typekeys "cd $M"$'\n'; sleep 0.4; ~/lens/bin/typekeys $'clear; ls\n'; sleep 1
mark
check "first folder again: its mark is still kept" 'new | grep "files on screen" | tail -1 | grep -q "1 marked · kept from before"'
~/lens/bin/keytap 36; sleep 1; ~/lens/bin/keytap 36; waitlog "mark: saved" 6; sleep 0.5; ~/lens/bin/keytap 36; sleep 0.6
check "saved the kept mark to a set" 'new | grep "mark: saved" | tail -1 | grep -q "saved 1 to keptmarks"'
mark
check "after Saved the folder starts empty" 'new | grep "files on screen" | tail -1 | grep -vq "kept from before"'
~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
