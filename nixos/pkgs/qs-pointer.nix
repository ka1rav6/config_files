# window-manager/hypr/plugins/qs-pointer, built against the exact Hyprland the
# system runs. On Ubuntu load.sh compiles it at login against
# /usr/include/hyprland; NixOS has no such headers, so load.sh picks this build
# up from /run/current-system/sw/lib/qs-pointer/qs-pointer.so instead.
{ lib, hyprlandPlugins, hyprland, src }:

hyprlandPlugins.mkHyprlandPlugin {
  inherit hyprland;
  pluginName = "qs-pointer";
  version = "0-unstable";
  src = "${src}/window-manager/hypr/plugins/qs-pointer";

  buildPhase = ''
    runHook preBuild
    $CXX -shared -fPIC -std=c++2b -O2 -idirafter compat main.cpp -o qs-pointer.so \
      $(pkg-config --cflags pixman-1 libdrm hyprland pangocairo libinput libudev wayland-server xkbcommon)
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 qs-pointer.so $out/lib/qs-pointer/qs-pointer.so
    runHook postInstall
  '';

  meta.platforms = lib.platforms.linux;
}
