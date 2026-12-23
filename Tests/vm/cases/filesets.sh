# filesets: Mark files on screen in Terminal → a file set → the File Sets window → drag the real files into Finder.
# Real keys throughout: ⌘L + typed globs/rejects (a space typed into the filter must stay a space), ⌃A marks only the
# rows the filter shows, Space/Tab mark the row under the cursor, ⏎ saves; then a file is deleted while the window is
# open (it must stay listed, marked missing, not dragged, not zipped).
# Usage: Tests/vm/lens-vm run filesets 180
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
M=~/lens/marktest
DROP=~/lens/dropzone
export LENS_SETS=~/lens/sets-test.json
sets() { cat $LENS_SETS 2>/dev/null; }
has() { sets | grep -q "\"$M/$1\""; }
tidy() { pkill -x Terminal 2>/dev/null; killall Finder 2>/dev/null; defaults delete dev.danielbaker.lens "NSWindow Frame LensFileSets" 2>/dev/null; true; }
trap tidy EXIT

killall Finder 2>/dev/null; sleep 2           # a Finder window left on an old (deleted) dropzone refuses drops (-8060)
rm -rf $M $DROP $LENS_SETS ~/lens/zdot ~/lens/marktest.zip
mkdir -p $M/docs/review $DROP
for f in Makefile README.md PRODUCT.pdf PRODUCT.png docs/SHOWCASE.pdf docs/SHOWCASE.png docs/review/AUDIT.pdf; do echo "$f $RANDOM" > $M/$f; done
relaunch
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }

# a Terminal showing `ls` and `find docs -type f` under a `~/lens/marktest ❯` prompt (no AppleScript: ssh has no
# Automation grant for Terminal; a .command file + a throwaway ZDOTDIR sets the prompt)
pkill -x Terminal; sleep 1
mkdir -p ~/lens/zdot
printf "PROMPT='%%~ ❯ '\ncd %s\nclear\n" "$M" > ~/lens/zdot/.zshrc
printf '#!/bin/zsh\nexport ZDOTDIR=%s/lens/zdot\nexec zsh -i\n' "$HOME" > ~/lens/marktest.command; chmod +x ~/lens/marktest.command
open -a Terminal ~/lens/marktest.command
sleep 3
~/lens/bin/typekeys $'ls\n'; sleep 0.6
~/lens/bin/typekeys $'find docs -type f\n'; sleep 1.2

# 1. the row, then the marking view with every file on screen
L dev-run terminal-mark-files; waitlog "mark: [0-9]+ files on screen" 10
line=$(new | grep "mark: .* files on screen" | tail -1); echo "$line"
n=$(echo "$line" | sed -E 's/.*mark: ([0-9]+) files.*/\1/')
check "marking view lists the 8 files and folders on screen (got $n)" '[ "$n" = 8 ]'
check "names resolved against the prompt folder" 'echo "$line" | grep -q "folder $M"'
shot filesets-1-mark

# 2. filter *.png, ⌃A: only the 2 shown rows are marked, then ⏎ → Save to… (new set "marktest" first) → ⏎ → Saved → ⏎ Done
~/lens/bin/keytap 37 cmd; sleep 0.3          # ⌘L
~/lens/bin/typekeys '*.png'; sleep 0.6
shot filesets-2-filter
~/lens/bin/keytap 0 ctrl; sleep 0.4          # ⌃A
check "⌃A under '*.png' marks only the 2 rows shown" 'new | grep "⌃A:" | tail -1 | grep -q "2 marked, 2 shown, 0 hidden"'
~/lens/bin/keytap 53; sleep 0.4              # Esc: clears the filter, marks stay
~/lens/bin/keytap 36; sleep 1.2              # ⏎: Save to…, the name field holds "marktest", row 1 = New set
shot filesets-3-saveto
~/lens/bin/keytap 36; waitlog "mark: saved" 6   # ⏎: create it
sleep 0.8; shot filesets-3b-saved
~/lens/bin/keytap 36; sleep 0.6              # ⏎ on Saved = Done: closes
check "saved 2 to the new set marktest" 'new | grep "mark: saved" | tail -1 | grep -q "saved 2 to marktest: 2 new"'
check "set holds the two PNGs as absolute paths" 'has PRODUCT.png && has docs/SHOWCASE.png'
check "set holds nothing the filter hid" '! has PRODUCT.pdf && ! has Makefile'

