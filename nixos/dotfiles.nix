# Put the repo's configs into ~ (restore.py, the NixOS twin of bootstrap.py)
# and supply the per-user pieces Ubuntu got from installers rather than apt:
# oh-my-zsh and its two custom plugins, and ~/.fzf.zsh.
#
# On activation (every `nixos-rebuild switch` and every login) the first run
# restores everything; later runs only refresh the ~/.local/bin links to Nix
# builds. Use `dotfiles-restore` by hand for anything more (see its --help).
{ config, lib, pkgs, ... }:

let
  user = "kairav";

  dotfiles-restore = pkgs.writeShellScriptBin "dotfiles-restore" ''
    exec ${pkgs.python3}/bin/python3 -I ${./restore.py} "$@"
  '';

  zshSetup = pkgs.writeShellScript "dotfiles-zsh-setup" ''
    set -eu
    omz="$HOME/.oh-my-zsh"
    # A writable copy, like the git clone Ubuntu has: oh-my-zsh writes its
    # cache and completion dump inside $ZSH.
    if [ ! -e "$omz/oh-my-zsh.sh" ]; then
      ${pkgs.coreutils}/bin/mkdir -p "$omz"
      ${pkgs.coreutils}/bin/cp -rT ${pkgs.oh-my-zsh}/share/oh-my-zsh "$omz"
      ${pkgs.coreutils}/bin/chmod -R u+w "$omz"
    fi
    # .zshrc loads these two from $ZSH/custom/plugins. Point them at the
    # system copies (stable /run/current-system paths survive updates).
    for p in zsh-autosuggestions zsh-syntax-highlighting; do
      d="$omz/custom/plugins/$p"
      if [ ! -e "$d/$p.plugin.zsh" ]; then
        ${pkgs.coreutils}/bin/mkdir -p "$d"
        printf 'source /run/current-system/sw/share/%s/%s.zsh\n' "$p" "$p" > "$d/$p.plugin.zsh"
      fi
    done
    # .zshrc sources ~/.fzf.zsh for fzf's key bindings and completion.
    if [ ! -e "$HOME/.fzf.zsh" ]; then
      printf '%s\n' '# Written by the NixOS dotfiles module: fzf key bindings + completion.' \
        'eval "$(fzf --zsh)"' > "$HOME/.fzf.zsh"
    fi
  '';
in
{
  environment.systemPackages = [ dotfiles-restore ];

  system.userActivationScripts.dotfiles = {
    text = ''
      if [ "$USER" = "${user}" ] && [ -d "$HOME/dotfiles" ]; then
        export PATH=/run/current-system/sw/bin:$PATH
        ${zshSetup} || echo "dotfiles: zsh setup failed" >&2
        if [ -e "$HOME/.local/state/dotfiles-restore/first-restore-done" ]; then
          ${dotfiles-restore}/bin/dotfiles-restore --links-only --quiet || true
        else
          ${dotfiles-restore}/bin/dotfiles-restore --quiet || echo "dotfiles: restore failed" >&2
        fi
      fi
    '';
  };
}
