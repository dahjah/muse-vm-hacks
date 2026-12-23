#!/bin/sh
# Idempotent starter for the Alby Hub server (nix-installed) on a
# Muse VM. Mirrors bootstrap-api-bridge.sh: safe to run on every
# nix invocation; a cheap no-op when the hub is already running.
# The hub's default workdir is $HOME/.local/share/albyhub and
# /root does not persist across VM clears, so the hub is started
# with HOME=/home/hatch to keep its wallet database under
# /home/hatch. Port 8081 (8080 is the API bridge). Logs and the
# pidfile live in /home/hatch/.local/state/albyhub/. Everything
# this script and the hub create is private to the user
# (umask 077); the wallet state directory is kept mode 700.
umask 077
STATE=/home/hatch/.local/state/albyhub
DATA=/home/hatch/.local/share/albyhub
BIN=/root/.nix-profile/bin/albyhub
mkdir -p "$STATE" "$DATA"
chmod 700 "$STATE" "$DATA" 2>/dev/null || true
LOG="$STATE/bootstrap.log"
# Serialize: invoked on every nix call and by the watchdog, so
# concurrent starts must not both launch a hub. The hub start
# below closes fd 9 so the daemon does not inherit this lock.
exec 9>"$STATE/bootstrap.lock"
flock -n 9 || exit 0
ts() { date -Iseconds; }

# Keep a log to its newest 2000 lines once it passes 5 MB.
# Rewritten in place, so a process appending to it keeps its
# open file.
cull_log() {
  [ -f "$1" ] || return 0
  [ "$(wc -c < "$1" 2>/dev/null || echo 0)" -gt 5242880 ] || return 0
  if tail -n 2000 "$1" > "$1.cull.$$" 2>/dev/null; then
    cat "$1.cull.$$" > "$1" 2>/dev/null || true
  fi
  rm -f "$1.cull.$$"
}
cull_log "$STATE/server.log"
cull_log "$LOG"

if [ ! -x "$BIN" ]; then
  echo "$(ts) albyhub binary missing" >> "$LOG"
  exit 0
fi

# Already running? Check the pidfile first, then the process
# table (the pidfile can go stale across reboots; /proc is
# per-boot). Only trust the pidfile when that PID is actually
# the hub, or a reused PID would suppress every future start.
if [ -f "$STATE/server.pid" ]; then
  pid=$(cat "$STATE/server.pid" 2>/dev/null || echo "")
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && \
     tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q 'nix-profile/bin/albyhub'; then
    exit 0
  fi
fi
if pgrep -f "^$BIN( |$)" >/dev/null 2>&1; then
  pgrep -f "^$BIN( |$)" | head -1 > "$STATE/server.pid.tmp.$$"
  mv "$STATE/server.pid.tmp.$$" "$STATE/server.pid"
  exit 0
fi

HOME=/home/hatch PORT=8081 setsid "$BIN" >> "$STATE/server.log" 2>&1 9>&- &
pid=$!
printf '%s\n' "$pid" > "$STATE/server.pid.tmp.$$"
mv "$STATE/server.pid.tmp.$$" "$STATE/server.pid"
echo "$(ts) albyhub started (pid $pid)" >> "$LOG"
exit 0
