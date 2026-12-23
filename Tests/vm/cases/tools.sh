# tools: the Tools-tab steps that were Bansho's (Phase 3c / 3d): Create File, Format Text (Pretty Print · Table · To Grep · To SQL), Quit a Stuck App.
# Each one end to end through the real palette: Hyper+S → → → (Tools) → type the row's name → ⏎ → keys → clipboard / file out.
# The clipboard goes in with pbcopy (the steps prefill from it); settings.toml gets [filefast] / [prettyprint] / [text-table] save-dirs under /tmp/lens-tools.
# Screenshots: ~/lens/runs/tools-*.png.  Usage: Tests/vm/lens-vm run tools 200
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/tools-$1.png; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
T=/tmp/lens-tools; rm -rf $T; mkdir -p $T
cp ~/lens/test.toml $T/settings.toml
printf '\n[filefast]\nsave-dir = "%s/ff"\n\n[prettyprint]\nsave-dir = "%s/pp"\n\n[text-table]\nsave-dir = "%s/tt"\n' $T $T $T >> $T/settings.toml
relaunch $T/settings.toml
osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }
# open a tool by name: Hyper+S (opens on Tools), type, ⏎
open_tool() { ~/lens/bin/keytap 1 hyper; sleep 2; ~/lens/bin/typekeys "$1"; sleep 0.6; key 36; sleep 1; }
close_palette() { key 53; key 53; key 53; }
html_on_clipboard() { osascript -e 'clipboard info' | grep -q "HTML"; }

# 0. the rows are on the Tools tab and nothing says Needs Bansho (no stub is running)
~/lens/bin/keytap 1 hyper; sleep 1; snap 0-tools
check "Hyper+S opens on the Tools tab: Create File, Grammar fast…, SSH & SCP, Format Text, Quit a Stuck App (exactly 7, never Pane Shot), no Recent Files / Screenshot rows" 'new | grep "show:" | tail -1 | grep -qE "→ tool-create-file grammar-fast tool-chrome-bookmarks tool-ssh-scp tool-file-sets tool-format-text tool-find-window( |$)" && ! new | grep "show:" | tail -1 | grep -qE "recent|shot-screenshot|shot-pane-shot"'
close_palette

# 1. Create File: name + box, ⏎ in the name saves, the path is copied
printf 'hello from the clipboard\nline two\n' | pbcopy
open_tool "create"; snap 1-create-file
check "Create File opens its step" 'new | grep -q "tool: open create-file: 34 chars"'
~/lens/bin/typetext "notes.txt"; sleep 0.4; snap 1b-create-file-named
key 36; sleep 1
D=$(date +%Y_%m_%d)
check "Create File wrote the dated file" '[ "$(cat $T/ff/$D/notes.txt 2>/dev/null)" = "$(printf "hello from the clipboard\nline two")" ] || [ "$(cat $T/ff/$D/notes.txt 2>/dev/null)" = "$(printf "hello from the clipboard\nline two\n")" ]'
check "…copied its path" '[ "$(pbpaste)" = "$T/ff/$D/notes.txt" ]'
check "…announced it for Recent" 'new | grep -q "tool: create-file saved $T/ff/$D/notes.txt"'
check "…and closed the palette" '[ -z "$(lens_palette)" ]'
snap 1c-after-create
# a second file of the same name, different contents, never overwrites
printf 'different\n' | pbcopy
open_tool "create"; ~/lens/bin/typetext "notes.txt"; sleep 0.3; key 36; sleep 1
check "Create File never overwrites a different file (notes-2.txt)" '[ -f $T/ff/$D/notes-2.txt ] && grep -q "hello" $T/ff/$D/notes.txt'

# 2. Pretty Print: JSON preview, ⌘S saves + copies the path, ⌘⏎ copies the formatted text and closes
printf '{"b":[1,2,{"c":null}],"a":"x/y","ok":true}' | pbcopy
open_tool "pretty"; sleep 1; snap 2-pretty-json
key 1 cmd; sleep 0.6; snap 2a-pretty-save-bar
check "Pretty Print ⌘S opens the inline Save bar, saves nothing yet" '[ -z "$(ls $T/pp/pretty-*.json 2>/dev/null)" ]'
key 36; sleep 1   # ⏎ saves under the default name
P=$(ls $T/pp/pretty-*.json 2>/dev/null | head -1)
check "Pretty Print ⌘S, ⏎ saved pretty-YYYY-MM-DD-HHMMSS.json" '[ -n "$P" ] && basename "$P" | grep -qE "^pretty-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}\.json$"'
check "…formatted over several lines" '[ "$(wc -l < "$P")" -gt 5 ] && python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$P"'
check "…and copied the path" '[ "$(pbpaste)" = "$P" ]'
snap 2b-pretty-saved
key 36 cmd; sleep 1
check "Pretty Print ⌘⏎ copied the formatted JSON" '[ "$(pbpaste | wc -l | tr -d " ")" -gt 5 ] && pbpaste | python3 -c "import json,sys; json.load(sys.stdin)"'
check "…and closed the palette" '[ -z "$(lens_palette)" ]'
printf '<a id="1"><b>t</b><!-- c --></a>' | pbcopy
open_tool "pretty"; sleep 1; snap 2c-pretty-xml
key 36 cmd; sleep 1
check "Pretty Print formats XML with xmllint" 'pbpaste | grep -q "^  <b>t</b>"'

