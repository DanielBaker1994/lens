# screenshot: lens-shot, the screenshot helper Lens starts itself (Bansho merge Phase 2).
# Lens running -> lens-shot is its child; a region capture over the socket leaves a PNG on the clipboard; Copy Text over a known
# image returns its text; kill -9 -> Lens restarts it; Hyper+X shows the overlay (logged by lens-shot), Esc closes it.
# Usage: Tests/vm/lens-vm run screenshot 150
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
SHOTLOG=~/Library/Logs/lens/lens-shot.log
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
sock() { python3 ~/lens/bin/shot-sock.py "$@"; }
shotpid() { sock 'state' 3 | python3 -c 'import json,sys; print(json.load(sys.stdin)["pid"])' 2>/dev/null; }
waitshot() { for i in $(seq 1 ${1:-40}); do p=$(shotpid); [ -n "$p" ] && { echo $p; return 0; }; sleep 0.25; done; return 1; }
pkill -x lens-shot; sleep 0.5
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
relaunch
LENSPID=$(pgrep -x Lens | head -1)

# 1. Lens started lens-shot (its parent is Lens), the socket answers, versions agree
P=$(waitshot 40)
check "lens-shot answers on its socket" '[ -n "$P" ]'
check "lens-shot's parent is Lens (pid $LENSPID)" '[ -n "$P" ] && [ "$(ps -o ppid= -p $P | tr -d " ")" = "$LENSPID" ]'
check "Lens logged the start" 'new | grep -q "shot: started lens-shot pid $P"'
check "Lens doctor has the Screenshot helper line" 'lrun 20 doctor | grep -E "^ok +Screenshot helper .*pid $P"'
check "doctor says same Lens build" 'lrun 20 doctor | grep "Screenshot helper" | grep -q "same Lens build"'
check "lens-shot logs to lens-shot.log" 'grep -q "lens-shot 0.1.0: pid $P" $SHOTLOG'

# 2. a region capture over the socket (--region WxH+X+Y preselects it; Return = copy, the config default) leaves a PNG on the clipboard
osascript -e 'tell application "Finder" to activate'; sleep 1
pbcopy </dev/null
HIST=~/Library/Application\ Support/Lens/screenshots
MARK=$(mktemp /tmp/shot-mark.XXXXXX)   # the history is capped (history.max): a full folder keeps its count, so look for a newer file
sock 'screenshot\t--region\t300x200+100+100' 5 >/dev/null; sleep 1.5
screencapture -x ~/lens/runs/screenshot-region.png
~/lens/bin/keytap 36; sleep 2
check "region capture puts a PNG on the clipboard" 'osascript -e "clipboard info" | grep -q "PNGf"'
check "…and keeps it in the history folder" '[ -n "$(find "$HIST" -name "shot-*.png" -newer "$MARK" 2>/dev/null | head -1)" ]'
check "lens-shot is idle again" '[ "$(sock state 3 | grep -c "\"screenshotBusy\":false")" = 1 ]'

# 3. Copy Text over a known image
swift ~/lens/bin/text-image.swift /tmp/lens-known.png "LENS SHOT 4721" 2>/dev/null
check "known image exists" '[ -s /tmp/lens-known.png ]'
pbcopy </dev/null
sock 'copy-text\t/tmp/lens-known.png' 10 >/dev/null
for i in $(seq 1 40); do [ -n "$(pbpaste)" ] && break; sleep 0.5; done
TXT=$(pbpaste)
echo "copy-text returned: $TXT"
check "Copy Text returns the image's text" 'echo "$TXT" | grep -q "4721" && echo "$TXT" | grep -qi "lens"'
sock 'edit\t/tmp/lens-known.png' 5 >/dev/null; sleep 1.5
screencapture -x ~/lens/runs/screenshot-editor.png
check "edit opens the picture in the editor" 'tail -5 $SHOTLOG | grep -q "opened 1 picture(s) in the editor"'
~/lens/bin/keytap 53; sleep 0.8

# 4. kill -9 -> Lens restarts it (1 s)
OLD=$(shotpid)
kill -9 $OLD; sleep 0.3
check "the helper is gone" '! kill -0 $OLD 2>/dev/null'
NEW=$(waitshot 40)
check "Lens restarted lens-shot with a new pid" '[ -n "$NEW" ] && [ "$NEW" != "$OLD" ]'
check "the new one is Lens's child too" '[ "$(ps -o ppid= -p $NEW | tr -d " ")" = "$LENSPID" ]'
check "Lens logged the exit and the restart" 'new | grep -q "lens-shot pid $OLD exited" && new | grep -q "restarting in 1 s"'

# 5. Hyper+X: the overlay is shown (lens-shot logs the hotkey latency), Esc closes it
MARK=$(wc -l < $SHOTLOG)
~/lens/bin/keytap 7 hyper; sleep 2
screencapture -x ~/lens/runs/screenshot-overlay.png
check "Lens sent screenshot to lens-shot" 'new | grep -q "shot: screenshot: ok"'
check "lens-shot logged the overlay shown" 'tail -n +$((MARK+1)) $SHOTLOG | grep -q "hotkey: screenshot recv->shown"'
check "lens-shot is busy while the overlay is up" '[ "$(sock state 3 | grep -c "\"screenshotBusy\":true")" = 1 ]'
~/lens/bin/keytap 53; sleep 1
check "Esc closes the overlay" '[ "$(sock state 3 | grep -c "\"screenshotBusy\":false")" = 1 ]'

# 6. Quit: lens-shot goes with Lens
pkill -x Lens; sleep 1.5
check "lens-shot stops when Lens quits" '! pgrep -x lens-shot >/dev/null'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
