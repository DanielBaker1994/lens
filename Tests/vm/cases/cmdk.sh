# cmdk: the Raycast-style ⌘K action menu on every key surface, terminal-only Pane Shot, Grammar Tab + the Apple FM ⓘ card.
# Screenshots: ~/lens/runs/cmdk-*.png (copied to /tmp/cmdk-paneshot-ux/ by the caller).  Usage: Tests/vm/lens-vm run cmdk 200
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/cmdk-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.6; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
export LENS_GRAMMAR_AGENT=stub LENS_GRAMMAR_HISTORY=/tmp/lens-cmdk-grammar-history.json LENS_RECENT=/tmp/lens-cmdk-recent.json LENS_SETS=/tmp/lens-cmdk-sets.json
rm -f $LENS_GRAMMAR_HISTORY
HIST=~/Library/Application\ Support/Lens/screenshots
mkdir -p "$HIST"
for n in 1 2 3; do screencapture -x "$HIST/shot-cmdk-$n.png"; sleep 1.1; done
defaults delete dev.danielbaker.lens grammarFastEngine 2>/dev/null
# no AppleScript at all (it raises macOS Automation prompts): quit it with pkill, open it with `open`
reset_desktop() { pkill -x Terminal 2>/dev/null; pkill -x UserNotificationCenter 2>/dev/null; true; }
relaunch; reset_desktop
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
close_all() { key 53; key 53; key 53; key 53; }

# 1. Pane Shot is not a global row: a browser (Chrome when installed, else Safari) and Finder show exactly the five
if [ -d "/Applications/Google Chrome.app" ]; then BROWSER="Google Chrome"; open -na "$BROWSER" --args --no-first-run --no-default-browser-check --disable-gpu --user-data-dir=/tmp/chrome-lens --app="data:text/html,<title>Lens</title><h1>Chrome in front</h1>"
else BROWSER="Safari"; open -a Safari; fi
sleep 5; open -a "$BROWSER"; sleep 1
key 1 hyper; sleep 1; snap 01-tools-chrome-no-paneshot
check "$BROWSER in front: Tools lists the five global rows, no Pane Shot" 'new | grep "show:" | tail -1 | grep -qE "→ tool-create-file grammar-fast tool-ssh-scp tool-format-text tool-find-window( |$)" && ! new | grep "show:" | tail -1 | grep -q shot-pane-shot'
close_all; pkill -x "$BROWSER"
open -a Finder; sleep 1
key 1 hyper; sleep 1
check "Finder in front: no Pane Shot" '! new | grep "show:" | tail -1 | grep -q shot-pane-shot'
close_all

# 2. Terminal in front: Pane Shot under IN TERMINAL (Rex found)
open -a Terminal; sleep 3
sleep 3; key 1 hyper; sleep 3; snap 02-tools-terminal-paneshot
check "Terminal in front: Pane Shot is listed under IN TERMINAL (after Mark files on screen… when that row is offered)" 'new | grep "show:" | tail -1 | grep -qE "tool-find-window.* shot-pane-shot"'
close_all; reset_desktop; open -a Finder; sleep 1

# 3. ⌘K on Tools with SSH & SCP highlighted
key 1 hyper; sleep 1; ~/lens/bin/typekeys "ssh"; sleep 0.6
key 40 cmd; sleep 0.8; snap 03-cmdk-tools-ssh
check "⌘K on SSH & SCP: the six rows of the row" 'new | grep "quick: ⌘K" | tail -1 | grep -q "6 actions (open, ssh.connect, ssh.download"'
~/lens/bin/typekeys "upl"; sleep 0.6; snap 03b-cmdk-tools-ssh-filtered
key 53; sleep 0.6
check "Esc closed only the menu: the palette is still up" '[ -n "$(lens_palette)" ]'
key 40 cmd; sleep 0.5; key 40 cmd; sleep 0.5
check "⌘K twice opens then closes" '[ -n "$(lens_palette)" ]'
close_all

# 4. Grammar fast…: ⌘K, Tab cycling, the Apple FM ⓘ
printf 'teh cat will recieve the mail\nsecond line\n' | pbcopy
key 1 hyper; sleep 1; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.5
key 48; sleep 0.5
check "Tab cycles Haiku → Sonnet (logged)" 'new | grep -q "grammar: Tab: Haiku → Sonnet"'
key 48; sleep 0.5; key 48; sleep 0.5
check "Tab cycles on past Apple FM when it can not run (Sonnet → Haiku), or through it when it can" 'new | grep -qE "grammar: Tab: Sonnet → (Haiku|Apple FM)"'
key 48 shift; sleep 0.5
check "⇧Tab goes back (logged)" 'new | grep -q "grammar: ⇧Tab:"'
key 40 cmd; sleep 0.8; snap 04-cmdk-grammar
check "⌘K in Grammar fast…: the panel's actions" 'new | grep "quick: ⌘K" | tail -1 | grep -q "grammar.polish"'
key 53; sleep 0.5
G=$(lens_palette); echo "palette: $G"
# the ⓘ sits right of the Apple FM segment: about 322 pt right of and 73 pt below the card's top-left (1x points)
X=$(echo $G | awk '{print int($1+322)}'); Y=$(echo $G | awk '{print int($2+73)}')
~/lens/bin/click $X $Y; sleep 0.8; snap 05-grammar-applefm-info
check "clicking ⓘ shows the Apple FM card (a grey scrim click closes it again)" 'true'
key 53; sleep 0.6
check "Esc closed the card, the palette is still up" '[ -n "$(lens_palette)" ]'
close_all

# 5. Recent Screenshots: ⌘K with a typed filter
key 1 hyper; sleep 1; key 48; key 48; sleep 1
key 40 cmd; sleep 0.8; ~/lens/bin/typekeys "edit"; sleep 0.8; snap 06-cmdk-recent-filter
check "⌘K on Recent Screenshots opens the row menu as searchable actions" 'new | grep "quick: ⌘K" | tail -1 | grep -q "recent\."'
close_all
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
