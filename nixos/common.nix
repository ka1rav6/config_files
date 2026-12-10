# Machine-independent part: what the Ubuntu desktop is, as NixOS options.
# Host files (hosts/<name>) add disks, boot and hardware.
{ config, lib, pkgs, ... }:

{
  imports = [
    ./packages.nix
    ./fhs-compat.nix
    ./dotfiles.nix
  ];

  nixpkgs.config.allowUnfree = true;
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  time.timeZone = "Asia/Kolkata";
  i18n.defaultLocale = "en_US.UTF-8";

  # --- Network: NetworkManager + a default-deny firewall (ufw on Ubuntu).
  networking.networkmanager.enable = true;
  networking.firewall.enable = true;

  # --- User
  users.users.kairav = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [ "wheel" "networkmanager" "video" "audio" "input" "dialout" "docker" "libvirtd" ];
  };

  # --- Shell. oh-my-zsh (from ~/.zshrc) runs compinit and draws the prompt, so
  # the system zshrc must not do either first.
  programs.zsh = {
    enable = true;
    enableGlobalCompInit = false;
    promptInit = "";
  };

  # --- Hyprland session, started by SDDM through UWSM.
  programs.hyprland = {
    enable = true;
    withUWSM = true;
    xwayland.enable = true;
  };
  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
  };
  services.displayManager.defaultSession = "hyprland-uwsm";
  xdg.portal.extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
  hardware.graphics.enable = true;

  # autostart.lua runs `systemctl --user start hyprpolkitagent.service`.
  systemd.packages = [ pkgs.hyprpolkitagent ];
  security.polkit.enable = true;

  # --- Desktop services Ubuntu has enabled.
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };
  security.rtkit.enable = true;
  hardware.bluetooth.enable = true;
  services.blueman.enable = true;
  services.power-profiles-daemon.enable = true;
  services.upower.enable = true;
  services.udisks2.enable = true;
  services.gvfs.enable = true;
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.sddm.enableGnomeKeyring = true;
  programs.dconf.enable = true;
  programs.gnupg.agent.enable = true;
  programs.kdeconnect.enable = true; # also opens its firewall ports
  programs.firefox.enable = true;
  services.flatpak.enable = true;
  zramSwap.enable = true; # zram-config

  # Installed but not started at boot, as on Ubuntu (docker.socket still
  # starts the daemon on first use).
  virtualisation.docker = {
    enable = true;
    enableOnBoot = false;
  };
  virtualisation.libvirtd.enable = true;
}
