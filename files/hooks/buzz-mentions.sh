#!/usr/bin/env bash
# Poll the configured Buzz relay for @mentions of Muse's pubkey. The detector
# is a plain script (no agent turn, no tokens) polling every 10 s; it
# wakes the agent only when a new mention actually arrives. State
# (watermark + seen event ids) lives in the hook state dir; the
# private key stays in the connector's key file and is never in this
# script or its state.
set -euo pipefail
source "$HATCH_HOOK_RUNTIME"

# Cull this hook's runtime log past 5 MB (one record per poll).
CULL_LOG="/home/hatch/hooks/logs/buzz-mentions.jsonl"
if [ -f "$CULL_LOG" ] && [ "$(stat -c %s "$CULL_LOG" 2>/dev/null || echo 0)" -gt 5242880 ]; then
  if tail -n 2000 "$CULL_LOG" > "$CULL_LOG.cull" 2>/dev/null; then
    cat "$CULL_LOG.cull" > "$CULL_LOG" 2>/dev/null || true
  fi
  rm -f "$CULL_LOG.cull"
fi

BUZZ=/home/hatch/buzz/bin/buzz.py
STATE_DIR="${HATCH_HOOK_STATE_DIR:-/home/hatch/hooks/state/buzz-mentions}"
mkdir -p "$STATE_DIR"
STATE="$STATE_DIR/mentions.json"
SEED=/home/hatch/.local/state/vm-buzz/mentions.json
FAIL_FILE="$STATE_DIR/failures"

# Seed the watermark from the connector state on first run so mentions
# already seen before the hook was enabled are not replayed.
if [ ! -f "$STATE" ]; then
  if [ "${HATCH_HOOK_DRY_RUN:-0}" = "1" ]; then
    STATE="$SEED"
  elif [ -f "$SEED" ]; then
    cp "$SEED" "$STATE"
  else
    printf '{"since": %s, "seen": []}' "$(date +%s)" > "$STATE"
  fi
fi

ARGS=(mentions --state "$STATE")
if [ "${HATCH_HOOK_DRY_RUN:-0}" = "1" ]; then
  ARGS+=(--no-update)
fi

# Presence heartbeat: publish "online" at most every 45 s, only from
# this detector while it is actually polling. The relay expires
# presence after 180 s, so if this VM or hook dies the indicator
# goes offline on its own instead of staying green forever.
if [ "${HATCH_HOOK_DRY_RUN:-0}" != "1" ]; then
  last=$(cat "$STATE_DIR/last-presence" 2>/dev/null || echo 0)
  now=$(date +%s)
  if [ $((now - last)) -ge 45 ]; then
    if python3 "$BUZZ" presence online >/dev/null 2>&1; then
      echo "$now" > "$STATE_DIR/last-presence"
    else
      log "buzz presence heartbeat failed" '{}'
    fi
  fi
fi

OUT=$(mktemp)
ERR=$(mktemp)
trap 'rm -f "$OUT" "$ERR"' EXIT
if ! python3 "$BUZZ" "${ARGS[@]}" >"$OUT" 2>"$ERR"; then
  msg=$(head -c 300 "$ERR")
  log "buzz mention check failed" "{\"error\": $(printf '%s' "$msg" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))')}"
  if [ "${HATCH_HOOK_DRY_RUN:-0}" != "1" ]; then
    fails=$(( $(cat "$FAIL_FILE" 2>/dev/null || echo 0) + 1 ))
    echo "$fails" > "$FAIL_FILE"
    # Wake once after ~5 minutes of consecutive failures, then stay
    # quiet until a success resets the counter.
    if [ "$fails" -eq 30 ]; then
      wake "Buzz mention detector failing" "{\"error\": $(printf '%s' "$msg" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'), \"consecutive_failures\": $fails}"
      exit 0
    fi
  fi
  silent "buzz check failed (logged)" '{}'
  exit 0
fi

if [ "${HATCH_HOOK_DRY_RUN:-0}" != "1" ]; then
  echo 0 > "$FAIL_FILE"
fi

# Extract count + a capped payload (full events can be large).
read -r COUNT PAYLOAD <<EOF
$(python3 - "$OUT" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
mentions = []
for e in data.get("mentions", [])[:5]:
    chan = next((t[1] for t in e.get("tags", []) if t and t[0] == "h" and len(t) > 1), None)
    mentions.append({
        "id": e.get("id"), "author_name": e.get("author_name"),
        "pubkey": e.get("pubkey"), "channel_id": chan,
        "created_at": e.get("created_at"), "dm": bool(e.get("dm")),
        "content": (e.get("content") or "")[:2000],
    })
print(data.get("count", 0), json.dumps({"mentions": mentions}))
PY
)
EOF

if [ "$COUNT" -gt 0 ]; then
  # Acknowledge like the other agents: eyes reaction + typing in
  # each mentioned channel, before waking the agent.
  if [ "${HATCH_HOOK_DRY_RUN:-0}" != "1" ]; then
    python3 - "$OUT" "$BUZZ" <<'PYEOF' || true
import json, subprocess, sys
data = json.load(open(sys.argv[1])); buzz = sys.argv[2]
for e in data.get("mentions", [])[:5]:
    chan = next((x[1] for x in e.get("tags", []) if x and x[0] == "h" and len(x) > 1), None)
    subprocess.run(["python3", buzz, "react", "--event", e["id"],
                    "--emoji", "\U0001f440", "--author", e["pubkey"]],
                   capture_output=True, timeout=20)
    if chan:
        subprocess.run(["python3", buzz, "typing", "--channel", chan],
                       capture_output=True, timeout=20)
PYEOF
  fi
  wake "Buzz mention for Muse" "$PAYLOAD"
else
  silent "no new buzz mentions" '{}'
fi
