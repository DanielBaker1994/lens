# recent: the native Recent Files tab (Bansho merge Phase 3a). Files created / downloaded (quarantine + rename) / renamed / moved in /
# screenshot / ignored show up in recent.json with the right why; the palette lists them (Hyper+R opens on Recent), the Lens glob
# filter narrows the list, Space marks, ⏎ opens one text file in Lens's text viewer (Esc Esc closes) and anything else in its default app, ⌘K shows the grouped row menu,
# ⌘R renames (the entry keeps its why), ⌘⌫ forgets, ⏎ in Finder opens too, in Terminal pastes the quoted path.
# Screenshots: ~/lens/runs/recent-*.png.  Usage: Tests/vm/lens-vm run recent 240
. ~/lens/bin/g.sh; . ~/lens/bin/term.sh
mkdir -p ~/lens/runs
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
snap() { screencapture -x ~/lens/runs/recent-$1.png; }
D=~/lens-recent-case; STORE=~/lens/recent-test.json
export LENS_RECENT=$STORE
rm -rf $D $STORE; mkdir -p $D
cp ~/lens/test.toml ~/lens/recent.toml
printf '\n[recent]\nignore = ["*.skipme"]\n\n[hotkeys]\nrecent = "hyper+r"\n' >> ~/lens/recent.toml
pkill -x Lens; sleep 1.5; rm -f ~/Library/Application\ Support/lens/recent.json   # a Lens that lens-shot revived after an earlier case's pkill has no LENS_RECENT: its journal replay must not make this check fail
relaunch ~/lens/recent.toml
START=$(wc -l < $LOG); new() { tail -n +$((START+1)) $LOG; }
hyper() { ~/lens/bin/keytap "$1" hyper; sleep 1; }
lens_palette() { ~/lens/bin/wins Lens | awk -F'\t' '$6>=560 {print $4,$5,$6,$7; exit}'; }
palette_h() { lens_palette | awk '{print $4}'; }
# what recent.json holds for a name: "why" (empty when absent). The file is written ~2 s after the last change.
why() { python3 -I - "$STORE" "$1" <<'PY'
import json,sys
try: es=json.load(open(sys.argv[1]))["entries"]
except Exception: es=[]
print(next((e["why"] for e in es if e["path"].endswith("/"+sys.argv[2])), ""))
PY
}
waitwhy() { for i in $(seq 1 ${3:-20}); do [ "$(why "$1")" = "$2" ] && return 0; sleep 1; done; return 1; }
# the file URLs on the clipboard, one path per line
clipfiles() { osascript -l JavaScript -e 'ObjC.import("AppKit"); var a=$.NSPasteboard.generalPasteboard.readObjectsForClassesOptions($([$.NSURL]),$()); var o=[]; if (a.count) for (var i=0;i<a.count;i++) o.push(ObjC.unwrap(a.objectAtIndex(i).path)); o.join("\n")' 2>/dev/null; }

check "the watcher started" 'waitlog "recent: watching" 10'
sleep 2

# 1. the why of each kind of change
echo hi > $D/created.txt; sleep 1.2
printf '%%PDF-1.4\n' > $D/a.crdownload; xattr -w com.apple.quarantine "0083;5f3c;Safari;ABCD-1234" $D/a.crdownload; sleep 1.2
mv $D/a.crdownload $D/report.pdf; sleep 1.2                      # a browser finishing a download: rename + quarantine
mkdir -p $D/.stash; echo m > $D/.stash/m.txt; sleep 1.2
mv $D/.stash/m.txt $D/moved.txt; sleep 1.2                       # moved in from a place the list never shows
echo n > $D/old-name.txt; sleep 1.2; mv $D/old-name.txt $D/new-name.txt; sleep 1.2   # a rename keeps the entry
echo s > $D/x.skipme; echo p > $D/a.pyc; echo h > $D/.hidden; sleep 1.2
screencapture -x "$D/Screenshot 2026-12-11 at 10.00.00.png"; sleep 1
check "created file → created"                 'waitwhy created.txt created'
check "download (quarantine, renamed in) → downloaded" 'waitwhy report.pdf downloaded'
check "…with Safari and no host in its source"  'grep -q "Safari" $STORE'
check "moved in from a hidden folder → copied"  'waitwhy moved.txt copied'
check "renamed file keeps its entry and why"    'waitwhy new-name.txt created && [ -z "$(why old-name.txt)" ]'
check "Screenshot… name → screenshot"           'waitwhy "Screenshot 2026-12-11 at 10.00.00.png" screenshot'
check "[recent] ignore, *.pyc and dotfiles are not listed" '[ -z "$(why x.skipme)$(why a.pyc)$(why .hidden)" ]'
check "recent.json is the test store, not the real one" '[ ! -s ~/Library/Application\ Support/lens/recent.json ] || ! grep -q lens-recent-case ~/Library/Application\ Support/lens/recent.json'
check "Lens doctor has the Recent Files line"   'LENS_CONFIG=~/lens/recent.toml lrun 20 doctor | grep -E "^ok +Recent Files .*[0-9]+ files? in .*recent-test.json.*1 own ignore rule"'

