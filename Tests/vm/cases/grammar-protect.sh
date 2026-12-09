# grammar-protect: the live checker never flags names, @mentions, emails, Markdown, code or identifiers, and no longer
# flags spelling at all (the mail app does), but still catches grammar. Usage: Tests/vm/lens-vm run grammar-protect 90
. ~/lens/bin/g.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
T='Hi team, Siobhan said @Aoife Ni Bhriain will restart PaymentService and order-servce tonight. The ~~deprected~~ `kubeclt` flag is gone, mail jo.smith@contoso.com or ping useStaet. We will recieve it soon. All of our APIs was down.'
B=$(~/py/bin/python3 -I -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$T")
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
serve; owa "body=$B"; focusbody; sleep 4      # keys from a shell don't reach Chrome: the page fills the body itself
shot grammar-protect-1
L=$(new | grep "writing:" | tail -1); echo "last: $L"
for w in Siobhan Bhriain PaymentService order-servce deprected kubeclt contoso useStaet recieve; do
  check "not flagged: $w" '! echo "$L" | grep -q "$w"'
done
check "grammar still caught (APIs was → were)" 'echo "$L" | grep -q "was"'
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
