# filesets-scp: upload what you marked, and a whole file set, to a server over the loopback alias `selftest`.
# Terminal shows `ls`; Mark files on screen; filter '*.png', ⌃A, ⌃U → host → folder; then the terminal row
# "Upload a file set to server…" (set → host → folder). Files must land, missing files must be left out.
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
~/lens/bin/keytap 32 ctrl; waitlog "pick: .*lens:ssh-hosts" 8   # ⌃U
shot scp-1-hosts
check "⌃U uploads the 2 marked files" 'new | grep -q "scp: upload 2 marked files"'
L dev-choose selftest; sleep 1
shot scp-2-folder
L dev-choose $UP
waitfile $UP/b.png 40; sleep 1
ls -la $UP
check "marked files landed on the server" '[ -f $UP/a.png ] && [ -f $UP/b.png ]'
check "only the marked files went" '[ ! -e $UP/notes.txt ] && [ ! -e $UP/report.pdf ]'
check "content matches" 'cmp -s $M/a.png $UP/a.png && cmp -s $M/b.png $UP/b.png'

# 2. a set with a missing file, uploaded from the terminal row: set → host → folder
L dev-run terminal-mark-files; waitlog "mark: [0-9]+ files on screen" 10
~/lens/bin/keytap 0 ctrl; sleep 0.3                     # ⌃A: all 4
~/lens/bin/keytap 36; sleep 1; ~/lens/bin/keytap 36; sleep 0.8; ~/lens/bin/keytap 36   # ⏎ → New set… → name
waitlog "mark: saved" 6
rm $M/report.pdf                                        # now missing: must be left out, not fail the upload
sleep 2
open -a Terminal; sleep 0.8
L dev-run terminal-scp-set; waitlog "pick: terminal-scp-set" 8
L dev-choose scptest; waitlog "pick: .*lens:ssh-hosts" 8
L dev-choose selftest; sleep 1
L dev-choose $SETUP
waitfile $SETUP/notes.txt 40; sleep 1
ls -la $SETUP
check "set upload: present files landed" '[ -f $SETUP/a.png ] && [ -f $SETUP/b.png ] && [ -f $SETUP/notes.txt ]'
check "set upload: the missing file was left out (logged)" 'new | grep -q "upload 3 of 4 from scptest to selftest:$SETUP, 1 skipped"'
check "no transfer failed" '! new | grep -q "ERROR scp"'

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
