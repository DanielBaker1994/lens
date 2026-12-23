# g.sh: guest helpers (source it in the VM). Usage: . ~/lens/bin/g.sh; relaunch; owa reply; focusbody; L dev-run ID; waitlog "paste: done"; shot NAME
L() { ~/lens/Lens.app/Contents/MacOS/Lens "$@"; }
LOG=~/Library/Logs/lens/lens.log
# mdgen stub only; rex is the real one (Rex.app is installed in the VM: Lens finds it in the app, no stub)
install_stubs() { mkdir -p ~/.local/bin; cp ~/lens/bin/mdgen ~/.local/bin/; chmod +x ~/.local/bin/mdgen; }
relaunch() { pkill -x Lens; sleep 0.5; (LENS_DEV=1 LENS_CONFIG=${1:-$HOME/lens/test.toml} nohup ~/lens/Lens.app/Contents/MacOS/Lens >/tmp/lens.out 2>&1 &); sleep 2.5; }
serve() { lsof -iTCP:8733 -sTCP:LISTEN >/dev/null 2>&1 || (cd ~/lens/fixtures && nohup ~/py/bin/python3 -m http.server 8733 --bind 127.0.0.1 >/dev/null 2>&1 &); sleep 0.5; }
owa() { osascript -e 'tell application "Google Chrome" to quit' 2>/dev/null; sleep 1; open -na "Google Chrome" --args --no-first-run --no-default-browser-check --disable-gpu --user-data-dir=/tmp/chrome-lens --app="http://127.0.0.1:8733/outlook-web-compose.html?u=outlook.office.com&r=$RANDOM#$1"; sleep 6; }
focusbody() { osascript -e 'tell application "Google Chrome" to activate'; sleep 0.5; ~/lens/bin/axfocus "$(pgrep -x 'Google Chrome' | head -1)" "Message body" >/dev/null; sleep 0.4; }
waitlog() { for i in $(seq 1 ${2:-40}); do sleep 1; tail -4 $LOG | grep -qE "$1" && return 0; done; echo "waitlog: no '$1'"; return 1; }
shot() { screencapture -x ~/lens/shots/$1.png; }
# answer Lens's ssh passphrase panel like a person: wait until Lens logs that the panel has the keyboard (key window of
# the active app), then type the passphrase + Return. Usage: answer_askpass PASS [seconds]
answer_askpass() { local n=$(wc -l < $LOG); for i in $(seq 1 $(( ${2:-20} * 5 ))); do perl -e 'select undef,undef,undef,0.2'; tail -n +$((n+1)) $LOG | grep -q "askpass: panel has the keyboard" && { ~/lens/bin/typetext "$1"; ~/lens/bin/keytap 36; echo "askpass answered after $((i/5)).$((i%5*2))s"; return 0; }; done; echo "askpass: no dialog"; return 1; }
# kill whatever an earlier case left running (stuck transfers, dialogs, consent prompts); keeps the menu bar Lens
cleanup() { pkill -f "Lens run" 2>/dev/null; pkill -x scp 2>/dev/null; pkill -f "MacOS/Lens Enter" 2>/dev/null; pkill -f "ssh .*-fN" 2>/dev/null; pkill -f answer_askpass 2>/dev/null; pkill -x UserNotificationCenter 2>/dev/null; pkill osascript 2>/dev/null; reset_desktop; true; }
# close stray Finder/Terminal windows and notification banners so Quit a Stuck App, SCP and screenshots start from a clean desktop
reset_desktop() {
  osascript -e 'tell application "Finder" to close every window' >/dev/null 2>&1 || true
  osascript -e 'if application "Terminal" is running then tell application "Terminal" to close every window' >/dev/null 2>&1 || true
  pkill -x UserNotificationCenter 2>/dev/null || true
}
# build Lens.app inside the VM reusing the persistent ~/Library/Caches/LensBuild Swift+Rust cache, then install into ~/lens/Lens.app
vm_build() {
  make app SIGN_ID=- && rsync -a --delete "$HOME/Library/Caches/LensBuild/Lens.app/" "$HOME/lens/Lens.app/"
}
# run a Lens CLI command with a limit (no timeout(1) in the VM): lrun SECONDS ARGS
lrun() { local t=$1; shift; perl -e 'alarm shift; exec @ARGV' $t ~/lens/Lens.app/Contents/MacOS/Lens "$@" 2>&1 | grep -v IOService; }
