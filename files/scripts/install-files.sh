#!/bin/sh
# install-files.sh: lay down the Muse VM setup files from this
# repo in one idempotent step (INSTALL.md Phase B), replacing the
# manual copy table. Safe to re-run: identical files are left
# alone, changed files are refreshed.
#
# Usage (install, from the repo clone):
#   sh files/scripts/install-files.sh [--with-bridge] [--with-tailnet-outbound] [--with-albyhub]
# Usage (drift check, anywhere; the installed copy at
# ~/scripts/install-files.sh works standalone):
#   install-files.sh [--with-bridge] [--with-tailnet-outbound] [--with-albyhub] --check
#   --with-bridge  also handle the API Bridge module's scripts,
#                  its ~/bridge/src tool copies and its autostart
#                  flag (INSTALL.md 11).
#   --with-tailnet-outbound
#                  also install the optional outbound-tailnet
#                  module (SSH settings and its flag; INSTALL.md
#                  12). Off by default: the standard install is
#                  receive-only.
#   --with-albyhub also handle the Alby Hub module's bootstrap
#                  script (INSTALL.md 13). Deliberately does NOT
#                  create the autostart flag: enabling is a
#                  separate explicit step after the user is
#                  ready for first-run setup, so the watchdog
#                  cannot start an unconfigured hub early.
#   --check        write nothing; verify each installed file
#                  against the manifest recorded at install
#                  time and exit 1 on any drift.
#
# The manifest (~/.config/vm-setup/manifest) records the sha256
# of every installed file, so the machine itself knows what was
# installed without the repo at hand. Refreshing to a newer repo
# version still means: pull, then run the installer again.
#
# nixwrap is special: a block between '# BEGIN local-only' and
# '# END local-only' in the installed file is machine-local (the
# repo ships it empty). Refreshes preserve it, the manifest hashes
# nixwrap with that block normalized out, and --check ignores it.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
FILES="$REPO/files"
MANIFEST=/home/hatch/.config/vm-setup/manifest
CHECK=0
BRIDGE=0
OUTBOUND=0
ALBYHUB=0
for a in "$@"; do
  case "$a" in
    --check) CHECK=1 ;;
    --with-bridge) BRIDGE=1 ;;
    --with-tailnet-outbound) OUTBOUND=1 ;;
    --with-albyhub) ALBYHUB=1 ;;
    *) echo "install-files.sh: unknown argument: $a" >&2; exit 2 ;;
  esac
done
if [ "$CHECK" = 0 ] && [ ! -d "$FILES" ]; then
  echo "install-files.sh: no repo files tree found at $FILES" >&2
  echo "run the copy inside the repo clone to install; the installed" >&2
  echo "copy at ~/scripts supports --check standalone." >&2
  exit 2
fi
FAIL=0
say() { printf '%s\n' "$*"; }
MTMP=""
if [ "$CHECK" = 0 ]; then
  mkdir -p "$(dirname "$MANIFEST")"
  MTMP=$(mktemp)
fi

hash_nixwrap() {
  sed '/^# BEGIN local-only/,/^# END local-only/c # LOCAL-ONLY' "$1" | sha256sum | cut -d' ' -f1
}
hash_of() {
  if [ "$1" = /home/hatch/bin/nixwrap ]; then
    hash_nixwrap "$1"
  else
    sha256sum "$1" | cut -d' ' -f1
  fi
}
manifest_hash() {
  awk -v d="$1" '$1=="file" && $3==d {print $2}' "$MANIFEST" 2>/dev/null | head -1
}
record() { [ "$CHECK" = 0 ] && printf 'file %s %s\n' "$(hash_of "$1")" "$1" >> "$MTMP"; }

