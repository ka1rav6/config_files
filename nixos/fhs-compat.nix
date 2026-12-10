# Make the Ubuntu-shaped paths the dotfiles use resolve on NixOS, so the
# configs themselves do not have to change.
{ pkgs, ... }:

{
  # /usr/bin/<anything> and /bin/<anything> resolve through PATH: covers the
  # 50-odd `#!/usr/bin/python`, `#!/bin/bash` and `#!/bin/python` scripts, and
  # literal paths such as /usr/bin/cava in quickshell or /usr/bin/sioyek.
  services.envfs.enable = true;

  # Run binaries built on Ubuntu (copa, orga, dev, odinfmt in ~/.local/bin;
  # nvm/npm-downloaded tools; vendor tarballs) with the standard loader path.
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib zlib zstd openssl curl glib libgcc
      libx11 libxkbcommon wayland libGL vulkan-loader
      fontconfig freetype dbus systemd icu nss nspr expat
    ];
  };

  # Fixed paths that the configs name and envfs does not cover.
  systemd.tmpfiles.rules = [
    # scratchpads.lua and Chrome's own web-app .desktop files.
    "L+ /opt/google/chrome/google-chrome - - - - /run/current-system/sw/bin/google-chrome-stable"
    # ~/.config/systemd/user/ollama.service (the user-level server Ubuntu runs).
    "L+ /usr/local/bin/ollama - - - - /run/current-system/sw/bin/ollama"
    # autostart.lua starts KDE Connect's daemon from Ubuntu's libexec path.
    "L+ /usr/lib/x86_64-linux-gnu/libexec/kdeconnectd - - - - ${pkgs.kdePackages.kdeconnect-kde}/bin/kdeconnectd"
    # btop.conf and theme-switch use /usr/share/btop/themes/<name>.theme.
    "L+ /usr/share/btop - - - - ${pkgs.btop}/share/btop"
    # Quickshell's cursor-theme picker scans /usr/share/icons.
    "L+ /usr/share/icons - - - - /run/current-system/sw/share/icons"
  ];

  # Expose the pieces above under /run/current-system/sw.
  environment.pathsToLink = [
    "/share/icons"
    "/lib/qs-pointer"
    "/share/zsh-autosuggestions"
    "/share/zsh-syntax-highlighting"
    "/share/oh-my-zsh"
  ];
}
