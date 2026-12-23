# gp-s: Create File and Format Text save under the default ~/Downloads/Lens/<yyyy_MM_dd>, appear in Recent Files as single rows, path readable.
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fi; }
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x -t jpg ~/lens/runs/gp-s-$1.jpg; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
STORE=~/lens/gp-s.json; export LENS_RECENT=$STORE
D=$(date +%Y_%m_%d); DIR=~/Downloads/Lens/$D
pkill -x Lens; sleep 2; rm -rf $STORE; mv ~/Downloads/Lens ~/Downloads/Lens.gp-bak 2>/dev/null
relaunch ~/lens/test.toml; reset_desktop; osascript -e 'tell application "Finder" to activate'; sleep 3
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
open_tool() { ~/lens/bin/keytap 1 hyper; sleep 2; ~/lens/bin/typekeys "$1"; sleep 0.6; key 36; sleep 1; }
close_palette() { key 53; key 53; key 53; }
printf 'hello gp-s\nline two\n' | pbcopy
open_tool "create"; ~/lens/bin/typekeys "gps-note.txt"; sleep 0.3; snap 1-create
key 36; sleep 1.5
check "Create File saved ~/Downloads/Lens/$D/gps-note.txt" '[ -f $DIR/gps-note.txt ] && grep -q "hello gp-s" $DIR/gps-note.txt'
printf '{"a":1,"b":[1,2,3]}' | pbcopy
open_tool "format"; sleep 1; key 1 cmd; sleep 0.6; snap 2-save-bar; key 36; sleep 1.5
check "Pretty Print saved under ~/Downloads/Lens/$D" 'ls $DIR/pretty-*.json >/dev/null 2>&1'
close_palette
printf 'Name\tPoints\nAda\t5\nBob\t12\n' | pbcopy
open_tool "format"; sleep 1; key 1 cmd; sleep 0.6; key 36; sleep 1.5
check "Table saved under ~/Downloads/Lens/$D" 'ls $DIR/table-*.md >/dev/null 2>&1'
close_palette; sleep 4
echo "  files in $DIR:"; ls $DIR | sed 's/^/    /'
key 15 hyper; sleep 1.5; ~/lens/bin/typekeys "Lens/"; sleep 1; snap 3-recent
python3 -I - $STORE "$D" <<'PY'
import json,sys
d=json.load(open(sys.argv[1])); n=[e["path"].split("/")[-1] for e in d["entries"] if "/Downloads/Lens/"+sys.argv[2] in e["path"]]
print("  recent entries:", sorted(n))
raise SystemExit(0 if len(n)>=3 and len(n)==len(set(n)) else 1)
PY
check "the three saved files are single rows in Recent Files" '[ $? = 0 ]'
close_palette
rm -rf ~/Downloads/Lens; mv ~/Downloads/Lens.gp-bak ~/Downloads/Lens 2>/dev/null
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
