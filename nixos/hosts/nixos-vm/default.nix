# The QEMU test VM (~/nixos-vm on the Ubuntu host: ./run.sh, ./vmssh.sh).
# Carries over everything VM-specific from the original /etc/nixos/configuration.nix.
{ ... }:

{
  imports = [ ./hardware-configuration.nix ];

  networking.hostName = "nixos-vm";

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # Console on both the QEMU window and the serial port.
  boot.kernelParams = [ "console=ttyS0,115200" "console=tty0" ];

  users.users.kairav = {
    # Only applies when the user is first created; the password you set with
    # `passwd` is kept.
    initialPassword = "nixos";
    openssh.authorizedKeys.keyFiles = [ ./authorized_key ];
  };
  security.sudo.wheelNeedsPassword = true;

  # SSH from the host (port 2222 forwarded by run.sh).
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  # Guest integration for QEMU.
  services.qemuGuest.enable = true;
  services.spice-vdagentd.enable = true;

  # Do not change after install. See `man configuration.nix`.
  system.stateVersion = "26.11";
}
