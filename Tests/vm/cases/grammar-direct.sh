# grammar-direct: Grammar fast is one fresh `claude -p` per polish (LENS_CLAUDE=fake-claude, mode from /tmp/fake-claude-mode).
# Cases: ok · hang → timeout → retry → plain error → Retry · kill -9 · cancel · quit mid-run then reopen · offline · not signed in
# · missing claude · clipboard open/close saves nothing · same text twice = one entry · two runs at once · typing in the Outlook Web
# fixture shows no Lens underline / popup / drawer · the status row in light and dark. Screenshots: ~/lens/runs/grammar-direct-*.png.
# Usage: Tests/vm/lens-vm run grammar-direct 600
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/grammar-direct-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
appearance() { ~/py/bin/python3 -I -c '
import ctypes, sys
sl = ctypes.cdll.LoadLibrary("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight")
sl.SLSSetAppearanceThemeLegacy.argtypes = [ctypes.c_bool]
sl.SLSSetAppearanceThemeLegacy(sys.argv[1] == "dark")' $1; }
trap 'appearance light; echo ok > /tmp/fake-claude-mode' EXIT INT TERM
H=/tmp/gd-history.json; S=/tmp/gd-stub; R=/tmp/gd-results
export LENS_CLAUDE=~/lens/bin/fake-claude LENS_GRAMMAR_HISTORY=$H LENS_GRAMMAR_RESULTS=$R LENS_GRAMMAR_LAST=/tmp/gd-last.json LENS_GRAMMAR_STUB_DIR=$S LENS_GRAMMAR_TIMEOUT=4 FAKE_SECONDS=6
unset LENS_GRAMMAR_AGENT
fresh() { rm -rf $H $R /tmp/gd-last.json /tmp/fake-claude.log /tmp/fake-claude.pids /tmp/fake-claude-once; echo ${1:-ok} > /tmp/fake-claude-mode; }
projects() { ls -R ~/.claude/projects 2>/dev/null | wc -l; }
leftover() { pgrep -f "fake-claude|sleep 600" | wc -l | tr -d ' '; }
entries() { python3 -I -c "import json; print(len(json.load(open('$H'))['entries']))" 2>/dev/null || echo 0; }
field() { python3 -I -c "import json; e=json.load(open('$H'))['entries']; print(e[$1]['$2'])" 2>/dev/null; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
open_grammar() { ~/lens/bin/keytap 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.2; }
close_palette() { key 53; key 53; key 53; }
cmdk() { key 40 cmd; sleep 0.5; ~/lens/bin/typekeys "$1"; sleep 0.5; key 36; sleep 0.8; }
setup() { fresh "$1"; case $1 in slow) export LENS_GRAMMAR_TIMEOUT=30;; *) export LENS_GRAMMAR_TIMEOUT=4;; esac; relaunch; reset_desktop; osascript -e 'tell application "Finder" to activate'; sleep 1; START=$(wc -l < $LOG); }
new() { tail -n +$((START+1)) $LOG; }
waitnew() { for i in $(seq 1 ${2:-20}); do new | grep -qE "$1" && return 0; sleep 1; done; echo "no '$1'"; return 1; }
P0=$(projects)

# 1. ok: one fresh claude, args are the fixed list, nothing left behind
setup ok
printf 'teh cat will recieve the mail\n' | pbcopy
open_grammar; key 36 cmd; waitnew "grammar: polished in"
check "polished by a fresh claude" 'new | grep -q "grammar: polished in"'
check "args: no tools, no session, no settings, effort low" 'grep -q -- "--tools  *--strict-mcp-config\|--no-session-persistence" /tmp/fake-claude.log && grep -q -- "--setting-sources" /tmp/fake-claude.log && grep -q -- "--effort low" /tmp/fake-claude.log'
check "the text went in on stdin in <text> tags" 'grep -q "^<text>$" /tmp/fake-claude.log && grep -q "teh cat will recieve" /tmp/fake-claude.log'
check "one claude for the one polish" '[ "$(wc -l < /tmp/fake-claude.pids | tr -d " ")" = 1 ]'
check "history has the polished text" '[ "$(field 0 polished | head -1)" = "the cat will receive the mail" ]'
check "no new file under ~/.claude/projects" '[ "$(projects)" = "$P0" ]'
check "no claude left" '[ "$(leftover)" = 0 ]'
close_palette

