# activity: background jobs end to end. Finder uploads run as jobs (progress from scp's meter, Cancel kills scp,
# a third upload to the same host queues), a background command, a failing one, and Esc sending a running action to
# the background. Prints PASS/FAIL per check; screenshots in ~/lens/shots/act-*.png.
# Needs the ssh alias `selftest` (this VM's own sshd: see Tests/vm/README.md). Usage: Tests/vm/lens-vm run activity 240
. ~/lens/bin/g.sh
export LENS_CONFIG=~/lens/test.toml
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
state() { L jobs | grep -F "$1" | head -1 | awk '{print $1}'; }   # newest job whose title has $1 (no python in the VM)
D=~/lens-act; rm -rf $D; mkdir -p $D
for n in a b c; do mkfile -n 4g $D/big-$n.bin; done            # sparse: no disk used; uploads go to /dev/null
rm -f ~/Library/Application\ Support/lens/activity.json
relaunch
finder_select() { open -R "$D/$1"; sleep 2; }   # reveal + select in Finder (no Apple Events: no consent prompt over ssh)
upload() {   # upload FILE via Finder → finder-scp → host selftest → folder /dev/null
  finder_select $1
  L dev-run finder-scp; sleep 2; L dev-choose selftest; sleep 1.5; L dev-choose /dev/null; sleep 1
}

# 1. an upload runs in the background with live progress
upload big-a.bin
sleep 3; shot act-upload-running
check "upload is a running job"            '[ "$(state big-a.bin)" = running ]'
check "progress comes from scp's meter"    'L jobs | grep "big-a.bin" | grep -qE "[0-9]+%"'
L activity; sleep 1.5; shot act-activity-running
open -a Finder; sleep 0.5

# 2. Cancel kills scp
L dev-cancel; sleep 2
check "cancelled"                          '[ "$(state big-a.bin)" = cancelled ]'
check "no scp left running"                '! pgrep -x scp >/dev/null'

# 3. three uploads to one host: two run, the third waits
upload big-a.bin; upload big-b.bin; upload big-c.bin
sleep 1; L jobs > /tmp/act-q.txt
check "third upload queued (2 per host)"   'grep -q "jobs: queued (2 running on selftest): .*big-c.bin" $LOG'
grep -E "big-(a|b|c)" /tmp/act-q.txt | head -3
shot act-queue
for i in $(seq 1 60); do sleep 2; L jobs | grep -qE "^(running|queued)" || break; done
check "all three uploads done"             '[ $(L jobs | grep -cE "^done .*big-") -ge 3 ]'
check "queued one ran after a slot freed"  'grep -q "jobs: start: .*big-c.bin" $LOG'

# 4. background command (orb segment), failing command, Esc → background
L dev-run test-slow-bg; sleep 2.5; shot act-pip-running
check "background command running"         '[ "$(state "(background test)")" = running ]'
sleep 7; shot act-pip-done
check "background command done"            '[ "$(state "(background test)")" = done ]'
L dev-run test-fails; sleep 3
check "failing command failed"             '[ "$(state Failing)" = failed ]'
L dev-run test-slow-fg; sleep 1.5; ~/lens/bin/keytap 53; sleep 1
check "Esc sent it to the background"      'grep -q "jobs: to the background: Slow count (foreground" $LOG'
sleep 6
check "it finished in the background"      '[ "$(state "(foreground test)")" = done ]'
L activity; sleep 1.5; shot act-activity
check "history saved"                      '[ -s ~/Library/Application\ Support/lens/activity.json ]'
check "an output log per job"              '[ $(ls ~/Library/Caches/lens/activity | wc -l) -ge 5 ]'
# 5. a preview sent to the background comes back ready; Replace applies it only while the text is unchanged
edit_doc() { pkill -x TextEdit; sleep 0.5; printf 'hello world' > $D/doc.txt; open -a TextEdit $D/doc.txt; sleep 2.5; }
edit_doc
L dev-run test-slow-upper; sleep 1.5; ~/lens/bin/keytap 53; sleep 5.5
check "preview finished as ready"          '[ "$(state "Uppercase slowly")" = ready ]'
shot act-ready-pip
L dev-open-ready; sleep 1.5; shot act-ready-open
L dev-accept; sleep 3
check "ready result pasted"                'tail -20 $LOG | grep -q "paste: done in com.apple.TextEdit"'
check "job says applied"                   'L jobs | grep -A1 "Uppercase slowly" | grep -q "Applied in TextEdit"'
edit_doc
L dev-run test-slow-upper; sleep 1.5; ~/lens/bin/keytap 53; sleep 0.5
~/lens/bin/typetext " and more"; sleep 5
L dev-open-ready; sleep 1.5; L dev-accept; sleep 3
check "changed text: nothing pasted"       'tail -20 $LOG | grep -q "paste: aborted\|field text changed"'
check "job says not pasted"                'L jobs | grep -A1 "Uppercase slowly" | head -2 | grep -q "Not pasted"'
shot act-ready-refused
pkill -x TextEdit
rm -rf $D
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
