#!/bin/sh
# doctor.sh: assert the Muse VM setup is healthy, layer by
# layer (INSTALL.md sections 8 and 9 as executable checks).
# Exit 0 means every layer passes. Exit 2 means warnings only:
# the VM is ready but something is pending (no source peer
# yet, or a pre-choice install recording its policy choice). Exit 1 means a layer failed; it names itself and
# the guide section that covers it.
#
# Usage: doctor.sh [--fix]
#   --fix  after the first pass, attempt the mechanical repairs
#          (trigger the wrappers' self-healing and boot
#          recovery, reinstall a missing profile package), then
#          check again and report the final state. Layout drift
#          is not auto-fixed: it needs the repo (install-files.sh).
set -u
FIX=0
[ "${1:-}" = "--fix" ] && FIX=1
FAILS=0
WARNS=0
pass() { printf 'PASS  %s\n' "$1"; }
warn() { printf 'WARN  %s: %s\n' "$1" "$2"; WARNS=$((WARNS + 1)); }
fail() { printf 'FAIL  %s: %s\n' "$1" "$2"; FAILS=$((FAILS + 1)); }
BRIDGE_FLAG=/home/hatch/.config/vm-api-bridge/autostart
OUTBOUND_FLAG=/home/hatch/.config/vm-tailscale/outbound
ALBYHUB_FLAG=/home/hatch/.config/vm-albyhub/autostart