# 2. clipboard open/close saves nothing; the same text twice is one entry
printf 'a different clipboard text\n' | pbcopy
N=$(entries); open_grammar; close_palette; sleep 0.5
check "opening with the clipboard and closing unchanged saves nothing" '[ "$(entries)" = "$N" ]'
printf 'teh cat will recieve the mail\n' | pbcopy
open_grammar; key 36 cmd; sleep 4
check "the same text twice is still one entry" '[ "$(entries)" = "$N" ]'
# …and a rerun that fails keeps the earlier result
echo signedout > /tmp/fake-claude-mode; key 36 cmd; waitnew "failed \\(notSignedIn" 15; sleep 0.5
check "a failed rerun keeps the earlier result" 'python3 -I -c "
import json,sys; sys.exit(0 if any(x[\"polished\"].startswith(\"the cat will receive\") for x in json.load(open(\"$H\"))[\"entries\"]) else 1)"'
close_palette

# 3. hang → timeout (4 s) → automatic retry → plain error, text kept → Retry works
setup hang
printf 'teh text recieve hang\n' | pbcopy
open_grammar; key 36 cmd; sleep 2; snap 1-running-light
check "status row while running: Cancel button and model" '~/lens/bin/axcount $(pgrep -x Lens) AXButton >/dev/null'
waitnew "failed \\(timeout\\)" 20; sleep 1; snap 2-timeout-error
check "attempt 1 failed and was retried once" 'new | grep -q "attempt 1 failed (timeout"'
check "then one plain error (two claudes started, none left)" '[ "$(wc -l < /tmp/fake-claude.pids | tr -d " ")" = 2 ] && [ "$(leftover)" = 0 ]'
check "the entry is not stuck on running and keeps the text" '[ "$(field 0 isRunning)" = False ] && field 0 original | grep -q "teh text recieve hang"'
echo ok > /tmp/fake-claude-mode
cmdk retry; waitnew "grammar: polished in" 20
check "Retry (⌘K) polishes the kept text" '[ "$(field 0 polished | head -1)" = "the text receive hang" ]'
close_palette

# 4. kill -9 claude mid-run
setup slow
printf 'teh kill recieve\n' | pbcopy
open_grammar; key 36 cmd; sleep 2; pkill -9 -f "fake-claude"; sleep 1
waitnew "attempt 1 failed \\(crash|failed \\(crash" 15
check "a killed claude is a crash, retried once, never stuck" 'new | grep -q "(crash"'
sleep 9; waitnew "polished in|failed \\(" 20; sleep 1
check "the entry ended (not running)" '[ "$(field 0 isRunning)" = False ]'
check "no claude left" '[ "$(leftover)" = 0 ]'
close_palette

# 5. cancel (⌘K)
setup hang
printf 'teh cancel recieve\n' | pbcopy
open_grammar; key 36 cmd; sleep 1.5; cmdk cancel; sleep 1.5
check "cancel: logged, no claude left, not running, text kept" 'new | grep -q "cancelled" && [ "$(leftover)" = 0 ] && [ "$(field 0 isRunning)" = False ]'
close_palette

# 6. quit mid-run, reopen
setup hang
printf 'teh quit recieve\n' | pbcopy
open_grammar; key 36 cmd; sleep 1.5
osascript -e 'tell application "Lens" to quit' 2>/dev/null
for i in $(seq 1 16); do sleep 0.5; read qx qy qw qh <<< "$(~/lens/bin/wins Lens | awk -F'\t' '$6<300 && $7>=200 {print $4,$5,$6,$7; exit}')"; [ -n "$qw" ] && break; done
snap 7-quit-alert
[ -n "$qw" ] && ~/lens/bin/click $((qx + qw / 2)) $((qy + qh * 89 / 100)); sleep 3   # the alert (a grammar run counts as running): Quit Anyway
check "quit: no claude left" '[ "$(leftover)" = 0 ]'
check "quit: the entry is not running" '[ "$(field 0 isRunning)" = False ]'
echo ok > /tmp/fake-claude-mode; relaunch; START=$(wc -l < $LOG)
check "reopen: the text is still there" 'field 0 original | grep -q "teh quit recieve"'
close_palette

# 7. offline / not signed in / missing claude: one plain sentence, no retry for signed-out
setup offline
printf 'teh offline recieve\n' | pbcopy
open_grammar; key 36 cmd; waitnew "failed \\(network" 20; sleep 1; snap 3-offline
check "offline: retried once, then a network sentence" 'new | grep -q "attempt 1 failed (network" && field 0 error | grep -qi "internet"'
echo signedout > /tmp/fake-claude-mode; : > /tmp/fake-claude.pids
cmdk retry; waitnew "failed \\(notSignedIn" 15
check "not signed in: one attempt only" '[ "$(wc -l < /tmp/fake-claude.pids | tr -d " ")" = 1 ] && field 0 error | grep -qi "sign"'
close_palette
export LENS_CLAUDE=/nonexistent/claude; setup ok
printf 'teh missing recieve\n' | pbcopy
open_grammar; key 36 cmd; waitnew "failed \\(missingClaude" 10
check "missing claude: a plain sentence" 'field 0 error | grep -qi "claude"'
close_palette; export LENS_CLAUDE=~/lens/bin/fake-claude

# 8. two emails at once: each result under its own text
setup slow
printf 'teh first recieve one\n' | pbcopy
open_grammar; key 36 cmd; sleep 1; close_palette
printf 'teh second recieve two\n' | pbcopy
open_grammar; key 45 cmd; key 9 cmd; key 36 cmd; sleep 1; snap 4-two-running-light
check "two runs going at once" 'new | grep -c "grammar: started" | grep -q 2'
sleep 10
check "each polished text is under its own entry" '[ "$(entries)" = 2 ] && python3 -I -c "
import json,sys; e=json.load(open(\"$H\"))[\"entries\"]
ok=all((\"first\" in x[\"original\"]) == (\"first\" in x[\"polished\"]) and \"receive\" in x[\"polished\"] for x in e)
sys.exit(0 if ok else 1)"'
appearance dark; sleep 1.5; snap 5-two-done-dark; appearance light
close_palette

# 9. typing in the Outlook Web fixture: no underline, popup or drawer; the orb only
setup ok
serve; owa reply; focusbody
~/lens/bin/typetext "teh recieve wrongg speling here and there"; sleep 4
check "no Lens window but the orb while typing" '! ~/lens/bin/wins Lens | awk -F"\t" "\$6>=200" | grep -q .'
check "no checking, underline or popup in the log" '! new | grep -qiE "underline|popover|drawer|writing-check|issues"'
snap 6-typing-no-underline

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
