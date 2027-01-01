# gp-g2: a second email polishes at once while another polish runs; unseen result shown only with no draft or the same text, else the new text loads, polishes,
# the old result keeps its dot, notice "Your last result is in the history (⌘H)". Stub delay 12 s so a run outlives the window.
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x -t jpg ~/lens/runs/gp-g2-$1.jpg; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
H=/tmp/gp-gh2.json; R=/tmp/gp-gr2; rm -rf $H $R
export LENS_GRAMMAR_AGENT=stub LENS_GRAMMAR_HISTORY=$H LENS_GRAMMAR_RESULTS=$R LENS_GRAMMAR_STUB_DELAY=22 LENS_OWNER_NAME="Daniel Baker"
defaults delete dev.danielbaker.lens grammarEngineV2 2>/dev/null
relaunch; reset_desktop; serve
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
nstart() { new | grep -c "grammar: started"; }
nend() { new | grep -c "grammar: polished in"; }
open_grammar() { ~/lens/bin/keytap 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.5; }
wait_end() { for i in $(seq 1 ${2:-30}); do [ "$(nend)" -ge "$1" ] && return 0; sleep 1; done; return 1; }
close_palette() { key 53; key 53; key 53; }
unseen() { python3 -I -c "
import json; e=json.load(open('$H'))['entries']
print(sum(1 for x in e if x.get('unseen')))" 2>/dev/null; }

# 1. same text: unseen result for the Outlook draft; opening again over the same draft shows that result
owa new; focusbody; open_grammar; snap 1-running
check "1 draft polish started (delay 22 s)" '[ "$(nstart)" = 1 ]'
close_palette; sleep 1
wait_end 1 40; sleep 1
check "1 the run ended while the window was closed: one unseen result" '[ "$(unseen)" = 1 ]'
open_grammar; sleep 1; snap 2-same-text
check "1 same draft text: the unseen result is shown (no second start)" '[ "$(nstart)" = 1 ] && new | grep -q "opened: showing the unseen result"'
check "1 …and it is seen now" '[ "$(unseen)" = 0 ]'
close_palette

# 2. different text: Finder clipboard polish ends unseen; then the Outlook draft (other text) loads and polishes at once
reset_desktop; osascript -e 'tell application "Finder" to make new Finder window' -e 'tell application "Finder" to activate'; sleep 1
printf 'teh other text recieve' | pbcopy
open_grammar; key 0 cmd; key 36 cmd; sleep 0.5
check "2 Finder clipboard polish started" '[ "$(nstart)" = 2 ]'
close_palette; wait_end 2 40; sleep 1
check "2 unseen result from the clipboard text" '[ "$(unseen)" = 1 ]'
owa new; focusbody; open_grammar; sleep 1.5; snap 3-draft-over-unseen
check "2 new draft text beats the unseen result: polish started at once" '[ "$(nstart)" = 3 ]'
check "2 …the old result keeps its dot" '[ "$(unseen)" = 1 ]'
check "2 …log says the new text was loaded" 'new | grep -q "new Outlook Web text loaded, the unseen result stays in the history"'
key 4 cmd; sleep 1; snap 4-history-rail
close_palette

# 3. a second email while another polish RUNS: its text loads and polishes at once, both finish under their own text
wait_end 3 40; sleep 1
reset_desktop; osascript -e 'tell application "Finder" to make new Finder window' -e 'tell application "Finder" to activate'; sleep 1
for i in 1 2 3; do [ "$(unseen)" = 0 ] && break; open_grammar; sleep 0.8; close_palette; sleep 0.5; done   # no draft text: each open shows the newest unseen result and marks it seen
check "3 every unseen result is seen" '[ "$(unseen)" = 0 ]'
printf 'teh running text' | pbcopy
open_grammar; key 45 cmd; sleep 0.3; key 9 cmd; sleep 0.3; key 36 cmd; sleep 0.8   # ⌘N, ⌘V, ⌘⏎
check "3 Finder polish started" '[ "$(nstart)" = 4 ]'
close_palette; sleep 0.5
owa new; focusbody; N=$(nstart); open_grammar; sleep 1.5; snap 5-two-runs
check "3 the second email starts at once, next to the first" '[ "$(nstart)" = $((N+1)) ] && new | grep -q "2 run(s) going"'
close_palette; wait_end 5 50; sleep 1
check "3 both ended, each result under its own text" '[ "$(nend)" = 5 ] && python3 -I -c "
import json,sys; e=json.load(open(\"$H\"))[\"entries\"]
sys.exit(0 if not any(x.get(\"isRunning\") for x in e) and [x[\"polished\"] for x in e if x[\"original\"].strip()==\"teh running text\"]==[\"the running text\"] else 1)"'
osascript -e 'tell application "Google Chrome" to quit' 2>/dev/null
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
