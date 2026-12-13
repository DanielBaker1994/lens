# keys: Bansho merge Phase 5. The key sheet (⌘/ = this step, Hyper+/ = every key), the hidden Edit menu (⌘A ⌘C in a filter),
# ⌃W, ⌘W, bare 1–9 on an empty filter, per-press latency in the log, `Lens keys --json`, `Lens doctor` (Keys line, clash check),
# the old shots = line is ignored. Real keys through keytap / typekeys. Screenshots: ~/lens/runs/keys-*.png.
# Usage: bash Tests/vm/cases/keys.sh      (or Tests/vm/lens-vm run keys 240)
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/keys-$1.png; }
D=~/lens-keys-case; rm -rf $D; mkdir -p $D; swift ~/lens/bin/text-image.swift $D/shot-20261212-100000-000.png "KEYS CASE" 2>/dev/null; touch -t 202612121001 $D/shot-20261212-100000-000.png; cp $D/shot-20261212-100000-000.png $D/a.png
rm -f /tmp/lens-digit-ran
mk() { sed 's/^hotkey = .*/hotkey = "hyper+space"/' ~/lens/test.toml > $1
  printf '\n[[action]]\nid = "test-digit"\ntitle = "Digit test"\napps = ["com.apple.TextEdit"]\ninput = "none"\nrun = "touch /tmp/lens-digit-ran"\noutput = "show"\n\n[screenshot]\nhistory-dir = "%s"\n' $D >> $1; }
