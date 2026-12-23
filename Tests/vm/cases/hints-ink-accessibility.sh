# hints-ink (visual: read the screenshots): hints on the brightest (07) and darkest (06) bundled photo on Tools, both Recent tabs, the SSH panel
# and Grammar; Reduce Transparency and Increase Contrast each (restored at the end); ⌘/ and Hyper+/ show no ⌘, row.
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x -t jpg ~/lens/runs/hints-ink-$1.jpg; }
key() { ~/lens/bin/keytap "$@"; sleep 0.5; }
export LENS_GRAMMAR_AGENT=stub LENS_GRAMMAR_HISTORY=/tmp/gp-gh6.json LENS_GRAMMAR_RESULTS=/tmp/gp-gr6 LENS_RECENT=~/lens/recent-test.json
rm -rf /tmp/gp-gh6.json /tmp/gp-gr6
tabs() {  # $1 = tag: Tools, SSH panel, Recent Files, Recent Screenshots, Grammar
  osascript -e 'tell application "Finder" to activate' -e 'tell application "Finder" to make new Finder window'; sleep 1
  key 1 hyper; sleep 1.5; snap $1-tools
  ~/lens/bin/typekeys "ssh"; sleep 0.5; key 36; sleep 1.5; snap $1-ssh; key 53; key 53; key 53; sleep 0.5
  key 1 hyper; sleep 1.2; key 48; sleep 1; snap $1-recent-files
  key 48; sleep 1; snap $1-recent-shots; key 53; key 53; key 53; sleep 0.5
  printf 'teh cat will recieve it' | pbcopy
  key 1 hyper; sleep 1.5; ~/lens/bin/typekeys "grammar"; sleep 0.5; key 36; sleep 1.2; key 36 cmd; sleep 1.5; snap $1-grammar
  key 53; key 53; key 53; reset_desktop
}
for P in 07-lake-tazawa-and-kansa-g-20210213 06-cherry-blossoms-along-the-moat-of-hirosa; do
  N=${P%%-*}; printf '[theme]\nphoto = "%s.jpg"\n' $P > /tmp/hints-ink-$N.toml; cat ~/lens/test.toml >> /tmp/hints-ink-$N.toml
  relaunch /tmp/hints-ink-$N.toml; reset_desktop; sleep 1; tabs p$N
done
# the photo 06 setup is kept for the accessibility settings
for S in reduceTransparency increaseContrast; do
  defaults write com.apple.universalaccess $S -bool true; killall cfprefsd 2>/dev/null; sleep 1
  relaunch /tmp/hints-ink-06.toml; reset_desktop; sleep 1; tabs $S
  defaults delete com.apple.universalaccess $S 2>/dev/null; killall cfprefsd 2>/dev/null; sleep 1
done
relaunch /tmp/hints-ink-07.toml; reset_desktop
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
osascript -e 'tell application "Finder" to activate' -e 'tell application "Finder" to make new Finder window'; sleep 1
key 1 hyper; sleep 1.2; key 44 cmd; sleep 1; snap keys-cmd-slash
key 53; key 53; key 53; sleep 0.5
key 44 hyper; sleep 1.5; snap keys-hyper-slash; key 53; key 53; key 53
echo "  reduceTransparency now: $(defaults read com.apple.universalaccess reduceTransparency 2>&1 | tail -1)"
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
