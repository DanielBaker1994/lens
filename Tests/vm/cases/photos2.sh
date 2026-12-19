. ~/lens/bin/g.sh
OUT=~/lens/runs/photos2
cleanup
pkill -x TextEdit; sleep 0.5; printf ' ' > /tmp/white.txt; open -a TextEdit /tmp/white.txt; sleep 2
osascript -e 'tell application "TextEdit" to activate' -e 'tell application "System Events" to keystroke "f" using {command down, control down}' 2>/dev/null; sleep 1
hyper() { ~/lens/bin/keytap "$1" hyper; sleep 1.6; }
for P in 01-lake-kawaguchiko-fuji-maple 06-cherry-blossoms-along-the-moat-of-hirosa 10-autumn-at-hondo-ji-temple-chiba-november 11-leaves-in-autumn-and-snow 04-water-reflection-of-kinkaku-ji-temple-a; do
  N=${P%%-*}
  printf 'hotkey = "hyper+space"\nocr = false\n[theme]\nphoto = "%s.jpg"\n' $P > /tmp/ph-$N.toml
  relaunch /tmp/ph-$N.toml
  osascript -e 'tell application "TextEdit" to activate'; sleep 1
  hyper 49; screencapture -x $OUT/$N-tools.png
  ~/lens/bin/keytap 53; sleep 0.8
done
grep "photo:" $LOG | tail -12