# 3. reopen: type "Make", Tab marks it (and stops typing), Esc clears the filter; then a typed space must stay in the
#    filter ("pdf !review"), ⌃A marks the 2 shown rows (Makefile stays marked, hidden), ⏎ adds all 3 to marktest
sleep 1.5
open -a Terminal; sleep 0.8
L dev-run terminal-mark-files; waitlog "mark: [0-9]+ files on screen" 10
~/lens/bin/typekeys 'Make'; sleep 0.4
~/lens/bin/keytap 48; sleep 0.3              # Tab: mark Makefile
~/lens/bin/keytap 53; sleep 0.3              # Esc: clear the filter, marks stay
~/lens/bin/keytap 37 cmd; sleep 0.3
~/lens/bin/typekeys 'pdf !review'; sleep 0.6
shot filesets-4-reject
~/lens/bin/keytap 0 ctrl; sleep 0.4
check "typed space kept: 'pdf !review' shows 2 rows, ⌃A marks them + the hidden Makefile" 'new | grep "⌃A:" | tail -1 | grep -q "3 marked, 2 shown, 1 hidden"'
~/lens/bin/keytap 125; sleep 0.2             # ↓ leaves typing mode
~/lens/bin/keytap 36; sleep 1                # ⏎: Save to… (row 1 = a new "marktest 2"; row 2 = marktest, 3 new)
~/lens/bin/keytap 125; sleep 0.3             # ↓ to marktest
shot filesets-4b-existing
~/lens/bin/keytap 36; waitlog "mark: saved" 6
check "adding to an existing set from Save to… (3 new)" 'new | grep "mark: saved" | tail -1 | grep -q "saved 3 to marktest: 3 new"'
~/lens/bin/keytap 53; sleep 0.5              # Esc on Saved closes

# 3b. the same files again: Save to… shows "all already in it" and ⏎ there saves nothing
before=$(sets | grep -c '"path"')
open -a Terminal; sleep 0.8
L dev-run terminal-mark-files; waitlog "mark: [0-9]+ files on screen" 10
~/lens/bin/keytap 37 cmd; sleep 0.3; ~/lens/bin/typekeys '*.png'; sleep 0.4
~/lens/bin/keytap 0 ctrl; sleep 0.3; ~/lens/bin/keytap 125; sleep 0.2
n0=$(new | grep -c "mark: saved")
~/lens/bin/keytap 36; sleep 1; ~/lens/bin/keytap 125; sleep 0.3   # Save to… → ↓ marktest (has both PNGs)
~/lens/bin/keytap 36; sleep 1
shot filesets-4c-already
check "files already in the set are not added twice (nothing saved)" '[ "$(new | grep -c "mark: saved")" = "$n0" ] && [ "$(sets | grep -c "\"path\"")" = "$before" ]'
~/lens/bin/keytap 53; sleep 0.3; ~/lens/bin/keytap 53; sleep 0.3; ~/lens/bin/keytap 53; sleep 0.3
check "set now has Makefile, PRODUCT.pdf, docs/SHOWCASE.pdf" 'has Makefile && has PRODUCT.pdf && has docs/SHOWCASE.pdf'
check "AUDIT.pdf (rejected by !review), README.md and the docs folder stay out" '! has docs/review/AUDIT.pdf && ! has README.md && ! has docs'
L sets

# 4. the File Sets window (placed bottom-left so a Finder window stays reachable for the drag); a file disappears
~/lens/bin/mouse 20 700                       # the window opens beside the mouse: bottom-left, clear of Finder's right side
L sets open marktest; sleep 2
read wx wy ww wh <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=500 && $7>=280 {print $4,$5,$6,$7; exit}')"
echo "window $wx,$wy ${ww}x$wh"
check "File Sets window is open, compact" '[ -n "$wx" ] && [ "$ww" -le 900 ]'
shot filesets-5-window
rm $M/PRODUCT.pdf
waitlog "missing now: .*PRODUCT.pdf" 6
check "deleted file noticed as missing (not an error)" 'new | grep -q "missing now: $M/PRODUCT.pdf" && ! tail -5 $LOG | grep -q " ERROR "'
sleep 1; shot filesets-6-missing
check "set still remembers the missing file" 'has PRODUCT.pdf'

# 5. zip leaves the missing file out
z=$(L sets zip marktest --to ~/lens/marktest.zip | head -1)
check "zip written" '[ -f ~/lens/marktest.zip ]'
check "zip has the 4 present files, not the missing one" '[ "$(unzip -Z1 ~/lens/marktest.zip | sort | tr "\n" " ")" = "Makefile PRODUCT.png SHOWCASE.pdf SHOWCASE.png " ]'
check "zip reports the missing file left out" 'L sets zip marktest --to /tmp/x.zip | grep -q "left out: $M/PRODUCT.pdf"'

