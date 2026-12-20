# ssh-space: "SSH to server…" through its CLI twin, against utm-ubuntu only, in Rex sessions it makes and kills itself.
#   1. `Lens ssh-space utm 3`: one Rex session "utm", 3 blocks stacked top to bottom (equal rows), all logged in, the
#      [rc] file loaded (it sets PS1 and an env var full of quotes, read back with `rex capture`)
#   2. again: the old session is killed, a new one replaces it
#   3. a [pam] server: a password-only user `pamtest` on utm-ubuntu, a random password with special characters
#      (never printed, never committed), 2 blocks, both logged in; the password appears nowhere (blocks, Lens log)
#   4. a wrong password: the block says so
#   5. the palette row: Server box (completion), Tab, Panes; then the [pam] server with the password pasted (⌘V)
#   6. SCP local → remote to a [pam] server: the Password box once (after ⏎ on the line), the shared connection opens with it, both files land
#   7. NOT in [pam]: `Lens ssh-space utm-nopam 2 --password` (checkbox twin): password with every awkward character piped on stdin,
#      2 blocks logged in, no second prompt, wrong password line, no SSHPASS / password in any argv, ps or log; the palette
#      checkbox (Tab, Space, ⌘V) with screenshots: off, on (Password box + focus ring), a [pam] server (no checkbox)
# Needs: utm-ubuntu up (192.168.64.1:2222, Tests/vm/README.md), Rex.app (its rex CLI) + sshpass in ~/.local/bin.
# Rex words: session (was workspace), block (was pane). The test uses the default Rex server and only touches the sessions
# labelled utm / utm-pam.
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
tidy() { killsess utm utm-pam utm-nopam; [ -n "$SSH_AGENT_PID" ] && kill $SSH_AGENT_PID 2>/dev/null; PW=; true; }
trap tidy EXIT

# the test key (passphrase documented in ~/.ssh/config) in an agent the Rex blocks inherit (Lens copies SSH_AUTH_SOCK with --env)
eval $(ssh-agent -s -a $SSH_AUTH_SOCK) >/dev/null
printf '#!/bin/sh\necho %s\n' "${UTM_PASSPHRASE:-lens-pass}" > $T/ap.sh; chmod 700 $T/ap.sh
SSH_ASKPASS=$T/ap.sh SSH_ASKPASS_REQUIRE=force DISPLAY=:0 ssh-add ~/.ssh/utm_pass </dev/null 2>/dev/null
rm -f $T/ap.sh
if ! ssh -o BatchMode=yes -o ConnectTimeout=8 utm true 2>/dev/null; then
  echo "FAIL utm-ubuntu not reachable (192.168.64.1:2222)"; echo "FAIL (1)"; exit 1
fi
rex ls >/dev/null 2>&1   # starts the server when none runs

cat > $T/ssh.ini <<'EOF'
[rc]
utm* = vm.bashrc     # every utm alias loads it
[pam]
utm-pam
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

killsess utm utm-pam

# 1. three blocks stacked, logged in, rc loaded
$LENS ssh-space utm 3 | tee $T/out1
W1=$(ws utm)
check "one session labelled utm" '[ $(echo $W1 | wc -w) = 1 ]'
P=($(panes $W1))
check "3 blocks in it" '[ ${#P[@]} = 3 ]'
check "stacked top to bottom, equal rows" '[ "$(stacked ${P[1]} 3)" = stacked ]'
for p in $P; do waitp $p 'lensrc danielbaker' 40 || echo "  $p: no rc prompt"; done
for p in $P; do runp $p 'echo "RC=[$LENS_RC_OK]"'; done; sleep 2
check "every block logged in with the rc file (PS1 + env var round-tripped)" 'for p in $P; do readp $p | grep -qF "RC=[it'"'"'s \"loaded\" \$HOME! #1]" || exit 1; done'

