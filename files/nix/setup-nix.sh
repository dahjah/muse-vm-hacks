#!/bin/sh
# Reinstall Nix on a Muse VM (e.g. after a VM replacement).
# Installs the one Nix release pinned below (NIX_VERSION), from its
# versioned official installer, checked against NIX_INSTALL_SHA256.
#
# Key discovery: files on the regular filesystems here acquire an immutable
# xattr (user.hatch_tainted[.n]) that cannot be removed from inside the VM,
# and stock Nix refuses store paths whose xattrs it cannot strip. The fix is
# Nix's own `ignored-acls` setting (runbook section 4): list the marker
# attributes there and Nix leaves them alone. That lets the store live on
# the real disk at /home/hatch/nixdisk (100G volume, persistent), bind-mounted
# over /nix per session (mounts don't persist across sessions; the wrappers
# in /home/hatch/bin do the mount automatically).
# Also: root single-user install needs the sandbox off (see /etc/nix/nix.conf).
set -e

# Backing directory for the store: default is the persistent disk
# volume. Pass /var/tmp/nixroot for the tmpfs stage (INSTALL.md
# section 4, "Installing packages").

# Nix release pin: the version, its versioned installer, and that
# installer's SHA-256 (published beside it as install.sha256). The
# installer carries the hashes of the tarballs it downloads, so this
# one checksum covers the whole download. To move to another
# release, change NIX_VERSION and NIX_INSTALL_SHA256 together.
# Nix 2.36 cannot run here (INSTALL.md section 10): check both
# points listed there before moving to any other release.
NIX_VERSION=2.35.4
NIX_INSTALL_URL=https://releases.nixos.org/nix/nix-$NIX_VERSION/install
NIX_INSTALL_SHA256=118c3dfa04bdc946b3f577365b9a295607142c9b920e2c07b184e266d62b1ee1

# xattr-retry shim: ensure the pinned CI-built .so is present
# and preload it for everything this script runs, since these
# nix calls do not pass through the wrappers (see nixwrap for
# the full explanation). The pin here and in nixwrap must
# match. A .so already present is never overwritten.
XATTR_SHIM=/home/hatch/bin/xattr-retry.so
XATTR_SHIM_URL=https://github.com/dahjah/muse-vm-hacks/releases/download/shim-v1/xattr-retry.so
XATTR_SHIM_SHA256=19038c96d55f08eda8388b41a68be4c9bcdc3554fa7fc6e1fe5985c5189852e2
if [ ! -f "$XATTR_SHIM" ]; then
  shim_tmp="$XATTR_SHIM.tmp.$$"
  if curl -fsSL --max-time 30 -o "$shim_tmp" "$XATTR_SHIM_URL" && \
     echo "$XATTR_SHIM_SHA256  $shim_tmp" | sha256sum -c - >/dev/null; then
    mv "$shim_tmp" "$XATTR_SHIM"
  else
    rm -f "$shim_tmp"
    echo "setup-nix.sh: warning: xattr-retry shim could not be fetched; continuing without it" >&2
  fi
fi
if [ -f "$XATTR_SHIM" ]; then
  LD_PRELOAD="$XATTR_SHIM${LD_PRELOAD:+:$LD_PRELOAD}"
  export LD_PRELOAD
fi

BACKING=${1:-/home/hatch/nixdisk}
mkdir -p "$BACKING" /nix /etc/nix
# The ignored-acls list is single-sourced in ignored-acls.txt,
# beside this script (INSTALL.md sections 4 and 10); fall back
# to the built-in list if that file is unavailable.
ACL_FILE="$(dirname "$0")/ignored-acls.txt"
if [ -f "$ACL_FILE" ]; then
  ACL_VALUE=$(grep -v -e '^#' -e '^$' "$ACL_FILE" | tr '\n' ' ' | sed 's/  */ /g; s/ $//')
else
  ACL_VALUE='security.csm security.selinux system.nfs4_acl security.tamper_marker user.hatch_tainted user.hatch_tainted.n user.hatch_tainted.u'
fi
cat > /etc/nix/nix.conf <<CONF
sandbox = false
build-users-group =
experimental-features = nix-command flakes
ignored-acls = $ACL_VALUE
CONF
mountpoint -q /nix || mount --bind "$BACKING" /nix

# Fetch the pinned installer and run it only if it matches the pin.
# A failed download or a checksum mismatch stops here with nothing
# installed.
NIX_INSTALL_TMP=$(mktemp)
if ! curl -fsSL --max-time 120 "$NIX_INSTALL_URL" -o "$NIX_INSTALL_TMP"; then
  rm -f "$NIX_INSTALL_TMP"
  echo "setup-nix.sh: could not download the Nix $NIX_VERSION installer from $NIX_INSTALL_URL; nothing was installed" >&2
  exit 1
fi
if ! echo "$NIX_INSTALL_SHA256  $NIX_INSTALL_TMP" | sha256sum -c - >/dev/null; then
  rm -f "$NIX_INSTALL_TMP"
  echo "setup-nix.sh: the Nix $NIX_VERSION installer failed its checksum; nothing was installed" >&2
  exit 1
fi
sh "$NIX_INSTALL_TMP" --no-daemon --yes || true
rm -f "$NIX_INSTALL_TMP"
# The store path of the pinned release: the one named
# <hash>-nix-<NIX_VERSION> that holds a runnable nix-env.
NIXBIN=
for p in /nix/store/*-nix-"$NIX_VERSION"; do
  if [ -x "$p/bin/nix-env" ]; then NIXBIN=$p; break; fi
done
# The root profile must hold exactly the pinned release. A profile
# that has no nix, or another release (an earlier install), gets the
# pinned one, which replaces any nix already there.
profile_is_pinned() {
  [ "$(/root/.nix-profile/bin/nix --version 2>/dev/null)" = "nix (Nix) $NIX_VERSION" ]
}
if ! profile_is_pinned; then
  if [ -z "$NIXBIN" ]; then
    echo "setup-nix.sh: no nix $NIX_VERSION found in /nix/store after the installer ran; cannot set up the root profile" >&2
    exit 1
  fi
  sudo HOME=/root "$NIXBIN/bin/nix-env" -i "$NIXBIN"
  if ! profile_is_pinned; then
    echo "setup-nix.sh: the root profile still does not run nix $NIX_VERSION after installing it (got: $(/root/.nix-profile/bin/nix --version 2>&1)); stopping before the channel steps" >&2
    exit 1
  fi
fi
export PATH="/root/.nix-profile/bin:$PATH"
nix-channel --add https://channels.nixos.org/nixpkgs-unstable nixpkgs || true
nix-channel --update
nix --version
