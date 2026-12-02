#!/usr/bin/env bash
set -euo pipefail
: "${IMAGE_FILE:?}" "${ARTIFACT_DIR:?}" "${WORKDIR:?}" "${GAOKUN_DIR:?}"
tmp=$(mktemp -d)
loop=
cleanup(){ sudo umount "$tmp/esp" 2>/dev/null || true; sudo umount "$tmp/root" 2>/dev/null || true; if [[ -n "$loop" ]]; then sudo losetup -d "$loop"; fi; rmdir "$tmp/esp" "$tmp/root" "$tmp" 2>/dev/null || true; }
trap cleanup EXIT
mkdir "$tmp/root" "$tmp/esp"
loop=$(sudo losetup --read-only --show -fP "$IMAGE_FILE")
sudo mount -o ro,noload "${loop}p2" "$tmp/root"
sudo mount -o ro "${loop}p1" "$tmp/esp"
out="$ARTIFACT_DIR/multiboot"
mkdir -p "$out"
sudo tar --numeric-owner --acls --xattrs --xattrs-include='*' --one-file-system -C "$tmp/root" -cpf - . | zstd -T0 -6 -o "$out/rootfs.tar.zst"
# Only standard EL1 boot files; no fallback loader or EL2 drivers.
krel=$(cat "$WORKDIR/kernel-release.txt")
sudo tar -C "$tmp/esp" -cpf - "aosc/$krel" "loader/entries/aosc-$krel.conf" | zstd -T0 -6 -o "$out/boot.tar.zst"
cp "$WORKDIR/root-uuid.txt" "$out/"
cp "$GAOKUN_DIR/scripts/local/install-aosc-multiboot.sh" "$out/install.sh"
(cd "$out"; sha256sum rootfs.tar.zst boot.tar.zst root-uuid.txt install.sh > SHA256SUMS)
