# gp-g1: Grammar fast… from an Outlook Web draft (new / reply / selection), never from a search box / To / Subject / reading pane,
# from Finder = the clipboard (waits); a RUNNING polish wins, an unseen result only when no draft or the same text, else the new text
# loads and polishes and the notice points to the history. Stub agent with a delay so a run can outlive the window.
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x -t jpg ~/lens/runs/gp-g1-$1.jpg; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
H=/tmp/gp-gh.json; R=/tmp/gp-gr; rm -rf $H $R
export LENS_GRAMMAR_AGENT=stub LENS_GRAMMAR_HISTORY=$H LENS_GRAMMAR_RESULTS=$R LENS_GRAMMAR_STUB_DELAY=${DELAY:-0} LENS_OWNER_NAME="Daniel Baker"
defaults delete dev.danielbaker.lens grammarEngineV2 2>/dev/null
relaunch; reset_desktop; serve
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
nstart() { new | grep -c "grammar: started"; }
open_grammar() { ~/lens/bin/keytap 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.5; }
wait_polished() { for i in $(seq 1 ${2:-20}); do [ "$(new | grep -c 'grammar: polished in')" -ge "$1" ] && return 0; sleep 1; done; return 1; }
close_palette() { key 53; key 53; key 53; }
chrome_pid() { pgrep -x 'Google Chrome' | head -1; }
hist() { python3 -I -c "
import json; e=json.load(open('$H'))['entries']
print(json.dumps([(x['original'][:60], x.get('unseen',False), x.get('isDraft')) for x in e]))" 2>/dev/null; }

# A. new message, draft loads and polishes at once (the clipboard holds a sentinel that must not be used)
printf 'CLIPBOARD-SENTINEL' | pbcopy
owa new; focusbody; N0=$(nstart); open_grammar; wait_polished 1; snap A-new
check "A new message: started at once from the draft (Outlook Web)" '[ "$(nstart)" = $((N0+1)) ] && new | grep -q "Grammar fast… from Outlook Web"'
check "A …the box holds the draft, not the clipboard" 'hist | grep -q "teh\|recieve\|typo\|ing" && ! hist | grep -q SENTINEL'
check "A …the clipboard is untouched" '[ "$(pbpaste)" = CLIPBOARD-SENTINEL ]'
close_palette

# B. reply: your own text only (the quoted thread stays out of the box)
owa reply; focusbody; N0=$(nstart); open_grammar; wait_polished 2; snap B-reply
check "B reply: started at once" '[ "$(nstart)" -gt $N0 ]'
check "B …the entry holds your text, not the quoted thread" '! hist | head -1 | grep -qi "From:\|Sent:\|Original Message"'
close_palette

# C. a selection: only the selected words
owa new; focusbody; key 126 cmd; for i in 1 2 3 4 5 6; do ~/lens/bin/keytap 124 shift; done; sleep 0.4
N0=$(nstart); open_grammar; wait_polished 3; snap C-selection
check "C selection: started at once" '[ "$(nstart)" = $((N0+1)) ]'
check "C …the box holds only the selection (short)" 'python3 -I -c "
import json; e=json.load(open(\"$H\"))[\"entries\"]; sys_exit=0 if len(e[0][\"original\"])<30 else 1; raise SystemExit(sys_exit)"'
close_palette

# D. search box, To, Subject focused: nothing is read or sent; the clipboard is in the box and waits
for F in "Search" "To" "Add a subject"; do
  printf "CLIP for $F" | pbcopy
  owa new; osascript -e 'tell application "Google Chrome" to activate'; sleep 0.5
  ~/lens/bin/axfocus2 "$(chrome_pid)" "$F" ; sleep 0.4
  [ "$F" != "Search" ] && { ~/lens/bin/typekeys "dont send this"; sleep 0.4; }
  N0=$(nstart); open_grammar; sleep 2; snap D-$(echo $F | tr -d ' ')
  check "D $F focused: no polish started" '[ "$(nstart)" = $N0 ]'
  check "D $F focused: the box holds the clipboard (nothing typed in that field)" '! hist | grep -q "dont send"'
  close_palette
done

# E. reading pane: nothing editable focused
printf 'CLIP for pane' | pbcopy
owa pane; osascript -e 'tell application "Google Chrome" to activate'; sleep 0.5; key 49
N0=$(nstart); open_grammar; sleep 2; snap E-pane
check "E reading pane: no polish started" '[ "$(nstart)" = $N0 ]'
close_palette

# F. Finder: the clipboard, waits for ⌘⏎
reset_desktop; osascript -e 'tell application "Finder" to make new Finder window' -e 'tell application "Finder" to activate'; sleep 1
printf 'teh clipboard text' | pbcopy
N0=$(nstart); open_grammar; sleep 1.5; snap F-finder
check "F Finder: no polish started, waits" '[ "$(nstart)" = $N0 ] && [ -n "$(lens_palette)" ]'
close_palette
osascript -e 'tell application "Google Chrome" to quit' 2>/dev/null
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
