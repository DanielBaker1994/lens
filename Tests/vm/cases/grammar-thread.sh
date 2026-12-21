# grammar-thread: Grammar fast's "Thread context" over Outlook Web fixtures, offline (LENS_GRAMMAR_AGENT=stub, which keeps the request line
# in last-request.txt and the context file in last-context.md of the agent folder). #thread = reply with rough notes above a 4-message
# quoted chain (Anna Lee, Daniel Baker = the owner, Raj Patel, Anna Lee); #pane = reading pane with 3 messages, compose empty.
# Checks: the thread is read when the window opens (log: source / messages), the chip + status line (screenshots), ⌘⏎ sends
# `with context CTXFILE` and the file holds the thread, ⌘T off sends none, Apple FM falls back to Sonnet, a copied thread is refused,
# the history keeps usedThread but no thread text. Screenshots: ~/lens/runs/grammar-thread-*.png.  Usage: Tests/vm/lens-vm run grammar-thread 240
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/grammar-thread-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
H=/tmp/lens-grammar-thread-history.json; rm -f $H
AG=~/Library/Application\ Support/Lens/grammar-agent
export LENS_GRAMMAR_AGENT=stub LENS_GRAMMAR_HISTORY=$H LENS_OWNER_NAME="Daniel Baker"
defaults delete dev.danielbaker.lens grammarFastEngine 2>/dev/null
rm -f "$AG/last-request.txt" "$AG/last-context.md"
relaunch; reset_desktop; serve
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }
npolished() { new | grep -c "grammar: polished in"; }
wait_polished() { for i in $(seq 1 ${2:-20}); do [ "$(npolished)" -ge "$1" ] && return 0; sleep 1; done; echo "no polish #$1"; return 1; }
open_grammar() { ~/lens/bin/keytap 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.5; }
close_palette() { key 53; key 53; key 53; }
last_json() { python3 -I -c "
import json,sys; e=json.load(open('$H'))['entries']; print(json.dumps(e[0]))"; }

# 1. #thread: the compose quote
printf 'say yes to thursday, ask raj for the numbers' | pbcopy
owa thread; focusbody; sleep 1
open_grammar; sleep 1; snap 1-chip
check "the thread is read from the compose quote (4 messages)" 'new | grep -q "grammar: thread: compose quote, source=compose quote messages=4"'
check "the log never holds thread text" '! new | grep -q "Raj Patel\|Anna Lee\|Kicking off"'
check "the panel is open" 'new | grep -q "show:"'

# 2. ⌘⏎ with the thread on: request line with the context file, the file holds the thread
key 0 cmd; key 36 cmd; wait_polished 1; sleep 0.3; snap 2-reply
check "…started with a thread" 'new | grep -q "grammar: started (Sonnet).*with thread (source=compose quote messages=4"'
check "…the stub got 'with context CTXFILE'" 'grep -q "^polish .* with context .*ctx-[0-9]*.md" "$AG/last-request.txt"'
check "…and a hint to read thread-context.md" 'grep -q "read thread-context.md for how to use" "$AG/last-request.txt"'
check "…the context file held the whole chain" 'grep -q "From: Anna Lee" "$AG/last-context.md" && grep -q "Raj Patel" "$AG/last-context.md" && grep -q "Kicking off the thread" "$AG/last-context.md" && grep -q "Messages: 4" "$AG/last-context.md"'
check "…the context file names the owner" 'grep -q "Daniel Baker" "$AG/last-context.md"'
check "…the context file does not hold the box text" '! grep -q "say yes to thursday" "$AG/last-context.md"'
check "…it was deleted after the run" '[ -z "$(ls "$AG" | grep "^ctx-")" ]'
check "…the history entry says a thread was used, with no thread text" 'last_json | grep -q "\"usedThread\": true" && ! grep -q "Kicking off\|Anna Lee" $H'
check "…the reply is not the thread" '! last_json | grep -q "From:"'
~/lens/bin/keytap 8 ctrl; sleep 0.5
check "⌃C copies the reply" '[ "$(pbpaste | head -1)" = "Hi," ]'

# 3. ⌘T off: no context
key 17 cmd; sleep 0.4; snap 3-chip-off
check "⌘T switched the thread off" 'new | grep -q "grammar: thread context: off"'
printf 'teh cat will recieve it' | pbcopy; key 45 cmd; key 9 cmd; sleep 0.3
key 36 cmd; wait_polished 2
check "…the request has no context" '! grep -q "with context" "$AG/last-request.txt" && [ ! -e "$AG/last-context.md" ]'
check "…the history entry has usedThread false" 'last_json | grep -q "\"usedThread\": false"'

# 4. Apple FM with the thread on: Sonnet runs and says so
key 17 cmd; key 20 cmd; sleep 0.4; snap 4-applefm-chip
key 45 cmd; printf 'say yes' | pbcopy; key 9 cmd; sleep 0.3
key 36 cmd; wait_polished 3; sleep 0.3; snap 4b-applefm-fallback
check "…Apple FM falls back to Sonnet" 'new | grep -q "grammar: started (Sonnet).*Apple FM can.t use the thread"'
check "…and the request carried the context" 'grep -q "with context" "$AG/last-request.txt"'
check "…the entry's engine is sonnet" 'last_json | grep -q "\"engine\": \"sonnet\""'
key 18 cmd

# 5. an empty box with the thread drafts a reply
key 45 cmd; sleep 0.3; key 36 cmd; wait_polished 4
check "an empty box + thread polishes (drafts)" 'new | grep -c "grammar: started" | grep -q 4 && new | grep -q "started (Sonnet): 0 chars, with thread"'

# 6. a reply that copies the thread is refused
close_palette
export LENS_GRAMMAR_AGENT=stub-copy; relaunch; START=$(wc -l < $LOG)
owa thread; focusbody; open_grammar; printf 'yes thursday' | pbcopy; key 45 cmd; key 9 cmd; key 36 cmd; sleep 3; snap 5-refused
check "a reply with the thread copied in is refused" 'new | grep -q "grammar: refused after .*repeats the quoted thread"'
close_palette
export LENS_GRAMMAR_AGENT=stub-leak; relaunch; START=$(wc -l < $LOG)
owa thread; focusbody; open_grammar; printf 'yes thursday' | pbcopy; key 45 cmd; key 9 cmd; key 36 cmd; wait_polished 1
check "a trailing echoed thread is stripped, not refused" 'new | grep -q "grammar: polished in" && ! last_json | grep -q "Kicking off"'
close_palette

# 7. #pane: the reading pane (compose empty)
export LENS_GRAMMAR_AGENT=stub; relaunch; START=$(wc -l < $LOG)
printf '' | pbcopy
owa pane; osascript -e 'tell application "Google Chrome" to activate'; sleep 1
open_grammar; sleep 1; snap 6-pane-chip
check "the thread is read from the reading pane (3 messages)" 'new | grep -q "grammar: thread: reading pane, source=reading pane messages=3"'
key 36 cmd; wait_polished 1; sleep 0.3
check "…the context file holds the conversation, newest first" 'grep -q "reading pane" "$AG/last-context.md" && grep -q "Raj Patel" "$AG/last-context.md" && grep -q "vendor call" "$AG/last-context.md"'
snap 7-pane-reply
close_palette

[ $fails = 0 ] && echo "ALL PASS" || { echo "$fails FAILED"; exit 1; }
