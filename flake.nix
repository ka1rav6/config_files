{
  # NixOS port of the Ubuntu 24.04 desktop this repo snapshots.
  #
  # The modules live in ./nixos. The configs themselves
  # are NOT turned into Nix: they stay the plain files this repo already holds,
  # and nixos/restore.py copies them into ~ the same way bootstrap.py does on
  # Ubuntu. Nix supplies what apt, PPAs, snaps and hand builds supplied there.
  #
  # Apply on the VM (the repo is a git checkout, so new files must be
  # `git add`ed before Nix can see them):
  #     sudo nixos-rebuild switch --flake ~/dotfiles#nixos-vm
  description = "kairav's desktop: NixOS edition of the Ubuntu dotfiles";

  inputs = {
    # Pinned to the revision the VM was installed from, so the first switch
    # reuses everything already in its store. `nix flake update` moves it on.
    nixpkgs.url = "github:NixOS/nixpkgs/4d32be5ef474bfdd57d7074c70e61e1f029b62af";
  };

  outputs = { self, nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; config.allowUnfree = true; };
    in
    {
      nixosConfigurations.nixos-vm = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { dotfilesSrc = self; };
        modules = [
          ./nixos/common.nix
          ./nixos/hosts/nixos-vm
        ];
      };

      packages.${system} = {
        hypr-daemons = pkgs.callPackage ./nixos/pkgs/hypr-daemons.nix { src = self; };
        qs-pointer = pkgs.callPackage ./nixos/pkgs/qs-pointer.nix { src = self; };
      };

      # Ubuntu had ~50 lib*-dev packages installed globally so that bare
      # `cmake`/`make`/pkg-config builds found them. NixOS keeps headers out of
      # the global environment; enter this shell to get the same set:
      #     nix develop ~/dotfiles#native
      devShells.${system}.native = pkgs.mkShell {
        packages = with pkgs; [ pkg-config cmake meson ninja gnumake gcc clang-tools gdb valgrind bear ];
        buildInputs = with pkgs; [
          gtk3 gtk4 libadwaita gtk-layer-shell libayatana-appindicator gobject-introspection
          glfw glew libdrm libgbm libinput mesa freetype
          opencv gtest fmt jsoncpp cli11 cereal asio assimp jemalloc libdwarf
          pipewire polkit pam dbus systemd bluez fuse
          hyprland.dev aquamarine hyprutils hyprlang hyprcursor hyprgraphics
          wayland wayland-protocols wayland-scanner libxkbcommon pixman pango cairo
        ];
      };
    };
}
