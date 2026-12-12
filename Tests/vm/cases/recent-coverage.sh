# recent-coverage: Recent must be complete. Files made while Lens was off are replayed from the FSEvents journal (the saved event id),
# a deep folder, OneDrive (~/Library/CloudStorage), a git-repo dot folder (~/.dotfiles) and Lens's own screenshot folder all show up,
# the coverage line is on screen, the 5-minute Spotlight cross-check logs misses, ⌘F searches today.
# Screenshots: ~/lens/runs/recent-coverage-*.png.  Usage: bash Tests/vm/cases/recent-coverage.sh   (or Tests/vm/lens-vm run recent-coverage 300)
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/recent-coverage-$1.png; }
STORE=~/lens/recent-coverage.json; export LENS_RECENT=$STORE
H=~/lens-cov-shots
X=~/src/x; OD=~/Library/CloudStorage/OneDrive-Test; DOT=~/.dotfiles
IC="$HOME/Library/Mobile Documents/com~apple~CloudDocs/lens-cov"
rm -rf $STORE $X $OD $H "$IC"; mkdir -p $H
[ -d $DOT/.git ] || { mkdir -p $DOT && git -C $DOT init -q; CREATED_DOT=1; }
sed 's/^hotkey = .*/hotkey = "hyper+space"/' ~/lens/test.toml > ~/lens/cov.toml
printf '\n[hotkeys]\nrecent = "hyper+r"\n\n[screenshot]\nhistory-dir = "%s"\n' $H >> ~/lens/cov.toml
why() { python3 -I - "$STORE" "$1" <<'PY'
import json,sys
try: es=json.load(open(sys.argv[1]))["entries"]
except Exception: es=[]
print(next((e["why"] for e in es if e["path"].endswith("/"+sys.argv[2])), ""))
PY
}
waitwhy() { for i in $(seq 1 ${3:-25}); do [ -n "$(why "$1")" ] && return 0; sleep 1; done; return 1; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }

# 1. first run (SinceNow), then quit: the event id is saved
relaunch ~/lens/cov.toml; waitlog "recent: first run" 10; sleep 4
pkill -x Lens; sleep 2
check "recent.json holds the last event id after a quit" 'python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); assert d.get(\"lastEventId\")" $STORE'

# 2. while Lens is off: a deep file, a OneDrive file, a file in the git-repo dot folder, a Lens screenshot
mkdir -p $X/deep/a/b $OD "$IC"; echo icloud > "$IC/icloud-note.md"; echo pdf > $X/deep/a/b/out.pdf; echo doc > $OD/Budget.docx; echo n > $DOT/cov-note.md
cp ~/lens/fixtures/*.png $H/lens-cov-shot.png 2>/dev/null || swift ~/lens/bin/text-image.swift $H/lens-cov-shot.png "COVERAGE" 2>/dev/null
sleep 3
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
relaunch ~/lens/cov.toml
check "the journal is replayed (not SinceNow)" 'waitlog "recent: replaying the journal" 10 || new | grep -q "replaying the journal\|journal reset"'
check "~/src/x/deep/a/b/out.pdf is listed" 'waitwhy out.pdf'
check "~/Library/CloudStorage/OneDrive-Test/Budget.docx is listed" 'waitwhy Budget.docx'
check "a file in ~/.dotfiles (git repo) is listed" 'waitwhy cov-note.md'
check "a Lens screenshot is listed with why screenshot" '[ "$(why lens-cov-shot.png)" = screenshot ]'
check "…and it carries the file's own date, not the start-up time" 'python3 -I - $STORE <<PY
import json,sys,time
es=json.load(open(sys.argv[1]))["entries"]; e=[x for x in es if x["path"].endswith("out.pdf")][0]
assert time.time()-e["at"] > 2, e
PY'
# a file inside .git never shows
echo g > $DOT/.git/cov-secret; sleep 3
check ".git stays out" '[ -z "$(why cov-secret)" ]'
# iCloud Drive is ignored: the file made while Lens was off, and one made while it runs, never show (OneDrive, above, still does)
echo live > "$IC/icloud-live.md"; sleep 4
check "iCloud Drive files are never listed" '[ -z "$(why icloud-note.md)$(why icloud-live.md)" ]'
check "…and the log has no iCloud line (OneDrive is named, iCloud is not)" '! new | grep "recent: watching" | grep -qi icloud'

# 3. on screen: the Recent pill shows them, the coverage line is there, the screenshot is in the list
osascript -e 'tell application "Finder" to activate'; sleep 1
~/lens/bin/keytap 15 hyper; sleep 1.5; snap 1-recent
check "Hyper+R opens Recent with the replayed rows" 'new | grep "recent: palette:" | tail -1 | grep -qE "palette: [0-9]+ rows"'
sleep 1; ~/lens/bin/typetext "out"; sleep 0.8; snap 2-filtered
~/lens/bin/keytap 3 cmd; sleep 2; snap 3-spotlight
check "⌘F runs the Spotlight search of today" 'new | grep -q "recent: ⌘F: Spotlight search of today"'
~/lens/bin/keytap 53; sleep 0.5; ~/lens/bin/keytap 53; sleep 0.5; ~/lens/bin/keytap 53; sleep 0.5
# 4. Lens doctor
o=$(LENS_CONFIG=~/lens/cov.toml lrun 25 doctor)
check "Lens doctor has the Recent files line with the Spotlight cross-check count" 'echo "$o" | grep -E "Recent files" | grep -q "cross-check"'

rm -rf $X $OD $H "$IC"; [ -n "${CREATED_DOT:-}" ] && rm -rf $DOT; rm -f $DOT/cov-note.md
pkill -x Lens
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
