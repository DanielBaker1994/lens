# pills: the palette's three tabs (Tools · Recent Files · Recent Screenshots) and the Hyper keys.
# Hyper+S opens on Tools; Tab / ⇧Tab = next / previous tab (one press, one tab, wrapping), ← → too (⌃Tab is eaten by macOS for
# synthetic keys in the VM: unit-tested only); Hyper+S while open = next tab; (Recent Files: recent.sh; Recent Screenshots: shots.sh; Tools: tools.sh).
# Every tab has the same size and the same place: centred on the screen that has the mouse.
# Hyper+X goes to lens-shot now (screenshot.sh covers it).
# Screenshots of each tab: ~/lens/runs/pills-*.png.  Usage: Tests/vm/lens-vm run pills 150
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
snap() { screencapture -x ~/lens/runs/pills-$1.png; }
hyper() { ~/lens/bin/keytap "$1" hyper; sleep 1; }
tab() { ~/lens/bin/keytap 48 "$@"; sleep 0.8; }
relaunch; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }
since() { tail -n +$((START+1)) $LOG | grep -c "$1"; }
moves() { new | grep -c "pill: →"; }
lastpill() { new | grep "pill: →" | tail -1 | sed 's/.*→ //'; }
# the centre of the screen's visibleFrame (menu bar and Dock left out), in top-left coordinates like `wins`
SCREEN=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); var f=$.NSScreen.mainScreen.frame, v=$.NSScreen.mainScreen.visibleFrame; [v.origin.x+v.size.width/2, f.size.height-(v.origin.y+v.size.height/2)].join(" ")')
centred() { local g; g=$(lens_palette); [ -n "$g" ] || return 1
  echo "$g $SCREEN" | awk '{dx=$1+$3/2-$5; dy=$2+$4/2-$6; if (dx<0) dx=-dx; if (dy<0) dy=-dy; exit !(dx<=3 && dy<=3)}'; }

# 1. Hyper+S opens on Tools: rows 1–5 (Create File, Grammar fast…, SSH & SCP, Format Text, Find Window; Pane Shot only under IN TERMINAL; no Recent Files, no Screenshot, no Screenshot Recents)
hyper 1                                       # S
check "Hyper+S opens the palette on Tools" 'new | grep -q "pill: opened on tools" && [ -n "$(lens_palette)" ]'
check "Tools lists Create File, Grammar fast…, SSH & SCP, Format Text, Find Window in order, never Pane Shot, no Recent / Screenshot rows" 'new | grep "show:" | tail -1 | grep -qE "→ tool-create-file grammar-fast tool-ssh-scp tool-format-text tool-find-window( |$)" && ! new | grep "show:" | tail -1 | grep -qE "recent|shot-screenshot|shot-pane-shot"'
GT=$(lens_palette); echo "Tools: $GT (visible centre $SCREEN)"
snap 1-tools
check "the palette is centred on the screen" 'centred'

