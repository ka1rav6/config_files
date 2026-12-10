# Everything the Ubuntu machine had installed, by source:
#   packages_installed.txt (apt), the README's "tools apt does not have"
#   (upstream tarballs, cargo, pipx, snaps), and ~/.local/bin pip tools.
# Ubuntu-only plumbing (ubuntu-desktop, grub/shim, language packs, snapd,
# software-properties) has no counterpart and is left out on purpose.
# lib*-dev packages are in the flake's devShell (`nix develop ~/dotfiles#native`).
{ pkgs, dotfilesSrc, ... }:

let
  # apt python3-* packages plus the pip-installed console scripts that lived
  # in ~/.local/bin (jupyter*, ipython, uvicorn, streamlit, pyinstaller, ...).
  # `python` is included, standing in for python-is-python3.
  python = pkgs.python3.withPackages (ps: with ps; [
    pip virtualenv build pybind11 tkinter
    numpy pandas matplotlib pillow plotly
    fastapi flask django uvicorn httpx websockets websocket-client pymongo netifaces
    jupyterlab notebook ipython debugpy
    pyinstaller watchdog sqlparse send2trash pygments cairosvg jsonschema mistune
    pynvim python-dotenv pyjson5 cffi
  ]);

  # texlive-latex-extra + texlive-fonts-extra/recommended on top of a medium scheme.
  texlive = pkgs.texliveMedium.withPackages (ps: with ps; [ collection-latexextra collection-fontsextra ]);

  hypr-daemons = pkgs.callPackage ./pkgs/hypr-daemons.nix { src = dotfilesSrc; };
  qs-pointer = pkgs.callPackage ./pkgs/qs-pointer.nix { src = dotfilesSrc; };
in
{
  environment.systemPackages = with pkgs; [
    # --- Hyprland desktop (hyprland, xdph and xwayland come from programs.hyprland)
    hypridle hyprlock hyprpaper hyprpicker hyprpolkitagent
    quickshell waybar wofi wlogout mako nwg-dock-hyprland nwg-drawer
    matugen gsimplecal cliphist wl-clipboard grim slurp wf-recorder wtype wev wlsunset
    brightnessctl playerctl pavucontrol networkmanagerapplet libnotify zenity xclip
    xdg-utils xdg-user-dirs yaru-theme adwaita-icon-theme qt6.qtwayland
    hypr-daemons qs-pointer

    # --- Terminal, shell, CLI
    kitty zsh oh-my-zsh zsh-autosuggestions zsh-syntax-highlighting
    bat eza fd ripgrep fzf zoxide sd delta jq tree btop htop tmux yazi lazygit just
    fastfetch direnv gh git glow file hexedit p7zip zip unzip wget curl rsync socat
    rclone gocryptfs sshfs lsof pciutils usbutils net-tools iw dnsutils
    cmatrix sl pipes moon-buggy nsnake tty-clock asciiquarium

    # --- Editors
    neovim neovide vim-full vscode code-cursor kdePackages.ghostwriter

    # --- C/C++ and other toolchains (build-essential, gcc-14/15, clang-20, ...)
    gcc gnumake cmake meson ninja pkg-config clang-tools lld bear nasm tinycc gdb valgrind
    universal-ctags doxygen graphviz acpica-tools
    pkgsCross.riscv64-embedded.buildPackages.gcc
    lua5_4 go rustup zig odin ols nodejs typescript uv pipx pipenv maven jdk21
    python cppman

    # --- Documents and media
    sioyek zathura kdePackages.okular mupdf poppler-utils pandoc texlive
    libreoffice ffmpeg imagemagick exiftool vlc obs-studio blender eog cava

    # --- Apps
    google-chrome brave thunderbird nautilus gnome-calculator endeavour gtg
    blueman kdePackages.kdeconnect-kde arduino-ide scenebuilder godot
    jetbrains-toolbox antigravity-ide opencode claude-code ollama
    notmuch lieer postgresql mongosh

    # --- Hardware / diagnostics
    evtest libinput inotify-tools mesa-demos vulkan-tools intel-gpu-tools efibootmgr
  ];

  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      inter                         # Quickshell UI font
      nerd-fonts.jetbrains-mono     # kitty, waybar
      nerd-fonts.symbols-only
      material-symbols              # Quickshell icons
      ubuntu-classic ubuntu-sans    # GTK font (gtk-font-name=Ubuntu 11)
      fira-code                     # fonts-firacode
      noto-fonts noto-fonts-cjk-sans noto-fonts-color-emoji
      font-awesome
    ];
  };
}