place_nixwrap() {
  src=$1; dest=$2
  if [ "$CHECK" = 1 ]; then
    if [ ! -f "$dest" ]; then say "MISSING  $dest"; FAIL=1; return; fi
    want=$(manifest_hash "$dest")
    if [ -z "$want" ]; then say "UNRECORDED $dest (re-run the installer from the repo)"; FAIL=1
    elif [ "$(hash_of "$dest")" = "$want" ]; then say "ok       $dest"
    else say "DIFFERS  $dest"; FAIL=1; fi
    return
  fi
  if [ ! -f "$dest" ]; then
    tmp="$dest.tmp.$$"; cp "$src" "$tmp"; chmod 755 "$tmp"; mv "$tmp" "$dest"
    say "installed $dest"; record "$dest"; return
  fi
  region=$(mktemp); merged=$(mktemp)
  sed -n '/^# BEGIN local-only/,/^# END local-only/p' "$dest" > "$region"
  [ -s "$region" ] || printf '# BEGIN local-only\n# END local-only\n' > "$region"
  sed '/^# BEGIN local-only/,$d' "$src" > "$merged"
  cat "$region" >> "$merged"
  sed -n '/^# END local-only/,$p' "$src" | tail -n +2 >> "$merged"
  # Both sides are hashed with the local-only block normalized out.
  # hash_nixwrap is called directly because hash_of normalizes only
  # the destination path and would hash the temp merged file raw.
  if [ "$(hash_nixwrap "$merged")" = "$(hash_nixwrap "$dest")" ]; then
    chmod 755 "$dest"; say "ok       $dest"
  else
    tmp="$dest.tmp.$$"; cp "$merged" "$tmp"; chmod 755 "$tmp"; mv "$tmp" "$dest"
    say "updated  $dest (local-only block preserved)"
  fi
  rm -f "$region" "$merged"
  record "$dest"
}

place() {
  src=$1; dest=$2; mode=$3
  if [ "$dest" = /home/hatch/bin/nixwrap ]; then place_nixwrap "$src" "$dest"; return; fi
  if [ "$CHECK" = 1 ]; then
    if [ ! -f "$dest" ]; then say "MISSING  $dest"; FAIL=1; return; fi
    want=$(manifest_hash "$dest")
    if [ -z "$want" ]; then say "UNRECORDED $dest (re-run the installer from the repo)"; FAIL=1
    elif [ "$(hash_of "$dest")" = "$want" ]; then say "ok       $dest"
    else say "DIFFERS  $dest"; FAIL=1; fi
    return
  fi
  if [ ! -f "$src" ]; then say "ERROR    source missing: $src"; FAIL=1; return; fi
  mkdir -p "$(dirname "$dest")"
  existed=0; [ -f "$dest" ] && existed=1
  if [ "$existed" = 1 ] && cmp -s "$src" "$dest"; then
    chmod "$mode" "$dest"; say "ok       $dest"
  else
    # Write to a temp file and rename: replacing a script in place
    # truncates the inode a running poll may be executing.
    tmp="$dest.tmp.$$"; cp "$src" "$tmp"; chmod "$mode" "$tmp"; mv "$tmp" "$dest"
    if [ "$existed" = 1 ]; then say "updated  $dest"; else say "installed $dest"; fi
  fi
  record "$dest"
}

link() {
  dest=/home/hatch/bin/$1
  want=nixwrap
  case "$1" in
    tailscale|tailscaled)
      # Primary after Phase C is the pixi-base env (setup-pixi.sh
      # repoints these links); until it exists, nixwrap (the nix
      # backup) is the target. Phase B runs before Phase C, so on
      # a fresh install this first links to nixwrap.
      pixi_bin=/home/hatch/pixi-base/.pixi/envs/default/bin/$1
      [ -x "$pixi_bin" ] && want=$pixi_bin
      ;;
  esac
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$want" ]; then
    say "ok       $dest -> $want"
  elif [ "$CHECK" = 1 ]; then
    # A tailscale link still on nixwrap also passes a check run
    # before setup-pixi.sh has repointed it: the nix binary
    # remains a working backup path to the same daemon socket.
    if [ "$want" != nixwrap ] && [ -L "$dest" ] && [ "$(readlink "$dest")" = nixwrap ]; then
      say "ok       $dest -> nixwrap (run setup-pixi.sh for pixi primary)"
    else
      say "BADLINK  $dest"; FAIL=1
    fi
  else
    ln -sf "$want" "$dest"; say "linked   $dest -> $want"
  fi
}

flag() {
  f=$1
  if [ -f "$f" ]; then say "ok       $f"
  elif [ "$CHECK" = 1 ]; then say "MISSING  $f"; FAIL=1
  else mkdir -p "$(dirname "$f")"; touch "$f"; say "created  $f"; fi
}

