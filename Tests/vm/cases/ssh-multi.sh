# ssh-multi: "SSH to server…" and the terminal context with SEVERAL Rex sessions open, against `selftest` only
# (the VM's own sshd, Tests/vm/README.md), in sessions it makes and kills itself. ssh-space.sh needs the utm VM; this one does not.
#   1. two decoy sessions (dirA, dirB, other folders) exist; `Lens ssh-space selftest 3 --run "echo PANE1 | echo PANE2"` run
#      from INSIDE a decoy block ($REX_BLOCK set) still makes one session "selftest", 3 blocks stacked, every block logged in,
#      PANE1 / PANE2 typed in the first two blocks of THAT session (never in a decoy), the decoys untouched
#   2. run again: the old selftest session is replaced, the decoys stay
#   2b. SSH to server… with selftest open: ⏎ switches to it (same id), ⌘⏎ replaces it (new id); banner screenshot ssh-multi-banner.png
#   3. the palette (Terminal.app in front, a blank Rex session beside it): the terminal context ignores the Rex block
#      (a blank session used to pass for any terminal); Rex.app in front with the dirB session shown: cwd = dirB
# (⌃A with a folder row and its files in Pick files marking only the files: FileSetsTests.selectAllSkipsAFolderWhoseFilesAreShownToo)
# Usage: Tests/vm/lens-vm run ssh-multi 240
. ~/lens/bin/g.sh
fails=0
check() { if ( eval "$2" ); then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
LENS=${LENS_BIN:-$HOME/lens/Lens.app/Contents/MacOS/Lens}
REX=$(command -v rex || ls "$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex" "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" 2>/dev/null | head -1)
[ -x "$REX" ] || { echo "FAIL no rex (install Rex.app in the VM)"; echo "FAIL (1)"; exit 1; }
rex() { "$REX" "$@"; }
ssh -o BatchMode=yes -o ConnectTimeout=5 selftest true 2>/dev/null || { echo "FAIL ssh selftest not set up (Tests/vm/README.md)"; echo "FAIL (1)"; exit 1; }
sessids() { rex ls --json | python3 -c "import json,sys; print(' '.join(x['session_id'] for x in json.load(sys.stdin)['sessions'] if x.get('label')=='$1'))"; }
killsess() { for l in "$@"; do for id in $(sessids "$l"); do rex kill "$id" >/dev/null 2>&1; done; done; }
tidy() { killsess selftest decoyA decoyB; pkill -x Terminal 2>/dev/null; rm -rf /tmp/lens-multi; true; }
trap tidy EXIT
LAYOUT='
import json,sys
d=json.load(sys.stdin)
def walk(n):
    if "block_id" in n: yield n
    for k in ("before","after"):
        if k in n.get("split",{}): yield from walk(n["split"][k])
w=[w for w in d["windows"] if w["window_id"]==d["active_window_id"]][0]
r=sorted(walk(w["layers"][0]["layout"]), key=lambda n:n["rect"][1])'
panes() { rex session inspect $1 --json | python3 -c "$LAYOUT
print(' '.join(n['block_id'] for n in r))"; }
readp() { rex capture -s $1 -b $2 --trim --unwrap | tail -n ${3:-40}; }
waitp() { for i in $(seq 1 ${4:-30}); do readp $1 $2 | grep -qF -- "$3" && return 0; sleep 1; done; return 1; }

mkdir -p /tmp/lens-multi/dirA /tmp/lens-multi/dirB; killsess selftest decoyA decoyB
for d in A B; do rex new decoy$d --json > /tmp/lens-multi/n$d.json; done
id() { python3 -c "import json;d=json.load(open('/tmp/lens-multi/n$1.json'));print(d['session_id'] if '$2'=='s' else d['initial_windows'][0]['block_ids'][0])"; }
SA=$(id A s); BA=$(id A b); SB=$(id B s); BB=$(id B b)
rex send -s $SA -b $BA "cd /tmp/lens-multi/dirA"; rex send-key -s $SA -b $BA enter >/dev/null
rex send -s $SB -b $BB "cd /tmp/lens-multi/dirB"; rex send-key -s $SB -b $BB enter >/dev/null

# 1. from inside a decoy block
REX_BLOCK=$BA $LENS ssh-space selftest 3 --run 'echo PANE1 | echo PANE2' | tee /tmp/lens-multi/out1
W=$(sessids selftest)
check "one session labelled selftest" '[ $(echo $W | wc -w) = 1 ]'
P=($(panes $W))
check "3 blocks in it" '[ ${#P[@]} = 3 ]'
check "typed in 2 panes, no failure line" 'grep -q "typed in 2 panes" /tmp/lens-multi/out1'
check "PANE1 in block 1, PANE2 in block 2, nothing in block 3" 'waitp $W ${P[1]} PANE1 20 && waitp $W ${P[2]} PANE2 20 && ! readp $W ${P[3]} | grep -q PANE'
check "the decoys got nothing typed" '! readp $SA $BA | grep -q "PANE\|Lens. ssh" && ! readp $SB $BB | grep -q "PANE\|Lens. ssh"'
check "the decoys are still there" '[ -n "$(sessids decoyA)" ] && [ -n "$(sessids decoyB)" ]'

# 2. again: replaced
$LENS ssh-space selftest 2 --run "" >/dev/null
W2=$(sessids selftest)
check "run again: one session, a new one, 2 blocks" '[ $(echo $W2 | wc -w) = 1 ] && [ "$W2" != "$W" ] && [ $(panes $W2 | wc -w) = 2 ]'
check "run again: the decoys are untouched" '[ -n "$(sessids decoyA)" ] && [ -n "$(sessids decoyB)" ]'


# 2b. SSH to server… with that session already open: banner, ⏎ switches (same session id, nothing killed), ⌘⏎ replaces (new id)
relaunch
osascript -e 'tell application "Finder" to activate'; sleep 1
W3=$(sessids selftest)
LOGN=$(wc -l < $LOG)
L dev-run terminal-ssh-space; sleep 2.5
check "SSH form: the open selftest session is seen" 'tail -n +$((LOGN+1)) $LOG | grep -q "ssh: SSH to server"'
screencapture -x ~/lens/runs/ssh-multi-banner.png
~/lens/bin/keytap 36; sleep 3
check "⏎ switches: logged, same session id, decoys alive" 'tail -n +$((LOGN+1)) $LOG | grep -q "switched to the open session “selftest” ($W3)" && [ "$(sessids selftest)" = "$W3" ] && [ -n "$(sessids decoyA)" ]'
osascript -e 'tell application "Finder" to activate'; sleep 1.5
LOGN=$(wc -l < $LOG)
L dev-run terminal-ssh-space; sleep 2.5
~/lens/bin/keytap 36 cmd; sleep 6
W4=$(sessids selftest)
check "⌘⏎ replaces: one selftest session, a new id" '[ $(echo $W4 | wc -w) = 1 ] && [ "$W4" != "$W3" ] && tail -n +$((LOGN+1)) $LOG | grep -q "replaced 1 old"'
killsess selftest   # the later checks want blank sessions only

# 3. terminal context
relaunch
pkill -x Terminal; sleep 1; open -a Terminal; sleep 3
LOGN=$(wc -l < $LOG)
~/lens/bin/keytap 1 hyper; sleep 2; ~/lens/bin/keytap 53; sleep 0.5
check "Terminal.app in front: the blank Rex session is not taken for it" 'tail -n +$((LOGN+1)) $LOG | grep -q "terminal: rex: none of"  && ! tail -n +$((LOGN+1)) $LOG | grep -q "terminal: rex session="'
CL=$(rex client ls --json | python3 -c "import json,sys; print([c['client_id'] for c in json.load(sys.stdin)['clients'] if c.get('info',{}).get('kind')=='app'][0])" 2>/dev/null)
if [ -n "$CL" ]; then
  rex -C $CL do session.select session_id=$SB >/dev/null; open -a Rex; sleep 2
  LOGN=$(wc -l < $LOG)
  ~/lens/bin/keytap 1 hyper; sleep 2; ~/lens/bin/keytap 53; sleep 0.5
  check "Rex.app showing decoyB: the context is dirB (the session on screen, not the first)" 'tail -n +$((LOGN+1)) $LOG | grep -q "terminal: rex session=decoyB .*cwd=.*/lens-multi/dirB"'
  rex -C $CL do session.select session_id=$SA >/dev/null; sleep 1.5
  LOGN=$(wc -l < $LOG)
  ~/lens/bin/keytap 1 hyper; sleep 2; ~/lens/bin/keytap 53; sleep 0.5
  check "…then decoyA: dirA" 'tail -n +$((LOGN+1)) $LOG | grep -q "terminal: rex session=decoyA .*cwd=.*/lens-multi/dirA"'
else echo "SKIP no Rex app client (the Rex window context)"; fi

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