# 6. ⌘A then drag the rows into a Finder window: the files arrive as copies, originals untouched
open $DROP; sleep 2
read fx fy fw fh <<< "$(~/lens/bin/wins Finder | awk -F'\t' '$3==0 && $6>=300 {print $4,$5,$6,$7; exit}')"
echo "finder $fx,$fy ${fw}x$fh"
L sets open marktest; sleep 1.5
read wx wy ww wh <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=500 && $7>=280 {print $4,$5,$6,$7; exit}')"
echo "window $wx,$wy ${ww}x$wh"
rx=$((wx + 180 + 120)); ry=$((wy + 34 + 30 + 10 + 28 + 14))     # sidebar + 1st row (under the header and column titles)
~/lens/bin/click $rx $ry; sleep 0.3
~/lens/bin/keytap 0 cmd; sleep 0.4           # ⌘A
shot filesets-7-selected
~/lens/bin/drag $rx $ry $((fx + fw - 120)) $((fy + 140)); sleep 2.5   # Finder's part the window does not cover
shot filesets-8-dropped
ls -la $DROP
check "dragged files landed in Finder's folder" '[ -f $DROP/Makefile ] && [ -f $DROP/PRODUCT.png ]'
check "the missing file was not dragged" '[ ! -e $DROP/PRODUCT.pdf ]'
check "originals are still in place (copied, not moved)" '[ -f $M/Makefile ] && [ -f $M/PRODUCT.png ] && [ -f $M/docs/SHOWCASE.png ]'
check "drag logged from the window" 'new | grep -q "sets: drag out: 4 file"'

# 6b. the set in the palette over Finder (what Attach a file set… shows over a mail): drag one row into the folder
rm -f $DROP/*; sleep 0.5
open $DROP; sleep 1.5
L sets attach marktest; waitlog "sets: palette: marktest" 6
read px py pw ph <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=260 && $6<=480 && $7>=150 {print $4,$5,$6,$7; exit}')"   # compact set view (F1)
echo "palette $px,$py ${pw}x$ph"
shot filesets-10-palette
check "set opens in the palette, not a window (${pw}x${ph})" '[ -n "$px" ] && [ "$pw" -le 700 ]'
# drop on the folder's empty content area, right of Finder's sidebar (the palette sits beside Finder since F1)
~/lens/bin/drag $((px + 120)) $((py + 140)) $((fx + 300)) $((fy + 100)); sleep 2.5   # high in the Finder window: the File Sets window covers its lower left
shot filesets-11-palette-drop
ls -la $DROP
check "a palette row dragged into Finder (one real file copied)" '[ "$(ls $DROP | wc -l | tr -d " ")" = 1 ]'
check "palette drag logged" 'new | grep -q "drag out: 1 file(s) from marktest (palette)"'

# 6c. a zoomed, full-screen saved frame must not come back: the window opens small beside the mouse
osascript -e 'tell application "Finder" to activate' 2>/dev/null; L sets open marktest >/dev/null; sleep 1
pkill -x Lens; sleep 0.5
defaults write dev.danielbaker.lens "NSWindow Frame LensFileSets" "0 0 1020 760 0 0 1024 768"
relaunch; sleep 0.5
~/lens/bin/mouse 300 300
L sets open marktest; sleep 2
read wx wy ww wh <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=400 && $7>=250 {print $4,$5,$6,$7; exit}')"
echo "window after a zoomed frame: $wx,$wy ${ww}x$wh"
check "File Sets window opens compact (≤ 900 × 700), not full screen" '[ -n "$ww" ] && [ "$ww" -le 900 ] && [ "$wh" -le 700 ]'
shot filesets-12-compact

# 7. ⌫ removes from the set only; the file stays (one click selects one row, even with the window inactive)
~/lens/bin/keytap 53; sleep 0.3
L sets open marktest; sleep 1
read wx wy ww wh <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6>=400 && $7>=250 {print $4,$5,$6,$7; exit}')"
rx=$((wx + 180 + 120)); ry=$((wy + 34 + 30 + 10 + 28 + 14))
~/lens/bin/click $rx $ry; sleep 0.5
~/lens/bin/keytap 51; sleep 0.6              # ⌫
check "⌫ removed one file from the set" 'new | grep -q "sets: removed 1 from marktest (files untouched)"'
check "the removed file is still on disk" '[ -f $M/Makefile ]'
shot filesets-9-removed

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
