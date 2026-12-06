# g.sh: guest helpers (source it in the VM). Usage: . ~/lens/bin/g.sh; relaunch; owa reply; focusbody; L dev-run ID; waitlog "paste: done"; shot NAME
L() { ~/lens/Lens.app/Contents/MacOS/Lens "$@"; }
LOG=~/Library/Logs/lens/lens.log
install_stubs() { mkdir -p ~/.local/bin; cp ~/lens/bin/mdgen ~/lens/bin/herdr ~/.local/bin/; chmod +x ~/.local/bin/mdgen ~/.local/bin/herdr; }
relaunch() { pkill -x Lens; sleep 0.5; (LENS_DEV=1 LENS_CONFIG=${1:-$HOME/lens/test.toml} nohup ~/lens/Lens.app/Contents/MacOS/Lens >/tmp/lens.out 2>&1 &); sleep 2.5; }
serve() { lsof -iTCP:8733 -sTCP:LISTEN >/dev/null 2>&1 || (cd ~/lens/fixtures && nohup ~/py/bin/python3 -m http.server 8733 --bind 127.0.0.1 >/dev/null 2>&1 &); sleep 0.5; }
owa() { osascript -e 'tell application "Google Chrome" to quit' 2>/dev/null; sleep 1; open -na "Google Chrome" --args --no-first-run --no-default-browser-check --disable-gpu --user-data-dir=/tmp/chrome-lens --app="http://127.0.0.1:8733/outlook-web-compose.html?u=outlook.office.com&r=$RANDOM#$1"; sleep 6; }
focusbody() { osascript -e 'tell application "Google Chrome" to activate'; sleep 0.5; ~/lens/bin/axfocus "$(pgrep -x 'Google Chrome' | head -1)" "Message body" >/dev/null; sleep 0.4; }
waitlog() { for i in $(seq 1 ${2:-40}); do sleep 1; tail -4 $LOG | grep -qE "$1" && return 0; done; echo "waitlog: no '$1'"; return 1; }
shot() { screencapture -x ~/lens/shots/$1.png; }
