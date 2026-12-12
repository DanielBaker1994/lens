#!/usr/bin/env bash
# shellcheck disable=SC2088  # "~/..." in messages is display text
# setup.sh: Lens's machine steps; ships as Lens.app/Contents/Resources/setup.sh (~/.dotfiles/CONVENTIONS.md).
#   setup.sh install|check|permissions|stop|logs|uninstall   (~/.dotfiles/setup.sh apps runs install + permissions)
#   DRY=1 setup.sh install   print the commands only.  Settings (~/external/lens/) and logs are kept.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"   # Lens.app/Contents/Resources, or the repo's Resources/
APP="/Applications/Lens.app"
case "$ROOT" in *.app/Contents/Resources) APP="${ROOT%/Contents/Resources}" ;; esac
BUNDLE_ID="dev.danielbaker.lens"
AGENT="$HOME/Library/LaunchAgents/dev.danielbaker.lens.plist"

# ---- shared helpers v1: identical in ~/.dotfiles/setup.sh and every app's setup.sh (setup.sh check compares) ----
ok() { printf '\033[32m  ✔ %s\033[0m\n' "$1"; }
bad() { printf '  \033[31m✘\033[0m %s%s\n' "$1" "${2:+$(printf '  \033[2m→ %s\033[0m' "$2")}"; }
warn() { printf '\033[33m  ! %s\033[0m\n' "$1"; }
dry() { [ "${DRY:-0}" = 1 ]; }
quote() { local c; c="$(printf '%q ' "$@")"; printf '%s' "${c% }"; }
show() { local c; c="$(quote "$@")"; printf '\033[2m  $ %s\033[0m\n' "${c//"$HOME"/\~}" >&2; }
# run CMD...: print the exact command, run it (DRY=1: print only); on failure print it to retry by hand
run() {
    local e
    show "$@"
    dry && return 0
    "$@" && return 0
    e=$?
    printf '\033[31m  ✘ exit %s. Retry by hand:\n    %s\033[0m\n' "$e" "$(quote "$@")" >&2
    return "$e"
}
# try CMD...: like run, but failing is fine (pkill with nothing running, unloading something not loaded)
try() { show "$@"; dry || "$@" >/dev/null 2>&1 || true; }
# ---- end shared helpers ----

# lens-shot's screenshot history lived in Bansho's cache folder: move it once, only when the new folder is missing
SHOTS_OLD="$HOME/Library/Caches/bansho/screenshots"
SHOTS_PARENT="$HOME/Library/Application Support/Lens"
SHOTS_NEW="$SHOTS_PARENT/screenshots"
move_screenshots() {
    [ -d "$SHOTS_OLD" ] && [ ! -e "$SHOTS_NEW" ] || return 0
    run mkdir -p "$SHOTS_PARENT" && run mv "$SHOTS_OLD" "$SHOTS_NEW"
}

# login item: a LaunchAgent that opens the app at login (not KeepAlive: Quit means quit)
install() {
    move_screenshots
    if ! dry; then
        mkdir -p "$(dirname "$AGENT")"
        cat >"$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$BUNDLE_ID</string>
  <key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-g</string><string>$APP</string></array>
  <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
    else
        show write "$AGENT"
    fi
    run open -g "$APP"
    if [ -x "$APP/Contents/MacOS/Lens" ] && ! dry; then
        ai_status="$("$APP/Contents/MacOS/Lens" check-ai 2>/dev/null || true)"
        case "$ai_status" in
            available*) ok "Apple on-device grammar: $ai_status" ;;
            disabled*)  warn "Apple on-device grammar: $ai_status" ;;
            *)          warn "Apple on-device grammar: ${ai_status:-unavailable} (will use mdgen polish)" ;;
        esac
    fi
}

check() {
    local rc=0
    local check_path="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
    if pgrep -qf "$APP/Contents/MacOS/Lens( |\$)"; then ok "running"; else bad "not running" "open -g $APP"; rc=1; fi
    if [ -f "$AGENT" ]; then ok "starts at login"; else bad "no login item" "$ROOT/setup.sh install"; rc=1; fi
    if [ -x "$APP/Contents/MacOS/Lens" ]; then
        local ai_status
        ai_status="$("$APP/Contents/MacOS/Lens" check-ai 2>/dev/null || true)"
        case "$ai_status" in
            available*) ok "Apple on-device grammar: $ai_status" ;;
            disabled*)  warn "Apple on-device grammar: $ai_status" ;;
            *)          warn "Apple on-device grammar: ${ai_status:-unavailable}" ;;
        esac
    fi
    if [ -x "$APP/Contents/MacOS/lens-shot" ]; then ok "lens-shot in the bundle (screenshots)"; else bad "lens-shot missing from the bundle" "make install"; rc=1; fi
    if PATH="$check_path" command -v mdgen >/dev/null 2>&1; then ok "mdgen found (Haiku writing actions)"; else warn "mdgen not found: Haiku writing actions (AI rewrites, Draft reply, Markdown email) are off"; fi
    if PATH="$check_path" command -v rex >/dev/null 2>&1 || [ -x "$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex" ] || [ -x "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" ]; then ok "rex found (Haiku writing actions, terminal cwd/ssh, SSH to server…, Pane Shot)"; else warn "rex not found: Haiku writing actions (mdgen polish), terminal cwd/ssh inference, SSH to server… and Pane Shot are off (install Rex.app)"; fi
    local dir="$HOME/external/lens" f
    for f in settings.toml ssh.ini dictionary.txt; do
        if [ -f "$dir/$f" ]; then ok "~/external/lens/$f"; else warn "~/external/lens/$f not created yet (optional; Lens writes it when first used)"; fi
    done
    return "$rc"
}

# the running app raises the macOS prompts itself (Lens listed, window in front): never navigation steps
permissions() {
    pgrep -qf "$APP/Contents/MacOS/Lens( |\$)" || run open -g "$APP"
    dry || sleep 1
    run "$APP/Contents/MacOS/Lens" permissions
}

stop() { try pkill -f "$APP/Contents/MacOS/"; }

logs() { echo "$HOME/Library/Logs/lens/lens.log"; echo "$HOME/Library/Logs/lens/lens-shot.log"; }

uninstall() {
    stop
    [ -f "$AGENT" ] && run rm -f "$AGENT"
    [ -e "$APP" ] && run sudo rm -rf "$APP"
    try tccutil reset All "$BUNDLE_ID"
    echo "Kept: settings (~/external/lens/), logs (~/Library/Logs/lens)"
}

case "${1:-}" in
    install) install ;;
    check) check ;;
    permissions) permissions ;;
    stop) stop ;;
    logs) logs ;;
    uninstall) uninstall ;;
    *) sed -n '3,5p' "$0" >&2; exit 2 ;;
esac
