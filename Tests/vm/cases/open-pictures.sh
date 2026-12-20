# open-pictures: Open on a picture is never the Preview app. One picture → lens-shot's popup; 2+ marked (or a picture + other files) → the
# Screenshot Editor (stacked, numbered); helper killed → restarted, else a note. Recent Files and Recent Screenshots.
# Screenshots: ~/lens/runs/openpic-*.png.  Usage: Tests/vm/lens-vm run open-pictures 300
. ~/lens/bin/g.sh
# a private copy of the build (OPC_APP) when another worker shares ~/lens/Lens.app
APP=${OPC_APP:-$HOME/lens/Lens.app}
relaunch() { pkill -x Lens; sleep 0.5; (LENS_DEV=1 LENS_CONFIG=$HOME/lens/test.toml nohup $APP/Contents/MacOS/Lens >/tmp/lens.out 2>&1 &); sleep 2.5; }
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/openpic-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.6; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
popup() { osascript -e 'tell application "System Events" to count windows of (first process whose name is "lens-shot")' 2>/dev/null; }
previewapp() { pgrep -x Preview >/dev/null; }
export LENS_RECENT=/tmp/openpic-recent.json; rm -f $LENS_RECENT
HIST=~/Library/Application\ Support/Lens/screenshots
mkdir -p "$HIST"
for n in 1 2 3; do screencapture -x "$HIST/opc-shot-$n.png"; sleep 1.1; done
D=$HOME/opc-case; rm -rf $D; mkdir -p $D
relaunch
osascript -e 'tell application "Finder" to activate'; sleep 1
for n in 1 2 3; do screencapture -x $D/opc-pic-$n.png; sleep 1.1; done; echo hello > $D/opc-note.txt; sleep 3
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
curtab() { new | grep -E "pill: (→|opened on) " | tail -1 | sed -E "s/.*(→|opened on) //"; }
goto_tab() { key 1 hyper; sleep 1; for i in 1 2 3; do [ "$(curtab)" = "$1" ] && break; key 48; done; }
closeshot() { pkill -f "lens-shot.*(edit|merge)" 2>/dev/null; key 53; }

# ---- Recent Screenshots
goto_tab screenshots
~/lens/bin/typekeys "opc-shot"; sleep 0.8
key 36; sleep 2; snap a-one-picture
check "(a) screenshots: one picture ⏎ → lens-shot popup" 'new | grep -q "recent: preview: opc-shot-" && [ "$(popup)" -ge 1 ]'
check "(a) …Preview.app not running" '! previewapp'
key 53; sleep 1.2
key 125; key 126; key 49; key 49; key 49    # (b) list gets the keyboard, three marked
snap b-three-marked-footer
key 36; sleep 4; snap b-editor; echo "editor windows: $(popup)"; osascript -e 'tell application "System Events" to get name of every window of (first process whose name is "lens-shot")' 2>&1 | head -3
check "(b) screenshots: 3 marked ⏎ → editor with 3 pictures" 'new | grep -q "recent: open: 3 file(s) → 3 in editor" && new | grep -q "shot: merge: ok"'
check "(b) …Preview.app not running" '! previewapp'
pkill -f "lens-shot.*editor" 2>/dev/null; key 53; sleep 0.5

# ---- (c) helper killed
pkill -x lens-shot; sleep 0.5
START=$(wc -l < $LOG)
goto_tab screenshots; ~/lens/bin/typekeys "opc-shot"; sleep 0.8
key 36; sleep 3; snap c-helper-restarted
check "(c) helper killed → ⏎ on one picture → popup after restart (or a note), never Preview" '! previewapp && { [ "$(popup)" -ge 1 ] || new | grep -q "lens-shot did not answer"; }'
check "(c) …lens-shot was started again" 'pgrep -x lens-shot >/dev/null'
key 53; sleep 1; key 53; sleep 0.5

# ---- Recent Files
goto_tab recent
~/lens/bin/typekeys "opc-pic-1"; sleep 0.8
key 36; sleep 2; snap d-files-one
check "files: one picture ⏎ → popup, no Preview" 'new | grep -q "recent: preview: opc-pic-1.png" && ! previewapp'
key 53; sleep 1.2
key 0 cmd; ~/lens/bin/typekeys "opc-pic"; sleep 0.8
key 125; key 126; key 49; key 49; key 49   # three pictures
key 36; sleep 3; snap e-files-editor
check "(b) files: 3 pictures marked ⏎ → editor, no Preview" 'new | grep -q "→ 3 in editor" && ! previewapp'
pkill -f "lens-shot.*editor" 2>/dev/null; key 53; sleep 0.5

# ---- (d) one picture + one text file marked
goto_tab recent
~/lens/bin/typekeys "opc-"; sleep 0.8
key 125; key 126; key 49; key 49   # the text file (newest) and the newest picture
key 36; sleep 3; snap f-mixed
check "(d) picture + text: editor + text viewer, no Preview" '! previewapp && new | grep -q "in editor, text 1, system 0"'
key 53; sleep 0.5; key 53; sleep 0.5; key 53
rm -rf $D
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
