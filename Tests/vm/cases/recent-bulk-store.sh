# gp-r1: Recent Files: an unzip of 600 files is ONE row (own files still listed), ⏎ opens the folder; a few files saved one by one stay
# separate; an existing big recent.json loads; each Lens start's Spotlight cross-check logs at most one MISS line.
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x -t jpg ~/lens/runs/gp-r1-$1.jpg; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
STORE=~/lens/gp-recent.json; export LENS_RECENT=$STORE
pkill -x Lens; sleep 2; T0=$(date +%s); rm -rf $STORE ~/Downloads/gp-x ~/Downloads/gp-seq ~/Downloads/own-*.txt /tmp/gp-src ~/lens/gp-bulk.zip
mkdir -p /tmp/gp-src/pkg/sub; for i in $(seq 1 600); do echo "file $i" > /tmp/gp-src/pkg/sub/f$i.txt; done
(cd /tmp/gp-src && zip -qr ~/lens/gp-bulk.zip pkg); rm -rf /tmp/gp-src
mkdir -p ~/Downloads; sleep 3
relaunch ~/lens/recent.toml; reset_desktop; sleep 3
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
# 1. the unzip, with two own files saved while it runs
echo mine1 > ~/Downloads/own-before.txt; sleep 1.2
mkdir -p ~/Downloads/gp-x; unzip -q ~/lens/gp-bulk.zip -d ~/Downloads/gp-x; echo mine2 > ~/Downloads/own-after.txt
check "600 files were unzipped" '[ "$(find ~/Downloads/gp-x -type f | wc -l | tr -d " ")" = 600 ]'
sleep 8
osascript -e 'tell application "Finder" to activate' -e 'tell application "Finder" to make new Finder window'; sleep 1
key 15 hyper; sleep 1.5; snap 1-recent
new | grep "recent: palette:" | tail -1 | cut -c1-200
check "Recent opened on Recent Files" 'new | grep -q "recent: palette:"'
python3 -I - $STORE <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
b=d.get("bursts") or []
print("  bursts:", [(x["folder"].split("/")[-1], x["count"]) for x in b])
n=[e["path"].split("/")[-1] for e in d["entries"] if "/gp-x/" in e["path"]]
print("  entries inside gp-x:", len(n))
print("  own files:", sorted(e["path"].split("/")[-1] for e in d["entries"] if "/own-" in e["path"]))
PY
check "the unzip is one burst row (600 files), not 600 rows" 'python3 -I -c "
import json; d=json.load(open(\"$STORE\")); b=[x for x in d.get(\"bursts\",[]) if \"/gp-x\" in x[\"folder\"] and x[\"at\"]>=$T0]
n=[e for e in d[\"entries\"] if \"/gp-x/\" in e[\"path\"] and e[\"path\"].count(\"/\")>=7]; raise SystemExit(0 if len(b)==1 and b[0][\"count\"]==600 and len(n)==0 else 1)"'
check "own files are still listed" 'python3 -I -c "
import json; d=json.load(open(\"$STORE\")); names={e[\"path\"].split(\"/\")[-1] for e in d[\"entries\"]}; raise SystemExit(0 if {\"own-before.txt\",\"own-after.txt\"} <= names else 1)"'
~/lens/bin/typekeys "gp-x/pkg/sub"; sleep 0.8; snap 2-burst-row
key 36; sleep 2; snap 3-opened
check "⏎ on the burst row opens the folder in Finder" 'osascript -e "tell application \"Finder\" to get name of front window" | grep -qx "sub"'
key 53; key 53; reset_desktop

# 2. a few files saved one by one stay separate rows
mkdir -p ~/Downloads/gp-seq; for i in 1 2 3 4 5; do echo $i > ~/Downloads/gp-seq/seq$i.txt; sleep 1.3; done; sleep 4
check "5 files saved one by one: 5 separate entries, no burst" 'python3 -I -c "
import json; d=json.load(open(\"$STORE\")); n=[e for e in d[\"entries\"] if \"/gp-seq/\" in e[\"path\"]]; b=[x for x in d.get(\"bursts\",[]) if x[\"folder\"].endswith(\"gp-seq\")]
raise SystemExit(0 if len(n)==5 and not b else 1)"'

# 3. two more starts: each start's cross-check (20 s after launch) logs at most one MISS line
for R in 1 2; do
  relaunch ~/lens/recent.toml; sleep 28
  NM=$(new | grep -c "recent: MISS"); echo "  start $R: MISS lines so far: $NM"
done
check "at most one MISS line per cross-check (2 starts)" '[ "$(new | grep -c "recent: MISS")" -le 2 ]'
check "the cross-check ran (doctor counts it)" 'LENS_CONFIG=~/lens/recent.toml lrun 25 doctor | grep -E "Recent Files" | grep -q "cross-check"'

# 4. an existing big recent.json (9000 entries) loads
python3 -I - ~/lens/gp-big.json <<'PY'
import json,sys,time
now=time.time(); es=[{"at": now-i*20, "path": "/private/tmp/gp-big/d%d/file%d.txt"%(i%50,i), "why":"created"} for i in range(9000)]
json.dump({"entries":es,"version":1}, open(sys.argv[1],"w"))
PY
export LENS_RECENT=~/lens/gp-big.json
relaunch ~/lens/recent.toml; sleep 6
START=$(wc -l < $LOG)
osascript -e 'tell application "Finder" to activate'; sleep 1
key 15 hyper; sleep 2; snap 4-big
check "the big store loaded: Recent opens with rows" 'new | grep "recent: palette:" | tail -1 | grep -qE "palette: [0-9]+ rows"'
new | grep -E "recent: palette:|hotkey: palette recv" | tail -2 | cut -c1-160
key 53; key 53
rm -rf ~/Downloads/gp-x ~/Downloads/gp-seq ~/Downloads/own-*.txt ~/lens/gp-bulk.zip ~/lens/gp-big.json
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
