# grammar-fast: Tools row 2 "Grammar fast…" in the one 800 × 592 card, offline (LENS_GRAMMAR_AGENT=stub fixes "teh" / "recieve").
# ⌘⏎ polishes IN the window and leaves the clipboard alone; the result is kept in the history file; ⌃C copies it; ⌘P shows the
# prompt Markdown and Esc / ⌘P go back; ⌘1–⌘3 pick the engine; ⌘H the history rail; ⌘N a fresh box.
# Screenshots: ~/lens/runs/grammar-fast-*.png.  Usage: Tests/vm/lens-vm run grammar-fast 150
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/grammar-fast-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
H=/tmp/lens-grammar-history-test.json; rm -f $H
export LENS_GRAMMAR_AGENT=stub LENS_GRAMMAR_HISTORY=$H
defaults delete dev.danielbaker.lens grammarFastEngine 2>/dev/null
relaunch; reset_desktop; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }
open_grammar() { ~/lens/bin/keytap 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.2; }
npolished() { new | grep -c "grammar: polished in"; }
wait_polished() { for i in $(seq 1 ${2:-20}); do [ "$(npolished)" -ge "$1" ] && return 0; sleep 1; done; echo "no polish #$1"; return 1; }
close_palette() { key 53; key 53; key 53; }

# 1. open: the clipboard text is in the box, Haiku is the engine, nothing is polished yet
printf 'teh cat will recieve the mail\nsecond line\n' | pbcopy
open_grammar; snap 1-input
check "the row opens the step" 'new | grep -q "show:" && [ -n "$(lens_palette)" ]'
check "same card size as the list tabs (800 wide)" '[ "$(lens_palette | cut -d" " -f3)" = 800 ]'

# 2. ⌘2 / ⌘3 / ⌘1 pick the engine (remembered), ⌘3 is Apple FM (dimmed in the VM, but selectable: the stub answers)
key 19 cmd; check "⌘2 picks Sonnet" 'new | grep -q "grammar: engine: Sonnet"'
key 20 cmd; check "⌘3 picks Apple FM" 'new | grep -q "grammar: engine: Apple FM"'
check "the engine is remembered in UserDefaults" '[ "$(defaults read dev.danielbaker.lens grammarFastEngine)" = appleFM ]'
key 18 cmd; check "⌘1 picks Haiku" 'new | grep -q "grammar: engine: Haiku"'

# 3. ⌘P: the prompt Markdown (Haiku → CLAUDE.md), ⌘P again and Esc return to the text
key 35 cmd; sleep 0.5; snap 4-prompt
check "⌘P shows the prompt" 'new | grep -q "grammar: prompt: shown (Haiku)"'
key 35 cmd; check "⌘P again hides it" 'new | grep -q "grammar: prompt: hidden (Haiku)"'
key 35 cmd; key 53; check "Esc in the prompt view goes back to the text, not out of the panel" 'new | grep -q "prompt: hidden (Esc)" && [ -n "$(lens_palette)" ]'
key 20 cmd; key 35 cmd; check "Apple FM's prompt view opens too" 'new | grep -q "prompt: shown (Apple FM)"'; snap 4b-prompt-applefm
key 35 cmd; key 18 cmd

# 4. ⌘⏎: polishes in the window, the clipboard is NOT touched, the result lands in the history file
printf 'teh cat will recieve the mail\nsecond line\n' | pbcopy
key 0 cmd   # ⌘A in the box
key 36 cmd; sleep 0.1; snap 2b-busy
wait_polished 1
snap 3-output
check "⌘⏎ started a polish with Haiku" 'new | grep -q "grammar: started (Haiku)"'
check "…it polished in the window" 'new | grep -q "grammar: polished in .*clipboard untouched"'
check "…and the palette is still open" '[ -n "$(lens_palette)" ]'
check "…the clipboard still holds the ORIGINAL text" '[ "$(pbpaste | head -1)" = "teh cat will recieve the mail" ]'
check "…the history file has the entry (engine, original, polished)" 'python3 -I -c "
import json,sys; e=json.load(open(\"$H\"))[\"entries\"]
sys.exit(0 if len(e)==1 and e[0][\"engine\"]==\"haiku\" and e[0][\"polished\"].startswith(\"the cat will receive\") and e[0][\"original\"].startswith(\"teh cat\") else 1)"'

# 5. ⌃C copies the polished text, even with the cursor in the input
~/lens/bin/keytap 8 ctrl; sleep 0.6; snap 3b-copied
check "⌃C copied the polished text" 'new | grep -q "grammar: copied the polished text" && [ "$(pbpaste | head -1)" = "the cat will receive the mail" ]'
printf 'something else\n' | pbcopy
~/lens/bin/keytap 8 cmd+shift; sleep 0.5
check "⌘⇧C copies it too" '[ "$(pbpaste | head -1)" = "the cat will receive the mail" ]'

# 6. ⌘H: the history rail; ⌘N: a fresh box; clicking the entry brings it back
key 4 cmd; sleep 0.5; snap 2-history
check "⌘H shows the rail with 1 entry" 'new | grep -q "grammar: history: shown (1 entries)"'
key 45 cmd; sleep 0.3
check "⌘N starts a new polish" 'new | grep -q "grammar: new polish"'
printf 'second polish with teh typo\n' | pbcopy; key 9 cmd; sleep 0.3; key 36 cmd; wait_polished 2; sleep 0.3
check "a second polish is a second history entry" 'python3 -I -c "
import json,sys; e=json.load(open(\"$H\"))[\"entries\"]; sys.exit(0 if len(e)==2 and e[0][\"original\"].startswith(\"second polish\") else 1)"'
snap 5-two-entries
close_palette
check "Esc closed the palette" '[ -z "$(lens_palette)" ]'
[ $fails = 0 ] && echo "ALL PASS" || { echo "$fails FAILED"; exit 1; }
