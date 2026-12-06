# scp-reuse: two downloads from utm. The first asks the passphrase once (typed into Lens's panel, no click);
# the second reuses the shared connection: no panel. Prints PASS/FAIL per check. Usage: Tests/vm/lens-vm run scp-reuse 150
. ~/lens/bin/g.sh
ssh -o ControlPath=$HOME/Library/Caches/lens/cm/%C -O exit utm 2>/dev/null   # start with no shared connection
rm -f ~/Downloads/hostname*(N) ~/Downloads/os-release*(N)
open -a Terminal; sleep 1                                                       # scp rows belong to terminals
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
for f in /etc/hostname /etc/os-release; do
  n=$(wc -l < $LOG)
  answer_askpass lens-pass 15 > /tmp/ap.out 2>&1 & A=$!
  S=$(date +%s); lrun 60 run path-scp-down --entity $f --pick utm
  kill $A 2>/dev/null; wait $A 2>/dev/null
  tail -n +$((n+1)) $LOG > /tmp/scp-$(basename $f).log
  echo "$f: $(( $(date +%s)-S )) s, $(cat /tmp/ap.out)"
done
H=/tmp/scp-hostname.log O=/tmp/scp-os-release.log
check "1st download asks once"            '[ $(grep -c "askpass: ask" $H) = 1 ]'
check "1st download opens the connection" 'grep -q "scp: opened a shared connection" $H'
check "2nd download asks nothing"         '! grep -q "askpass: ask" $O'
check "2nd download reuses it"            'grep -q "scp: reusing the open connection" $O && ! grep -q "ControlMaster=yes" $O'
check "both files land"                   '[ -s ~/Downloads/hostname ] && [ -s ~/Downloads/os-release ]'
check "no ssh left waiting"               '! pgrep -qf "bash -c ssh .*-fN" && ! pgrep -qf "MacOS/Lens Enter"'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
