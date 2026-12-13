# ssh-scp-polish: the SSH / SCP / Pane Shot polish of 2026-12-13, live (the ⏎ Switch / ⌘⏎ Replace half is ssh-multi.sh 2b):
#   1. ⌃U on Recent Files with Finder in front opens SCP local → remote with the file in Send (it was terminals only)
#   2. a download that fails (a path that does not exist on selftest) shows the warning toast `Download failed`
#   3. Pane Shot from Terminal with 2+ Rex sessions: the inline `Pane Shot › Pick Rex session` step, ⏎ captures that block
#   (⌃O / Pick files… open a native dialog: covered by the guard and the footer)
# Needs the ssh alias `selftest` (Tests/vm/README.md) and Rex. Screenshots: ~/lens/runs/polish-*.png.
# Usage: Tests/vm/lens-vm run ssh-scp-polish 240
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/polish-$1.png; }
REX=$(command -v rex)
D=~/lens-polish-case; STORE=~/lens/polish-recent.json
export LENS_RECENT=$STORE
tidy() { for l in polA polB; do for id in $($REX ls --json | python3 -c "import json,sys; print(' '.join(x['session_id'] for x in json.load(sys.stdin)['sessions'] if x.get('label')=='$l'))"); do $REX kill $id >/dev/null 2>&1; done; done; rm -rf $D $STORE; }
trap tidy EXIT
rm -rf $D $STORE; mkdir -p $D
sed 's/^hotkey = .*/hotkey = "hyper+space"/' ~/lens/test.toml > ~/lens/polish.toml
printf '\n[hotkeys]\nrecent = "hyper+r"\n' >> ~/lens/polish.toml
relaunch ~/lens/polish.toml
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
waitlog "recent: watching" 10; sleep 2

# 1. ⌃U from Recent Files over Finder
echo hi > $D/send-me.txt; sleep 5
osascript -e 'tell application "Finder" to activate'; sleep 1.5
~/lens/bin/keytap 15 hyper; sleep 2
snap 1-recent
~/lens/bin/keytap 32 ctrl; sleep 2
check "⌃U over Finder opens SCP local → remote with the file in Send" 'new | grep -q "scp: SCP local → remote: [0-9]* servers, 1 to send"'
snap 2-upload-send
~/lens/bin/keytap 53; sleep 0.5; ~/lens/bin/keytap 53; sleep 0.5

# 2. a failed download warns
osascript -e 'tell application "Finder" to activate'; sleep 1
L dev-run terminal-scp-down; sleep 1.5
~/lens/bin/typekeys selftest; sleep 0.3; ~/lens/bin/keytap 36; sleep 0.4
~/lens/bin/typekeys "/nonexistent-lens-polish/file.txt"; sleep 0.3; ~/lens/bin/keytap 36; sleep 8
check "the failed download logs the warning toast" 'new | grep -q "scp: Download failed: "'
snap 3-download-failed
~/lens/bin/keytap 53; sleep 1

# 3. Pane Shot from Terminal (not Rex; it is terminal-only now) with 2 Rex sessions
for l in polA polB; do $REX new $l --json >/dev/null; done
osascript -e 'tell application "Terminal" to activate'; sleep 1.5
L dev-run shot-pane-shot; sleep 3
check "Pane Shot offers the inline session picker" 'new | grep -qE "shot: Pane Shot: [2-9][0-9]* Rex sessions, picking"'
snap 4-pane-shot-picker
~/lens/bin/keytap 36; sleep 4
check "⏎ captures the chosen pane (lens-shot answers)" 'new | grep -q "shot: pane shot: "'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
