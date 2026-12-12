# shots: the native Shots pill (Bansho merge Phase 3b). The screenshot history folder as a thumbnail list, newest first; the filter
# narrows it; ⌘E opens the editor (lens-shot `edit`), two marked + ⌘M the merge editor (`merge`), ⌘T Copy Text from Picture (OCR of a
# known image), ⌘⇧M Copy as Markdown, ⇧Space Quick Look, ⏎ in TextEdit copies the file, ⌘G opens the overlay's Recents grid, an empty
# folder says so, Lens doctor has the Screenshot history line. Screenshots: ~/lens/runs/shots-*.png.
# Usage: Tests/vm/lens-vm run shots 240
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/shots-$1.png; }
D=~/lens-shots-case; E=~/lens-shots-empty
SHOTLOG=~/Library/Logs/lens/lens-shot.log
pkill -x qlmanage; pkill -x lens-shot; rm -rf $D $E; mkdir -p $D $E
# four pictures with known text, one minute apart (newest = LENS FOUR)
i=0
for t in "LENS ONE 1111" "LENS TWO 2222" "LENS THREE 3333" "LENS FOUR 4444"; do
  i=$((i+1)); f=$D/shot-2026121$i-100000-000.png
  swift ~/lens/bin/text-image.swift $f "$t" 2>/dev/null
  touch -t 20261212100$i $f
done
echo not-a-picture > $D/notes.txt
mk() { sed 's/^hotkey = .*/hotkey = "hyper+space"/' ~/lens/test.toml > $1; printf '\n[hotkeys]\nshots = "hyper+r"\n\n[screenshot]\nhistory-dir = "%s"\n' $2 >> $1; }
mk ~/lens/shots.toml $D; mk ~/lens/shots-empty.toml $E
export LENS_RECENT=~/lens/shots-recent.json
relaunch ~/lens/shots.toml
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
SSTART=$(wc -l < $SHOTLOG 2>/dev/null || echo 0); newshot() { tail -n +$((SSTART+1)) $SHOTLOG; }
hyper() { ~/lens/bin/keytap "$1" hyper; sleep 1; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
palette_h() { lens_palette | awk '{print $4}'; }
clip() { pbpaste; }
clipfiles() { osascript -l JavaScript -e 'ObjC.import("AppKit"); var a=$.NSPasteboard.generalPasteboard.readObjectsForClassesOptions($([$.NSURL]),$()); var o=[]; if (a.count) for (var i=0;i<a.count;i++) o.push(ObjC.unwrap(a.objectAtIndex(i).path)); o.join("\n")' 2>/dev/null; }
osascript -e 'tell application "TextEdit" to activate' -e 'tell application "TextEdit" to make new document'; sleep 1.5
sleep 2

check "Lens doctor has the Screenshot history line (4 pictures, the .txt is not one)" 'LENS_CONFIG=~/lens/shots.toml lrun 20 doctor | grep -E "^ok +Screenshot history +4 pictures in .*lens-shots-case"'

# 1. open on Shots (Hyper+R): newest first, thumbnails, the footer verb
hyper 15
check "Hyper+R opens the Shots pill: 4 rows, newest first, ⏎ Copy" 'new | grep "shots: palette:" | tail -1 | grep -q "4 rows, first shot-20261214-100000-000.png.*⏎ Copy"'
sleep 1.2; snap 1-list
check "the palette is up" '[ -n "$(lens_palette)" ]'
H4=$(palette_h)

# 2. the filter narrows (a glob on the name); Esc clears it
~/lens/bin/typekeys "*1-1*"; sleep 0.8; snap 2-filter
H1=$(palette_h)
check "a filter narrows the list (palette gets shorter)" '[ -n "$H4" ] && [ -n "$H1" ] && [ "$H1" -lt "$H4" ]'
~/lens/bin/keytap 53; sleep 0.6

# 3. ⌘T: Copy Text from Picture on the row under the cursor (the newest: LENS FOUR 4444)
pbcopy </dev/null
~/lens/bin/keytap 17 cmd; sleep 8
check "⌘T sent copy-text to lens-shot" 'new | grep -q "shot: copy text from picture: ok"'
check "…and the clipboard has the picture's text" 'clip | grep -q "4444"'

# 4. ⌘⇧M Copy as Markdown
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15
~/lens/bin/keytap 46 cmd+shift; sleep 1
check "⌘⇧M copies ![](path) of the row" '[ "$(clip)" = "![]($D/shot-20261214-100000-000.png)" ]'

# 5. ⏎ in TextEdit copies the file
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15
~/lens/bin/keytap 36; sleep 1.5
check "⏎ in TextEdit copies the file" '[ "$(clipfiles)" = "$D/shot-20261214-100000-000.png" ]'

# 6. ⌘E: the editor (lens-shot edit)
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15
~/lens/bin/keytap 14 cmd; sleep 3; snap 3-editor
check "⌘E sent edit to lens-shot (reply ok)" 'new | grep -q "shot: edit: ok"'
check "lens-shot opened the editor on 1 picture" 'newshot | grep -q "edit/merge 1 picture"'
~/lens/bin/keytap 53; sleep 1; ~/lens/bin/keytap 53; sleep 1

# 7. mark two (Space, down, Space) then ⌘M: the merge editor
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15
~/lens/bin/keytap 49; sleep 0.3; ~/lens/bin/keytap 125; sleep 0.3; ~/lens/bin/keytap 49; sleep 0.6; snap 4-marked
~/lens/bin/keytap 46 cmd; sleep 3; snap 5-merge
check "⌘M with two marked sent merge to lens-shot (reply ok)" 'new | grep -q "shot: merge: ok"'
check "lens-shot logged the merge of 2 pictures" 'newshot | grep -qi "merge.*2"'
~/lens/bin/keytap 53; sleep 1; ~/lens/bin/keytap 53; sleep 1

# 8. ⌘M on one row does nothing but say so; ⇧Space Quick Look
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15
~/lens/bin/keytap 49 shift; sleep 2; snap 6-quicklook
check "⇧Space opens Quick Look" 'pgrep -x qlmanage >/dev/null && new | grep -q "recent: quick look: 1 file"'
pkill -x qlmanage; sleep 0.8
[ -z "$(lens_palette)" ] && hyper 15

# 9. ⌘K: the row menu has the screenshot rows and the grid
~/lens/bin/keytap 40 cmd; sleep 1; snap 7-menu
check "⌘K shows the row menu with the Shots rows (12 commands for one picture, no Forget on Shots)" 'new | grep -q "recent: row menu: 12 commands"'
~/lens/bin/keytap 53; sleep 0.6

# 10. ⌘G: the overlay's own Recents grid
~/lens/bin/keytap 5 cmd; sleep 3; snap 8-grid
check "⌘G asked lens-shot for the Recents grid" 'new | grep -q "shot: screenshot recents: ok"'
~/lens/bin/keytap 53; sleep 1.5

# 11. an empty folder says so
relaunch ~/lens/shots-empty.toml
START=$(wc -l < $LOG)
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15
check "empty folder: 0 rows" 'new | grep "shots: palette:" | tail -1 | grep -q "0 rows"'
snap 9-empty
~/lens/bin/keytap 53; sleep 0.6
pkill -x qlmanage
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
