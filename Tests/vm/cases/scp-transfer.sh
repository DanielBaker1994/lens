# scp-transfer: scp upload + download through the real action pipeline, over the loopback alias `selftest`.
# Upload content check, ControlMaster reuse on the 2nd transfer, download into ~/Downloads with collision numbering
# ("src.txt", then "src (2).txt", never overwriting), plus `Lens servers` / `Lens jobs --json` sanity.
# Needs the ssh alias `selftest` (see Tests/vm/README.md). Leaves nothing behind in /tmp or ~/Downloads.
# Usage: Tests/vm/lens-vm run scp-transfer 120
. ~/lens/bin/g.sh
export LENS_CONFIG=~/lens/test.toml
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
D=/tmp/lens-scp-test
R=~/lens-scp-dl
DL=~/Downloads
sum() { cksum < "$1" 2>/dev/null; }
cleanup_files() { rm -rf $D $R "$DL/src.txt" "$DL/src (2).txt" "$DL/src (3).txt"; pkill -x Terminal 2>/dev/null || true; }

if ! ssh -o BatchMode=yes -o ConnectTimeout=5 selftest true 2>/dev/null; then
  echo "FAIL ssh alias 'selftest' missing or not reachable (setup: Tests/vm/README.md)"; echo "FAIL (1)"; exit 1
fi
mkdir -p $DL
if [ -e "$DL/src.txt" ] || [ -e "$DL/src (2).txt" ] || [ -e "$DL/src (3).txt" ]; then
  echo "FAIL ~/Downloads already has src*.txt (would be deleted by cleanup); move it away"; echo "FAIL (1)"; exit 1
fi
trap cleanup_files EXIT
rm -rf $D; mkdir -p $D
printf 'lens scp test %s\nline two\n' "$RANDOM" > $D/src.txt
printf 'second file %s\n' "$RANDOM" > $D/src2.txt
want=$(sum $D/src.txt); want2=$(sum $D/src2.txt)
relaunch
# test-scp-up / test-scp-down (test.toml) are apps = ["terminal"] actions: Terminal must be in front for `Lens run` to offer them
open -a Terminal; sleep 1.5

# a. upload + ControlMaster reuse
L run test-scp-up --entity "$D/src.txt" --pick selftest --input "$D/up.txt" --live > /tmp/scp-up1.out 2>&1
check "upload landed"                    '[ -f $D/up.txt ]'
check "upload content matches"           '[ "$(sum $D/up.txt)" = "$want" ]'
n=$(wc -l < $LOG)
L run test-scp-up --entity "$D/src2.txt" --pick selftest --input "$D/up2.txt" --live > /tmp/scp-up2.out 2>&1
check "second upload content matches"    '[ "$(sum $D/up2.txt)" = "$want2" ]'
check "second upload reuses the open connection" \
  'grep -q "Using the open connection" /tmp/scp-up2.out || tail -n +$((n+1)) $LOG | grep -q "reusing the open connection to selftest"'
check "first upload did not overwrite"   '[ "$(sum $D/up.txt)" = "$want" ]'

# b. download twice: collision auto-numbering, first file untouched
# Put the remote source under ~/lens-scp-dl and run from /tmp so the relative path is treated as remote by Lens,
# while scp resolves it against admin's $HOME on selftest.
rm -rf $R; mkdir -p $R; cp $D/src.txt $R/src.txt
( cd /tmp && L run test-scp-down --entity "lens-scp-dl/src.txt" --pick selftest --live ) > /tmp/scp-dn1.out 2>&1
check "download 1 lands as src.txt"      '[ "$(sum "$DL/src.txt")" = "$want" ]'
( cd /tmp && L run test-scp-down --entity "lens-scp-dl/src.txt" --pick selftest --live ) > /tmp/scp-dn2.out 2>&1
check "download 2 lands as src (2).txt"  '[ "$(sum "$DL/src (2).txt")" = "$want" ]'
check "download 2 did not overwrite 1"   '[ "$(sum "$DL/src.txt")" = "$want" ]'
check "no stray src-2 / extra copies"    '[ ! -e "$DL/src (3).txt" ] && [ ! -e "$DL/src-2.txt" ]'

# c. CLI diagnostics
check "servers lists selftest"           'L servers 2>/dev/null | grep -qx selftest'
L jobs --json 2>/dev/null | grep -v IOService > /tmp/scp-jobs.json
check "jobs --json is a JSON array"      '~/py/bin/python3 -I -c "import json,sys; d=json.load(sys.stdin); assert isinstance(d, list)" < /tmp/scp-jobs.json'

rm -f /tmp/scp-up1.out /tmp/scp-up2.out /tmp/scp-dn1.out /tmp/scp-dn2.out /tmp/scp-jobs.json
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
exit $fails
