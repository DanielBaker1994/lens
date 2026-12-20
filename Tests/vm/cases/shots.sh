# shots: the Recent Screenshots tab (thumbnails, newest first, the history folder) and the floating picture preview.
# ⏎ (also ⌘O, double-click) on one picture opens lens-shot's file_popup (never the Preview app); Esc closes it and the palette is back
# with the same tab, filter and selection. Same on Recent Files. Non-pictures keep ⏎'s old action.
# Screenshots: ~/lens/runs/shots-*.png.  Usage: Tests/vm/lens-vm run shots 200
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/shots-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.6; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
HIST=~/Library/Application\ Support/Lens/screenshots
mkdir -p "$HIST"
# three pictures of known names (real PNGs), newest last
for n in 1 2 3; do screencapture -x "$HIST/shot-case-$n.png"; sleep 1.1; done
# a Recent Files fixture: one picture and one text file in a watched folder
D=$HOME/lens-shots-case; rm -rf $D; mkdir -p $D
relaunch
osascript -e 'tell application "Finder" to activate'; sleep 1
sleep 2; screencapture -x $D/pic-case.png; echo hello > $D/note-case.txt; sleep 3
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
popup() { osascript -e 'tell application "System Events" to count windows of (first process whose name is "lens-shot")' 2>/dev/null; }
previewapp() { pgrep -x Preview >/dev/null; }

# 1. Recent Screenshots: Hyper+S, Tab Tab… Tools → Recent Files → Recent Screenshots
key 1 hyper; sleep 1; key 48; key 48
check "Tab twice from Tools is Recent Screenshots" 'new | grep "pill: →" | tail -1 | grep -q screenshots'
snap 1-list
G=$(lens_palette)
# 2. a filter (real key codes), the second row, ⏎ → the floating preview
~/lens/bin/typekeys "shot-case"; sleep 0.8
key 125                                        # ↓: row 2 (shot-case-2.png)
snap 2-filtered
key 36; sleep 2; snap 3-preview
check "⏎ on a picture logged the preview of row 2" 'new | grep -q "recent: preview: shot-case-2.png"'
check "…lens-shot shows its popup window" '[ "$(popup)" -ge 1 ]'
check "…and the Preview app never opened" '! previewapp'
check "…and the palette is still up behind it" '[ -n "$(lens_palette)" ]'
key 53; sleep 1.2                              # Esc: the preview closes
snap 4-back
check "Esc closed the popup" '[ "$(popup)" = 0 ]'
check "…and logged the close" 'new | grep -q "recent: preview closed: ok"'
check "…the palette is back, same size and place" '[ "$(lens_palette)" = "$G" ]'
check "…on the same tab (no tab switch since Recent Screenshots)" '[ "$(new | grep "pill: →" | tail -1 | sed "s/.*→ //")" = screenshots ]'
key 36; sleep 1.5
check "…same filter and selection: ⏎ previews row 2 again" '[ "$(new | grep -c "recent: preview: shot-case-2.png")" = 2 ]'
key 53; sleep 1
# 3. ⌘O is the preview too; ⌃C still copies the path
key 31 cmd; sleep 1.5
check "⌘O on a picture opens the preview, not Preview.app" '[ "$(new | grep -c "recent: preview: shot-case-2.png")" = 3 ] && ! previewapp'
key 53; sleep 1
check "the palette is still up after Esc" '[ -n "$(lens_palette)" ]'
# 4. several marked rows: ⏎ does not use the one-picture popup (it opens the editor: cases/open-pictures.sh)
key 49; key 125; key 49
snap 5-two-marked
key 36; sleep 1.5
check "two marked: ⏎ opens the editor, not the popup, not Preview" '[ "$(new | grep -c "recent: preview: ")" = 3 ] && new | grep -q "recent: open: 2 file(s) → 2 in editor" && ! previewapp'
pkill -f "lens-shot.*edit" 2>/dev/null; key 53; sleep 0.5; key 53; sleep 0.8
# 5. Recent Files: a picture previews, a text file does what ⏎ did (Finder in front: Reveal)
key 1 hyper; sleep 1; key 48
~/lens/bin/typekeys "pic-c"; sleep 0.8
snap 6-recent-files
key 36; sleep 2
check "⏎ on a picture in Recent Files opens the preview" '[ "$(popup)" -ge 1 ] && new | grep -q "recent: preview: pic-case.png"'
snap 7-recent-files-preview
key 53; sleep 1.2
check "Esc: back on Recent Files with the filter" '[ "$(popup)" = 0 ] && [ -n "$(lens_palette)" ] && [ "$(new | grep "pill: →" | tail -1 | sed "s/.*→ //")" = recent ]'
# the filter survives the preview: the next letters extend it (a selected filter would be replaced: "ase" alone puts note-case.txt first)
~/lens/bin/typekeys "ase"; sleep 0.8; key 36; sleep 2
check "typing after the preview extends the filter (pic-c + ase previews pic-case.png again)" '[ "$(new | grep -c "recent: preview: pic-case.png")" = 2 ]'
key 53; sleep 1.2
key 0 cmd; ~/lens/bin/typekeys "note-case"; sleep 0.8; key 36; sleep 1.5
check "a text file opens in the text viewer (no picture preview, no Finder reveal)" 'new | grep -q "text-viewer: opened note-case.txt" && [ "$(new | grep -c "recent: preview: ")" = 5 ]'
key 53; sleep 0.3; key 53; sleep 0.8   # Esc Esc closes the viewer
key 53; sleep 0.5
[ -z "$(lens_palette)" ] || { key 53; key 53; }
rm -rf $D
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
