# esc: one Esc rule (UI audit F2/F3). Drawer → Tab → palette shows "Review › Actions" and Esc goes back to the drawer;
# a Haiku preview left with Esc goes back one step and its result waits in Activity as ready.
# Usage: Tests/vm/lens-vm run esc 120
. ~/lens/bin/g.sh
relaunch; serve; owa reply; focusbody
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
lens_pill() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=30 && $6<=100 && $7>=28 && $7<=56 {print $4,$5,$6,$7; exit}'; }
lens_drawer() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=340 && $6<=430 && $7>=140 {print $4,$5,$6,$7; exit}'; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }

# 1. orb → drawer → Tab → palette; Esc → the drawer again
~/lens/bin/mouse 600 700
for i in $(seq 1 15); do sleep 1; read bx by bw bh <<< "$(lens_pill)"; [ -n "$bw" ] && [ "$bw" -ge 48 ] && break; done   # the orb has counted
sleep 1
focusbody; ~/lens/bin/click $((bx + bw / 2)) $((by + bh / 2)); sleep 1.5
check "review drawer opens" '[ -n "$(lens_drawer)" ]'
~/lens/bin/keytap 48; sleep 1.5               # Tab: the Actions palette
check "Tab opens the palette from the drawer" '[ -n "$(lens_palette)" ]'
shot esc-1-review-actions
~/lens/bin/keytap 53; sleep 1.5               # Esc: back to the drawer, not closed
check "Esc on the palette goes back to the drawer" 'new | grep -q "nav: Esc: back to the Review Drawer" && [ -n "$(lens_drawer)" ] && [ -z "$(lens_palette)" ]'
shot esc-2-back-to-drawer
~/lens/bin/keytap 53; sleep 1                 # Esc: drawer closes

# 2. Polish or rewrite… → ⏎ (polish) → preview → Esc: back to the note step, the result is ready in Activity
focusbody
L dev-run fix-writing-email; sleep 1.5
~/lens/bin/keytap 36                          # ⏎ on the empty note: polish
for i in $(seq 1 30); do sleep 1; [ -n "$(lens_palette)" ] && new | grep -q "mdgen\|polish\|run:" && break; done
sleep 4
shot esc-3-preview
~/lens/bin/keytap 53; sleep 1.2               # Esc: back one step
check "preview left with Esc → ready in Activity" 'new | grep -q "preview left with Esc: ready in Activity"'
check "Lens jobs lists the ready result" 'L jobs | grep -qi "ready"'
shot esc-4-back-to-note
~/lens/bin/keytap 53; sleep 0.6

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
