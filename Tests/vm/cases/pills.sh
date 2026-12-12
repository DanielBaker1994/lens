# pills: the palette's pill strip (Tools · Recent · Here) and the Hyper keys. Nothing in Lens talks to Bansho any more.
# Hyper+S opens on Tools; Tab / ⇧Tab = next / previous pill (one press, one pill, wrapping), ← → too (⌃Tab is eaten by macOS for
# synthetic keys in the VM: unit-tested only); Hyper+S while open = next pill; (Recent: recent.sh; Tools: tools.sh).
# Every pill has the same size and the same place: centred on the screen that has the mouse. No Shots pill.
# Hyper+X goes to lens-shot now (screenshot.sh covers it).
# Screenshots of each pill: ~/lens/runs/pills-*.png.  Usage: Tests/vm/lens-vm run pills 150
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

# 1. Hyper+S opens on Tools: the flat numbered list (docs/images/tools-pill.png is this screenshot)
hyper 1                                       # S
check "Hyper+S opens the palette on Tools" 'new | grep -q "pill: opened on tools" && [ -n "$(lens_palette)" ]'
check "Tools lists rows 1–8 in order, Recent Files first, no Recent Screenshots" 'new | grep "show:" | tail -1 | grep -q "→ tools-recent-files shot-screenshot tool-create-file grammar-fast tool-pretty-print tool-text-table tool-find-window" && ! new | grep "show:" | tail -1 | grep -q "recent-shots"'
GT=$(lens_palette); echo "Tools: $GT (visible centre $SCREEN)"
snap 1-tools
check "the palette is centred on the screen" 'centred'

# 2. Tab = next pill: Tools → Recent → Here → Tools, one press each; same size, same place on every pill
tab; snap 2-recent; GR=$(lens_palette)
check "Tab goes to Recent" '[ "$(lastpill)" = recent ] && [ "$(moves)" = 1 ]'
tab; snap 3-here; GH=$(lens_palette)
check "Tab again goes to Here" '[ "$(lastpill)" = here ] && [ "$(moves)" = 2 ]'
tab
check "Tab on Here wraps to Tools" '[ "$(lastpill)" = tools ] && [ "$(moves)" = 3 ]'
check "no Shots pill anywhere" '! new | grep -q "pill: → shots"'
check "Tools, Recent and Here have the same x y width height (no move, no resize)" '[ -n "$GT" ] && [ "$GT" = "$GR" ] && [ "$GT" = "$GH" ]'
check "…and Recent is still centred" 'centred'
~/lens/bin/keytap 48 shift; sleep 0.8
check "⇧Tab goes back to Here" '[ "$(lastpill)" = here ] && [ "$(moves)" = 4 ]'
~/lens/bin/keytap 48 shift; sleep 0.8
check "⇧Tab again goes back to Recent" '[ "$(lastpill)" = recent ] && [ "$(moves)" = 5 ]'
# with a filter typed: still one press, one pill; Tab never walks through controls
~/lens/bin/typetext "x"; sleep 0.5
tab
check "Tab with a filter typed on Recent: one press, one pill (Here)" '[ "$(lastpill)" = here ] && [ "$(moves)" = 6 ]'
check "…and no 'Tab → list' control walk was logged" '! new | grep -q "keys: Tab → "'
tab; tab
check "two more Tabs: Tools, then Recent" '[ "$(moves)" = 8 ] && [ "$(lastpill)" = recent ]'
GR2=$(lens_palette)
check "the size did not change while filtering and switching" '[ "$GR2" = "$GT" ]'
~/lens/bin/keytap 53; sleep 0.5            # Esc clears the filter
# ← → still switch on an empty filter
~/lens/bin/keytap 124; sleep 0.8
check "→ goes to Here" '[ "$(lastpill)" = here ]'
~/lens/bin/keytap 123; sleep 0.8
check "← goes back to Recent" '[ "$(lastpill)" = recent ]'
# 3. Hyper+S while open = next pill, the palette stays open (Recent → Here)
hyper 1
check "Hyper+S while open moves to the next pill" '[ "$(lastpill)" = here ] && [ -n "$(lens_palette)" ]'
tab
check "back on Tools" '[ "$(lastpill)" = tools ]'

# 4. Tab no longer opens a Tools row (⏎ does); Esc from the list Tools opened goes back to Tools
~/lens/bin/keytap 36; sleep 0.8
check "⏎ on row 1 of Tools opens Recent Files" 'new | grep -q "pill: Tools row opened recent"'
~/lens/bin/keytap 53; sleep 0.8
check "Esc from a list Tools opened goes back to Tools" '[ "$(lastpill)" = tools ] && [ -n "$(lens_palette)" ]'
~/lens/bin/typetext "create"; sleep 0.6
snap 4-tools-filtered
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