# 2. again: the old session goes, a new one comes
$LENS ssh-space utm 2 >/dev/null
W2=$(ws utm)
check "run again: still one session utm" '[ $(echo $W2 | wc -w) = 1 ]'
check "run again: the old one was replaced" '[ "$W2" != "$W1" ]'
check "run again: 2 blocks" '[ $(panes $W2 | wc -w) = 2 ]'
R2=($(panes $W2)); waitp ${R2[2]} 'lensrc danielbaker' 40
runp ${R2[2]} 'exit'; sleep 2; runp ${R2[2]} 'echo "LOCAL_INI=[$LENS_SSH_INI]"'; sleep 1.5
check "a split block has LENS_SSH_INI (--env on the session and on every split)" 'readp ${R2[2]} | grep -qF "LOCAL_INI=[$T/ssh.ini]"'

# 3. a [pam] server: password-only user, random password with special characters, never shown
PW=$(python3 - <<'PY'
import secrets, string
a = string.ascii_letters + string.digits + " $!#\"\\`';&|<>*?(){}~^%"
print("".join(secrets.choice(a) for _ in range(20)) + "$'\"\\ #x")
PY
)
printf 'pamtest:%s\n' "$PW" | ssh utm 'sudo chpasswd' || echo "  chpasswd failed"
grep -q '^Host utm-pam$' ~/.ssh/config || printf '\n# Lens VM test (ssh-space.sh): password-only user on utm-ubuntu\nHost utm-pam\n  HostName 192.168.64.1\n  Port 2222\n  User pamtest\n  StrictHostKeyChecking accept-new\n' >> ~/.ssh/config
LOGN=$(wc -l < $LOG)
printf '%s\n' "$PW" | $LENS ssh-space utm-pam 2 | tee $T/out3
W3=$(ws utm-pam)
Q=($(panes $W3))
check "pam: 2 blocks" '[ ${#Q[@]} = 2 ]'
for p in $Q; do waitp $p 'lensrc pamtest' 40 || echo "  $p: not logged in"; done
for p in $Q; do runp $p 'echo "WHO=$(whoami)@$(hostname)"'; done; sleep 2
check "pam: both blocks logged in as pamtest with the typed password" 'for p in $Q; do readp $p | grep -q "WHO=pamtest@" || exit 1; done'
check "pam: the CLI handed the password to exactly 2 blocks" 'grep -q "password: (given)" $T/out3 && ! grep -q "did not take" $T/out3'
check "pam: the password is in no block, no output, no log" '! { for p in $Q; do readp $p 400; done; cat $T/out3; tail -n +$((LOGN+1)) $LOG; } | grep -qF -- "$PW"'
check "pam: the handoff socket folder is 0700" '[ "$(stat -f %Lp ~/Library/Caches/lens/handoff)" = 700 ]'

# 4. a wrong password: the block says so, nothing hangs
printf 'not-the-password\n' | $LENS ssh-space utm-pam 1 >/dev/null
W4=$(ws utm-pam); R=$(panes $W4)
waitp $R "Wrong password for utm-pam" 40
check "wrong password: the block says run SSH to server again" 'readp $R | grep -qF "Wrong password for utm-pam: run SSH to server again"'

# 5. the palette, typed like a person over Terminal: Server, Tab, Panes, ⏎; then a [pam] server with the password
#    pasted (⌘V) into the hidden box. The app inherits LENS_SSH_INI / SSH_AUTH_SOCK from here.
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
check "palette: both blocks logged in with the rc file" 'for p in $G; do waitp $p "lensrc danielbaker" 40 || exit 1; done'
check "palette: Rex is in front (the session lives there)" '[ "$(lsappinfo info -only name $(lsappinfo front) | sed -E "s/.*=\"(.*)\"/\1/")" = Rex ]'
L dev-run terminal-ssh-space; waitlog "SSH to server…: [0-9]+ servers known" 10; sleep 0.6   # the box on screen and focused, as a person sees it
~/lens/bin/typekeys 'utm-pam'; sleep 0.4; ~/lens/bin/keytap 48; sleep 0.3; ~/lens/bin/keytap 48; sleep 0.3   # → Password
printf '%s' "$PW" | pbcopy; ~/lens/bin/keytap 9 cmd; sleep 0.4; printf '' | pbcopy                    # ⌘V, clipboard emptied
shot ssh-gui-2-password
~/lens/bin/keytap 36; waitlog "session “utm-pam” .*password: \(given\)" 20
W6=$(ws utm-pam); K=($(panes $W6))
check "palette pam: 2 blocks logged in as pamtest with the pasted password" '[ ${#K[@]} = 2 ] && for p in $K; do waitp $p "lensrc pamtest" 40 || exit 1; done'
check "palette pam: the password is in no block and not in the log" '! { for p in $K; do readp $p 400; done; tail -n +$((LOGN+1)) $LOG; } | grep -qF -- "$PW"'
check "palette pam: the log says password: (given)" 'tail -n +$((LOGN+1)) $LOG | grep -q "password: (given)"'

