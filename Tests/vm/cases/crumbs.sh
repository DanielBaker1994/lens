# crumbs: the header is the context on the list step, then a › breadcrumb of the task; footers name the verb;
# the set view's hint follows the app and ⏎ in a terminal types the quoted paths at the prompt (UI audit F8 / F10).
# Usage: Tests/vm/lens-vm run crumbs 150
. ~/lens/bin/g.sh; . ~/lens/bin/term.sh
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
export LENS_SETS=~/lens/sets-crumbs.json; rm -f $LENS_SETS
relaunch ~/lens/audit.toml
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
term_setup

# 1. SCP local → remote → mark 2 → ⏎ → the SCP line (Send filled) → Server → Remote path
L dev-run terminal-scp-up; sleep 1.5
~/lens/bin/keytap 49; sleep 0.2; ~/lens/bin/keytap 49; sleep 0.3
shot crumbs-1-mark
~/lens/bin/keytap 36; sleep 1.5
shot crumbs-2-server
L dev-choose selftest; sleep 1.2
shot crumbs-3-folder
~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53; sleep 0.4

# 2. Mark files → Save to… → Saved → Open here → ⏎ types the paths at the prompt
open -a Terminal; sleep 0.8
L dev-run terminal-mark-files; sleep 1.5
~/lens/bin/keytap 125; sleep 0.2; ~/lens/bin/keytap 49; sleep 0.2; ~/lens/bin/keytap 49; sleep 0.3   # Makefile, PRODUCT.pdf
~/lens/bin/keytap 36; sleep 1.2; ~/lens/bin/keytap 36; waitlog "mark: saved" 6; sleep 0.5
~/lens/bin/keytap 125; sleep 0.3; ~/lens/bin/keytap 36; sleep 1.2      # ↓ Open here
shot crumbs-4-setview
~/lens/bin/keytap 0 cmd; sleep 0.3; ~/lens/bin/keytap 36; sleep 2      # ⌘A all, ⏎ insert
check "⏎ in a terminal types the paths at the prompt" 'new | grep -q "inserted 2 path(s) at the prompt: done"'
shot crumbs-5-inserted
~/lens/bin/keytap 0 ctrl; ~/lens/bin/keytap 40 ctrl; sleep 0.3          # ⌃A ⌃K: clear the typed line
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
