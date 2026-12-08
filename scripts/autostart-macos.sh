#!/usr/bin/env bash
# Run the backend in the background at login (macOS launchd LaunchAgent).
#
#   scripts/autostart-macos.sh install     build if needed, register and start now
#   scripts/autostart-macos.sh uninstall   stop and remove the login item
#   scripts/autostart-macos.sh status      show whether it's running + last log lines
#   scripts/autostart-macos.sh restart     restart (e.g. after editing .env or courses.json)
set -euo pipefail

LABEL="com.orangeapple.backend"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND="$ROOT/backend"
BIN="$BACKEND/target/release/lesson_comment_backend"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/orangeapple-backend.log"
DOMAIN="gui/$(id -u)"

xml_escape() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' <<<"$1"; }

install() {
  if [[ ! -x "$BIN" || -n "$(find "$BACKEND/src" "$BACKEND/Cargo.toml" -newer "$BIN" -print -quit)" ]]; then
    echo "Building backend (release)…"
    (cd "$BACKEND" && cargo build --release)
  fi
  [[ -f "$BACKEND/.env" ]] || echo "warning: $BACKEND/.env not found — the backend may fail to start." >&2

  mkdir -p "$(dirname "$PLIST")" "$(dirname "$LOG")"
  # WorkingDirectory matters: the backend reads .env and config/ relative to it.
  cat >"$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$(xml_escape "$BIN")</string></array>
  <key>WorkingDirectory</key><string>$(xml_escape "$BACKEND")</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>ProcessType</key><string>Background</string>
  <key>StandardOutPath</key><string>$(xml_escape "$LOG")</string>
  <key>StandardErrorPath</key><string>$(xml_escape "$LOG")</string>
</dict>
</plist>
EOF

  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  launchctl bootstrap "$DOMAIN" "$PLIST"
  echo "Installed: the backend now starts at login. Log: $LOG"
  sleep 2
  status
}

uninstall() {
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  echo "Removed login item $LABEL."
}

restart() {
  launchctl kickstart -k "$DOMAIN/$LABEL"
  sleep 2
  status
}

status() {
  if launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
    launchctl print "$DOMAIN/$LABEL" | grep -E '^\s*(state|pid|last exit code) =' || true
  else
    echo "Not installed."
  fi
  local ok=""
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    curl -fsS --max-time 2 "http://127.0.0.1:${SERVER_PORT:-8787}/health" >/dev/null 2>&1 && { ok=1; break; }
    sleep 1
  done
  if [[ -n "$ok" ]]; then
    echo "Health check: OK"
  else
    echo "Health check: not responding (see log below)"
    [[ -f "$LOG" ]] && tail -n 15 "$LOG"
  fi
}

case "${1:-}" in
  install) install ;;
  uninstall) uninstall ;;
  restart) restart ;;
  status) status ;;
  *) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
