#!/usr/bin/env python3
"""dotfiles-restore: bootstrap.py for NixOS.

Copies every tracked config out of ~/dotfiles into place, using the same path
list as bootstrap.py (custom-binaries/bin/config-backup's DEFAULT_BACKUP_PATHS
plus backup_paths.json). The files land as ordinary, writable copies -- exactly
like Ubuntu -- so theme-switch, matugen and config-backup keep working.

What differs from bootstrap.py, and why:

  * ~/.local/bin is filtered. pip/uv console-script shims (they import modules
    from Ubuntu's Python), and wrappers for things Ubuntu installed by hand
    (~/Qt Quickshell, kitty.app, AppImages), are skipped: NixOS provides the
    real programs on PATH. The C daemons and a few hand-installed tools are
    linked to the system's Nix builds instead (NIX_LINKS).
  * Snap units are skipped (there is no snapd).
  * Anything overwritten is first moved to
    ~/.local/state/dotfiles-restore/backup-<time>/, so a restore can be undone.
  * After the first full restore, runs are "missing files only" unless --force:
    the NixOS activation calls this on every rebuild and login, and must never
    clobber what you changed since.

    dotfiles-restore --dry-run     # show what would happen
    dotfiles-restore               # first time: everything; later: missing only
    dotfiles-restore --force       # overwrite again from the repo (backed up)
"""

import argparse
import importlib.util
import json
import os
import shutil
import sys
import time
from importlib.machinery import SourceFileLoader
from pathlib import Path

HOME = Path.home()
REPO = Path(os.environ.get("DOTFILES_DIR", HOME / "dotfiles"))
STATE = HOME / ".local/state/dotfiles-restore"
STAMP = STATE / "first-restore-done"
LOCAL_BIN = HOME / ".local/bin"
SYSTEM_BIN = Path("/run/current-system/sw/bin")

# ~/.local/bin/<name> -> /run/current-system/sw/bin/<name>. These names are
# called by absolute ~/.local/bin path from the configs, so they must exist
# there; pointing at the system profile keeps them current across rebuilds.
NIX_LINKS = [
    "barfeed-hyprtodo", "barfeed-kdeconnect", "hypr-ipc-shim", "hypr-ipc-send",
    "hypr-digitizer-ctl", "matugen", "quickshell",
]

# Ubuntu-only wrappers and binaries in custom-binaries/bin that would shadow
# the Nix-provided program of the same name (~/.local/bin is first on PATH).
SKIP_BIN = {
    "quickshell",      # wrapper around ~/Qt/6.8.3 + ~/dev/forks/quickshell
    "kitty",           # ~/.local/kitty.app launcher
    "zoxide", "uvx",   # release binaries; Nix has both
    "arduino",         # ~/.local/opt/arduino-ide.AppImage
    "antigravity",     # ~/.local/opt/antigravity
    "cursor", "agent", "cursor-agent",  # ~/.local/opt Cursor install
    "magick",          # ImageMagick AppImage dispatcher
    "markitdown",      # uv tool shim with a hardcoded venv interpreter
}

SKIP_PATHS = {
    HOME / ".config/systemd/user/default.target.wants/snap.snapd-desktop-integration.snapd-desktop-integration.service",
    HOME / ".config/systemd/user/timers.target.wants/snap.firmware-updater.firmware-notifier.timer",
}

PIP_SHIM_MARK = b"sys.argv[0] = re.sub("


def entries():
    """The exact list bootstrap.py restores."""
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_loader(
        "bootstrap", SourceFileLoader("bootstrap", str(REPO / "bootstrap.py")))
    bootstrap = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(bootstrap)
    return bootstrap.entries()


def skip_reason(dest: Path, src: Path):
    if dest in SKIP_PATHS:
        return "snap unit"
    if dest.parent == LOCAL_BIN:
        if dest.name in NIX_LINKS:
            return "linked to Nix build"
        if dest.name in SKIP_BIN:
            return "Ubuntu-only wrapper"
        if not src.is_symlink() and src.is_file():
            head = src.read_bytes()[:4096]
            if head.startswith(b"\x7fELF"):
                return None  # copied as on Ubuntu; nix-ld lets it run
            if PIP_SHIM_MARK in head or head.startswith(b"#!/home/"):
                return "pip/uv shim (Nix provides the tool)"
    return None


def walk(src: Path, dest: Path):
    """Yield (src_file, dest_file) pairs, files and symlinks only."""
    if src.is_dir() and not src.is_symlink():
        for root, dirs, files in os.walk(src):
            r = Path(root)
            for d in list(dirs):
                if (r / d).is_symlink():
                    files.append(d)
                    dirs.remove(d)
            for f in files:
                s = r / f
                yield s, dest / s.relative_to(src)
    else:
        yield src, dest


def place(src: Path, dest: Path, backup_root: Path, dry: bool):
    if dest.exists() or dest.is_symlink():
        rel = dest.relative_to(HOME) if dest.is_relative_to(HOME) else Path(str(dest).lstrip("/"))
        if not dry:
            target = backup_root / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(dest), str(target))
    if dry:
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    if src.is_symlink():
        os.symlink(os.readlink(src), dest)
    else:
        shutil.copy2(src, dest)
        # Store-style read-only files are useless as configs.
        dest.chmod(dest.stat().st_mode | 0o200)


def link_nix_builds(dry: bool, backup_root: Path):
    for name in NIX_LINKS:
        target = SYSTEM_BIN / name
        dest = LOCAL_BIN / name
        if not target.exists():
            continue
        if dest.is_symlink() and os.readlink(dest) == str(target):
            continue
        print(f"  link  {dest}  ->  {target}")
        if dry:
            continue
        if dest.exists() or dest.is_symlink():
            place_backup = backup_root / dest.relative_to(HOME)
            place_backup.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(dest), str(place_backup))
        LOCAL_BIN.mkdir(parents=True, exist_ok=True)
        os.symlink(target, dest)


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("-n", "--dry-run", action="store_true")
    ap.add_argument("--force", action="store_true",
                    help="overwrite existing files from the repo (backed up first)")
    ap.add_argument("--links-only", action="store_true",
                    help="only refresh the ~/.local/bin links to Nix builds")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args(argv)

    if not (REPO / "bootstrap.py").exists():
        print(f"dotfiles-restore: no repo at {REPO}, nothing to do", file=sys.stderr)
        return 0

    backup_root = STATE / time.strftime("backup-%Y%m%d-%H%M%S")
    overwrite = args.force or not STAMP.exists()
    copied = kept = skipped = 0

    if not args.links_only:
        for entry in entries():
            dest_top = Path(entry["path"])
            src_top = REPO / entry["category"] / dest_top.name
            if not src_top.exists():
                continue
            for src, dest in walk(src_top, dest_top):
                why = skip_reason(dest, src)
                if why:
                    skipped += 1
                    if not args.quiet:
                        print(f"  skip  {dest}  ({why})")
                    continue
                if (dest.exists() or dest.is_symlink()) and not overwrite:
                    kept += 1
                    continue
                copied += 1
                if not args.quiet:
                    print(f"  copy  {src.relative_to(REPO)}  ->  {dest}")
                place(src, dest, backup_root, args.dry_run)

    link_nix_builds(args.dry_run, backup_root)

    if not args.dry_run and not args.links_only:
        STATE.mkdir(parents=True, exist_ok=True)
        STAMP.touch()
    verb = "would copy" if args.dry_run else "copied"
    print(f"dotfiles-restore: {verb} {copied}, kept {kept} existing, skipped {skipped}"
          + (f"; replaced files are in {backup_root}" if backup_root.exists() else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
