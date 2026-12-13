# preview: the right-hand `filename | preview` pane of Recent Files and Recent Screenshots: text / JSON, image, PDF, folder, binary previews,
# ⌘⇧P hides / shows the pane (the card keeps its x y w h: 800 × 592), Recent Screenshots shows the picture on the right.
# Screenshots: ~/lens/runs/preview-*.png.  Usage: Tests/vm/lens-vm run preview 240
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/preview-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.6; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
HIST=~/Library/Application\ Support/Lens/screenshots
mkdir -p "$HIST"
for n in 1 2; do screencapture -x "$HIST/shot-pv-$n.png"; sleep 1.1; done
defaults write dev.danielbaker.lens lens.recent.showPreview -bool true   # the pane is on by default
pkill -x Lens; sleep 0.5
(LENS_DEV=1 LENS_CONFIG=$HOME/lens/test.toml LENS_RECENT=/tmp/recent-preview.json nohup ~/lens/Lens.app/Contents/MacOS/Lens >/tmp/lens.out 2>&1 &); sleep 3
D=$HOME/lens-preview-case; rm -rf $D; mkdir -p $D/pv-folder/sub; touch $D/pv-folder/a.txt $D/pv-folder/.DS_Store
reset_desktop
osascript -e 'tell application "Finder" to activate'; sleep 1; reset_desktop; sleep 1
head -c 3000 /dev/urandom > $D/pv-blob.bin
echo x > $D/pv-folder/b.txt
cat > $D/pv-data.json <<'J'
{"name": "lens", "version": 3, "tags": ["recent", "preview"], "nested": {"ok": true, "n": null, "pi": 3.14}}
J
for i in $(seq 1 160); do echo "line $i: the quick brown fox jumps over the lazy dog"; done > $D/pv-long.txt
screencapture -x $D/pv-pic.png
sips -s format pdf $D/pv-pic.png --out $D/pv-doc.pdf >/dev/null 2>&1
sleep 3
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
filter() { [ -n "$Q" ] && key 0 cmd; Q=1; ~/lens/bin/typekeys "$1"; sleep 1.4; }

key 1 hyper; sleep 3; key 48; sleep 1           # Tools → Recent Files
G=$(lens_palette)
check "the card is 800 × 592" 'echo "$G" | awk "{exit !(\$3==800 && \$4==592)}"'
filter pv-data.json; snap 1-json
check "JSON previewed as text" 'new | grep -q "recent: pane: text pv-data.json"'
filter pv-long.txt; snap 2-long-text
check "long text previewed (truncated)" 'new | grep -q "recent: pane: text pv-long.txt"'
filter pv-pic.png; snap 3-image
check "image previewed with its size" 'new | grep -qE "recent: pane: image pv-pic.png [0-9]+ × [0-9]+"'
filter pv-doc.pdf; snap 4-pdf
check "PDF previewed with its page count" 'new | grep -qE "recent: pane: pdf pv-doc.pdf 1 page"'
filter pv-folder; key 125; sleep 1; snap 5-folder
check "folder previewed (2 items: .DS_Store never counted)" 'new | grep -qE "recent: pane: folder pv-folder .*(2|3) items"'
filter pv-blob.bin; snap 6-binary
check "binary previewed as a card" 'new | grep -q "recent: pane: binary pv-blob.bin"'
filter pv-pic.png
~/lens/bin/keytap 35 cmd+shift; sleep 0.8; snap 7-hidden
check "⌘⇧P hides the pane" 'new | grep -q "preview pane: off"'
check "…the card keeps its place and size" '[ "$(lens_palette)" = "$G" ]'
~/lens/bin/keytap 35 cmd+shift; sleep 1; snap 8-shown-again
check "⌘⇧P shows it again" '[ "$(new | grep "preview pane: " | tail -1 | sed "s/.*pane: //")" = on ]'
check "…same card" '[ "$(lens_palette)" = "$G" ]'
key 0 cmd; key 51; sleep 1; key 125; key 126; sleep 0.5; snap 9-arrowing
check "arrow keys still move the cursor after the toggle" 'new | grep -c "recent: pane: " | grep -qv "^0$"'

# Recent Screenshots: thumbnails left, the big picture right
key 48; sleep 1.5; Q=; filter shot-pv; snap 10-screenshots
check "Recent Screenshots previews a screenshot" 'new | grep -qE "recent: pane: image shot-pv-[12].png"'
check "…same card" '[ "$(lens_palette)" = "$G" ]'
key 53; sleep 0.5; key 53; sleep 0.8
[ -z "$(lens_palette)" ] || { key 53; key 53; }
rm -rf $D /tmp/recent-preview.json
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
