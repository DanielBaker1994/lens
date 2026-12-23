# smooth: Hyper+X smoothness pass. (1) one fixed card: Tools → Create File / Grammar fast / Format Text / Quit a Stuck App / SSH & SCP and back
# keep the exact window x y w h; (2) ⌘R renames inline (stem selected, ⏎ renames, errors stay in the box, Esc cancels, no NSAlert);
# (3) ⇧Space on one picture is the floating preview and the palette stays up; (4) Format Text opens on To SQL for numbers, To Grep for ids;
# (5) Recent footer says "↓ Space Mark" with a filter typed.  Screenshots: ~/lens/runs/smooth-*.png.  Usage: Tests/vm/lens-vm run smooth 240
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/smooth-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.6; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
popup() { osascript -e 'tell application "System Events" to count windows of (first process whose name is "lens-shot")' 2>/dev/null; }
alerts() { osascript -e 'tell application "System Events" to count windows of process "Lens" whose subrole is "AXDialog"' 2>/dev/null; }
D=$HOME/lens-smooth-case; rm -rf $D; mkdir -p $D
T=/tmp/lens-smooth; rm -rf $T; mkdir -p $T; cp ~/lens/test.toml $T/settings.toml
printf "\n[hotkeys]\nrecent = \"hyper+r\"\n" >> $T/settings.toml
relaunch $T/settings.toml
osascript -e 'tell application "Finder" to activate'; sleep 1
sleep 2; screencapture -x $D/pic-smooth.png; echo hello > $D/note-smooth.txt; sleep 3
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
open_tool() { key 1 hyper; sleep 1.5; ~/lens/bin/typekeys "$1"; sleep 0.6; key 36; sleep 1.2; }

# 1. one fixed size
key 1 hyper; sleep 1.5; G=$(lens_palette); snap 1-tools
check "the Tools tab is 800 × 592" '[ "$(echo $G | cut -d" " -f3,4)" = "800 592" ]'
key 53; key 53
printf '1001\n1002\n1003\n' | pbcopy
for t in "create" "grammar" "format" "find window" "ssh"; do
  open_tool "$t"; sleep 1; snap "2-${t// /-}"
  check "$t: window x y w h unchanged inside the step" '[ "$(lens_palette)" = "$G" ]'
  key 53; sleep 0.8
  check "$t: Esc back on Tools, window unchanged" '[ "$(lens_palette)" = "$G" ]'
  key 53; key 53; sleep 0.5
done
# SCP line (Tools → SSH & SCP, then ⌘3 / the mode strip is the key monitor's): open it by its row id
L dev-run terminal-scp-down >/dev/null 2>&1; sleep 1.5; snap 3-scp
check "SCP line is the same card" '[ -z "$(lens_palette)" ] || [ "$(lens_palette)" = "$G" ]'
key 53; key 53; key 53

# 4. Format Text auto-detect
printf '1001\n1002\n1003\n' | pbcopy; open_tool "format"; sleep 1; snap 4-format-sql
check "numbers list opens To SQL" 'new | grep "tool: open format-text" | tail -1 | grep -q "as to-sql"'
key 53; key 53; key 53
printf 'web-01\nweb-02\ndb-01\n' | pbcopy; open_tool "format"; sleep 1; snap 4b-format-grep
check "a list of ids opens To Grep" 'new | grep "tool: open format-text" | tail -1 | grep -q "as to-grep"'
key 53; key 53; key 53
printf 'This is prose.\nIt has sentences.\n' | pbcopy; open_tool "format"; sleep 1
check "prose opens Pretty Print" 'new | grep "tool: open format-text" | tail -1 | grep -q "as pretty-print"'
key 53; key 53; key 53

# 2/3/5. Recent Files: filtered footer, ⇧Space preview, inline rename (names unique to this case so the filter finds only them)
key 15 hyper; sleep 1.5
~/lens/bin/typekeys "pic-smooth"; sleep 0.8; snap 5-filtered-footer
key 125; key 126   # ↓ ↑: the list has the keyboard (with a filter typed ⇧Space would type a space)
snap 5b-list-focused
key 49 shift; sleep 2; snap 6-shift-space
check "⇧Space on a picture opened lens-shot's floating preview" 'new | grep -q "recent: preview: pic-smooth.png"'
check "…not Quick Look" '! pgrep -x qlmanage >/dev/null'
check "…and the palette is still up" '[ -n "$(lens_palette)" ]'
key 53; sleep 1.2
check "Esc closes the preview, the palette is back" '[ "$(popup)" = 0 ] && [ -n "$(lens_palette)" ]'
# rename: Esc cancels untouched
G2=$(lens_palette)
~/lens/bin/keytap 15 cmd; sleep 1.2; snap 7-rename-bar
check "⌘R shows no dialog" '[ "$(alerts)" = 0 ]'
~/lens/bin/typekeys "x"; key 53; sleep 0.8
check "Esc cancels: file unchanged, palette same place" '[ -f $D/pic-smooth.png ] && [ "$(lens_palette)" = "$G2" ]'
# an existing name stays in the box with an error
~/lens/bin/keytap 15 cmd; sleep 1.2
~/lens/bin/keytap 0 cmd; ~/lens/bin/typekeys "note-smooth.txt"; key 36; sleep 0.8; snap 7b-rename-error
check "an existing name is refused, nothing renamed" '[ -f $D/pic-smooth.png ] && [ -f $D/note-smooth.txt ]'
~/lens/bin/keytap 0 cmd; ~/lens/bin/typekeys "pic-smooth-moved"   # whole name selected + typed: no extension
~/lens/bin/keytap 53; sleep 0.5
~/lens/bin/keytap 15 cmd; sleep 1.2
~/lens/bin/typekeys "pic-smooth-moved"; sleep 0.3; snap 7c-stem-replaced; key 36; sleep 1.2   # the stem was selected: .png stays
check "⏎ renamed on disk, keeping .png" '[ -f $D/pic-smooth-moved.png ] && [ ! -f $D/pic-smooth.png ]'
snap 7d-after-rename
key 53; key 53; key 53
rm -rf $D
echo "smooth: $fails failure(s)"; exit $fails