[ "$CHECK" = 0 ] && mkdir -p /home/hatch/bin /home/hatch/scripts \
  /home/hatch/hooks/scripts /home/hatch/workspace/nix \
  /home/hatch/workspace/pixi \
  /home/hatch/.config/vm-tailscale /home/hatch/.local/state/tailscale

place "$FILES/bin/nixwrap" /home/hatch/bin/nixwrap 755
for t in nix nix-env nix-shell nix-build nix-store nix-channel \
         nix-instantiate nix-collect-garbage nix-hash \
         nix-copy-closure nixsh tailscale tailscaled; do
  link "$t"
done
place "$FILES/scripts/bootstrap-tailscale.sh" /home/hatch/scripts/bootstrap-tailscale.sh 755
place "$FILES/scripts/install-files.sh" /home/hatch/scripts/install-files.sh 755
place "$FILES/scripts/doctor.sh" /home/hatch/scripts/doctor.sh 755
place "$FILES/hooks/nix-boot-trigger.sh" /home/hatch/hooks/scripts/nix-boot-trigger.sh 755
place "$FILES/nix/setup-nix.sh" /home/hatch/workspace/nix/setup-nix.sh 755
place "$FILES/pixi/setup-pixi.sh" /home/hatch/workspace/pixi/setup-pixi.sh 755
place "$FILES/nix/ignored-acls.txt" /home/hatch/workspace/nix/ignored-acls.txt 644
place "$FILES/bin/xattr-retry.c" /home/hatch/workspace/nix/xattr-retry.c 644
flag /home/hatch/.config/vm-tailscale/autostart

if [ "$OUTBOUND" = 1 ]; then
  [ "$CHECK" = 0 ] && mkdir -p /home/hatch/.ssh && chmod 700 /home/hatch/.ssh
  place "$FILES/ssh/tailnet.conf" /home/hatch/.ssh/tailnet.conf 644
  flag /home/hatch/.config/vm-tailscale/outbound
fi

if [ "$BRIDGE" = 1 ]; then
  [ "$CHECK" = 0 ] && mkdir -p /home/hatch/.config/vm-api-bridge /home/hatch/bridge/src
  place "$FILES/scripts/bootstrap-api-bridge.sh" /home/hatch/scripts/bootstrap-api-bridge.sh 755
  place "$FILES/hooks/api-bridge.sh" /home/hatch/hooks/scripts/api-bridge.sh 755
  # The tool copies that bootstrap-api-bridge.sh links into
  # ~/bridge/bin/; the worker answers jobs through those links.
  place "$FILES/api-bridge/bridge-respond" /home/hatch/bridge/src/bridge-respond 755
  place "$FILES/api-bridge/bridge-key" /home/hatch/bridge/src/bridge-key 755
  place "$FILES/api-bridge/bridge-session" /home/hatch/bridge/src/bridge-session 755
  flag /home/hatch/.config/vm-api-bridge/autostart
fi

if [ "$ALBYHUB" = 1 ]; then
  [ "$CHECK" = 0 ] && mkdir -p /home/hatch/.config/vm-albyhub
  place "$FILES/scripts/bootstrap-albyhub.sh" /home/hatch/scripts/bootstrap-albyhub.sh 755
  # No autostart flag here (see header): INSTALL.md 13 creates
  # it only after the user confirms readiness for first-run
  # setup. An existing flag is left untouched.
fi

if [ "$CHECK" = 0 ]; then
  # Preserve manifest entries for files this run did not place
  # (e.g. bridge files on a core-only rerun); replacing the
  # manifest wholesale made doctor report them UNRECORDED.
  if [ -f "$MANIFEST" ]; then
    awk 'NR==FNR { placed[$3]=1; next } $1=="file" && !($3 in placed)' \
      "$MTMP" "$MANIFEST" >> "$MTMP"
  fi
  mv "$MTMP" "$MANIFEST"; say "manifest written to $MANIFEST"
fi
if [ "$FAIL" = 0 ]; then
  say "install-files: all files in place"
else
  say "install-files: drift found (see above)"
fi
exit $FAIL
