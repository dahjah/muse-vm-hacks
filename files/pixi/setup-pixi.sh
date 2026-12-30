#!/bin/sh
# setup-pixi.sh: install Pixi and create the base environment that
# carries Tailscale (INSTALL.md Phase C).
#
# Pixi itself is pinned: PIXI_VERSION, its versioned release
# tarball, and that tarball's SHA-256. To move to another release,
# change both together. The asset below is the x86_64 build (the
# Muse VM architecture); on another architecture, fetch the
# matching asset and its checksum instead.
#
# The Tailscale version follows conda-forge and is locked by the
# base project's pixi.lock after `pixi add`. The conda-forge
# *tailscale* package ships only the CLI; the daemon is the
# separate conda-forge *tailscaled* package, so both are added.
#
# This script starts NOTHING: it never runs tailscaled and never
# stops one. It only (re)points /home/hatch/bin/tailscale[d] at
# the pixi-base env binaries. If a tailscaled from an earlier Nix
# install is already running, its process is untouched (a symlink
# repoint cannot affect an exec'd process); leave it running and
# let the user decide about any later cutover (INSTALL.md sec. 7).
set -e

HOME=/home/hatch
export HOME
export PIXI_NO_TELEMETRY=1

PIXI_VERSION=0.87.0
PIXI_TARBALL_URL=https://github.com/prefix-dev/pixi/releases/download/v$PIXI_VERSION/pixi-x86_64-unknown-linux-musl.tar.gz
PIXI_TARBALL_SHA256=8b101f60fcd7a3792e5788f92477f9e5d77ab7aa57f30ab25e244fbf7bac6aa7

PIXI_BIN=/home/hatch/.pixi/bin/pixi
BASE=/home/hatch/pixi-base
ENV_BIN="$BASE/.pixi/envs/default/bin"

if [ ! -x "$PIXI_BIN" ]; then
  tmp=$(mktemp -d)
  if ! curl -fsSL --max-time 120 -o "$tmp/pixi.tar.gz" "$PIXI_TARBALL_URL"; then
    echo "setup-pixi.sh: could not download Pixi $PIXI_VERSION; nothing was installed" >&2
    rm -rf "$tmp"
    exit 1
  fi
  if ! echo "$PIXI_TARBALL_SHA256  $tmp/pixi.tar.gz" | sha256sum -c - >/dev/null; then
    echo "setup-pixi.sh: the Pixi $PIXI_VERSION tarball failed its checksum; nothing was installed" >&2
    rm -rf "$tmp"
    exit 1
  fi
  tar -xzf "$tmp/pixi.tar.gz" -C "$tmp"
  mkdir -p "$(dirname "$PIXI_BIN")"
  cp "$tmp/pixi" "$PIXI_BIN"
  chmod 755 "$PIXI_BIN"
  rm -rf "$tmp"
fi

if [ ! -f "$BASE/pixi.toml" ]; then
  "$PIXI_BIN" init "$BASE"
fi
cd "$BASE"
grep -q '^tailscale = ' pixi.toml || "$PIXI_BIN" add tailscale
grep -q '^tailscaled = ' pixi.toml || "$PIXI_BIN" add tailscaled
"$PIXI_BIN" install

if [ ! -x "$ENV_BIN/tailscale" ] || [ ! -x "$ENV_BIN/tailscaled" ]; then
  echo "setup-pixi.sh: pixi-base env binaries missing after install; stopping" >&2
  exit 1
fi
"$ENV_BIN/tailscale" version

mkdir -p /home/hatch/bin
ln -sf "$ENV_BIN/tailscale" /home/hatch/bin/tailscale
ln -sf "$ENV_BIN/tailscaled" /home/hatch/bin/tailscaled
echo "setup-pixi.sh: pixi-base ready; /home/hatch/bin/tailscale[d] now point into it. Nothing was started or stopped."
