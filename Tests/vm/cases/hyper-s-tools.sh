# gp-hyper: Hyper+S (and Lens button / menu are unit-guarded) always opens Tools, also after running something on each Recent tab;
# Hyper+S while open = next tab; the first 7 rows are the same in Finder, Terminal, Outlook Web and Chrome.
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/gp-hyper-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
defaults delete dev.danielbaker.lens lens.palette.lastPill 2>/dev/null
relaunch; reset_desktop; osascript -e 'tell application "Finder" to activate'; sleep 1
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
lastopen() { new | grep "pill: opened on" | tail -1; }
rows7() { new | grep "show:" | tail -1 | sed 's/.*→ //' | tr ' ' '\n' | head -7 | tr '\n' ' '; }
mkdir -p ~/lens-gp; echo hi > ~/lens-gp/a.txt; sleep 2   # one fresh row for Recent Files

# 1. each Recent tab: run something there, then Hyper+S opens Tools
key 1 hyper; sleep 1
check "Hyper+S opens Tools" 'lastopen | grep -q "opened on tools"'
key 48; sleep 0.8; snap 1-recent-files
check "Tab → Recent Files" 'new | grep "pill: →" | tail -1 | grep -q recent'
~/lens/bin/keytap 8 cmd+shift; sleep 0.8; key 53; key 53; sleep 0.5      # ⌘⇧C copies the file: something was run on this tab
check "…ran ⌘⇧C copy file on Recent Files (palette closed)" '[ -z "$(lens_palette)" ]'
key 1 hyper; sleep 1; snap 2-after-recent-files
check "Hyper+S after Recent Files opens Tools, not Recent" 'lastopen | grep -q "opened on tools"'
key 48; key 48; sleep 0.8; snap 3-recent-screenshots
check "Tab Tab → Recent Screenshots" 'new | grep "pill: →" | tail -1 | grep -q screenshots'
~/lens/bin/keytap 8 cmd+shift; sleep 0.8; key 53; key 53; sleep 0.5
key 1 hyper; sleep 1; snap 4-after-screenshots
check "Hyper+S after Recent Screenshots opens Tools" 'lastopen | grep -q "opened on tools"'
# 2. again = next tab
key 1 hyper; sleep 0.8
check "Hyper+S again → Recent Files" 'new | grep "pill: →" | tail -1 | grep -q recent'
key 1 hyper; sleep 0.8
check "…again → Recent Screenshots" 'new | grep "pill: →" | tail -1 | grep -q screenshots'
key 1 hyper; sleep 0.8
check "…again → Tools" 'new | grep "pill: →" | tail -1 | grep -q tools'
key 53; key 53; sleep 0.5

# 3. rows 1–7 in four apps
ref=""
for app in Finder Terminal OWA Chrome; do
  reset_desktop
  case $app in
    Finder) osascript -e 'tell application "Finder" to make new Finder window' -e 'tell application "Finder" to activate' ;;
    Terminal) open -a Terminal; sleep 2; osascript -e 'tell application "Terminal" to activate' ;;
    OWA) serve; owa new; focusbody ;;
    Chrome) osascript -e 'tell application "Google Chrome" to quit' 2>/dev/null; sleep 1; serve; open -na "Google Chrome" --args --no-first-run --user-data-dir=/tmp/chrome-lens --app="http://127.0.0.1:8733/README.md"; sleep 5; osascript -e 'tell application "Google Chrome" to activate' ;;
  esac
  sleep 1.5
  # a fresh start offset for this app
  START=$(wc -l < $LOG)
  key 1 hyper; sleep 1.5; snap 5-$app
  r=$(rows7); echo "  $app rows: $r"
  check "$app: Hyper+S opens Tools" 'lastopen | grep -q "opened on tools"'
  check "$app: seven tool rows" '[ "$(echo $r | wc -w | tr -d " ")" = 7 ]'
  if [ -z "$ref" ]; then ref="$r"; else check "$app: rows 1–7 equal Finder's" '[ "$r" = "$ref" ]'; fi
  key 53; key 53; sleep 0.5
done
osascript -e 'tell application "Google Chrome" to quit' 2>/dev/null
rm -rf ~/lens-gp
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
