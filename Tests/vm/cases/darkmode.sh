# darkmode: every floating Lens surface in macOS Dark Mode (orb with issues, drag + persisted per-app offset + reset,
# Review Drawer, Actions Palette, word-diff preview, post-apply diff toast + clean orb); Light Mode is restored on exit.
# Usage: Tests/vm/lens-vm run darkmode 120     (screenshots: ~/lens/shots/dark-*.png in the VM)
. ~/lens/bin/g.sh
# appearance dark|light: the system-wide switch (SkyLight, what the Control Center toggle calls; System Events hangs on
# a hidden Automation consent over ssh). Running apps repaint live.
appearance() { ~/py/bin/python3 -I -c '
import ctypes, sys
sl = ctypes.cdll.LoadLibrary("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight")
sl.SLSSetAppearanceThemeLegacy.argtypes = [ctypes.c_bool]
sl.SLSSetAppearanceThemeLegacy(sys.argv[1] == "dark")' $1; }
offkeys() { defaults delete dev.danielbaker.lens orb.offsetX.com.google.Chrome 2>/dev/null; defaults delete dev.danielbaker.lens orb.offsetY.com.google.Chrome 2>/dev/null; true; }
trap 'appearance light; offkeys' EXIT INT TERM
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
pill() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=30 && $6<=100 && $7>=28 && $7<=56 {print $4,$5,$6,$7; exit}'; }
# wait (up to 10 s) for the orb to show the issue count, then print it
issuepill() { local p; for i in $(seq 1 20); do p=$(pill); [ -n "$p" ] && [ $(echo $p | cut -d' ' -f3) -ge 70 ] && break; sleep 0.5; done; echo $p; }
since() { tail -n +$((N0 + 1)) $LOG | grep -q "$1"; }   # this run's log lines only
big() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=300 {print $4,$5,$6,$7; exit}'; }
# cgmouse X0 Y0 X1 Y1 [right]: a real left-button drag in 12 steps, or (right) a right-click at X0,Y0
# (CoreGraphics through ctypes: the VM has no swiftc)
cgmouse() { ~/py/bin/python3 -I -c '
import ctypes, sys, time
cg = ctypes.cdll.LoadLibrary("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
cf = ctypes.cdll.LoadLibrary("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
class P(ctypes.Structure): _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]
cg.CGEventCreateMouseEvent.restype = ctypes.c_void_p
cg.CGEventCreateMouseEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint32, P, ctypes.c_uint32]
cg.CGEventPost.argtypes = [ctypes.c_uint32, ctypes.c_void_p]
cf.CFRelease.argtypes = [ctypes.c_void_p]
def post(t, x, y, pause, button=0):
    e = cg.CGEventCreateMouseEvent(None, t, P(x, y), button); cg.CGEventPost(0, e); cf.CFRelease(e); time.sleep(pause)
x0, y0, x1, y1 = map(float, sys.argv[1:5])
post(5, x0, y0, 0.15)
if sys.argv[5:] == ["right"]:
    post(3, x0, y0, 0.06, 1); post(4, x0, y0, 0.1, 1)
else:
    post(1, x0, y0, 0.08)
    for i in range(1, 13): post(6, x0 + (x1 - x0) * i / 12, y0 + (y1 - y0) * i / 12, 0.02)
    post(2, x1, y1, 0.1)' "$@"; }
drag() { cgmouse "$@"; }
rclick() { cgmouse $1 $2 $1 $2 right; }

offkeys
appearance dark
check "VM is in Dark Mode" '[ "$(defaults read -g AppleInterfaceStyle 2>/dev/null)" = Dark ]'
N0=$(wc -l < $LOG)
relaunch; serve; owa reply; focusbody
~/lens/bin/mouse 600 700
read bx by bw bh <<< "$(issuepill)"
echo "pill $bx,$by ${bw}x$bh"
check "orb shows issue count in Dark Mode" '[ -n "$bx" ] && [ $bw -ge 48 ]'
shot dark-01-orb


# 1. Drag the orb 140 pt left, 60 pt down: it follows and the offset is saved for Chrome
drag $((bx + bw / 2)) $((by + bh / 2)) $((bx + bw / 2 - 140)) $((by + bh / 2 + 60)); waitlog "orb dragged" 6; sleep 0.8
read nx ny nw nh <<< "$(pill)"
echo "dragged pill $nx,$ny ${nw}x$nh"
check "drag moved the orb (dx=$((nx - bx)), dy=$((ny - by)))" '[ $((nx - bx)) -le -130 ] && [ $((nx - bx)) -ge -150 ] && [ $((ny - by)) -ge 50 ] && [ $((ny - by)) -le 70 ]'
check "drag did not open the drawer" '[ -z "$(big)" ] && ! since "review: opened drawer"'
ox=$(defaults read dev.danielbaker.lens orb.offsetX.com.google.Chrome 2>/dev/null); oy=$(defaults read dev.danielbaker.lens orb.offsetY.com.google.Chrome 2>/dev/null)
check "offset saved per app ($ox,$oy; Cocoa y is up)" '[ "${ox:-0}" -ge -143 ] && [ "${ox:-0}" -le -137 ] && [ "${oy:-0}" -ge -63 ] && [ "${oy:-0}" -le -57 ]'
shot dark-02-orb-dragged

# 2. The offset survives a relaunch (re-anchored + offset on the next tick)
relaunch; focusbody; ~/lens/bin/mouse 600 700
read rx ry rw rh <<< "$(issuepill)"
check "offset persists across relaunch ($rx,$ry vs $nx,$ny)" '[ -n "$rx" ] && [ $((rx - nx)) -ge -3 ] && [ $((rx - nx)) -le 3 ] && [ $((ry - ny)) -ge -3 ] && [ $((ry - ny)) -le 3 ]'

# 3. Right-click → "Reset orb position" puts it back on the default anchor
# (menu type-select: keys r e s e pick "Reset…" over "Review…"/"Resume…", Return runs it)
rclick $((rx + rw / 2)) $((ry + rh / 2)); sleep 1.0
for k in 15 14 1 14; do ~/lens/bin/keytap $k; sleep 0.15; done; sleep 0.4; ~/lens/bin/keytap 36
waitlog "orb position reset" 4; sleep 1.2
read zx zy zw zh <<< "$(pill)"
check "reset returns the orb to its anchor ($zx,$zy vs $bx,$by)" '[ $((zx - bx)) -ge -3 ] && [ $((zx - bx)) -le 3 ] && [ $((zy - by)) -ge -3 ] && [ $((zy - by)) -le 3 ]'
check "reset menu item works" 'since "orb position reset for com.google.Chrome"'

# 4. Click (no movement) still opens the Review Drawer
focusbody; ~/lens/bin/click $((zx + zw / 2)) $((zy + zh / 2)); sleep 1.5
read dx dy dw dh <<< "$(big)"
check "click opens the Review Drawer in Dark Mode" '[ -n "$dx" ] && [ $dw -ge 340 ] && [ $dw -le 430 ]'
shot dark-03-review

# 5. Tab → Actions Palette (row 0 = Fix spelling & grammar · Apple FM, always enabled; Apple FM greyed in the VM)
~/lens/bin/keytap 48; sleep 1.5
read px py pw ph <<< "$(big)"
check "palette opens in Dark Mode" '[ -n "$px" ] && since "show: "'
shot dark-04-palette

# 6. ⏎ on Harper (no ask step) → word-diff preview with per-paragraph checkboxes (a reply, so it previews first)
~/lens/bin/keytap 36; waitlog "harper-grammar completed|word edits|result in|failed" 15; sleep 1.5
check "Harper ran from one Enter in Dark Mode" 'since "fix-grammar-harper-email harper-grammar completed"'
read vx vy vw vh <<< "$(big)"
check "diff preview opens in Dark Mode" '[ -n "$vx" ] && [ $vw -ge 500 ]'
shot dark-05-diff

# 7. ⏎ → applied: diff toast beside the orb, orb turns green/clean
~/lens/bin/keytap 36; waitlog "toast: shown beside orb" 15; sleep 1.2
check "diff toast shown in Dark Mode" 'since "toast: shown beside orb"'
shot dark-06-toast

[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
