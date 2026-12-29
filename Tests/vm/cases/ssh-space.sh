# ssh-space: "SSH to server…" through its CLI twin, against testbox (alias utm) only, in Rex sessions it makes and kills itself.
#   1. `Lens ssh-space utm 3`: one Rex session "utm", 3 blocks stacked top to bottom (equal rows), all logged in, the
#      [rc] file loaded (it sets PS1 and an env var full of quotes, read back with `rex capture`)
#   2. again: the old session is killed, a new one replaces it
#   3. the palette row: Server box (completion), Tab, Panes
# Key login only: the password ([pam]) paths are covered by the unit tests (SSHSpaceTests), not live.
# Needs: testbox reachable (Tests/vm/README.md), Rex.app (its rex CLI).
# Rex words: session (was workspace), block (was pane). The test uses the default Rex server and only touches the sessions
# labelled utm.
# Usage: Tests/vm/lens-vm run ssh-space 840
. ~/lens/bin/g.sh
fails=0
check() { if ( eval "$2" ); then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
LENS=${LENS_BIN:-$HOME/lens/Lens.app/Contents/MacOS/Lens}
REX=$(command -v rex || ls "$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex" "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" 2>/dev/null | head -1)
[ -x "$REX" ] || { echo "FAIL no rex (install Rex.app in the VM)"; echo "FAIL (1)"; exit 1; }
rex() { "$REX" "$@"; }
T=/tmp/lens-ssh-space; rm -rf $T; mkdir -p $T/rc
export SSH_AUTH_SOCK=$T/agent.sock
export LENS_SSH_INI=$T/ssh.ini
sessids() { rex ls --json | python3 -c "import json,sys; print(' '.join(x['session_id'] for x in json.load(sys.stdin)['sessions'] if x.get('label')=='$1'))"; }
killsess() { for l in "$@"; do for id in $(sessids "$l"); do rex kill "$id" >/dev/null 2>&1; done; done; }
tidy() { killsess utm; [ -n "$SSH_AGENT_PID" ] && kill $SSH_AGENT_PID 2>/dev/null; PW=; true; }
trap tidy EXIT

# the test key (passphrase documented in ~/.ssh/config) in an agent the Rex blocks inherit (Lens copies SSH_AUTH_SOCK with --env)
eval $(ssh-agent -s -a $SSH_AUTH_SOCK) >/dev/null
printf '#!/bin/sh\necho %s\n' "${UTM_PASSPHRASE:-lens-pass}" > $T/ap.sh; chmod 700 $T/ap.sh
SSH_ASKPASS=$T/ap.sh SSH_ASKPASS_REQUIRE=force DISPLAY=:0 ssh-add ~/.ssh/utm_pass </dev/null 2>/dev/null
rm -f $T/ap.sh
if ! ssh -o BatchMode=yes -o ConnectTimeout=8 utm true 2>/dev/null; then
  echo "FAIL testbox (alias utm) not reachable"; echo "FAIL (1)"; exit 1
fi
rex ls >/dev/null 2>&1   # starts the server when none runs

cat > $T/ssh.ini <<'EOF'
[rc]
utm* = vm.bashrc     # every utm alias loads it
EOF
cat > $T/rc/vm.bashrc <<'EOF'
# quoting trouble on purpose: ' " \ ` $ ! # and spaces
export LENS_RC_OK="it's \"loaded\" \$HOME! #1"
PS1='lensrc \u ❯ '
EOF

ws() { sessids "$1"; }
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
stacked() {   # every block full width, one under the other, heights within 2 % of each other
  rex session inspect $1 --json | python3 -c "$LAYOUT
r=[n['rect'] for n in r]; hs=[x[3] for x in r]
ok=len(r)==$2 and all(x[0]==0 and abs(x[2]-1)<1e-6 for x in r) and all(abs(r[i][1]+r[i][3]-r[i+1][1])<1e-6 for i in range(len(r)-1)) and max(hs)-min(hs)<=0.02
print('stacked' if ok else 'not stacked: %s' % r)"
}
readp() { rex capture -b $1 --trim --unwrap | tail -n ${2:-40}; }
runp() { rex send -b $1 "$2" >/dev/null; rex send-key -b $1 enter >/dev/null; }
waitp() { for i in $(seq 1 ${3:-30}); do readp $1 | grep -qF -- "$2" && return 0; sleep 1; done; return 1; }

killsess utm

# 1. three blocks stacked, logged in, rc loaded
$LENS ssh-space utm 3 | tee $T/out1
W1=$(ws utm)
check "one session labelled utm" '[ $(echo $W1 | wc -w) = 1 ]'
P=($(panes $W1))
check "3 blocks in it" '[ ${#P[@]} = 3 ]'
check "stacked top to bottom, equal rows" '[ "$(stacked ${P[1]} 3)" = stacked ]'
for p in $P; do waitp $p 'lensrc tester' 40 || echo "  $p: no rc prompt"; done
for p in $P; do runp $p 'echo "RC=[$LENS_RC_OK]"'; done; sleep 2
check "every block logged in with the rc file (PS1 + env var round-tripped)" 'for p in $P; do readp $p | grep -qF "RC=[it'"'"'s \"loaded\" \$HOME! #1]" || exit 1; done'

# 2. again: the old session goes, a new one comes
$LENS ssh-space utm 2 >/dev/null
W2=$(ws utm)
check "run again: still one session utm" '[ $(echo $W2 | wc -w) = 1 ]'
check "run again: the old one was replaced" '[ "$W2" != "$W1" ]'
check "run again: 2 blocks" '[ $(panes $W2 | wc -w) = 2 ]'
R2=($(panes $W2)); waitp ${R2[2]} 'lensrc tester' 40
runp ${R2[2]} 'exit'; sleep 2; runp ${R2[2]} 'echo "LOCAL_INI=[$LENS_SSH_INI]"'; sleep 1.5
check "a split block has LENS_SSH_INI (--env on the session and on every split)" 'readp ${R2[2]} | grep -qF "LOCAL_INI=[$T/ssh.ini]"'

# 3. the palette, typed like a person over Terminal: Server, Tab, Panes, ⏎. The app inherits LENS_SSH_INI / SSH_AUTH_SOCK from here.
pkill -x UserNotificationCenter 2>/dev/null; relaunch
pkill -x Terminal; sleep 1; open -g -a Rex; open -a Terminal; sleep 3
LOGN=$(wc -l < $LOG)
L dev-run terminal-ssh-space; waitlog "SSH to server…: [0-9]+ servers known" 10; sleep 0.6   # the box on screen and focused, as a person sees it
~/lens/bin/typekeys 'utm'; sleep 0.4; ~/lens/bin/keytap 48; sleep 0.3; ~/lens/bin/typekeys '2'; sleep 0.3
shot ssh-gui-1-form
~/lens/bin/keytap 36; waitlog "session “utm” .*2 blocks stacked" 20
W5=$(ws utm); G=($(panes $W5))
check "palette: one session utm, 2 blocks, the old one replaced" '[ $(echo $W5 | wc -w) = 1 ] && [ "$W5" != "$W2" ] && [ ${#G[@]} = 2 ]'
check "palette: blocks stacked" '[ "$(stacked ${G[1]} 2)" = stacked ]'
check "palette: both blocks logged in with the rc file" 'for p in $G; do waitp $p "lensrc tester" 40 || exit 1; done'
check "palette: Rex is in front (the session lives there)" '[ "$(lsappinfo info -only name $(lsappinfo front) | sed -E "s/.*=\"(.*)\"/\1/")" = Rex ]'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
