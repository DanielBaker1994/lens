# filesets-scp: upload what you marked, and a whole file set, to a server over the loopback alias `selftest`.
# Terminal shows `ls`; Mark files on screen; filter '*.png', ⌃A, ⌃U → host → folder; then the one upload row
# "SCP local → remote" (the same picker, ⏎ uploads). Files must land, a deleted file must not be offered.
# Needs the ssh alias `selftest` (Tests/vm/README.md). Usage: Tests/vm/lens-vm run filesets-scp 180
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
M=~/lens/scptest
UP=/tmp/lens-mark-up
SETUP=/tmp/lens-set-up
export LENS_SETS=~/lens/sets-scp.json
tidy() { pkill -x Terminal 2>/dev/null; rm -rf $UP $SETUP; true; }
trap tidy EXIT
if ! ssh -o BatchMode=yes -o ConnectTimeout=5 selftest true 2>/dev/null; then
  echo "FAIL ssh alias 'selftest' missing or not reachable (setup: Tests/vm/README.md)"; echo "FAIL (1)"; exit 1
fi
rm -rf $M $UP $SETUP $LENS_SETS ~/lens/zdot2; mkdir -p $M $UP $SETUP
for f in a.png b.png notes.txt report.pdf; do echo "$f $RANDOM" > $M/$f; done
mkdir -p $M/photos/2026; echo "deep $RANDOM" > $M/photos/2026/inner.txt   # a folder with a nested file: scp -r
relaunch
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }
waitfile() { for i in $(seq 1 ${2:-40}); do [ -e "$1" ] && return 0; sleep 1; done; return 1; }

pkill -x Terminal; sleep 1
mkdir -p ~/lens/zdot2
printf "PROMPT='%%~ ❯ '\ncd %s\nclear\n" "$M" > ~/lens/zdot2/.zshrc
printf '#!/bin/zsh\nexport ZDOTDIR=%s/lens/zdot2\nexec zsh -i\n' "$HOME" > ~/lens/scptest.command; chmod +x ~/lens/scptest.command
open -a Terminal ~/lens/scptest.command; sleep 3
~/lens/bin/typekeys $'ls\n'; sleep 1.2

# 1. mark the two PNGs, ⌃U → selftest → folder: one scp
L dev-run terminal-mark-files; waitlog "mark: [0-9]+ files on screen" 10
~/lens/bin/keytap 37 cmd; sleep 0.3
~/lens/bin/typekeys '*.png'; sleep 0.5
~/lens/bin/keytap 0 ctrl; sleep 0.3                     # ⌃A: the 2 shown
~/lens/bin/keytap 32 ctrl; waitlog "scp: SCP local → remote: [0-9]+ servers" 8   # ⌃U
shot scp-1-hosts
check "⌃U uploads the 2 marked files" 'new | grep -q "scp: upload 2 marked files"'
L dev-choose selftest; sleep 1
shot scp-2-folder
L dev-choose $UP
waitfile $UP/b.png 40; sleep 1
ls -la $UP
check "marked files landed on the server" '[ -f $UP/a.png ] && [ -f $UP/b.png ]'
check "only the marked files went" '[ ! -e $UP/notes.txt ] && [ ! -e $UP/report.pdf ] && [ ! -e $UP/photos ]'
check "content matches" 'cmp -s $M/a.png $UP/a.png && cmp -s $M/b.png $UP/b.png'

# 2. the one upload row, "SCP local → remote": the same picker, ⏎ uploads (a deleted file is not offered)
rm $M/report.pdf
open -a Terminal; sleep 0.8
~/lens/bin/typekeys $'clear; ls\n'; sleep 1.2
L dev-run terminal-scp-up; waitlog "mark: [0-9]+ files on screen" 10
shot scp-3-upload-row
check "the upload row opens the picker in upload mode (3 files + 1 folder on screen)" 'new | grep "mark: .* files on screen" | tail -1 | grep -q "mark: 4 files"'
~/lens/bin/keytap 0 ctrl; sleep 0.3                     # ⌃A: all 4, the folder too
~/lens/bin/keytap 36; waitlog "scp: SCP local → remote: [0-9]+ servers" 8   # ⏎ = upload
L dev-choose selftest; sleep 1
L dev-choose $SETUP
waitfile $SETUP/notes.txt 40; sleep 1
ls -la $SETUP
check "upload row: the 3 files landed" '[ -f $SETUP/a.png ] && [ -f $SETUP/b.png ] && [ -f $SETUP/notes.txt ]'
check "upload row: the marked folder went whole (scp -r), nested file included" 'cmp -s $M/photos/2026/inner.txt $SETUP/photos/2026/inner.txt'
check "upload row: second upload reused the open connection" 'new | grep -q "reusing the open connection to selftest"'
check "no transfer failed" '! new | grep -q "ERROR scp"'

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
