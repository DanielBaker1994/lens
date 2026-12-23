# paste-table: Outlook Web in front, a table on the clipboard → "Paste clipboard as table" pastes HTML into the mail.
# Screenshots: ~/lens/runs/paste-table-*.png.  Usage: Tests/vm/lens-vm run paste-table 60
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/paste-table-$1.png; }
relaunch ~/lens/test.toml
START=$(wc -l < $LOG)
new() { tail -n +$((START+1)) $LOG; }
serve; owa new; focusbody
printf 'Name\tPoints\nAda\t5\nBob\t12\n' | pbcopy
~/lens/bin/keytap 1 hyper; sleep 1.5; snap 1-tools
check "the row is offered in Outlook Web" 'new | grep "show:" | tail -1 | grep -q "paste-table-outlook"'
~/lens/bin/typekeys "clipboard as table"; sleep 0.6; snap 2-filtered
~/lens/bin/keytap 36; sleep 3; snap 3-pasted
check "it pasted into the mail" 'new | grep -q "paste: done"'
new | grep -vE "recent:|photo:" | tail -15 | cut -c1-200
[ $fails = 0 ] && echo "ALL PASS" || { echo "FAIL ($fails)"; exit 1; }
