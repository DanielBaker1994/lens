# scp-line: SCP remote → local / SCP local → remote, one line in scp's order (approved design A, 2026-12-11).
# ⌃Y takes the ghost, ⌃Y ⌃Y on an empty Remote path lists the history and fills a row, Esc puts the typed text back,
# ⌃R swaps, a real download into a typed Save to folder, a real two-file upload, both recorded with their direction.
# Needs an ssh alias (default `selftest`, this VM's own sshd; `utm` once its port forward is up).
# Usage: Tests/vm/lens-vm run scp-line 150   (inside the VM: zsh ~/lens/cases/scp-line.sh [HOST])
. ~/lens/bin/g.sh
H=${1:-selftest}
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
R=/tmp/scpline-remote; U=/tmp/scpline-up; S=/tmp/scpline-saveto
cleanup_case() { rm -rf $R $U $S; }
trap cleanup_case EXIT
cleanup_case; mkdir -p $R/in $U; echo "remote $RANDOM" > $R/scpline-dl.txt; echo up1 > $U/up-one.txt; echo up2 > $U/up-two.txt
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
open -a Terminal; sleep 1; ~/lens/bin/typekeys $'clear && ls -1 /tmp/scpline-up/*.txt\n'; sleep 1.5

# 1. the row opens the line on Server; typing the start of a server shows a ghost, ⌃Y takes it
L dev-run terminal-scp-down; sleep 1.5
check "SCP remote → local opens the line" 'new | grep -q "scp: SCP remote → local: [0-9]* servers"'
~/lens/bin/typekeys "${H%?}"; sleep 0.4; ~/lens/bin/keytap 16 ctrl; sleep 0.4
check "⌃Y takes the ghost (${H%?} → $H)" 'new | grep -q "⌃Y in server: ghost taken → $H"'
shot scpline-1-ghost
# 2. ⏎ → Remote path; ⌃Y ⌃Y lists and fills; Esc closes and puts the empty text back
~/lens/bin/keytap 36; sleep 0.4
~/lens/bin/keytap 16 ctrl; sleep 0.4; ~/lens/bin/keytap 16 ctrl; sleep 0.5
check "⌃Y ⌃Y on an empty Remote path opens the list and fills row 1" 'new | grep -q "⌃Y in remotePath: list, row 0 of"'
shot scpline-2-list
~/lens/bin/keytap 53; sleep 0.3
# 3. the real download, into a Save to folder that doesn't exist yet (made)
~/lens/bin/typekeys "$R/scpline-dl.txt"; sleep 0.3; ~/lens/bin/keytap 48; sleep 0.3
~/lens/bin/keytap 0 cmd; sleep 0.2; ~/lens/bin/typekeys "$S/"; sleep 0.3
~/lens/bin/keytap 36; sleep 6
check "downloaded into the typed Save to folder" '[ "$(cat $S/scpline-dl.txt 2>/dev/null)" = "$(cat $R/scpline-dl.txt)" ]'
check "the palette closed at once (background work)" 'new | grep -q "SCP remote → local: sent to the background, palette closed"'
# 4. local → remote: mark both files, ⏎ fills Send; ⌃R would swap; the real upload into a folder
L dev-run terminal-scp-up; sleep 1.5
~/lens/bin/keytap 0 ctrl; sleep 0.4; ~/lens/bin/keytap 36; sleep 1
check "the marks fill Send" 'new | grep -q "SCP local → remote: [0-9]* servers, 2 to send"'
~/lens/bin/typekeys "$H"; sleep 0.3; ~/lens/bin/keytap 48; sleep 0.3
~/lens/bin/typekeys "$R/in"; sleep 0.4
shot scpline-3-upload
~/lens/bin/keytap 15 ctrl; sleep 0.4; ~/lens/bin/keytap 15 ctrl; sleep 0.4   # ⌃R twice: back to local → remote
check "⌃R swaps the direction" 'new | grep -q "⌃R: SCP remote → local" && new | grep -q "⌃R: SCP local → remote"'
~/lens/bin/keytap 36; sleep 6
check "both files uploaded" '[ -f $R/in/up-one.txt ] && [ -f $R/in/up-two.txt ]'
H2=$(python3 -c "import json,os;d=json.load(open(os.path.expanduser('~/Library/Application Support/lens/history.json')));print(' '.join(('up' if 'lastUp' in e else '')+('down' if 'lastDown' in e else '')+':'+e['path'] for e in d.get('remoteTransfers',[]) if e['host']=='$H'))")
check "history: the download recorded as ↓" 'echo "$H2" | grep -q "down:$R/scpline-dl.txt"'
check "history: the upload recorded as ↑" 'echo "$H2" | grep -q "up:$R/in"'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
