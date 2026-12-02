#!/usr/bin/env bash
set -euo pipefail
die(){ echo "$*" >&2; exit 1; }
[[ $EUID == 0 && $# == 3 ]] || die "Usage: sudo bash install.sh ROOT_PART ESP_PART BUNDLE_DIR"
root=$(realpath "$1"); esp=$(realpath "$2"); bundle=$(realpath "$3")
[[ "$root" != "$esp" ]] || die "Partitions must differ"
for p in "$root" "$esp"; do
  [[ -b "$p" && $(lsblk -dnro TYPE "$p") == part ]] || die "Not a partition: $p"
  [[ -z $(lsblk -nro MOUNTPOINTS "$p") ]] || die "Already mounted: $p"
done
[[ $(blkid -s TYPE -o value "$root") == ext4 ]] || die "Root must be preformatted ext4"
[[ $(blkid -s TYPE -o value "$esp") == vfat ]] || die "ESP must be preformatted FAT32"
[[ $(lsblk -dnro PARTTYPE "$esp" | tr A-Z a-z) == c12a7328-f81f-11d2-ba4b-00a0c93ec93b ]] || die "ESP must have GPT EFI type"
ru=$(blkid -s UUID -o value "$root"); eu=$(blkid -s UUID -o value "$esp")
[[ -n "$ru" && -n "$eu" ]] || die "Missing UUID"
(cd "$bundle"; sha256sum -c SHA256SUMS)
tmp=$(mktemp -d)
cleanup(){ umount "$tmp/esp" 2>/dev/null || true; umount "$tmp/root" 2>/dev/null || true; rmdir "$tmp/esp" "$tmp/root" "$tmp" 2>/dev/null || true; }
trap cleanup EXIT
mkdir "$tmp/root" "$tmp/esp"
mount -o ro "$root" "$tmp/root"
mount -o ro "$esp" "$tmp/esp"
[[ -z $(find "$tmp/root" -mindepth 1 -maxdepth 1 ! -name lost+found -print -quit) ]] || die "Root is not empty"
[[ -z $(find "$tmp/esp" -mindepth 1 -maxdepth 1 -print -quit) ]] || die "ESP is not empty"
lsblk -o NAME,SIZE,FSTYPE,PARTLABEL,MOUNTPOINTS "$root" "$esp"
read -r -p "Type INSTALL to populate these empty partitions: " answer
[[ "$answer" == INSTALL ]] || die "Cancelled"
mount -o remount,rw "$tmp/root"
mount -o remount,rw "$tmp/esp"
tar --zstd --numeric-owner --acls --xattrs --xattrs-include='*' -xpf "$bundle/rootfs.tar.zst" -C "$tmp/root"
tar --zstd -xf "$bundle/boot.tar.zst" -C "$tmp/esp"
old=$(cat "$bundle/root-uuid.txt")
[[ "$old" =~ ^[0-9a-fA-F-]+$ ]] || die "Invalid source UUID"
printf 'UUID=%s / ext4 errors=remount-ro,noatime 0 1\nUUID=%s /boot/efi vfat umask=0077,shortname=winnt 0 2\n' "$ru" "$eu" > "$tmp/root/etc/fstab"
sed -i "s/root=UUID=$old/root=UUID=$ru/g" "$tmp/root/etc/kernel/cmdline"
for entry in "$tmp/esp"/loader/entries/*.conf; do
  sed -i "s/root=UUID=$old/root=UUID=$ru/g" "$entry"
  grep -Fq "root=UUID=$ru " "$entry" || die "Root UUID replacement failed"
done
sync
echo "Installed. Select AOSC in GaokunBoot; existing boot order was not changed."