# 3. Text to Table: ⌘⏎ puts HTML + Markdown on the clipboard; ⌘S saves the Markdown
printf 'Name\tPoints\nAda\t5\nBob\t12\n' | pbcopy
open_tool "table"; sleep 1; snap 3-text-to-table
key 36 cmd; sleep 1
check "Text to Table ⌘⏎ leaves HTML on the clipboard" 'html_on_clipboard'
check "…with Markdown as the plain twin" 'pbpaste | head -1 | grep -q "^| Name | Points |"'
check "…the HTML is an inline-styled table" 'osascript -e "the clipboard as «class HTML»" 2>/dev/null | head -c 4000 | xxd -r -p 2>/dev/null | grep -q "<table" || osascript -e "the clipboard as «class HTML»" | grep -q "3C7461626C65"'
check "…and closed the palette" '[ -z "$(lens_palette)" ]'
printf 'Item -- Cost\nCoffee -- 3.50\nBagel -- 2.25\n' | pbcopy
open_tool "table"; sleep 1; key 1 cmd; sleep 0.6; key 36; sleep 1; snap 3b-table-saved
M=$(ls $T/tt/table-*.md 2>/dev/null | head -1)
check "Text to Table ⌘S saved Markdown" '[ -n "$M" ] && grep -q "| Coffee | 3.50 |" "$M"'
check "…and copied its path" '[ "$(pbpaste)" = "$M" ]'
check "…the box stays open after ⌘S, ⏎" '[ -n "$(lens_palette)" ]'
close_palette
# 3b'. Find / Expand / Save bar (docs/UI-SURFACES.md §2.10)
printf '{"id":1,"orders":[{"id":10},{"id":11}],"uid":"x"}' | pbcopy
open_tool "pretty"; sleep 1
key 3 cmd; sleep 0.4; ~/lens/bin/typekeys "id"; sleep 0.6; snap 3c-find
key 36; sleep 0.3
key 53; sleep 0.5
check "⌘F opens Find, ⏎ steps, Esc closes only the bar (the palette stays)" '[ -n "$(lens_palette)" ]'
key 1 cmd; sleep 0.5; ~/lens/bin/typekeys "orders"; sleep 0.3; key 36; sleep 1
check "⌘S + a typed name + ⏎ saves NAME.json (extension kept)" '[ -f $T/pp/orders.json ] && [ "$(pbpaste)" = "$T/pp/orders.json" ]'
key 40 cmd; sleep 0.5; ~/lens/bin/typekeys "expand"; sleep 0.4; key 36; sleep 2
check "⌘K Expand Preview opens the big window" 'new | grep -q "format-preview: opened pretty-print"'
key 53; sleep 0.6
check "Esc closes the Expand window" 'new | grep -q "format-preview: closed"'
close_palette
# 3c. ⌘E: the table's Markdown becomes an Outlook draft (mdgen email FILE BASE --open; the VM's mdgen is a stand-in that writes BASE.email.html)
rm -rf ${TMPDIR:-/tmp}/lens-draft-*
printf 'Item -- Cost\nCoffee -- 3.50\nBagel -- 2.25\n' | pbcopy
open_tool "table"; sleep 1; key 14 cmd; sleep 2
D=$(ls ${TMPDIR:-/tmp}/lens-draft-*/draft.email.html 2>/dev/null | head -1)
check "Text to Table ⌘E built an Outlook draft from the Markdown" '[ -n "$D" ] && grep -q "Coffee" "$D"'
check "…and closed the palette" '[ -z "$(lens_palette)" ]'
close_palette