mk ~/lens/keys.toml
export LENS_RECENT=~/lens/shots-recent.json
relaunch ~/lens/keys.toml
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
nodialog() { pkill -9 -x UserNotificationCenter 2>/dev/null; true; }   # the screen-capture consent dialog would take the keys
hyper() { nodialog; ~/lens/bin/keytap "$1" hyper; sleep 1; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
clip() { pbpaste; }
nodialog
osascript -e 'tell application "TextEdit" to activate' -e 'tell application "TextEdit" to make new document'; sleep 1.5

# 1. CLI: Lens keys, Lens keys --json, doctor
check "Lens keys --json lists ⌘/ and ⌘W as JSON" 'lrun 20 keys --json | python3 -c "import json,sys; r=json.load(sys.stdin); k=[x[\"keys\"] for x in r]; assert \"⌘/\" in k and \"⌘W\" in k and any(x[\"scope\"]==\"global\" for x in r)"'
check "Lens keys prints a heading per scope" 'lrun 20 keys | grep -q "^Tools tab$" && lrun 20 keys | grep -q "^Recent Files tab$" && ! lrun 20 keys | grep -q "^Shots tab$"'
check "Lens doctor has the Keys line and no Hotkey clash" 'o=$(LENS_CONFIG=~/lens/keys.toml lrun 25 doctor); echo "$o" | grep -qE "^ok +Keys +[0-9]+ keys" && ! echo "$o" | grep -q "in macOS"'
printf '\n[hotkeys]\nkeys = "cmd+space"\n' > /tmp/lens-clash.toml; sed 's/^hotkey = .*//' ~/lens/test.toml > /tmp/lens-clash-full.toml; cat /tmp/lens-clash.toml >> /tmp/lens-clash-full.toml
check "Lens doctor names a clash with macOS (⌘Space is Spotlight)" 'LENS_CONFIG=/tmp/lens-clash-full.toml lrun 25 doctor | grep -q "Spotlight in macOS"'

# 2. Hyper+S: opens, and the log has the latency
hyper 1; sleep 1; snap 1-palette
check "Hyper+S opens on Tools" 'new | grep -q "pill: opened on tools"'
check "Hyper+S opens the palette" '[ -n "$(lens_palette)" ]'
check "the log has hotkey: palette recv->shown N ms" 'new | grep -qE "hotkey: palette recv->shown [0-9]+ ms"'

# 3. ⌘/ shows this step's keys (Tools pill), Esc closes the sheet only
~/lens/bin/keytap 44 cmd; sleep 1.2; snap 2-sheet-step
check "⌘/ shows the key sheet for the Tools tab" 'new | grep -q "keys: sheet shown: Keys: Tools tab"'
~/lens/bin/keytap 53; sleep 1
check "Esc closes the sheet" 'new | grep -q "keys: sheet closed"'
# 4. Hyper+/ shows every key; again closes it
hyper 44; sleep 0.5; snap 3-sheet-all
check "Hyper+/ shows every Lens key" 'new | grep -q "keys: sheet shown: Every Lens key"'
check "Hyper+/ logs its latency too" 'new | grep -qE "hotkey: keys recv->shown [0-9]+ ms"'
hyper 44
check "Hyper+/ again closes the sheet" '[ $(new | grep -c "keys: sheet closed") -ge 2 ]'

# 5. ⌘W closes the palette at once, even one step deep (the sheet on top first)
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 49; sleep 1.2     # Hyper+Space: Tools
~/lens/bin/typekeys "hello world"; sleep 0.5
# Edit menu: ⌘A then ⌘C in the filter copies the typed text (no per-box patch)
pbcopy </dev/null
~/lens/bin/keytap 0 cmd; sleep 0.3; ~/lens/bin/keytap 8 cmd; sleep 0.5
check "⌘A ⌘C in the filter: the Edit menu copied 'hello world'" '[ "$(clip)" = "hello world" ]'
# ⌃W deletes the word before the cursor
~/lens/bin/keytap 124 cmd; sleep 0.3     # ⌘→ : caret to the end
~/lens/bin/keytap 13 ctrl; sleep 0.4
~/lens/bin/keytap 0 cmd; sleep 0.3; ~/lens/bin/keytap 8 cmd; sleep 0.5
check "⌃W deleted the last word: the filter is 'hello '" '[ "$(clip)" = "hello " ]'
snap 4-edit
~/lens/bin/keytap 13 cmd; sleep 1
check "⌘W closes the palette" '[ -z "$(lens_palette)" ]'

# 6. a bare digit on an empty filter runs that row (the app's rows on Tools, over TextEdit); with a filter it is text
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 49; sleep 1.2
IDS=$(new | grep "show:" | tail -1 | sed -E 's/.*→ //')
N=$(echo $IDS | tr ' ' '\n' | grep -n '^test-digit$' | cut -d: -f1)   # the row number of the test row
~/lens/bin/typekeys "z"; sleep 0.4; ~/lens/bin/typekeys "$N"; sleep 1
check "a digit typed into a filter is text (nothing ran)" '[ ! -e /tmp/lens-digit-ran ]'
~/lens/bin/keytap 53; sleep 0.5                 # Esc: the filter is empty again
~/lens/bin/typekeys "$N"; sleep 2; snap 5-digit
check "bare $N on an empty filter ran row $N (test-digit of: $IDS)" '[ -n "$N" ] && [ -e /tmp/lens-digit-ran ]'
~/lens/bin/keytap 53; sleep 0.6; ~/lens/bin/keytap 53; sleep 0.6

# 7. The Shots pill is gone: an old `shots = ...` line in settings.toml is ignored (no error, no key, no problem line)
printf '[hotkeys]\nshots = "hyper+r"\n' >> ~/lens/keys.toml; relaunch ~/lens/keys.toml; START=$(wc -l < $LOG)
check "Lens still runs with an old shots = line" 'pgrep -x Lens >/dev/null'
check "…and logs no config error for it" '! tail -n +$((START-30)) $LOG | grep -iE "config.*shots|hotkey shots"'
check "Lens doctor shows no Hotkey problem for it" '! LENS_CONFIG=~/lens/keys.toml lrun 25 doctor | grep -E "^!! +Hotkey"'
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15; sleep 1
check "the old key opens nothing" '[ -z "$(lens_palette)" ]'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
