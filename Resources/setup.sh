#!/usr/bin/env bash
# shellcheck disable=SC2088  # "~/..." in messages is display text
# setup.sh: Lens's machine steps; ships as Lens.app/Contents/Resources/setup.sh (~/.dotfiles/CONVENTIONS.md).
#   setup.sh install|check|permissions|stop|logs|uninstall   (~/.dotfiles/setup.sh apps runs install + permissions)
#   DRY=1 setup.sh install   print the commands only.  Settings (~/external/lens.toml) and logs are kept.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"   # Lens.app/Contents/Resources, or the repo's Resources/
APP="/Applications/Lens.app"
case "$ROOT" in *.app/Contents/Resources) APP="${ROOT%/Contents/Resources}" ;; esac
BUNDLE_ID="dev.danielbaker.lens"
PANES="Accessibility ScreenCapture"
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

# login item: a LaunchAgent that opens the app at login (not KeepAlive: Quit means quit)
install() {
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
}

check() {
    local rc=0
    if pgrep -qf "$APP/Contents/MacOS/"; then ok "running"; else bad "not running" "open -g $APP"; rc=1; fi
    if [ -f "$AGENT" ]; then ok "starts at login"; else bad "no login item" "$ROOT/setup.sh install"; rc=1; fi
    return "$rc"
}

# one privacy pane at a time; grants are keyed to the signing cert, so this is needed once per Mac
permissions() {
    local p
    for p in $PANES; do
        echo "  Turn ON Lens in Privacy & Security ▸ $p (not listed? drag it in from the Finder window)."
        run open "x-apple.systempreferences:com.apple.preference.security?Privacy_$p"
        run open -R "$APP"
        if ! dry && [ -t 0 ] && [ "${YES_ALL:-0}" != 1 ]; then read -r -p "    Enter when done… " _ || true; fi
    done
}

stop() { try pkill -f "$APP/Contents/MacOS/"; }

logs() { echo "$HOME/Library/Logs/lens/lens.log"; }

uninstall() {
    stop
    [ -f "$AGENT" ] && run rm -f "$AGENT"
    [ -e "$APP" ] && run sudo rm -rf "$APP"
    try tccutil reset All "$BUNDLE_ID"
    echo "Kept: settings (~/external/lens.toml) and logs (~/Library/Logs/lens)"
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
