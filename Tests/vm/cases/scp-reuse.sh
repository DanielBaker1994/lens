# scp-reuse: two downloads from utm-ubuntu. The first asks the passphrase once (typed into Lens's dialog, no click);
# the second reuses the shared connection: no dialog, much faster. Usage: Tests/vm/lens-vm run scp-reuse 150
. ~/lens/bin/g.sh
ssh -o ControlPath=$HOME/Library/Caches/lens/cm/%C -O exit utm 2>/dev/null   # start with no shared connection
rm -f ~/Downloads/hostname* ~/Downloads/os-release*
open -a Terminal; sleep 1                                                       # scp rows belong to terminals
for f in /etc/hostname /etc/os-release; do
  (answer_askpass lens-pass 15 > /tmp/ap.out 2>&1 &)
  S=$(date +%s); lrun 60 run scp-down --pick utm --input $f
  sleep 1; echo "$f: $(( $(date +%s)-S )) s, $(cat /tmp/ap.out)"; pkill -f answer_askpass
done
ls ~/Downloads | grep -E "hostname|os-release"
grep -E "scp: (reusing|opened)" ~/Library/Logs/lens/lens.log | tail -2 | cut -c21-120
