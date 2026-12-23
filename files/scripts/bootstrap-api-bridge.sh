#!/bin/sh
# Idempotent starter for the muse-api-bridge server (nix-installed) on
# a Muse VM. Mirrors bootstrap-tailscale.sh: safe to run on every nix
# invocation; a cheap no-op when the server is already running.
# Runtime state (job queue, keys) lives in ~/bridge/; logs and the
# pidfile live in ~/.local/state/api-bridge/. Everything this script
# and the server create is private to the user (umask 077).
umask 077
STATE=/home/hatch/.local/state/api-bridge
BRIDGE_HOME=/home/hatch/bridge
BIN=/root/.nix-profile/bin/muse-api-bridge-server
mkdir -p "$STATE" "$BRIDGE_HOME/inbox" "$BRIDGE_HOME/outbox" "$BRIDGE_HOME/bin"
LOG="$STATE/bootstrap.log"
# Serialize: invoked on every nix call and by the watchdog, so
# concurrent starts must not both seed the keyring or both launch
# a server. The server start below closes fd 9 so the daemon does
# not inherit this lock.
exec 9>"$STATE/bootstrap.lock"
flock -n 9 || exit 0
ts() { date -Iseconds; }

# Keep a log to its newest 2000 lines once it passes 5 MB. Rewritten
# in place, so a process appending to it keeps its open file.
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

# The agent calls the bridge tools by their ~/bridge/bin paths.
# Point those symlinks at the copies in ~/bridge/src, not the nix
# profile: the profile paths resolve into /nix, which is not
# mounted in every shell the agent runs in, so the packaged tools
# kept appearing as dangling symlinks to the worker. The src
# copies are the same files (install-files.sh keeps them in sync
# with the repo). bridge-reply, bridge-next, and bridge-close are
# one script (bridge-session) dispatched on the name it is
# called by.
for tool in bridge-respond bridge-key; do
  if [ -e "$BRIDGE_HOME/src/$tool" ]; then
    ln -sf "$BRIDGE_HOME/src/$tool" "$BRIDGE_HOME/bin/$tool"
  else
    echo "$(ts) warning: $BRIDGE_HOME/src/$tool missing, no ~/bridge/bin/$tool link; run install-files.sh --with-bridge from the repo" >> "$LOG"
  fi
done
for tool in bridge-reply bridge-next bridge-close; do
  if [ -e "$BRIDGE_HOME/src/bridge-session" ]; then
    ln -sf "$BRIDGE_HOME/src/bridge-session" "$BRIDGE_HOME/bin/$tool"
  else
    echo "$(ts) warning: $BRIDGE_HOME/src/bridge-session missing, no ~/bridge/bin/$tool link; run install-files.sh --with-bridge from the repo" >> "$LOG"
  fi
done

# The keyring and the initial key are runtime state, never part of
# the nix package (the store is world-readable). When the keyring
# is missing (first start, or keys.json deleted), it is seeded
# from ~/bridge/token under the name "initial"; a token file that
# is missing then gets a fresh random key first. There is no
# documented or shared default key. Once the keyring exists the
# token file is left alone, and bridge-key revoke deletes the
# token file when it holds the revoked key, so a revoked key
# cannot be seeded back (bridge-key manages the keyring from
# then on). The user reads the initial key over SSH, not in chat.
if [ ! -f "$BRIDGE_HOME/keys.json" ]; then
  if [ ! -s "$BRIDGE_HOME/token" ]; then
    # Missing or empty token: generate to a temp file and rename,
    # so a failed generation never leaves an empty (known) key.
    tmp="$BRIDGE_HOME/token.tmp.$$"
    if python3 -c "import secrets; print(secrets.token_hex(24))" > "$tmp" && [ -s "$tmp" ]; then
      chmod 600 "$tmp" && mv "$tmp" "$BRIDGE_HOME/token" \
        && echo "$(ts) generated random initial bridge key" >> "$LOG"
    else
      rm -f "$tmp"
      echo "$(ts) error: could not generate initial bridge key; not seeding keyring" >> "$LOG"
      exit 0
    fi
  fi
  python3 - "$BRIDGE_HOME" <<'PYEOF' && echo "$(ts) seeded bridge keyring (key name: initial)" >> "$LOG"
import hashlib, json, os, sys
base = sys.argv[1]
token = open(os.path.join(base, "token")).read().strip()
if not token:
    sys.exit("empty token; refusing to seed keyring")
data = {"keys": [{"name": "initial", "sha256": hashlib.sha256(token.encode()).hexdigest(), "created": "bootstrap"}]}
path = os.path.join(base, "keys.json")
tmp = path + ".tmp.%d" % os.getpid()
with open(tmp, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
os.chmod(tmp, 0o600)
os.replace(tmp, path)
PYEOF
fi

if [ ! -x "$BIN" ]; then
  echo "$(ts) server binary missing" >> "$LOG"
  exit 0
fi

# Already running? Check the pidfile first, then the process table
# (the pidfile can go stale across reboots; /proc is per-boot).
if [ -f "$STATE/server.pid" ]; then
  pid=$(cat "$STATE/server.pid" 2>/dev/null || echo "")
  # The pidfile persists across reboots while PIDs do not; only
  # trust it when that PID is actually the bridge server, or a
  # reused PID would suppress every future start.
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && \
     tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q 'libexec/server\.py'; then
    exit 0
  fi
fi
if pgrep -f 'libexec/server\.py' >/dev/null 2>&1; then
  pgrep -f 'libexec/server\.py' | head -1 > "$STATE/server.pid"
  exit 0
fi

setsid "$BIN" >> "$STATE/server.log" 2>&1 9>&- &
echo $! > "$STATE/server.pid"
echo "$(ts) api-bridge server started (pid $!)" >> "$LOG"
exit 0