run_checks() {
  FAILS=0
  WARNS=0
  # Layout: every installed file matches the repo.
  if [ -x /home/hatch/scripts/install-files.sh ]; then
    extra=""
    [ -f "$BRIDGE_FLAG" ] && extra="$extra --with-bridge"
    [ -f "$OUTBOUND_FLAG" ] && extra="$extra --with-tailnet-outbound"
    [ -f "$ALBYHUB_FLAG" ] && extra="$extra --with-albyhub"
    [ -x /home/hatch/buzz/bin/buzz.py ] && extra="$extra --with-buzz"
    if /home/hatch/scripts/install-files.sh --check $extra >/dev/null 2>&1; then
      pass "layout (installed files match the install manifest)"
    else
      fail "layout" "drift; run install-files.sh from the repo (INSTALL.md Phase B)"
    fi
  else
    fail "layout" "install-files.sh not installed; run it from the repo (INSTALL.md Phase B)"
  fi
  # Shim: present, and the pinned release build.
  SHIM=/home/hatch/bin/xattr-retry.so
  PIN=$(sed -n 's/^XATTR_SHIM_SHA256=//p' /home/hatch/bin/nixwrap 2>/dev/null | head -1)
  if [ ! -f "$SHIM" ]; then
    fail "shim" "xattr-retry.so missing; any nix command refetches it (INSTALL.md section 4)"
  elif [ -n "$PIN" ] && [ "$(sha256sum "$SHIM" | cut -d' ' -f1)" = "$PIN" ]; then
    pass "shim (present, matches the pinned release checksum)"
  else
    fail "shim" "present but not the pinned release build (a deliberate local build is the one exception; INSTALL.md section 4)"
  fi
  # Nix through the wrapper. Any real version output passes: a VM
  # keeps the Nix it was installed with until setup-nix.sh is run
  # again, so its version can differ from the pin in setup-nix.sh.
  V=$(/home/hatch/bin/nix --version 2>/dev/null)
  case "$V" in
    "nix (Nix) "[0-9]*) pass "nix ($V)" ;;
    *) fail "nix" "no working nix via the wrappers (INSTALL.md section 4)" ;;
  esac
  # Profile contents.
  Q=$(/home/hatch/bin/nix-env -q 2>/dev/null)
  if printf '%s\n' "$Q" | grep -q '^tailscale-'; then
    pass "profile (tailscale installed)"
  else
    fail "profile" "tailscale not in the profile (INSTALL.md section 4)"
  fi
  if [ -f "$BRIDGE_FLAG" ]; then
    if printf '%s\n' "$Q" | grep -q '^muse-api-bridge'; then
      pass "profile (api-bridge installed)"
    else
      fail "profile" "api-bridge flag set but package missing (INSTALL.md section 11)"
    fi
  fi
  if [ -f "$ALBYHUB_FLAG" ]; then
    ALBY_PKG=$(printf '%s\n' "$Q" | grep '^albyhub-' | head -1)
    if [ -n "$ALBY_PKG" ]; then
      pass "profile ($ALBY_PKG installed)"
    else
      fail "profile" "albyhub flag set but package missing (INSTALL.md section 13)"
    fi
  fi
  # Tailscale daemon state, reported in parts: state, health,
  # and peers. A collapsed failure hides which one is wrong,
  # and the SSH health warning on an empty tailnet means "no
  # source peer exists yet", not "policy is broken".
  TS=$(/home/hatch/bin/tailscale status --json 2>/dev/null)
  TSINFO=$(printf '%s' "$TS" | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: d={}
peers=list((d.get("Peer") or {}).values())
member=[p for p in peers if not (p.get("Tags") or [])]
print(d.get("BackendState") or "NoState")
print(1 if (d.get("Self") or {}).get("Online") else 0)
print(len(peers))
print(len(member))
for h in d.get("Health") or []: print("HEALTH", h)
' 2>/dev/null)
  TS_STATE=$(printf '%s\n' "$TSINFO" | sed -n 1p)
  TS_ONLINE=$(printf '%s\n' "$TSINFO" | sed -n 2p)
  TS_PEERS=$(printf '%s\n' "$TSINFO" | sed -n 3p); TS_PEERS=${TS_PEERS:-0}
  TS_MEMBER=$(printf '%s\n' "$TSINFO" | sed -n 4p); TS_MEMBER=${TS_MEMBER:-0}
  TS_HEALTH=$(printf '%s\n' "$TSINFO" | sed -n 's/^HEALTH //p')
  TS_HEALTH_SSH=$(printf '%s\n' "$TS_HEALTH" | grep -i ssh || true)
  TS_HEALTH_OTHER=$(printf '%s\n' "$TS_HEALTH" | grep -iv ssh || true)
  if [ "$TS_STATE" = Running ] && [ "$TS_ONLINE" = 1 ]; then
    pass "tailscale (Running, online, $TS_PEERS peers, $TS_MEMBER member-owned)"
  else
    fail "tailscale" "BackendState=$TS_STATE Online=$TS_ONLINE peers=$TS_PEERS (INSTALL.md section 7)"
  fi
  if [ -z "$TS_HEALTH" ]; then
    pass "tailscale health []"
  else
    # SSH-access warning and other health entries are judged
    # separately: a pending-peer WARN must never mask a real
    # failure (DERP, DNS, ...) reported alongside it.
    if [ -n "$TS_HEALTH_OTHER" ]; then
      fail "tailscale health" "$TS_HEALTH_OTHER"
    fi
    if [ -n "$TS_HEALTH_SSH" ]; then
      if [ "$TS_PEERS" = 0 ]; then
        warn "tailscale ssh source" "VM ready, awaiting a source peer: no peers visible, so an autogroup:member SSH rule has no source device yet. Join a member device before changing policy. Health: $TS_HEALTH_SSH"
      elif [ "$TS_MEMBER" = 0 ]; then
        warn "tailscale ssh source" "VM ready, awaiting a source peer: peers visible but none member-owned (all tagged); join a member device or add a tag-to-tag SSH rule. Health: $TS_HEALTH_SSH"
      else
        fail "tailscale ssh policy" "member peer present but access controls still allow nobody; check an ssh rule covers this node for that source. Health: $TS_HEALTH_SSH"
      fi
    fi
  fi
  # Identity must match the user's recorded choice
  # (~/.config/vm-tailscale/policy-choice: tagged|untagged).
  # No file means a pre-choice install: infer, warn, never fail.
  CHOICE=$(cat /home/hatch/.config/vm-tailscale/policy-choice 2>/dev/null)
  [ -n "$CHOICE" ] || CHOICE=missing
  if printf '%s' "$TS" | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if "tag:muse" in ((d.get("Self") or {}).get("Tags") or []) else 1)' 2>/dev/null; then
    TAGGED=1
  else
    TAGGED=0
  fi
  if [ "$CHOICE" = missing ]; then
    # Pre-choice install: infer from actual tag state rather
    # than assuming tagged; an existing untagged node was a
    # supported choice on main and must not fail or be pushed
    # into a rejoin. Warn so the choice gets recorded.
    if [ "$TAGGED" = 1 ]; then
      warn "tailscale tag" "node carries tag:muse but no policy-choice recorded; record it: echo tagged > /home/hatch/.config/vm-tailscale/policy-choice"
    else
      warn "tailscale tag" "node untagged and no policy-choice recorded (pre-choice install); record it: echo untagged > /home/hatch/.config/vm-tailscale/policy-choice"
    fi
  elif [ "$CHOICE" = untagged ] && [ "$TAGGED" = 0 ]; then
    pass "tailscale (untagged, owner's identity, no policy edit)"
  elif [ "$CHOICE" = tagged ] && [ "$TAGGED" = 1 ]; then
    pass "tailscale (node carries tag:muse)"
  else
    fail "tailscale tag" "recorded choice is $CHOICE but node tagged=$TAGGED (INSTALL.md section 7)"
  fi
  # Bridge server, when the module is enabled.
  if [ -f "$BRIDGE_FLAG" ]; then
    if curl -fs --max-time 5 http://127.0.0.1:8080/health 2>/dev/null | grep -q '"ok"'; then
      pass "bridge (health ok)"
    else
      fail "bridge" "no health response on 127.0.0.1:8080 (INSTALL.md section 11)"
    fi
  fi
  # Alby Hub, when the module is enabled.
  if [ -f "$ALBYHUB_FLAG" ]; then
    if curl -fs --max-time 5 http://127.0.0.1:8081/ >/dev/null 2>&1; then
      pass "albyhub (UI responding on 8081)"
    else
      fail "albyhub" "no response on 127.0.0.1:8081 (INSTALL.md section 13)"
    fi
    # The wallet database lives here; group/world access to it
    # is a finding, not a hard failure: the bootstrap tightens
    # the mode to 700 on its next run.
    if [ -s /home/hatch/.local/state/albyhub/setup-code ] && \
       [ "$(stat -c %a /home/hatch/.local/state/albyhub/setup-code 2>/dev/null)" = 600 ]; then
      pass "albyhub setup code (present, mode 600)"
    else
      warn "albyhub setup code" "missing or not mode 600; any nix command reruns the bootstrap, which generates/tightens it (INSTALL.md section 13)"
    fi
    ALBY_MODE=$(stat -c %a /home/hatch/.local/share/albyhub 2>/dev/null || echo missing)
    if [ "$ALBY_MODE" = 700 ]; then
      pass "albyhub state (wallet directory mode 700)"
    else
      warn "albyhub state" "wallet directory mode is $ALBY_MODE, expected 700; any nix command reruns the bootstrap, which tightens it (INSTALL.md section 13)"
    fi
  elif [ -x /home/hatch/scripts/bootstrap-albyhub.sh ]; then
    warn "albyhub" "module installed but not enabled (no autostart flag); finish INSTALL.md section 13, or leave it disabled (the warning is expected then)"
  fi
  # Buzz connector, when the module is installed. Doctor does
  # not contact the relay: a mention round-trip is the real
  # verification (INSTALL.md section 14).
  if [ -x /home/hatch/buzz/bin/buzz.py ]; then
    if [ -s /home/hatch/.config/vm-buzz/relay-url ] && \
       [ -s /home/hatch/.config/vm-buzz/key.hex ]; then
      BUZZ_MODE=$(stat -c %a /home/hatch/.config/vm-buzz/key.hex 2>/dev/null || echo missing)
      if [ "$BUZZ_MODE" = 600 ]; then
        pass "buzz (relay configured, key mode 600)"
      else
        warn "buzz key" "mode is $BUZZ_MODE, expected 600 (INSTALL.md section 14)"
      fi
    else
      warn "buzz" "module installed but not configured (relay-url/key missing); finish INSTALL.md section 14, or leave it disabled (the warning is expected then)"
    fi
  fi
}

run_checks
if [ "$FIX" = 1 ] && [ "$FAILS" -gt 0 ]; then
  echo "--- attempting mechanical repairs"
  /home/hatch/bin/nix --version >/dev/null 2>&1 || true
  Q=$(/home/hatch/bin/nix-env -q 2>/dev/null)
  printf '%s\n' "$Q" | grep -q '^tailscale-' || \
    /home/hatch/bin/nix-env -iA nixpkgs.tailscale >/dev/null 2>&1 || true
  sleep 2
  echo "--- re-checking"
  run_checks
fi
if [ "$FAILS" -gt 0 ]; then
  echo "doctor: $FAILS layer(s) failing"
elif [ "$WARNS" -gt 0 ]; then
  echo "doctor: VM ready, $WARNS warning(s) pending external state"
else
  echo "doctor: all layers healthy"
fi
echo "note: hook registration itself is platform state and is not"
echo "visible from the shell; the layout check covers its scripts (section 6)."
if [ "$FAILS" -gt 0 ]; then exit 1; fi
if [ "$WARNS" -gt 0 ]; then exit 2; fi
exit 0
