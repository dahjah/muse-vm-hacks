#!/bin/sh
# Idempotent starter for the Alby Hub server (nix-installed) on a
# Muse VM. Mirrors bootstrap-api-bridge.sh: safe to run on every
# nix invocation; a cheap no-op when the hub is already running.
# The hub's default workdir is $HOME/.local/share/albyhub and
# /root does not persist across VM clears, so the hub is started
# with HOME=/home/hatch to keep its wallet database under
# /home/hatch. Port 8081 (8080 is the API bridge). Logs and the
# pidfile live in /home/hatch/.local/state/albyhub/.
STATE=/home/hatch/.local/state/albyhub
BIN=/root/.nix-profile/bin/albyhub
mkdir -p "$STATE" /home/hatch/.local/share/albyhub
LOG="$STATE/bootstrap.log"
ts() { date -Iseconds; }
if [ ! -x "$BIN" ]; then
  echo "$(ts) albyhub binary missing" >> "$LOG"
  exit 0
fi
if [ -f "$STATE/server.pid" ]; then
  pid=$(cat "$STATE/server.pid" 2>/dev/null || echo "")
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    exit 0
  fi
fi
if pgrep -f '/bin/albyhub' >/dev/null 2>&1; then
  pgrep -f '/bin/albyhub' | head -1 > "$STATE/server.pid"
  exit 0
fi
HOME=/home/hatch PORT=8081 setsid "$BIN" >> "$STATE/server.log" 2>&1 &
echo $! > "$STATE/server.pid"
echo "$(ts) albyhub started (pid $!)" >> "$LOG"
exit 0
