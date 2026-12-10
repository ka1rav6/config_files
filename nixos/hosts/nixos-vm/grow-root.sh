#!/usr/bin/env bash
# Grow the VM's root (/dev/vda2, ext4) to fill /dev/vda after the image was
# enlarged on the host with `qemu-img resize ~/nixos-vm/nixos.qcow2 80G`.
# Safe to run on the mounted root; run as root inside the VM.
set -euo pipefail
disk=/dev/vda
part=${disk}2

# The backup GPT header still sits at the old end of the disk: move it.
sfdisk --relocate gpt-bak-std "$disk"
# Extend partition 2 to the end of the disk (start sector unchanged).
echo ", +" | sfdisk --no-reread -N 2 "$disk"
partx -u "$disk"
resize2fs "$part"
df -h /