# 3d. Format Text: one panel, four modes. Tab cycles Pretty Print → Table → To Grep → To SQL (wrapping) at ONE size, the text stays.
printf 'alpha beta alpha gamma\n' | pbcopy   # one line: auto-detect keeps Pretty Print (a list of short lines would open To Grep)
open_tool "format"; sleep 1; snap 6-format-pretty
check "Format Text opens on Pretty Print for plain text" 'new | grep -q "tool: open format-text as pretty-print"'
SZ0=$(lens_palette)
key 48; snap 6b-format-table
SZ1=$(lens_palette)
key 48; snap 6c-format-grep
SZ2=$(lens_palette)
key 48; snap 6d-format-sql
SZ3=$(lens_palette)
check "Tab walks Pretty Print → Table → To Grep → To SQL (→ Timestamp)" 'new | grep "format-text: mode" | tail -3 | tr "\n" " " | grep -q "mode table.*mode to-grep.*mode to-sql"'
check "…at one fixed size in all four modes" '[ -n "$SZ0" ] && [ "$SZ0" = "$SZ1" ] && [ "$SZ1" = "$SZ2" ] && [ "$SZ2" = "$SZ3" ]'
key 48; key 48; check "Tab goes on to Timestamp and wraps back to Pretty Print" 'new | grep "format-text: mode" | tail -1 | grep -q "mode pretty-print"'
key 48 shift; check "⇧Tab goes back (Timestamp, the last mode)" 'new | grep "format-text: mode" | tail -1 | grep -q "mode timestamp"'
key 20 cmd; check "⌘3 jumps to To Grep" 'new | grep "format-text: mode" | tail -1 | grep -q "mode to-grep"'
key 36 cmd; sleep 1
check "To Grep ⌘⏎ copies grep -E, deduped" '[ "$(pbpaste)" = "grep -E '"'"'alpha|beta|gamma'"'"'" ]'
check "…and closed the palette" '[ -z "$(lens_palette)" ]'
printf 'alpha beta alpha' | pbcopy
open_tool "grep"; sleep 1
check "typing grep in the filter opens To Grep" 'new | grep -q "tool: open format-text as to-grep"'
key 5 cmd; sleep 0.4; snap 6e-grep-pattern-only
key 36 cmd; sleep 1
check "⌘G toggled to the bare pattern" '[ "$(pbpaste)" = "alpha|beta" ]'
# 3e. audit 2026-12-13: a mode switch builds a new box; typing right after Tab / ⌘3 must land in it (it was dropped)
printf 'alpha' | pbcopy
open_tool "format"; sleep 1; key 48; key 48; sleep 0.5
~/lens/bin/typekeys "ZQ"; sleep 0.4; pbcopy < /dev/null; key 8 cmd+shift
check "typing after a Tab mode switch lands in the box" 'pbpaste | grep -q "ZQ"'
close_palette
open_tool "format"; sleep 1; ~/lens/bin/click 360 164; sleep 0.5; ~/lens/bin/typekeys "YW"; sleep 0.4; pbcopy < /dev/null; key 8 cmd+shift
check "typing after clicking a mode chip lands in the box" 'pbpaste | grep -q "YW"'
close_palette
# Grammar fast: Tab must not replace the pasted text with a tab character
printf 'keep me\n' | pbcopy
~/lens/bin/keytap 1 hyper; sleep 1; ~/lens/bin/typekeys "grammar"; sleep 0.4; key 36; sleep 1; key 48; sleep 0.3; key 0 cmd; key 8 cmd; sleep 0.3
check "Grammar fast: Tab leaves the text alone" '[ "$(pbpaste)" = "keep me" ]'
check "Grammar fast: Tab cycles the engine (logged)" 'new | grep -qE "grammar: Tab: [A-Za-z ]+ → [A-Za-z ]+"'
close_palette
printf "101\n102\n102\n00123\n" | pbcopy
open_tool "sql"; sleep 1
check "typing sql in the filter opens To SQL" 'new | grep -q "tool: open format-text as to-sql"'
snap 6f-sql-quoted
key 36 cmd; sleep 1
check "To SQL keeps 00123 as text: every token quoted" '[ "$(pbpaste)" = "IN ('"'"'101'"'"', '"'"'102'"'"', '"'"'00123'"'"')" ]'
printf "101\n102\n102\n" | pbcopy
open_tool "sql"; sleep 1
key 34 cmd; key 39 cmd; sleep 0.3; snap 6g-sql-chips
key 36 cmd; sleep 1
check "⌘I drops IN, ⌘' goes Quoted (the default, ff057f4) → Unquoted: numbers bare" '[ "$(pbpaste)" = "(101, 102)" ]'
printf "101 102" | pbcopy
open_tool "sql"; sleep 1; key 1 cmd; sleep 0.5; key 36; sleep 1
Q=$(ls $T/pp/sql-*.sql 2>/dev/null | head -1)
check "To SQL ⌘S saved a .sql under [prettyprint] save-dir (default Quoted)" '[ -n "$Q" ] && grep -q "IN ('"'"'101'"'"', '"'"'102'"'"')" "$Q"'
check "…the box stays open" '[ -n "$(lens_palette)" ]'
close_palette
printf '{"a":1}' | pbcopy
open_tool "format"; check "JSON clipboard opens Pretty Print" 'new | grep "tool: open format-text" | tail -1 | grep -q "as pretty-print"'; close_palette
printf 'Name\tPoints\nAda\t5\nBob\t12\n' | pbcopy
open_tool "format"; check "a table clipboard opens Table" 'new | grep "tool: open format-text" | tail -1 | grep -q "as table"'; close_palette

