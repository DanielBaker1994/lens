# gp-g4: the clipboard after every copy path of a Markdown result: plain text types only (HTML only for "Copy for Email", with no
# highlight styling), never RTF / attributed text; ⌘C on the result pane and the context menu included.
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x -t jpg ~/lens/runs/gp-g4-$1.jpg; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
H=/tmp/gp-gh4.json; R=/tmp/gp-gr4; rm -rf $H $R
export LENS_GRAMMAR_AGENT=stub-md LENS_GRAMMAR_HISTORY=$H LENS_GRAMMAR_RESULTS=$R
install_stubs
defaults delete dev.danielbaker.lens grammarEngineV2 2>/dev/null
relaunch; reset_desktop; osascript -e 'tell application "Finder" to make new Finder window' -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
pbtypes() { osascript -l JavaScript -e 'ObjC.import("AppKit"); var t=$.NSPasteboard.generalPasteboard.types, o=[]; for (var i=0;i<t.count;i++) o.push(ObjC.unwrap(t.objectAtIndex(i))); o.join(",")'; }
pbdata() { osascript -l JavaScript -e 'ObjC.import("AppKit"); var d=$.NSPasteboard.generalPasteboard.dataForType("'$1'"); d.isNil() ? "" : ObjC.unwrap($.NSString.alloc.initWithDataEncoding(d,4))'; }
printf 'teh status update recieve' | pbcopy
~/lens/bin/keytap 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.5
key 36 cmd; sleep 2; snap 1-md-result
check "a Markdown result: Copy for Email / Webex / Markdown offered" 'new | grep -q "polished in"'
P=$(~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'); set -- ${=P}; PX=$1; PY=$2; PW=$3; PH=$4
bad() { echo "$1" | grep -qiE "rtf|attributed|NSRTF|flat"; }
for F in email webex markdown plain; do
  printf 'sentinel' | pbcopy
  L dev-choose "copy:$F" >/dev/null 2>&1; sleep 1
  T=$(pbtypes); echo "  copy:$F → $T"
  if [ $F = plain ]; then continue; fi
  check "copy:$F: clipboard changed and has no RTF / attributed type" '[ "$(pbpaste)" != sentinel ] && ! bad "$T"'
  if [ $F = email ]; then H1=$(pbdata public.html); check "copy:email: HTML has no highlight styling" '! echo "$H1" | grep -qiE "background|underline|text-decoration|font-weight: *600"'; fi
done
for K in "ctrl|⌃C" "cmd+shift|⌘⇧C"; do
  M=${K%%|*}; N=${K##*|}
  printf 'sentinel' | pbcopy; ~/lens/bin/keytap 8 $M; sleep 1; T=$(pbtypes); echo "  $N → $T"
  check "$N: clipboard changed, no RTF / attributed type" '[ "$(pbpaste)" != sentinel ] && ! bad "$T"'
done
# ⌘C with the result pane focused (a click in it), the selected words of the result
printf 'sentinel' | pbcopy
~/lens/bin/click $((PX + PW / 2)) $((PY + PH * 70 / 100)); sleep 0.6; ~/lens/bin/keytap 0 cmd; sleep 0.4; ~/lens/bin/keytap 8 cmd; sleep 1; T=$(pbtypes); echo "  ⌘C → $T"
check "⌘C on the result: clipboard changed, no RTF / attributed type" '[ "$(pbpaste)" != sentinel ] && ! bad "$T"'
# context menu: right-click the result, then the Copy item
printf 'sentinel' | pbcopy
~/lens/bin/rclick $((PX + PW / 2)) $((PY + PH * 70 / 100)); sleep 0.8; snap 2-context-menu
for V in 'menu item "Copy" of menu 1 of text area 1 of scroll area 2 of group 1 of window 1' 'menu item "Copy" of menu 1 of window 1' 'menu item "Copy" of menu 1 of menu bar 1'; do
  osascript -e "tell application \"System Events\" to tell process \"Lens\" to click $V" >/dev/null 2>&1 && { echo "  context menu clicked via: $V"; break; }
done
sleep 0.8; T=$(pbtypes); echo "  context menu Copy → $T"
check "context menu Copy: clipboard changed, no RTF / attributed type" '[ "$(pbpaste)" != sentinel ] && ! bad "$T"'
new | grep "clipboard types" | sed 's/.*clipboard types/  logged: clipboard types/'
~/lens/bin/keytap 53; ~/lens/bin/keytap 53; ~/lens/bin/keytap 53
osascript -e 'tell application "Finder" to close every window'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
