# popup: the Lens button and the popup over the Outlook Web copy. Button on the window's left edge about 42 % down,
# half outside it, × only on hover; a click opens the list beside it, sized to its rows, over the app; ⏎ shows the
# preview over most of the window, without a search field. Prints PASS/FAIL per check; screenshots ~/lens/shots/popup-*.png
# Usage: Tests/vm/lens-vm run popup 120
. ~/lens/bin/g.sh
relaunch; serve; owa reply; focusbody
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
win() { ~/lens/bin/wins "Google Chrome" | awk -F'\t' '$3==0 && $6>300 {print $4,$5,$6,$7; exit}'; }    # x y w h, top-left coords
lens() { ~/lens/bin/wins Lens | awk -F'\t' -v big=$1 '(big && $6>=300) || (!big && $6==40) {print $4,$5,$6,$7; exit}'; }
# darkest pixel (0-255) of a screenshot within 4 pt of point X,Y (pt): the × is a dark disc. Usage: dark SHOT X Y
dark() { sips -s format bmp "$1" --out /tmp/dark.bmp >/dev/null; python3 -I - /tmp/dark.bmp $2 $3 <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
off, w, h, bpp = struct.unpack_from('<I', d, 10)[0], *struct.unpack_from('<ii', d, 18), struct.unpack_from('<H', d, 28)[0]
s, bpr = w // 1024, ((w * bpp // 8) + 3) // 4 * 4          # screenshots are 2x of a 1024-pt wide screen
def px(x, y):
    row = y if h < 0 else abs(h) - 1 - y
    b, g, r = d[off + row * bpr + x * bpp // 8: off + row * bpr + x * bpp // 8 + 3]
    return (r * 3 + g * 6 + b) // 10
cx, cy = int(float(sys.argv[2]) * s), int(float(sys.argv[3]) * s)
print(min(px(x, y) for x in range(cx - 4 * s, cx + 4 * s) for y in range(cy - 4 * s, cy + 4 * s)))
PY
}

read wx wy ww wh <<< "$(win)"
~/lens/bin/mouse 600 700; sleep 1
read bx by bw bh <<< "$(lens 0)"
echo "window $wx,$wy ${ww}x$wh  button $bx,$by ${bw}x$bh"
[ -n "$bx" ] || { echo "FAIL no Lens button"; exit 1; }
cy=$((by + bh / 2)); out=$((wx - bx - 6))                         # the glass disc is x+6 … x+40
check "button on the window's left edge, half outside ($out of 34 pt out)" '[ $out -ge 10 ] && [ $out -le 24 ]'
check "button a little above the middle ($(( (cy - wy) * 100 / wh )) % down)" '[ $(( (cy - wy) * 100 / wh )) -ge 38 ] && [ $(( (cy - wy) * 100 / wh )) -le 46 ]'
shot popup-button; rest=$(dark ~/lens/shots/popup-button.png $((bx + 33)) $((by + 7)))
~/lens/bin/mouse $((bx + 20)) $((by + 26)); sleep 1
shot popup-hover; hover=$(dark ~/lens/shots/popup-hover.png $((bx + 33)) $((by + 7)))
check "× only on hover (darkest at its spot: rest $rest, hover $hover)" '[ $rest -gt 150 ] && [ $hover -lt 100 ]'
~/lens/bin/mouse 600 700; sleep 0.5

focusbody; ~/lens/bin/click $((bx + 18)) $((by + 28)); sleep 1.5
n=$(grep "show: " $LOG | tail -1 | sed 's/.*→ //' | wc -w | tr -d ' ')
read px py pw ph <<< "$(lens 1)"; shot popup-list
echo "list $px,$py ${pw}x$ph, $n rows"
check "list opens on a click" '[ -n "$px" ] && [ $n -gt 0 ]'
check "list fits its rows (${ph} pt for $n)" '[ $ph -le $((120 + n * 33 + 4)) ]'
check "list beside the button" '[ $px -ge $((bx + bw)) ] && [ $((px - bx - bw)) -le 60 ] && [ $py -le $cy ] && [ $((py + ph)) -ge $cy ]'
check "list over the app" '[ $px -ge $wx ] && [ $py -ge $wy ] && [ $((px + pw)) -le $((wx + ww)) ] && [ $((py + ph)) -le $((wy + wh)) ]'
check "list covers under a quarter of the window" '[ $((pw * ph * 4)) -le $((ww * wh)) ]'
check "list has its search field" '[ $(~/lens/bin/axcount $(pgrep -x Lens) AXTextField) -ge 1 ]'

~/lens/bin/keytap 36; waitlog "word edits|result in|failed" 30; sleep 1.5
read px py pw ph <<< "$(lens 1)"; shot popup-preview
echo "preview $px,$py ${pw}x$ph"
check "preview over most of the window ($(( pw * ph * 100 / (ww * wh) )) %)" '[ $((pw * ph * 100 / (ww * wh))) -ge 60 ] && [ $px -ge $wx ] && [ $py -ge $wy ] && [ $((px + pw)) -le $((wx + ww)) ] && [ $((py + ph)) -le $((wy + wh)) ]'
check "preview has no search field" '[ $(~/lens/bin/axcount $(pgrep -x Lens) AXTextField) = 0 ]'
~/lens/bin/keytap 53; sleep 0.5; ~/lens/bin/keytap 53; sleep 0.5
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