# 2. TextEdit in front: Hyper+R opens on Recent, newest first (the screenshot), ⏎ = Copy
osascript -e 'tell application "TextEdit" to activate' -e 'tell application "TextEdit" to make new document'; sleep 1.5
hyper 15
check "Hyper+R opens on Recent Files; ⏎ on the first row (a picture) is Open" 'new | grep "recent: palette:" | tail -1 | grep -q "first Screenshot 2026-12-11 at 10.00.00.png.*⏎ Open"'
H_ALL=$(palette_h); G_ALL=$(lens_palette); snap 1-list
check "the palette is up" '[ -n "$(lens_palette)" ]'
~/lens/bin/typekeys "*.pdf"; sleep 0.8; snap 2-filter
H_PDF=$(palette_h)
check "a Lens glob (*.pdf) narrows the list but the palette keeps its size (one fixed size on every tab)" '[ -n "$H_ALL" ] && [ "$H_PDF" = "$H_ALL" ]'
check "…and its whole frame (x y w h) is unchanged" '[ "$(lens_palette)" = "$G_ALL" ]'
~/lens/bin/keytap 36; sleep 1.5
check "⏎ on report.pdf (not text, not a picture) opens it in its default app" 'new | grep -q "recent: open: 1 file(s) → text 0, system 1"'
pkill -x Preview
check "the palette closed" '[ -z "$(lens_palette)" ]'
sleep 3; snap 3-toast

# 3. Space marks, ⏎ acts on all marked rows; marks survive a filter change
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
printf '%%PDF-1.4\n' > $D/second.pdf; sleep 1.5   # two non-picture, non-text rows (a newest-first pick would be this run's own screenshots: those open in the editor)
hyper 15
~/lens/bin/typekeys "pdf"; sleep 0.6
~/lens/bin/keytap 125; sleep 0.3; ~/lens/bin/keytap 49; sleep 0.3; ~/lens/bin/keytap 126; sleep 0.3; ~/lens/bin/keytap 49; sleep 0.3   # filter pdf: ↓ Space marks row 1, ↑ Space marks row 0
snap 4-marked
~/lens/bin/keytap 36; sleep 1.5
check "two marked rows → both open in their default apps, never the viewer" 'new | grep -q "recent: open: 2 file(s) → text 0, system 2"'
pkill -x Preview

# 3b. Tab on Recent Files = the next tab (Recent Screenshots), in one press, with rows marked and with a filter typed; ↑↓ give the list the keyboard (Space marks)
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15
M0=$(new | grep -c "pill: →")
~/lens/bin/keytap 49; sleep 0.3                     # mark row 0
~/lens/bin/keytap 48; sleep 0.8
check "Tab on Recent Files with a row marked: one press goes to Recent Screenshots (no control walk, no mark)" '[ "$(new | grep -c "pill: →")" = "$((M0+1))" ] && new | grep "pill: →" | tail -1 | grep -q screenshots && ! new | grep -q "keys: Tab → "'
~/lens/bin/keytap 48 shift; sleep 0.8
check "⇧Tab goes back to Recent" 'new | grep "pill: →" | tail -1 | grep -q recent'
~/lens/bin/typekeys "txt"; sleep 0.6
~/lens/bin/keytap 48; sleep 0.8
check "Tab on Recent Files with a filter typed: one press, Recent Screenshots" 'new | grep "pill: →" | tail -1 | grep -q screenshots'
~/lens/bin/keytap 48 shift; sleep 0.8
check "back on Recent, the filter is still there" 'new | grep "pill: →" | tail -1 | grep -q recent'
# filter "txt": rows new-name.txt, moved.txt, created.txt. ↓ gives the list the keyboard, Space marks moved.txt (a filter is typed), ↑, ⏎ acts on the mark
~/lens/bin/keytap 125; sleep 0.3; ~/lens/bin/keytap 49; sleep 0.4; ~/lens/bin/keytap 126; sleep 0.3
snap 4b-tab-marked
~/lens/bin/keytap 36; sleep 1.5
check "↓ then Space marks with a filter typed: ⏎ opened the marked moved.txt in the text viewer, not the cursor row" 'new | grep -q "recent: open: 1 file(s) → text" && new | grep -q "text-viewer: opened moved.txt"'
snap 4c-text-viewer
~/lens/bin/keytap 53; sleep 0.3; ~/lens/bin/keytap 53; sleep 0.8   # Esc Esc inside 0.8 s closes the viewer
check "Esc Esc closed the text viewer" 'new | grep -q "text-viewer: closed moved.txt"'
[ -z "$(lens_palette)" ] || { ~/lens/bin/keytap 53; sleep 0.8; ~/lens/bin/keytap 53; sleep 0.8; }

