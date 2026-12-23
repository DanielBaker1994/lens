# grammar-layout: the row above a Grammar result at the 800 pt window: copy buttons never truncate; Show original ⌘D sits at the right end
# of the line under the result. States: 3 buttons + Rewritten, 3 buttons + "12 changes", one Copy, history rail open (⌘H), thread chip,
# "Copied ✓", long origin, notice. Offline (stub agents). Screenshots: ~/lens/runs/grammar-layout-*.png.  Usage: Tests/vm/lens-vm run grammar-layout 240
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs; fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/grammar-layout-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
H=/tmp/lens-gl-history.json; R=/tmp/lens-gl-results; rm -rf $H $R
export LENS_GRAMMAR_HISTORY=$H LENS_GRAMMAR_RESULTS=$R LENS_GRAMMAR_AGENT=stub-md LENS_OWNER_NAME="Daniel Baker"
install_stubs
defaults delete dev.danielbaker.lens grammarEngineV2 2>/dev/null
relaunch; reset_desktop; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
npolished() { new | grep -c "grammar: polished in"; }
open_grammar() { ~/lens/bin/keytap 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.2; }
polish() { key 0 cmd; key 36 cmd; local n=$1; for i in $(seq 1 25); do [ "$(npolished)" -ge "$n" ] && break; sleep 1; done; sleep 0.6; }
close_palette() { key 53; key 53; key 53; }
dc() { L dev-choose "$1" >/dev/null 2>&1; sleep 0.8; }

# 1. three buttons + Rewritten (prose became Markdown)
printf 'teh cat will recieve the mail' | pbcopy
open_grammar; polish 1; snap 1-three-rewritten
key 4 cmd; sleep 0.6; snap 2-three-rewritten-rail   # ⌘H
key 4 cmd; sleep 0.3
dc "copy:email"; snap 3-copied
key 2 cmd; sleep 0.6; snap 4-show-original          # ⌘D
key 2 cmd
dc "origin:From your Outlook draft, the quarterly planning thread with the whole operations team and the vendors"; snap 5-long-origin
dc "notice:Lens couldn't read your Outlook text: this is the clipboard. Paste your text (⌘V) if that is not it. Open the draft and put the cursor in the body first."; snap 6-notice
key 4 cmd; sleep 0.6; snap 7-notice-rail; key 4 cmd
close_palette

# 2. three buttons + "12 changes": Markdown in, Markdown out
T='- teh first point
- teh second point
- teh third recieve point
- teh fourth point
- teh fifth point
- teh sixth recieve point
- teh seventh point
- teh eighth point
- teh ninth recieve point
- teh tenth point
- teh eleventh point
- teh twelfth point and a longer closing line so that the share of changed words stays far below half of everything here'
printf '%s' "$T" | pbcopy
open_grammar; polish 2; snap 8-three-changes
key 4 cmd; sleep 0.6; snap 9-three-changes-rail; key 4 cmd
close_palette

# 3. one Copy
pkill -x Lens; sleep 0.5; export LENS_GRAMMAR_AGENT=stub; relaunch; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG)
printf 'teh cat will recieve the mail' | pbcopy
open_grammar; polish 1; snap 10-one-copy
key 4 cmd; sleep 0.6; snap 11-one-copy-rail; key 4 cmd
close_palette

# 4. thread chip (+ rail)
pkill -x Lens; sleep 0.5; relaunch; serve; START=$(wc -l < $LOG)
printf 'say yes to thursday, ask raj for the numbers teh' | pbcopy
owa thread; focusbody; sleep 1
open_grammar; polish 1; snap 12-thread
key 4 cmd; sleep 0.6; snap 13-thread-rail; key 4 cmd
close_palette
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
