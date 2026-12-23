# albyhub: Alby Hub (self-custodial Lightning wallet hub with
# Nostr Wallet Connect), packaged as a Nix derivation.
#
# Unlike the API Bridge module there is no in-repo source: the
# derivation fetches the official getAlby/hub server release
# tarball (hash pinned below, taken from the release's signed
# manifest) and installs its two files, bin/albyhub and
# lib/libldk_node.so. The binary finds the library through its
# $ORIGIN/../lib rpath, which the $out layout preserves;
# autoPatchelf rewrites the interpreter and the remaining
# library paths for the Nix store.
#
# Install (from the repo checkout):
#   nix-env -f files/albyhub/albyhub.nix -i
# Wallet state is NOT part of the package; the hub keeps it in
# $HOME/.local/share/albyhub at runtime. The bootstrap starts
# the hub with HOME=/home/hatch so the wallet database persists
# across VM clears (see files/scripts/bootstrap-albyhub.sh).
let
  pkgs = import <nixpkgs> { };
in
pkgs.stdenv.mkDerivation rec {
  pname = "albyhub";
  version = "1.24.11";

  src = pkgs.fetchurl {
    url = "https://github.com/getAlby/hub/releases/download/v${version}/albyhub-Server-Linux-x86_64.tar.bz2";
    sha256 = "9d7102072509f43b3def49be72720166b8b4c8788e0adbd9fd0ef96373e6e92f";
  };

  nativeBuildInputs = [ pkgs.autoPatchelfHook ];

  # The release tarball records ownership as uid/gid 1001, which the
  # builder cannot chown to, so the default unpackPhase fails with
  # "Cannot change ownership". Extract manually in installPhase
  # with --no-same-owner instead.
  dontUnpack = true;
  buildInputs = [ pkgs.stdenv.cc.cc.lib ];

  installPhase = ''
    runHook preInstall
    tar --no-same-owner -xjf $src
    mkdir -p $out/bin $out/lib
    cp "$(find . -type f -name albyhub | head -n 1)" $out/bin/albyhub
    cp "$(find . -type f -name libldk_node.so | head -n 1)" $out/lib/libldk_node.so
    chmod +x $out/bin/albyhub
    runHook postInstall
  '';

  meta = {
    description = "Alby Hub: self-custodial Lightning wallet hub with Nostr Wallet Connect (official release binary)";
    homepage = "https://github.com/getAlby/hub";
    license = pkgs.lib.licenses.asl20;
    platforms = [ "x86_64-linux" ];
    mainProgram = "albyhub";
  };
}
