# ssh-space: "SSH to server…" through its CLI twin, against utm-ubuntu only, in an isolated herdr session.
#   1. `Lens ssh-space utm 3`: one space "utm", 3 panes stacked top to bottom (equal rows), all logged in, the
#      [rc] file loaded (it sets PS1 and an env var full of quotes, read back with `herdr pane read`)
#   2. again: the old space is closed, a new one replaces it
#   3. a [pam] server: a password-only user `pamtest` on utm-ubuntu, a random password with special characters
#      (never printed, never committed), 2 panes, both logged in; the password appears nowhere (panes, Lens log)
#   4. a wrong password: the pane says so
#   5. the palette row: Server box (completion), Tab, Panes; then the [pam] server with the password pasted (⌘V)
#   6. SCP local → remote to a [pam] server: the Password box once (after ⏎ on the line), the shared connection opens with it, both files land
# Needs: utm-ubuntu up (192.168.64.1:2222, Tests/vm/README.md), herdr + sshpass in ~/.local/bin.
# Usage: Tests/vm/lens-vm run ssh-space 840
. ~/lens/bin/g.sh
fails=0
check() { if ( eval "$2" ); then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
LENS=${LENS_BIN:-$HOME/lens/Lens.app/Contents/MacOS/Lens}
HERDR=~/.local/bin/herdr
file -b $HERDR | grep -q Mach-O || { [ -x ~/.local/bin/herdr-real ] && cp ~/.local/bin/herdr-real $HERDR; }   # the stub can't make spaces
T=/tmp/lens-ssh-space; rm -rf $T; mkdir -p $T/rc
SESSION=lens-vmtest
export HERDR_SOCKET_PATH=~/.config/herdr/sessions/$SESSION/herdr.sock HERDR_ENV=1
export SSH_AUTH_SOCK=$T/agent.sock
export LENS_SSH_INI=$T/ssh.ini
tidy() { $HERDR session stop $SESSION >/dev/null 2>&1; [ -n "$SSH_AGENT_PID" ] && kill $SSH_AGENT_PID 2>/dev/null; PW=; true; }
trap tidy EXIT

# the test key (passphrase documented in ~/.ssh/config) in an agent the herdr panes inherit
eval $(ssh-agent -s -a $SSH_AUTH_SOCK) >/dev/null
printf '#!/bin/sh\necho %s\n' "${UTM_PASSPHRASE:-lens-pass}" > $T/ap.sh; chmod 700 $T/ap.sh
SSH_ASKPASS=$T/ap.sh SSH_ASKPASS_REQUIRE=force DISPLAY=:0 ssh-add ~/.ssh/utm_pass </dev/null 2>/dev/null
rm -f $T/ap.sh
if ! ssh -o BatchMode=yes -o ConnectTimeout=8 utm true 2>/dev/null; then
  echo "FAIL utm-ubuntu not reachable (192.168.64.1:2222)"; echo "FAIL (1)"; exit 1
fi
$HERDR session stop $SESSION >/dev/null 2>&1; sleep 0.5
rm -rf ~/.config/herdr/sessions/$SESSION   # herdr restores a session's workspaces on restart: start empty
(env -u HERDR_ENV nohup $HERDR --session $SESSION server >$T/herdr.log 2>&1 &); sleep 2   # without HERDR_ENV: panes get it only from Lens's --env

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

ws() { $HERDR workspace list | python3 -c "import json,sys; print(' '.join(w['workspace_id'] for w in json.load(sys.stdin)['result']['workspaces'] if w['label']=='$1'))"; }
panes() { $HERDR pane list --workspace $1 | python3 -c "import json,sys; print(' '.join(p['pane_id'] for p in json.load(sys.stdin)['result']['panes']))"; }
stacked() {   # every pane full width, one under the other, heights within 1 row
  $HERDR pane layout --pane $1 | python3 -c "
import json,sys
ps=sorted(json.load(sys.stdin)['result']['layout']['panes'], key=lambda p:p['rect']['y'])
r=[p['rect'] for p in ps]; hs=[x['height'] for x in r]
ok=len(r)==$2 and all(x['x']==0 and x['width']==r[0]['width'] for x in r) and all(r[i]['y']+r[i]['height']==r[i+1]['y'] for i in range(len(r)-1)) and max(hs)-min(hs)<=1
print('stacked' if ok else 'not stacked: %s' % r)"
}
readp() { $HERDR pane read $1 --source recent-unwrapped --lines ${2:-40}; }
waitp() { for i in $(seq 1 ${3:-30}); do readp $1 | grep -qF -- "$2" && return 0; sleep 1; done; return 1; }

# 1. three panes stacked, logged in, rc loaded
$LENS ssh-space utm 3 | tee $T/out1
W1=$(ws utm)
check "one space labelled utm" '[ $(echo $W1 | wc -w) = 1 ]'
P=($(panes $W1))
check "3 panes in it" '[ ${#P[@]} = 3 ]'
check "stacked top to bottom, equal rows" '[ "$(stacked ${P[1]} 3)" = stacked ]'
for p in $P; do waitp $p 'lensrc danielbaker' 40 || echo "  $p: no rc prompt"; done
for p in $P; do $HERDR pane run $p 'echo "RC=[$LENS_RC_OK] HERDR_ENV=$HERDR_ENV"' >/dev/null; done; sleep 2
check "every pane logged in with the rc file (PS1 + env var round-tripped)" 'for p in $P; do readp $p | grep -qF "RC=[it'"'"'s \"loaded\" \$HOME! #1]" || exit 1; done'

# 2. again: the old space goes, a new one comes
$LENS ssh-space utm 2 >/dev/null
W2=$(ws utm)
check "run again: still one space utm" '[ $(echo $W2 | wc -w) = 1 ]'
check "run again: the old one was replaced" '[ "$W2" != "$W1" ]'
check "run again: 2 panes" '[ $(panes $W2 | wc -w) = 2 ]'
R2=($(panes $W2)); waitp ${R2[2]} 'lensrc danielbaker' 40
$HERDR pane run ${R2[2]} 'exit' >/dev/null; sleep 2; $HERDR pane run ${R2[2]} 'echo "LOCAL_HERDR_ENV=[$HERDR_ENV]"' >/dev/null; sleep 1.5
check "a split pane has HERDR_ENV=1 (--env on the space and on every split)" 'readp ${R2[2]} | grep -qF "LOCAL_HERDR_ENV=[1]"'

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
check "pam: 2 panes" '[ ${#Q[@]} = 2 ]'
for p in $Q; do waitp $p 'lensrc pamtest' 40 || echo "  $p: not logged in"; done
for p in $Q; do $HERDR pane run $p 'echo "WHO=$(whoami)@$(hostname)"' >/dev/null; done; sleep 2
check "pam: both panes logged in as pamtest with the typed password" 'for p in $Q; do readp $p | grep -q "WHO=pamtest@" || exit 1; done'
check "pam: the CLI handed the password to exactly 2 panes" 'grep -q "password: (given)" $T/out3 && ! grep -q "did not take" $T/out3'
check "pam: the password is in no pane, no output, no log" '! { for p in $Q; do readp $p 400; done; cat $T/out3; tail -n +$((LOGN+1)) $LOG; } | grep -qF -- "$PW"'
check "pam: the handoff socket folder is 0700" '[ "$(stat -f %Lp ~/Library/Caches/lens/handoff)" = 700 ]'

# 4. a wrong password: the pane says so, nothing hangs
printf 'not-the-password\n' | $LENS ssh-space utm-pam 1 >/dev/null
W4=$(ws utm-pam); R=$(panes $W4)
waitp $R "Wrong password for utm-pam" 40
check "wrong password: the pane says run SSH to server again" 'readp $R | grep -qF "Wrong password for utm-pam: run SSH to server again"'

# 5. the palette, typed like a person over Terminal: Server, Tab, Panes, ⏎; then a [pam] server with the password
#    pasted (⌘V) into the hidden box. The app inherits HERDR_SOCKET_PATH / LENS_SSH_INI / SSH_AUTH_SOCK from here.
pkill -x UserNotificationCenter 2>/dev/null; relaunch
pkill -x Terminal; sleep 1; open -a Terminal; sleep 3
LOGN=$(wc -l < $LOG)
L dev-run terminal-ssh-space; waitlog "SSH to server…: [0-9]+ servers known" 10; sleep 0.6   # the box on screen and focused, as a person sees it
~/lens/bin/typekeys 'utm'; sleep 0.4; ~/lens/bin/keytap 48; sleep 0.3; ~/lens/bin/typekeys '2'; sleep 0.3
shot ssh-gui-1-form
~/lens/bin/keytap 36; waitlog "space “utm” .*2 panes stacked" 20
W5=$(ws utm); G=($(panes $W5))
check "palette: one space utm, 2 panes, the old one replaced" '[ $(echo $W5 | wc -w) = 1 ] && [ "$W5" != "$W2" ] && [ ${#G[@]} = 2 ]'
check "palette: panes stacked" '[ "$(stacked ${G[1]} 2)" = stacked ]'
check "palette: both panes logged in with the rc file" 'for p in $G; do waitp $p "lensrc danielbaker" 40 || exit 1; done'
check "palette: Terminal is in front again" '[ "$(lsappinfo info -only name $(lsappinfo front) | sed -E "s/.*=\"(.*)\"/\1/")" = Terminal ]'
L dev-run terminal-ssh-space; waitlog "SSH to server…: [0-9]+ servers known" 10; sleep 0.6   # the box on screen and focused, as a person sees it
~/lens/bin/typekeys 'utm-pam'; sleep 0.4; ~/lens/bin/keytap 48; sleep 0.3; ~/lens/bin/keytap 48; sleep 0.3   # → Password
printf '%s' "$PW" | pbcopy; ~/lens/bin/keytap 9 cmd; sleep 0.4; printf '' | pbcopy                    # ⌘V, clipboard emptied
shot ssh-gui-2-password
~/lens/bin/keytap 36; waitlog "space “utm-pam” .*password: \(given\)" 20
W6=$(ws utm-pam); K=($(panes $W6))
check "palette pam: 2 panes logged in as pamtest with the pasted password" '[ ${#K[@]} = 2 ] && for p in $K; do waitp $p "lensrc pamtest" 40 || exit 1; done'
check "palette pam: the password is in no pane and not in the log" '! { for p in $K; do readp $p 400; done; tail -n +$((LOGN+1)) $LOG; } | grep -qF -- "$PW"'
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
PW=

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
