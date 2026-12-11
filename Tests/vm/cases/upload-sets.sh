# upload-sets: Upload files › Pick files jumps into file sets and folders; marks from every source make one upload.
# Against utm-ubuntu only (192.168.64.1:2222, Tests/vm/README.md).
#   1. CLI: `Lens sets upload shots --to utm:DIR/cli`: the folder is made, the 2 present files land, the missing one not
#   2. palette: the FILE SETS section shows (count logged); → opens "shots" (all marked), Space drops one, ← back;
#      → opens the folder `sub/` on screen, ⌃A marks its 2 files, ← back; ⏎ → utm → DIR/mix: exactly those 3 land
#   3. palette: Space on the set "docs" marks it whole; ⏎ → utm → the folder box offers DIR/mix/docs (⏎ takes it):
#      made on the server first, both files land in it
# Usage: Tests/vm/lens-vm run upload-sets 240
. ~/lens/bin/g.sh
fails=0
check() { if ( eval "$2" ); then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
LENS=${LENS_BIN:-$HOME/lens/Lens.app/Contents/MacOS/Lens}
T=/tmp/lens-upload-sets; rm -rf $T; mkdir -p $T/files $T/scr/sub
TAG=$RANDOM; R=/tmp/lens-us-$TAG
export SSH_AUTH_SOCK=$T/agent.sock
export LENS_SETS=$T/sets.json
tidy() { pkill -x Terminal 2>/dev/null; ssh utm "rm -rf $R" 2>/dev/null; [ -n "$SSH_AGENT_PID" ] && kill $SSH_AGENT_PID 2>/dev/null; true; }
trap tidy EXIT

eval $(ssh-agent -s -a $SSH_AUTH_SOCK) >/dev/null
printf '#!/bin/sh\necho %s\n' "${UTM_PASSPHRASE:-lens-pass}" > $T/ap.sh; chmod 700 $T/ap.sh
SSH_ASKPASS=$T/ap.sh SSH_ASKPASS_REQUIRE=force DISPLAY=:0 ssh-add ~/.ssh/utm_pass </dev/null 2>/dev/null
rm -f $T/ap.sh
if ! ssh -o BatchMode=yes -o ConnectTimeout=8 utm true 2>/dev/null; then
  echo "FAIL utm-ubuntu not reachable (192.168.64.1:2222)"; echo "FAIL (1)"; exit 1
fi

for f in s1.png s2.png d1.txt d2.txt; do echo "$f $TAG" > $T/files/$f; done
echo "note $TAG" > $T/scr/note.txt; echo "in1 $TAG" > $T/scr/sub/in1.txt; echo "in2 $TAG" > $T/scr/sub/in2.txt
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
item() { printf '{"added":"%s","isFolder":false,"path":"%s"}' $NOW "$1"; }
cat > $LENS_SETS <<EOF
{"sets":[
 {"name":"shots","created":"$NOW","updated":"$NOW","items":[$(item $T/files/s1.png),$(item $T/files/s2.png),$(item $T/files/gone.png)]},
 {"name":"docs","created":"$NOW","updated":"$NOW","items":[$(item $T/files/d1.txt),$(item $T/files/d2.txt)]}
]}
EOF
ssh utm "mkdir -p $R/mix"

# 1. CLI
$LENS sets upload shots --to utm:$R/cli > $T/cli.out 2>&1; echo "cli exit $?" >> $T/cli.out; cat $T/cli.out
check "cli: the set's 2 present files landed in a folder it made" '[ "$(ssh utm "ls $R/cli" | tr "\n" " ")" = "s1.png s2.png " ]'
check "cli: the missing file was left out and said so" 'grep -q "left out: 1" $T/cli.out && grep -q "cli exit 0" $T/cli.out'

# 2. palette: a set opened with →, one file unmarked; a folder opened with →, ⌃A; one upload
relaunch
LOGN=$(wc -l < $LOG)
new() { tail -n +$((LOGN+1)) $LOG; }
mkdir -p $T/zdot; printf "PROMPT='%%~ ❯ '\ncd %s\nclear\nprint -P '%%~ ❯ ls'\nls\n" "$T/scr" > $T/zdot/.zshrc
printf '#!/bin/zsh\nexport ZDOTDIR=%s\nexec zsh -i\n' "$T/zdot" > $T/scr.command; chmod +x $T/scr.command
pkill -x Terminal; sleep 1; open -a Terminal $T/scr.command; sleep 3
L dev-run terminal-scp-up; waitlog "mark: [0-9]+ files on screen" 10; sleep 0.6
shot upload-sets-1-picker
~/lens/bin/keytap 37 cmd; sleep 0.3; ~/lens/bin/typekeys 'shots'; sleep 0.4
~/lens/bin/keytap 125; sleep 0.3      # ↓: back to marking, the one row shown
~/lens/bin/keytap 124; sleep 0.6      # →: open the set
shot upload-sets-2-in-set
check "→ opened the set, its 2 present files marked" 'new | grep -q "upload: opened set shots (3 rows, 2 marked in all)"'
~/lens/bin/keytap 49; sleep 0.3       # Space: unmark the first file
~/lens/bin/keytap 123; sleep 0.4      # ←: back
~/lens/bin/keytap 53; sleep 0.3       # Esc: clear the filter
~/lens/bin/keytap 37 cmd; sleep 0.3; ~/lens/bin/typekeys 'sub'; sleep 0.4
~/lens/bin/keytap 125; sleep 0.3
~/lens/bin/keytap 124; sleep 0.6      # →: open the folder
check "→ opened the folder on screen" 'new | grep -q "upload: opened folder sub (2 rows, 1 marked in all)"'
~/lens/bin/keytap 0 ctrl; sleep 0.3   # ⌃A: both files in it
~/lens/bin/keytap 123; sleep 0.4      # ←
shot upload-sets-3-back
~/lens/bin/keytap 36; waitlog "scp: SCP local → remote: [0-9]+ servers" 10
check "one upload of 3 marked files (set, folder)" 'new | grep -q "scp: upload 3 marked files"'
L dev-choose utm; sleep 1.5
L dev-choose $R/mix
for i in $(seq 1 30); do [ "$(ssh utm "ls $R/mix 2>/dev/null | wc -l")" -ge 3 ] && break; sleep 1; done
ssh utm "ls $R/mix"
check "exactly the 3 marked files landed (one from the set, both from the folder)" '[ "$(ssh utm "ls $R/mix" | wc -l | tr -d " ")" = 3 ] && ssh utm "test -f $R/mix/in1.txt -a -f $R/mix/in2.txt"'
check "the missing file and the screen's own file did not go" '! ssh utm "test -e $R/mix/gone.png -o -e $R/mix/note.txt"'

# 3. palette: Space on the set "docs" = the whole set → the folder box offers <recent>/docs, made first
pkill -x Terminal; sleep 1; open -a Terminal $T/scr.command; sleep 3
LOGN=$(wc -l < $LOG)
L dev-run terminal-scp-up; waitlog "mark: [0-9]+ files on screen" 10; sleep 0.6
~/lens/bin/keytap 37 cmd; sleep 0.3; ~/lens/bin/typekeys 'docs'; sleep 0.4
~/lens/bin/keytap 125; sleep 0.3
~/lens/bin/keytap 49; sleep 0.3       # Space: the whole set
~/lens/bin/keytap 36; waitlog "scp: SCP local → remote: [0-9]+ servers" 10
check "Space on a set row: its whole set goes" 'new | grep -q "scp: upload 2 marked files, the whole set docs"'
L dev-choose utm; sleep 2
shot upload-sets-4-subfolder
~/lens/bin/keytap 36                  # ⏎: the offered folder
for i in $(seq 1 30); do ssh utm "test -f $R/mix/docs/d2.txt" 2>/dev/null && break; sleep 1; done
check "the offered subfolder DIR/mix/docs was made and both files landed in it" 'ssh utm "test -f $R/mix/docs/d1.txt -a -f $R/mix/docs/d2.txt"'
check "the log says it made the folder" 'new | grep -q "made the folder utm:$R/mix/docs"'
check "no transfer failed" '! new | grep -q "ERROR scp"'

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