# 4. the row menu (⌘K): grouped Open · Copy · Organize, Open With… swaps in the app rows, 1–9
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15
~/lens/bin/typekeys "report"; sleep 0.6; ~/lens/bin/keytap 125; sleep 0.3; ~/lens/bin/keytap 126; sleep 0.3   # report.pdf: not a picture
~/lens/bin/keytap 40 cmd; sleep 1
snap 6-menu
check "⌘K opens the searchable action menu with the row-menu commands (Open, Open With…, Reveal… then Copy / Organize; no Quick Look / Preview / Merge)" 'new | grep -E "quick: ⌘K: [0-9]+ actions \(recent\.open, recent\.openWith, recent\.reveal" | grep -q .'
~/lens/bin/keytap 53; sleep 0.5
~/lens/bin/keytap 40 cmd; sleep 0.8; ~/lens/bin/typekeys "open with"; sleep 0.5; ~/lens/bin/keytap 36; sleep 1; snap 6b-open-with
check "⌘K › Open With… lists the apps in the same menu (Esc goes back)" 'new | grep -q "quick: Open With…: [0-9]* rows"'
~/lens/bin/keytap 53; sleep 0.6
~/lens/bin/keytap 53; sleep 0.8; ~/lens/bin/keytap 53; sleep 0.6

# 5. Rename (⌘R) keeps the entry; Forget (⌘⌫) removes it, the file stays
osascript -e 'tell application "TextEdit" to activate'; sleep 0.8
hyper 15
~/lens/bin/typekeys "new-name"; sleep 0.6
~/lens/bin/keytap 15 cmd; sleep 1.5; snap 7-rename
~/lens/bin/typekeys "renamed-by-lens"; sleep 0.4; snap 7b-rename-typed; ~/lens/bin/keytap 36; sleep 1.5   # inline: the stem is selected, so ".txt" stays
check "⌘R renamed the file on disk" '[ -f $D/renamed-by-lens.txt ] && [ ! -f $D/new-name.txt ]'
check "…and the entry kept its why" 'waitwhy renamed-by-lens.txt created && [ -z "$(why new-name.txt)" ]'
snap 8-renamed
~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/typekeys "renamed-by"; sleep 0.6   # the old filter matches nothing now: filter the new name
~/lens/bin/keytap 51 cmd; sleep 1.2
check "⌘⌫ forgets: gone from recent.json, file still on disk" 'waitwhy renamed-by-lens.txt "" && [ -f $D/renamed-by-lens.txt ]'
~/lens/bin/keytap 53; sleep 0.4; ~/lens/bin/keytap 53; sleep 0.6

# 6. the app in front decides ⏎: Finder = Open, a terminal = Paste path
osascript -e 'tell application "Finder" to activate'; sleep 1
hyper 15
check "Finder: ⏎ is Open now (Reveal in Finder is a row)" 'new | grep "recent: palette:" | tail -1 | grep -q "app verb Open"'
snap 9-finder
~/lens/bin/keytap 53; sleep 0.8
term_setup
hyper 15
check "Terminal: the verb is Paste path" 'new | grep "recent: palette:" | tail -1 | grep -q "app verb Paste path"'
snap 10-terminal
~/lens/bin/typekeys "marktest.command"; sleep 1   # this case's own screenshots are the newest rows (pictures open, never paste): pick the script
~/lens/bin/keytap 36; sleep 3
snap 10b-terminal-pasted   # the path is on the prompt line (read it in the screenshot: no Automation prompt for Terminal)
check "⏎ in Terminal pasted the path at the prompt (logged)" 'new | grep -q "recent: pasted 1 path(s) at the prompt: done"'
pkill -x Terminal

# 7. Outlook Web: the verb is Attach (needs Chrome; the case says SKIP without it)
if [ ! -d "/Applications/Google Chrome.app" ]; then echo "SKIP Outlook Web (no Chrome in this VM)"; [ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"; exit; fi
serve; owa reply; focusbody; sleep 2
hyper 15
check "Outlook Web: the verb is Attach" 'new | grep "recent: palette:" | tail -1 | grep -q "app verb Attach"'
snap 11-outlook-web
~/lens/bin/keytap 53; sleep 0.5
[ $fails = 0 ] && echo PASS || echo "FAIL ($fails)"