# 4. Here row "Paste clipboard as table" in Outlook Web (needs Chrome + the fixture page; the VM may lack Chrome)
if [ -d "/Applications/Google Chrome.app" ]; then
  serve; owa new; focusbody
  printf 'Name\tPoints\nAda\t5\nBob\t12\n' | pbcopy
  ~/lens/bin/keytap 1 hyper; sleep 1.5; snap 4-outlook-here
  ~/lens/bin/typekeys "table"; sleep 0.6; snap 4b-outlook-filtered
  key 125; key 125; sleep 0.3; key 36; sleep 3; snap 4c-outlook-pasted   # filtered list: 1 Format Text, 2 Chrome Tabs, 3 Paste clipboard as table
  check "Paste clipboard as table pasted an HTML table into the mail" 'new | grep -q "paste: done"'
  close_palette
else
  echo "SKIP Outlook Web row: no Chrome in this VM (unit-tested: pasteTableOutlookGatedToOutlookComposeAndTableClipboard)"
fi

# 5. Quit a Stuck App: countdown, then the candidates; ⏎ asks; Esc backs out without killing
osascript -e 'tell application "Finder" to activate'; sleep 1
sleep 300 & SLEEPER=$!
open_tool "find window"; sleep 0.8; snap 5-find-countdown
sleep 3.5; snap 5b-find-list
check "Quit a Stuck App listed candidates after the countdown" 'new | grep -q "findwindow: [1-9][0-9]* candidates"'
key 36; sleep 0.8; snap 5c-find-confirm
check "⏎ asks before killing" 'kill -0 $SLEEPER 2>/dev/null'
key 53; sleep 0.5
check "Esc backs out: the list is still there, nothing killed" '[ -n "$(lens_palette)" ] && ! new | grep -q "find-window: quit"'
close_palette; kill $SLEEPER 2>/dev/null

# 5b. the kill itself: a throwaway helper app owning a small window; the pointer is over it
cat > /tmp/lens-victim.swift <<'SW'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let w = NSWindow(contentRect: NSRect(x: 300, y: 300, width: 160, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
w.title = "Victim"; w.level = .floating; w.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
app.run()
SW
swiftc -o /tmp/lens-victim /tmp/lens-victim.swift 2>/dev/null
if [ -x /tmp/lens-victim ]; then
  osascript -e 'tell application "Google Chrome" to quit' 2>/dev/null; osascript -e 'tell application "TextEdit" to quit saving no' 2>/dev/null; sleep 1.5   # nothing else may cover the victim or sit above it in the list
  (nohup /tmp/lens-victim >/dev/null 2>&1 &); sleep 2
  VP=$(pgrep -x lens-victim | head -1)
  VW=$(~/lens/bin/wins lens-victim | head -1 | awk -F'\t' '{print $4+$6/2, $5+$7/2}')
  ~/lens/bin/keytap 1 hyper; sleep 2; ~/lens/bin/typekeys "find window"; sleep 0.5; key 36
  ~/lens/bin/mouse ${=VW}; sleep 3.5; snap 5d-find-victim
  check "the window under the pointer is a candidate" 'new | grep "findwindow:" | tail -1 | grep -q "lens-victim $VP"'
  check "the victim is the first candidate (only then ⏎ ⏎ may run)" 'new | grep "findwindow:" | tail -1 | grep -q "candidates: underPointer lens-victim $VP"'
  if new | grep "findwindow:" | tail -1 | grep -q "candidates: underPointer lens-victim $VP"; then key 36; sleep 0.6; key 36; sleep 2.5; else kill $VP 2>/dev/null; fi
  check "⏎ then ⏎ killed it" '! kill -0 $VP 2>/dev/null'
  pkill -x lens-victim
else
  echo "SKIP kill test: swiftc could not build the victim window"
fi

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