# 2. Tab = next tab through all three, one press each, wrapping; same size, same place on every tab
tab; snap 2-recent-files; GR=$(lens_palette)
check "Tab goes to Recent Files" '[ "$(lastpill)" = recent ] && [ "$(moves)" = 1 ]'
tab; snap 3-recent-screenshots; GS=$(lens_palette)
check "Tab goes to Recent Screenshots" '[ "$(lastpill)" = screenshots ] && [ "$(moves)" = 2 ]'
tab
check "Tab on Recent Screenshots wraps to Tools (three tabs: no SSH, no Here)" '[ "$(lastpill)" = tools ] && [ "$(moves)" = 3 ]'
check "all three tabs have the same x y width height (no move, no resize)" '[ -n "$GT" ] && [ "$GT" = "$GR" ] && [ "$GT" = "$GS" ]'
check "…and the palette is still centred" 'centred'
~/lens/bin/keytap 48 shift; sleep 0.8
check "⇧Tab goes back to Recent Screenshots" '[ "$(lastpill)" = screenshots ] && [ "$(moves)" = 4 ]'
~/lens/bin/keytap 48 shift; sleep 0.8
check "⇧Tab again goes back to Recent Files" '[ "$(lastpill)" = recent ] && [ "$(moves)" = 5 ]'
~/lens/bin/keytap 48 shift; sleep 0.8
check "⇧Tab again goes back to Tools" '[ "$(lastpill)" = tools ] && [ "$(moves)" = 6 ]'
# Tools is numbered and filterable; SSH & SCP is row 3 and found by "scp" (typed with real key codes)
~/lens/bin/typekeys "scp"; sleep 0.6
snap 6-tools-scp-filtered
check "typing scp on Tools filters to SSH & SCP (no resize)" '[ "$(lens_palette)" = "$GT" ]'
~/lens/bin/keytap 53; sleep 0.5            # Esc clears the filter
# with a filter typed: still one press, one tab; Tab never walks through controls
~/lens/bin/typekeys "x"; sleep 0.5
tab
check "Tab with a filter typed on Tools: one press, one tab (Recent Files)" '[ "$(lastpill)" = recent ] && [ "$(moves)" = 7 ]'
check "…and no 'Tab → list' control walk was logged" '! new | grep -q "keys: Tab → "'
# ← → still switch on an empty filter
~/lens/bin/keytap 123; sleep 0.8
check "← goes back to Tools (which kept its filter)" '[ "$(lastpill)" = tools ]'
~/lens/bin/keytap 53; sleep 0.5            # Esc clears that filter: → needs an empty one
~/lens/bin/keytap 124; sleep 0.8
check "→ goes to Recent Files" '[ "$(lastpill)" = recent ]'
~/lens/bin/keytap 124; sleep 0.8
check "→ again goes to Recent Screenshots" '[ "$(lastpill)" = screenshots ]'
# 3. Hyper+S while open = next tab, the palette stays open (Recent Screenshots → Tools → Recent Files → Recent Screenshots)
hyper 1
check "Hyper+S while open moves to the next tab (wraps to Tools)" '[ "$(lastpill)" = tools ] && [ -n "$(lens_palette)" ]'
hyper 1
check "…and again: Recent Files" '[ "$(lastpill)" = recent ] && [ -n "$(lens_palette)" ]'
hyper 1
check "…and again: Recent Screenshots" '[ "$(lastpill)" = screenshots ] && [ -n "$(lens_palette)" ]'
tab
check "back on Tools after one more Tab (from Recent Screenshots)" '[ "$(lastpill)" = tools ]'
# Hyper+Space opens on Tools too (no Here tab) and closes when pressed on Tools; Hyper+Space from another tab goes to Tools
hyper 49
check "Hyper+Space on Tools closes the palette" '[ -z "$(lens_palette)" ]'
hyper 49
check "Hyper+Space opens on Tools" 'new | grep "pill: opened on" | tail -1 | grep -q "opened on tools" && [ -n "$(lens_palette)" ]'
tab
hyper 49
check "Hyper+Space from Recent Files goes to Tools (palette stays open)" '[ "$(lastpill)" = tools ] && [ -n "$(lens_palette)" ]'

# 4. a filter on Tools; ⌘1 mid-filter runs row 1 of the filtered list (Create File)
~/lens/bin/typekeys "create"; sleep 0.6
snap 7-tools-filtered
check "a filter on Tools does not resize the window" '[ "$(lens_palette)" = "$GT" ]'
~/lens/bin/keytap 18 cmd; sleep 0.8
check "⌘1 mid-filter runs row 1 of the filtered list (Create File)" 'new | grep -q "tool: open create-file"'
~/lens/bin/keytap 53; sleep 0.5; ~/lens/bin/keytap 53; sleep 0.5
# 5. Esc clears a typed filter first, then closes
[ -z "$(lens_palette)" ] || { ~/lens/bin/keytap 53; sleep 1; }
check "the palette closed" '[ -z "$(lens_palette)" ]'
# 6. an old [hotkeys] shots line must not matter; Hyper+X goes to lens-shot
hyper 7                                       # X
check "Hyper+X goes to lens-shot" 'new | grep -qE "shot: screenshot: (ok|no answer)"'
~/lens/bin/keytap 53; sleep 0.5
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