# 6. Upload to a [pam] server: the same Password box once (pasted), the shared connection opens with it, files land
U=$T/up; mkdir -p $U; TAG=$RANDOM; LOGN=$(wc -l < $LOG)
for n in a b; do echo "pam upload $n $TAG" > $U/pamup-$n-$TAG.txt; done
mkdir -p $T/zdot; printf "PROMPT='%%~ ❯ '\ncd %s\nclear\nprint -P '%%~ ❯ ls'\nls\n" "$U" > $T/zdot/.zshrc
printf '#!/bin/zsh\nexport ZDOTDIR=%s\nexec zsh -i\n' "$T/zdot" > $T/up.command; chmod +x $T/up.command
pkill -x Terminal; sleep 1; open -a Terminal $T/up.command; sleep 3
L dev-run terminal-scp-up; waitlog "mark: [0-9]+ files on screen" 10
~/lens/bin/keytap 0 ctrl; sleep 0.3; ~/lens/bin/keytap 36; waitlog "scp: SCP local → remote: [0-9]+ servers" 10
L dev-choose utm-pam; sleep 1        # the SCP line: Server, then Remote path
L dev-choose /tmp; sleep 3           # ⏎ on the line: a [pam] server asks its password before the copy
shot ssh-gui-3-transfer-password
check "pam upload: the Password box came up (no open connection)" 'tail -5 $LOG | grep -q "utm-pam: a \[pam\] server, asking its password"'
printf '%s' "$PW" | pbcopy; ~/lens/bin/keytap 9 cmd; sleep 0.4; printf '' | pbcopy
~/lens/bin/keytap 36; waitlog "opened a shared connection to utm-pam" 30
for i in $(seq 1 30); do ssh utm "test -f /tmp/pamup-b-$TAG.txt" 2>/dev/null && break; sleep 1; done
check "pam upload: both files landed on utm-ubuntu, owned by pamtest" '[ "$(ssh utm "stat -c %U /tmp/pamup-a-$TAG.txt /tmp/pamup-b-$TAG.txt" 2>/dev/null | sort -u)" = pamtest ]'
check "pam upload: the log says password: (given), never the password" 'tail -n +$((LOGN+1)) $LOG | grep -q "opened a shared connection to utm-pam.*password: (given)" && ! tail -n +$((LOGN+1)) $LOG | grep -qF -- "$PW"'
ssh utm "rm -f /tmp/pamup-*-$TAG.txt" 2>/dev/null
ssh -o ControlPath=$HOME/Library/Caches/lens/cm/%C -O exit utm-pam 2>/dev/null
pkill -x Terminal

