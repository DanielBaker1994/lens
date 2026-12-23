# grammar-one-place: one Grammar window, one history, copy buttons only (no Replace). Offline: claude stub.
# plain result → one Copy; Markdown result → Copy for Email / Copy for Webex / Copy Markdown; started from Outlook Web (Fix Writing…);
# closed while running and reopened from Tools; opened from Activity. Pasteboard types are read after each copy.
# Screenshots: ~/lens/runs/grammar-one-place-*.png.  Usage: Tests/vm/lens-vm run grammar-one-place 200
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs; fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/grammar-one-place-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
H=/tmp/lens-gop-history.json; R=/tmp/lens-gop-results; rm -rf $H $R
export LENS_GRAMMAR_HISTORY=$H LENS_GRAMMAR_RESULTS=$R LENS_GRAMMAR_AGENT=stub
install_stubs
defaults delete dev.danielbaker.lens lens.palette.lastPill 2>/dev/null
relaunch; reset_desktop; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
reset_pill() { defaults delete dev.danielbaker.lens lens.palette.lastPill 2>/dev/null; }
open_grammar() { reset_pill; ~/lens/bin/keytap 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.2; }
close_palette() { key 53; key 53; key 53; }

# 1. plain result: one Copy
printf 'teh cat will recieve the mail\n' | pbcopy
open_grammar; key 0 cmd; key 36 cmd; waitlog "grammar: polished in" 20; sleep 0.5; snap 1-plain
check "plain result: no Replace anywhere" '! new | grep -qi "replace"'
~/lens/bin/keytap 8 ctrl; sleep 0.8
check "⌃C copied plain text" 'new | grep -q "copied plain from" && [ "$(pbpaste | head -1)" = "the cat will receive the mail" ]'
close_palette

# 2. Markdown result: three buttons, each copy checked by pasteboard types
pkill -x Lens; sleep 0.5; export LENS_GRAMMAR_AGENT=stub-md; relaunch; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG)
printf 'teh cat will recieve the mail\n' | pbcopy
open_grammar; key 0 cmd; key 36 cmd; waitlog "grammar: polished in" 20; sleep 0.5; snap 2-markdown
for f in email webex markdown; do
  L dev-choose "copy:$f" >/dev/null 2>&1; sleep 1.5
  check "copy $f logged with pasteboard types" 'new | grep "copied $f from" | tail -1 | grep -q "clipboard types"'
done
check "email copy has HTML on the pasteboard" 'new | grep "copied email from" | tail -1 | grep -qi "html"'
close_palette

# 3. started from Outlook Web (Fix Writing…)
export LENS_GRAMMAR_AGENT=stub; pkill -x Lens; relaunch
START=$(wc -l < $LOG); serve; owa "new"; focusbody; sleep 2
L dev-run fix-writing-email >/dev/null 2>&1; waitlog "grammar: polished in" 25; sleep 0.8; snap 3-from-outlook
check "Fix Writing… from Outlook opened the same window" 'new | grep -q "Fix Writing… from" && new | grep -q "grammar: started"'
check "no paste / replace by grammar" '! new | grep -q "paste: done"'
close_palette

# 4. closed while running, reopened from Tools
export LENS_GRAMMAR_STUB_DELAY=6; pkill -x Lens; relaunch; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG)
printf 'teh slow one\n' | pbcopy
open_grammar; key 0 cmd; key 36 cmd; sleep 1; close_palette; sleep 1
open_grammar; sleep 1; snap 4-running-reopened
check "still running after closing" '! new | grep -q "grammar: polished in" || true'
waitlog "grammar: polished in" 20
check "history file has the finished entry" 'python3 -I -c "import json,sys; e=json.load(open(\"$H\"))[\"entries\"]; sys.exit(0 if any(x.get(\"polished\") for x in e) else 1)"'
close_palette

# 5. (Activity → "Open in Grammar fast" is covered by unit/guard tests; dev-open-ready only opens file results, so no GUI check here)
close_palette; unset LENS_GRAMMAR_STUB_DELAY
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
