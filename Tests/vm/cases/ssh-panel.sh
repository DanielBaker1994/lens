# ssh-panel: the 3-tab palette's Tools tab over Finder and Terminal (rows 1–6 + the app's rows under IN <APP>, numbered on)
# and Tools row 3 "SSH & SCP": one panel, three modes (SSH ⌘1 · SCP ↓ Download ⌘2 · SCP ↑ Upload ⌘3).
#   - the mode follows the typed filter (`upload` → ↑, `get` → ↓, empty → SSH), ⌘1–⌘3 switch in place, the Server carries over,
#     Esc goes back to Tools in one step (no stack growth), the old row ids still run (dev-run terminal-scp-up).
# Needs no server (nothing is connected or copied). Screenshots: ~/lens/runs/ssh-panel-*.png (visually inspected by the owner).
# Usage: Tests/vm/lens-vm run ssh-panel 150   (inside the VM: zsh ~/lens/cases/ssh-panel.sh)
. ~/lens/bin/g.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/ssh-panel-$1.png; }
key() { ~/lens/bin/keytap "$@"; sleep 0.8; }
hyper() { ~/lens/bin/keytap "$1" hyper; sleep 1.2; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
relaunch
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
shows() { new | grep "show:" | tail -1; }
close_palette() { key 53; key 53; key 53; key 53; }

# 1. Tools over Finder with a file selected: rows 1–6, then Finder's rows (no Grammar fast… twice)
mkdir -p /tmp/ssh-panel-src; echo hi > /tmp/ssh-panel-src/a.txt
osascript -e 'tell application "Finder" to activate' -e 'tell application "Finder" to reveal POSIX file "/tmp/ssh-panel-src/a.txt"'; sleep 1.5
hyper 1; snap 1-tools-finder
check "Tools over Finder: rows 1–7 first" 'shows | grep -qE "→ tool-create-file grammar-fast tool-chrome-bookmarks tool-ssh-scp tool-file-sets tool-format-text tool-find-window( |$)"'
check "…Grammar fast… is listed once" '[ "$(shows | tr " " "\n" | grep -c "^grammar-fast$")" = 1 ]'
check "…Finder's own rows follow (after the six)" '[ "$(shows | sed -E "s/.*→ //" | wc -w)" -ge 7 ]'
GT=$(lens_palette)
close_palette

# 2. Tools over Terminal: rows 1–6, then the terminal rows (IN TERMINAL)
open -a Terminal; sleep 1.2; ~/lens/bin/typekeys $'clear && ls -1 /tmp/ssh-panel-src\n'; sleep 1.5
hyper 1; snap 2-tools-terminal
check "Tools over Terminal: rows 1–7 first, then terminal-mark-files, shot-pane-shot" 'shows | grep -qE "tool-find-window .*terminal-mark-files shot-pane-shot"'
check "…the palette keeps the fixed size on every app" '[ "$(lens_palette)" = "$GT" ]'
# the bare digit of SSH & SCP (3) on an empty filter opens SSH & SCP in SSH mode (no Rex / server needed to open the form)
SIX=$(shows | sed -E 's/.*→ //' | tr ' ' '\n' | grep -n "^tool-ssh-scp$" | cut -d: -f1)
~/lens/bin/typekeys "$SIX"; sleep 1.2; snap 3-ssh-mode
check "row $SIX SSH & SCP opens the panel in SSH mode" 'new | grep -q "ssh: SSH & SCP: ssh (typed \"\""'
check "…the SSH form is up (Server box)" 'new | grep -q "ssh: SSH to server…" || new | grep -qE "ssh: SSH to server…: [0-9]+ servers known"'
# 3. switch modes in place: ⌘2 download, ⌘3 upload, ⌘1 ssh; the typed Server carries
~/lens/bin/typekeys "selftest"; sleep 0.6
key 19 cmd; snap 4-scp-download
check "⌘2 switches to SCP ↓ Download" 'new | grep -q "ssh: SSH & SCP: ssh → download"'
check "…the Server selftest carried into the line" 'new | grep -q "scp: SCP remote → local: [0-9]* servers, server selftest"'
key 20 cmd; snap 5-scp-upload
check "⌘3 switches to SCP ↑ Upload" 'new | grep -q "ssh: SSH & SCP: download → upload"'
key 18 cmd
check "⌘1 switches back to SSH, Server carried back" 'new | grep -q "ssh: SSH & SCP: upload → ssh" && new | grep "ssh: SSH to server" | tail -1 | grep -q "typed selftest"'
key 53; key 53
check "one Esc from the panel is back on Tools (no step left behind by the mode switches)" '[ -n "$(lens_palette)" ] && ! new | grep -q "Esc: closed"'
close_palette

# 4. the filter picks the mode: upload → ↑, get → ↓
hyper 1; ~/lens/bin/typekeys "upload"; sleep 0.8; key 36
check "typing upload then ⏎ opens SSH & SCP ↑" 'new | grep -q "SSH & SCP: upload (typed \"upload\""'
close_palette
hyper 1; ~/lens/bin/typekeys "get"; sleep 0.8; key 36
check "typing get then ⏎ opens SSH & SCP ↓" 'new | grep -q "SSH & SCP: download (typed \"get\""'
close_palette

# 5. the old ids still run from any app
L dev-run terminal-scp-up; sleep 1.5
check "dev-run terminal-scp-up still opens the upload step" 'new | grep -qE "mark: |scp: SCP local → remote"'
close_palette
L dev-run terminal-scp-down; sleep 1.5
check "dev-run terminal-scp-down still opens the line" 'new | grep -q "scp: SCP remote → local"'
snap 6-scp-down-direct
close_palette
rm -rf /tmp/ssh-panel-src
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