# 7. a server that is NOT in [pam]: the checkbox's CLI twin. pamtest gets a password with every awkward character
#    (leading and trailing spaces too); the real password is restored in the pam section's chpasswd at the end of the run.
grep -q '^Host utm-nopam$' ~/.ssh/config || printf '\n# Lens VM test (ssh-space.sh): same user as utm-pam, but not in [pam]\nHost utm-nopam\n  HostName 192.168.64.1\n  Port 2222\n  User pamtest\n  StrictHostKeyChecking accept-new\n' >> ~/.ssh/config
PW2='  $HOME `id` "q" '"'q'"' \ ! % ; & | < > * ? { } ~ #   é ü 日本 end  '
printf 'pamtest:%s\n' "$PW2" | ssh utm 'sudo chpasswd' || echo "  chpasswd failed"
killsess utm-nopam; LOGN=$(wc -l < $LOG)
printf '%s\n' "$PW2" | $LENS ssh-space utm-nopam 2 --run 'echo RUNONCE-$$ | echo RUNONCE-$$' | tee $T/out7 &
CLI=$!
sleep 3; PSOUT=$(ps -axww -o command=); wait $CLI
W7=$(ws utm-nopam); N=($(panes $W7))
check "nopam --password: 2 blocks" '[ ${#N[@]} = 2 ]'
check "nopam --password: both blocks logged in as pamtest, no second prompt" 'for p in $N; do waitp $p "pamtest@" 40 || exit 1; readp $p | grep -qiE "password:|Permission denied" && exit 1; done; true'
check "nopam --password: the Then run command was typed once per pane" 'for p in $N; do [ "$(readp $p 100 | grep -c "^.*RUNONCE-[0-9]*$")" -ge 1 ] || exit 1; done'
check "nopam --password: no SSHPASS and no password in any process argv" '! echo "$PSOUT" | grep -E "SSHPASS|[Ss]sh.*(\\$HOME|q.*日本)" | grep -v grep | grep -q .'
check "nopam --password: the password is in no block, no output, no log" '! { for p in $N; do readp $p 400; done; cat $T/out7; tail -n +$((LOGN+1)) $LOG; } | grep -qF -- "$PW2"'
printf 'not-the-password\n' | $LENS ssh-space utm-nopam 1 --password >/dev/null
R7=$(panes $(ws utm-nopam)); waitp $R7 "Wrong password for utm-nopam" 40
check "nopam --password, wrong password: the block says so" 'readp $R7 | grep -qF "Wrong password for utm-nopam"'
check "nopam without --password: not asked (a key or plain ssh, no handoff)" '! { $LENS ssh-space utm-nopam 1 </dev/null | grep -q "password: (given)"; }'
killsess utm-nopam

# 7b. the palette: Server, Tab ×3 → the checkbox (focus ring), Space, ⌘V the awkward password, ⏎
relaunch; pkill -x Terminal; sleep 1; open -a Terminal; sleep 3; LOGN=$(wc -l < $LOG)
L dev-run terminal-ssh-space; waitlog "SSH to server…: [0-9]+ servers known" 10; sleep 0.6
~/lens/bin/typekeys 'utm-nopam'; sleep 0.4
shot ssh-gui-4-checkbox-off
~/lens/bin/keytap 48; sleep 0.2; ~/lens/bin/keytap 48; sleep 0.2; ~/lens/bin/keytap 48; sleep 0.3   # Panes, Then run, the checkbox
~/lens/bin/keytap 49; sleep 0.4                                                                  # Space: on, focus moves to Password
printf '%s' "$PW2" | pbcopy; ~/lens/bin/keytap 9 cmd; sleep 0.4; printf '' | pbcopy
shot ssh-gui-5-checkbox-on
~/lens/bin/keytap 36; waitlog "session “utm-nopam” .*password: \(given\)" 20
K7=($(panes $(ws utm-nopam)))
check "palette checkbox: 2 blocks logged in as pamtest with the pasted password" '[ ${#K7[@]} = 2 ] && for p in $K7; do waitp $p "pamtest@" 40 || exit 1; done'
check "palette checkbox: the password is in no block and not in the log" '! { for p in $K7; do readp $p 400; done; tail -n +$((LOGN+1)) $LOG; } | grep -qF -- "$PW2"'
killsess utm-nopam
L dev-run terminal-ssh-space; waitlog "SSH to server…: [0-9]+ servers known" 10; sleep 0.6
~/lens/bin/typekeys 'utm-pam'; sleep 0.5
shot ssh-gui-6-pam-no-checkbox
~/lens/bin/keytap 53; sleep 0.3; ~/lens/bin/keytap 53; sleep 0.3
# restore pamtest's random password so the earlier sections stay valid on a re-run (each run sets its own anyway)
printf 'pamtest:%s\n' "$PW" | ssh utm 'sudo chpasswd' 2>/dev/null
PW2=
PW=

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
