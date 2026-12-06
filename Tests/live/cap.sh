# cap.sh: live-test helpers. Usage: . Tests/live/cap.sh; build; relaunch; nav reply; focusbody; shot g1; waitlog "paste: done"
LIVE=~/src/lens/Tests/live; BIN=${TMPDIR:-/tmp}/lens-live; L=~/Library/Caches/LensBuild/Lens.app/Contents/MacOS/Lens
build() { mkdir -p $BIN; for f in click axfocus wins keytap typetext mouse axcount; do swiftc -O -o $BIN/$f $LIVE/$f.swift 2>&1 | grep error; done; }
relaunch() { pkill -x Lens; sleep 0.8; open --env LENS_CONFIG=${1:-$LIVE/demo.toml} --env LENS_DEV=1 --env LENS_WEBEX_TOKEN=test-token ~/Library/Caches/LensBuild/Lens.app; sleep 2; }
dlg() { osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click button "Allow" of window 1' >/dev/null 2>&1; }
nav() { open -na "Google Chrome" --args --app="http://127.0.0.1:8733/outlook-web-compose.html?u=outlook.office.com&r=$RANDOM#$1"; sleep 3.5; }
focusbody() { osascript -e 'tell application "Google Chrome" to activate'; sleep 0.4; $BIN/axfocus "$(pgrep -x 'Google Chrome' | head -1)" "Message body" >/dev/null; sleep 0.4; }
shot() { dlg; mkdir -p ${SHOTS:-/tmp/lens-shots}; screencapture -x ${SHOTS:-/tmp/lens-shots}/$1.png; }
waitlog() { for i in $(seq 1 45); do sleep 1; dlg; tail -3 ~/Library/Logs/lens/lens.log | grep -qE "$1" && return 0; done; return 1; }
serve() { lsof -iTCP:8733 -sTCP:LISTEN >/dev/null || (cd ~/src/lens && nohup python3 -m http.server 8733 --bind 127.0.0.1 -d Tests/fixtures >/dev/null 2>&1 &); }
