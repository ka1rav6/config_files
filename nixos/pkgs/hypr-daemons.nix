# The event-driven C helpers in window-manager/hypr/daemons, built with the
# repo's own Makefile. On Ubuntu they are compiled by hand into ~/.local/bin;
# here the system builds them and restore.py links ~/.local/bin/<name> to
# /run/current-system/sw/bin/<name>, so every path that names them still works.
{ lib, stdenv, pkg-config, systemd, src }:

stdenv.mkDerivation {
  pname = "hypr-daemons";
  version = "0-unstable";
  src = "${src}/window-manager/hypr/daemons";

  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ systemd ]; # libsystemd (sd-bus) for barfeed-kdeconnect

  # `make install` only installs the user programs; install the root daemon
  # too so a host with the tablet-mode switch can point a service at it.
  installPhase = ''
    runHook preInstall
    make install PREFIX=$out
    install -m 0755 build/hypr-digitizerd $out/bin/
    runHook postInstall
  '';

  meta.platforms = lib.platforms.linux;
}
