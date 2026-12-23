# gp-g3 (visual: screenshots only, read them): changed-word highlights over the brightest (07) and darkest (06) bundled photo: 1 fix, 3 fixes, a heavy rewrite, a Markdown result
# ("Rewritten"), Show original ⌘D. Seeded unseen history entries show the rewrite and the Markdown result without an AI agent.
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x -t jpg ~/lens/runs/gp-g3-$1.jpg; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
H=/tmp/gp-gh3.json; R=/tmp/gp-gr3
export LENS_GRAMMAR_AGENT=stub LENS_GRAMMAR_HISTORY=$H LENS_GRAMMAR_RESULTS=$R
open_grammar() { ~/lens/bin/keytap 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.5; }
close_palette() { key 53; key 53; key 53; }
seed() { rm -rf $H $R; python3 -I - <<PY
import json, datetime
now = datetime.datetime.utcnow().replace(microsecond=0)
def iso(d): return d.strftime('%Y-%m-%dT%H:%M:%SZ')
def e(i, secs, orig, pol, dur):
    return {"id": i, "createdAt": iso(now - datetime.timedelta(seconds=secs)), "durationSeconds": dur, "engine": "sonnet", "isDraft": False,
            "isRunning": False, "original": orig, "polished": pol, "unseen": True, "usedThread": False}
heavy = e("11111111-0000-0000-0000-000000000001", 30,
  "hey so about the thing we talked about, i think we should maybe move the launch cause the vendor aint ready and also the numbers dont look great, lets chat tmrw and decide what to do about it",
  "Hi team,\n\nThe vendor is not ready, and the latest numbers are weaker than we hoped, so I suggest we move the launch date. Can we meet tomorrow to decide on the new timeline?\n\nThanks", 2.4)
md = e("11111111-0000-0000-0000-000000000002", 10,
  "status update the build is green the review is open the release is next week",
  "## Status\n\nThe build is green and the review is open.\n\n- Done: the build\n- Next: the review\n- Later: the release next week", 1.9)
json.dump({"entries": [md, heavy]}, open("$H", "w"))
PY
}
for P in 07-lake-tazawa-and-kansa-g-20210213 06-cherry-blossoms-along-the-moat-of-hirosa; do
  N=${P%%-*}
  printf '[theme]\nphoto = "%s.jpg"\n' $P > /tmp/gp-ph-$N.toml; cat ~/lens/test.toml >> /tmp/gp-ph-$N.toml
  seed; defaults delete dev.danielbaker.lens grammarEngineV2 2>/dev/null
  relaunch /tmp/gp-ph-$N.toml; reset_desktop; osascript -e 'tell application "Finder" to make new Finder window' -e 'tell application "Finder" to activate'; sleep 1
  START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
  # 1. the newest unseen = the Markdown result, then the heavy rewrite
  printf 'x' | pbcopy
  open_grammar; sleep 1; snap $N-1-markdown
  key 2 cmd; sleep 0.5; snap $N-1b-markdown-original   # ⌘D
  close_palette
  open_grammar; sleep 1; snap $N-2-heavy-rewrite
  key 2 cmd; sleep 0.5; snap $N-2b-heavy-original
  close_palette
  # 2. fresh polishes: 1 fix and 3 fixes
  printf 'teh cat sat on the mat and looked at the dog for a long time today' | pbcopy
  open_grammar; key 36 cmd; sleep 1.5; snap $N-3-one-fix
  printf 'teh quick fox will recieve teh package before teh deadline passes' | pbcopy
  key 45 cmd; sleep 0.3; key 9 cmd; sleep 0.3; key 36 cmd; sleep 1.5; snap $N-4-three-fixes
  key 2 cmd; sleep 0.5; snap $N-4b-three-fixes-original
  close_palette
done
osascript -e 'tell application "Finder" to close every window'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
