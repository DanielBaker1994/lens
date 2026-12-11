# results: no timed messages (UI audit F11 / F15). Background work closes the palette at once (no "Started…" panel),
# the job is titled by its payload, the pip shows a glyph (↑✓) and clears when Activity opens; palette work ends in a
# step that stays (⏎ Done, Esc back). Needs the ssh alias `selftest`. Usage: Tests/vm/lens-vm run results 150
. ~/lens/bin/g.sh; . ~/lens/bin/term.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
export LENS_SETS=~/lens/sets-results.json; rm -f $LENS_SETS
rm -f ~/Library/Application\ Support/lens/activity.json
relaunch ~/lens/audit.toml
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
term_setup

# 1. SCP local → remote → mark 2 → ⏎ → the line: Server selftest, Remote path (dev-choose fills the part + ⏎): closes at once
L dev-run terminal-scp-up; sleep 1.5
~/lens/bin/keytap 125; sleep 0.2; ~/lens/bin/keytap 49; sleep 0.2; ~/lens/bin/keytap 49; sleep 0.3   # Makefile, PRODUCT.pdf
~/lens/bin/keytap 36; sleep 1.5
L dev-choose selftest; sleep 1.2
L dev-choose /tmp/lens-results; sleep 0.6
shot results-1-closed
check "no Started… panel: the palette closed at once" 'new | grep -q "sent to the background, palette closed"'
check "job named by its payload" 'L jobs | grep -q "Upload marktest (2 files) → selftest:/tmp/lens-results"'
sleep 4

# 2. the pip over Outlook Web says ↑✓ (Sent), not a bare green dot
serve; owa reply; focusbody; sleep 6
shot results-2-pip
check "the job is from Terminal (the palette's app name)" 'L jobs --json | grep -A3 "\"appName\"" | grep -q "Terminal"'
check "pip shown with its glyph" '~/lens/bin/wins Lens | grep -q .'
L activity; sleep 1.5
shot results-3-activity
check "Activity opened: nothing unseen (pip clears)" '! L jobs --json | grep -q "\"seen\" : false"'
~/lens/bin/keytap 53; sleep 0.5

# 3. Copy in a set's view: a step that stays, Esc back to the set
printf '{"sets":[{"name":"results","created":"2026-12-08T15:45:09Z","updated":"2026-12-08T15:45:09Z","items":[{"added":"2026-12-08T15:45:09Z","isFolder":false,"path":"%s/lens/marktest/Makefile"},{"added":"2026-12-08T15:45:09Z","isFolder":false,"path":"%s/lens/marktest/README.md"}]}]}' $HOME $HOME > $LENS_SETS
focusbody; L dev-run email-file-set; sleep 1.5; L dev-choose results; sleep 1.2
~/lens/bin/keytap 0 cmd; sleep 0.2; ~/lens/bin/keytap 36; sleep 3
shot results-4-copied
check "the copy ends in a step that stays" 'new | grep -q "result step (stays): Copied 2 files"'
check "still on screen after 3 s" '~/lens/bin/wins Lens | grep -q .'
~/lens/bin/keytap 53; sleep 0.6
shot results-5-back
~/lens/bin/keytap 53; sleep 0.3; ~/lens/bin/keytap 53
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
