#!/usr/bin/env bash
set -euo pipefail

TOP=/root/aether-os-src
OUT=$TOP/out/target/product/emu64xa
KSRC=/root/aether-kernel-dist
STRIP=llvm-strip

cd "$TOP"

echo "=== 1. Verify closed-set controlled build-output provenance manifest (SHA-256) ==="
if [ ! -f "$KSRC/KERNEL_SHA256SUMS.txt" ]; then
  echo "ERROR: missing $KSRC/KERNEL_SHA256SUMS.txt; run build-aether-kernel.sh first." >&2
  exit 1
fi
(cd "$KSRC" && sha256sum -c --quiet KERNEL_SHA256SUMS.txt)

# Enforce exact closed-set membership: fail closed if ANY unlisted .ko exists in $KSRC (P0-01).
MANIFEST_KOS="$(awk '$2 ~ /^(gki_modules|goldfish_modules)\/.*\.ko$/ { print $2 }' "$KSRC/KERNEL_SHA256SUMS.txt" | sort)"
DISK_KOS="$(cd "$KSRC" && find gki_modules goldfish_modules -type f -name '*.ko' | sort)"
if [ "$MANIFEST_KOS" != "$DISK_KOS" ]; then
  echo "ERROR: .ko files in $KSRC do not match KERNEL_SHA256SUMS.txt closed set!" >&2
  diff -u <(printf '%s\n' "$MANIFEST_KOS") <(printf '%s\n' "$DISK_KOS") >&2 || true
  exit 1
fi
UNIQUE_KO_COUNT="$(printf '%s\n' "$MANIFEST_KOS" | grep -c '\.ko$')"
echo "Verified closed-set SHA-256 manifest ($UNIQUE_KO_COUNT unique .ko modules): $KSRC/KERNEL_SHA256SUMS.txt"
ls -lh "$KSRC/kernel-ranchu"
du -sh "$KSRC/gki_modules" "$KSRC/goldfish_modules"

echo "=== 2. Stage stripped .ko modules enumerated strictly from manifest into prebuilts/qemu-kernel/x86_64/6.12 ==="
rm -rf /tmp/aether-ko-stripped
mkdir -p /tmp/aether-ko-stripped/gki_modules /tmp/aether-ko-stripped/goldfish_modules
while IFS= read -r rel_ko; do
  [ -n "$rel_ko" ] || continue
  cp "$KSRC/$rel_ko" "/tmp/aether-ko-stripped/$rel_ko"
done <<< "$MANIFEST_KOS"
$STRIP --strip-debug /tmp/aether-ko-stripped/gki_modules/*.ko /tmp/aether-ko-stripped/goldfish_modules/*.ko
du -sh /tmp/aether-ko-stripped/gki_modules /tmp/aether-ko-stripped/goldfish_modules

# ABI sanity check only (vermagic confirms kernel ABI match; source provenance is enforced by KERNEL_SHA256SUMS.txt above)
BAD=0
TOTAL=0
for f in /tmp/aether-ko-stripped/gki_modules/*.ko /tmp/aether-ko-stripped/goldfish_modules/*.ko; do
  TOTAL=$((TOTAL+1))
  vm=$(modinfo -F vermagic "$f" 2>/dev/null || true)
  if [[ "$vm" != 6.12.38-android16-aetheros+* ]]; then
    echo "BAD VERMAGIC: $f -> $vm"
    BAD=$((BAD+1))
  fi
done
echo "ABI sanity-checked $TOTAL stripped .ko modules (bad_vermagic=$BAD)"
[ "$BAD" -eq 0 ]

# Update prebuilts dir cleanly with stripped modules too
rm -f "$TOP/prebuilts/qemu-kernel/x86_64/6.12/gki_modules/"*.ko "$TOP/prebuilts/qemu-kernel/x86_64/6.12/goldfish_modules/"*.ko
cp /tmp/aether-ko-stripped/gki_modules/*.ko "$TOP/prebuilts/qemu-kernel/x86_64/6.12/gki_modules/"
cp /tmp/aether-ko-stripped/goldfish_modules/*.ko "$TOP/prebuilts/qemu-kernel/x86_64/6.12/goldfish_modules/"
cp "$KSRC/kernel-ranchu" "$TOP/prebuilts/qemu-kernel/x86_64/6.12/kernel-qemu2"
cp "$KSRC/kernel-ranchu" "$OUT/kernel-ranchu"

echo "=== 3. Rebuild vendor_ramdisk (8 source-built .ko) + vendor_boot.img + ramdisk-qemu.img ==="
VR_MODS=(
  prebuilts/qemu-kernel/x86_64/6.12/goldfish_modules/virtio_dma_buf.ko
  prebuilts/qemu-kernel/x86_64/6.12/goldfish_modules/virtio-rng.ko
  prebuilts/qemu-kernel/x86_64/6.12/gki_modules/virtio_blk.ko
  prebuilts/qemu-kernel/x86_64/6.12/gki_modules/virtio_console.ko
  prebuilts/qemu-kernel/x86_64/6.12/gki_modules/virtio_pci.ko
  prebuilts/qemu-kernel/x86_64/6.12/gki_modules/virtio_pci_legacy_dev.ko
  prebuilts/qemu-kernel/x86_64/6.12/gki_modules/virtio_pci_modern_dev.ko
  prebuilts/qemu-kernel/x86_64/6.12/gki_modules/vmw_vsock_virtio_transport.ko
)
DEP_VR="$OUT/obj/PACKAGING/depmod_VENDOR_RAMDISK_intermediates"
rm -rf "$DEP_VR"
mkdir -p "$DEP_VR/lib/modules/0.0/lib/modules"
cp "${VR_MODS[@]}" "$DEP_VR/lib/modules/0.0/lib/modules/"
basename -a "${VR_MODS[@]}" > "$DEP_VR/lib/modules/0.0/modules.load"
out/host/linux-x86/bin/depmod -b "$DEP_VR" 0.0
sed -i.tmp -e 's|\([^: ]*lib/modules/[^: ]*\)|/\1|g' "$DEP_VR/lib/modules/0.0/modules.dep"

rm -f "$OUT/vendor_ramdisk/lib/modules/"*.ko
cp "${VR_MODS[@]}" "$OUT/vendor_ramdisk/lib/modules/"
cp "$DEP_VR/lib/modules/0.0/modules.dep" "$DEP_VR/lib/modules/0.0/modules.alias" "$DEP_VR/lib/modules/0.0/modules.softdep" "$DEP_VR/lib/modules/0.0/modules.load" "$OUT/vendor_ramdisk/lib/modules/"

out/host/linux-x86/bin/mkbootfs -d "$OUT/system" "$OUT/vendor_ramdisk" \
  | out/host/linux-x86/bin/lz4 -l -12 --favor-decSpeed \
  > "$OUT/obj/PACKAGING/vendor_boot_intermediates/vendor_ramdisk.cpio.lz4"

out/host/linux-x86/bin/mkbootimg \
  --dtb "$OUT/dtb.img" \
  --header_version 4 \
  --vendor_ramdisk "$OUT/obj/PACKAGING/vendor_boot_intermediates/vendor_ramdisk.cpio.lz4" \
  --vendor_boot "$OUT/vendor_boot.img"

SALT=$(sha256sum out/soong/build_number.txt out/build_date.txt | cut -d " " -f 1 | tr -d '\n')
FP=$(cat "$OUT/build_fingerprint-aether_x86_64.txt")
out/host/linux-x86/bin/avbtool add_hash_footer \
  --image "$OUT/vendor_boot.img" \
  --partition_size 0x06000000 \
  --salt "$SALT" \
  --partition_name vendor_boot \
  --prop "com.android.build.vendor_boot.fingerprint:$FP"

cat "$OUT/ramdisk.img" "$OUT/obj/PACKAGING/vendor_boot_intermediates/vendor_ramdisk.cpio.lz4" > "$OUT/ramdisk-qemu.img"
echo "Built ramdisk-qemu.img ($(stat -c %s "$OUT/ramdisk-qemu.img") bytes)"

echo "=== 4. Rebuild system_dlkm.img (96 source-built GKI .ko including virtio_balloon.ko) ==="
DEP_SYS="$OUT/obj/PACKAGING/depmod_SYSTEM_intermediates"
rm -rf "$DEP_SYS"
mkdir -p "$DEP_SYS/lib/modules/0.0/system/lib/modules"
cp prebuilts/qemu-kernel/x86_64/6.12/gki_modules/*.ko "$DEP_SYS/lib/modules/0.0/system/lib/modules/"
: > "$DEP_SYS/lib/modules/0.0/modules.load"
out/host/linux-x86/bin/depmod -b "$DEP_SYS" 0.0
sed -i.tmp -e 's|\([^: ]*lib/modules/[^: ]*\)|/\1|g' "$DEP_SYS/lib/modules/0.0/modules.dep"

rm -f "$OUT/system_dlkm/lib/modules/"*.ko
cp prebuilts/qemu-kernel/x86_64/6.12/gki_modules/*.ko "$OUT/system_dlkm/lib/modules/"
cp "$DEP_SYS/lib/modules/0.0/modules.dep" "$DEP_SYS/lib/modules/0.0/modules.alias" "$DEP_SYS/lib/modules/0.0/modules.softdep" "$DEP_SYS/lib/modules/0.0/modules.load" "$OUT/system_dlkm/lib/modules/"

# Remove optional rust_binder.ko from system_dlkm file_list if present; ensure virtio_balloon.ko is listed
SDLKM_FL="$OUT/obj/PACKAGING/system_dlkm_intermediates/file_list.txt"
sed -i '/rust_binder\.ko/d' "$SDLKM_FL"
grep -q 'virtio_balloon\.ko' "$SDLKM_FL" || echo "lib/modules/virtio_balloon.ko" >> "$SDLKM_FL"

cat > "$OUT/obj/PACKAGING/system_dlkm_intermediates/system_dlkm_image_info.txt" <<EOF
avb_avbtool=avbtool
avb_system_dlkm_add_hashtree_footer_args=--prop com.android.build.system_dlkm.os_version:16 --prop com.android.build.system_dlkm.fingerprint:$FP
avb_system_dlkm_hashtree_enable=true
building_system_dlkm_image=true
erofs_default_compressor=lz4hc,9
erofs_pcluster_size=16384
ext4_share_dup_blocks=true
ext_mkuserimg=mkuserimg_mke2fs
f2fs_sparse_flag=-S
fs_type=ext4
root_dir=out/target/product/emu64xa/root
skip_fsck=true
squashfs_sparse_flag=-s
system_dlkm_disable_sparse=true
system_dlkm_fs_type=erofs
system_dlkm_selinux_fc=out/target/product/emu64xa/obj/ETC/file_contexts.bin_intermediates/file_contexts.bin
use_dynamic_partition_size=true
EOF
PATH="out/host/linux-x86/bin/:system/extras/ext4_utils/:$PATH" \
  out/host/linux-x86/bin/build_image \
  --input-directory-filter-file "$SDLKM_FL" \
  "$OUT/system_dlkm" \
  "$OUT/obj/PACKAGING/system_dlkm_intermediates/system_dlkm_image_info.txt" \
  "$OUT/system_dlkm.img" \
  "$OUT/system"
echo "Built system_dlkm.img ($(stat -c %s "$OUT/system_dlkm.img") bytes)"

echo "=== 5. Rebuild vendor.img (44 source-built goldfish/virtual-device .ko) ==="
DEP_VND="$OUT/obj/PACKAGING/depmod_VENDOR_intermediates"
rm -rf "$DEP_VND"
mkdir -p "$DEP_VND/lib/modules/0.0/vendor/lib/modules" "$DEP_VND/lib/modules/0.0/system/lib/modules"
# Copy all vendor goldfish_modules EXCEPT the 2 already in vendor_ramdisk (virtio_dma_buf.ko, virtio-rng.ko)
for ko in prebuilts/qemu-kernel/x86_64/6.12/goldfish_modules/*.ko; do
  bn=$(basename "$ko")
  if [[ "$bn" != "virtio_dma_buf.ko" && "$bn" != "virtio-rng.ko" ]]; then
    cp "$ko" "$DEP_VND/lib/modules/0.0/vendor/lib/modules/"
  fi
done
basename -a "$DEP_VND/lib/modules/0.0/vendor/lib/modules/"*.ko > "$DEP_VND/lib/modules/0.0/modules.load"
cp prebuilts/qemu-kernel/x86_64/6.12/gki_modules/*.ko "$DEP_VND/lib/modules/0.0/system/lib/modules/"
out/host/linux-x86/bin/depmod -b "$DEP_VND" 0.0
sed -i.tmp -e 's|\([^: ]*lib/modules/[^: ]*\)|/\1|g' "$DEP_VND/lib/modules/0.0/modules.dep"

rm -f "$OUT/vendor/lib/modules/"*.ko
cp "$DEP_VND/lib/modules/0.0/vendor/lib/modules/"*.ko "$OUT/vendor/lib/modules/"
cp "$DEP_VND/lib/modules/0.0/modules.dep" "$DEP_VND/lib/modules/0.0/modules.alias" "$DEP_VND/lib/modules/0.0/modules.softdep" "$DEP_VND/lib/modules/0.0/modules.load" "$OUT/vendor/lib/modules/"

VND_FL="$OUT/obj/PACKAGING/vendor_intermediates/file_list.txt"
sed -i '/virtio-media\.ko/d' "$VND_FL"

cat > "$OUT/obj/PACKAGING/vendor_intermediates/vendor_image_info.txt" <<EOF
avb_avbtool=avbtool
avb_vendor_add_hashtree_footer_args=--prop com.android.build.vendor.os_version:16 --prop com.android.build.vendor.fingerprint:$FP --prop com.android.build.vendor.security_patch:2025-11-05
avb_vendor_hashtree_enable=true
building_vendor_image=true
erofs_default_compressor=lz4hc,9
erofs_pcluster_size=16384
ext4_share_dup_blocks=true
ext_mkuserimg=mkuserimg_mke2fs
f2fs_sparse_flag=-S
fs_type=ext4
root_dir=out/target/product/emu64xa/root
skip_fsck=true
squashfs_sparse_flag=-s
use_dynamic_partition_size=true
vendor_disable_sparse=true
vendor_fs_type=ext4
vendor_selinux_fc=out/target/product/emu64xa/obj/ETC/file_contexts.bin_intermediates/file_contexts.bin
EOF
PATH="out/host/linux-x86/bin/:system/extras/ext4_utils/:$PATH" \
  out/host/linux-x86/bin/build_image \
  --input-directory-filter-file "$VND_FL" \
  "$OUT/vendor" \
  "$OUT/obj/PACKAGING/vendor_intermediates/vendor_image_info.txt" \
  "$OUT/vendor.img" \
  "$OUT/system"
echo "Built vendor.img ($(stat -c %s "$OUT/vendor.img") bytes)"

echo "=== 6. Remove ro.berberis.flags=disable-ir-check & rebuild system.img ==="
sed -i '/^ro\.berberis\.flags=disable-ir-check$/d' "$OUT/system/build.prop"
if grep -q 'ro\.berberis\.flags' "$OUT/system/build.prop"; then
  echo "ERROR: ro.berberis.flags still in system/build.prop!"
  exit 1
fi
cat > "$OUT/obj/PACKAGING/system_intermediates/system_image_info.txt" <<EOF
avb_avbtool=avbtool
avb_system_add_hashtree_footer_args=--hash_algorithm sha256 --prop com.android.build.system.os_version:16 --prop com.android.build.system.fingerprint:$FP --prop com.android.build.system.security_patch:2025-11-05 --rollback_index 1762300800
avb_system_algorithm=SHA256_RSA2048
avb_system_hashtree_enable=true
avb_system_key_path=external/avb/test/data/testkey_rsa2048.pem
avb_system_rollback_index_location=1
building_system_image=true
erofs_default_compressor=lz4hc,9
erofs_pcluster_size=16384
ext4_share_dup_blocks=true
ext_mkuserimg=mkuserimg_mke2fs
f2fs_sparse_flag=-S
fs_type=ext4
root_dir=out/target/product/emu64xa/root
skip_fsck=true
squashfs_sparse_flag=-s
system_fs_type=ext4
system_reserved_size=67108864
system_selinux_fc=out/target/product/emu64xa/obj/ETC/file_contexts.bin_intermediates/file_contexts.bin
use_dynamic_partition_size=true
EOF
PATH="out/host/linux-x86/bin/:system/extras/ext4_utils/:$PATH" \
  out/host/linux-x86/bin/build_image \
  --input-directory-filter-file "$OUT/obj/PACKAGING/system_intermediates/file_list.txt" \
  "$OUT/system" \
  "$OUT/obj/PACKAGING/system_intermediates/system_image_info.txt" \
  "$OUT/obj/PACKAGING/system_intermediates/system.img" \
  "$OUT/system"
cp "$OUT/obj/PACKAGING/system_intermediates/system.img" "$OUT/system.img"
echo "Built system.img ($(stat -c %s "$OUT/system.img") bytes)"

echo "=== 7. Rebuild vbmeta.img, super.img, and system-qemu.img ==="
mkdir -p "$OUT/obj/avb_chain_keys"
out/host/linux-x86/bin/avbtool extract_public_key --key external/avb/test/data/testkey_rsa4096.pem --output "$OUT/obj/avb_chain_keys/boot.avbpubkey"
out/host/linux-x86/bin/avbtool extract_public_key --key external/avb/test/data/testkey_rsa2048.pem --output "$OUT/obj/avb_chain_keys/system.avbpubkey"
out/host/linux-x86/bin/avbtool make_vbmeta_image \
  --include_descriptors_from_image "$OUT/vendor_boot.img" \
  --chain_partition "system:1:$OUT/obj/avb_chain_keys/system.avbpubkey" \
  --include_descriptors_from_image "$OUT/vendor.img" \
  --include_descriptors_from_image "$OUT/product.img" \
  --include_descriptors_from_image "$OUT/system_ext.img" \
  --include_descriptors_from_image "$OUT/system_dlkm.img" \
  --algorithm SHA256_RSA4096 \
  --key external/avb/test/data/testkey_rsa4096.pem \
  --padding_size 4096 \
  --rollback_index 0 \
  --output "$OUT/vbmeta.img"
truncate -s 65536 "$OUT/vbmeta.img"
rm -rf "$OUT/obj/avb_chain_keys"

mkdir -p "$OUT/obj/PACKAGING/superimage_debug_intermediates"
cat > "$OUT/obj/PACKAGING/superimage_debug_intermediates/misc_info.txt" <<EOF
use_dynamic_partitions=true
lpmake=lpmake
build_super_partition=true
build_super_empty_partition=true
super_metadata_device=super
super_block_devices=super
super_super_device_size=1895825408
dynamic_partition_list=product system system_dlkm system_ext vendor
super_partition_groups=emulator_dynamic_partitions
super_emulator_dynamic_partitions_group_size=1887436800
super_emulator_dynamic_partitions_partition_list=system system_dlkm system_ext product vendor
build_non_sparse_super_partition=true
super_partition_size=1895825408
virtual_ab_cow_version=3
system_image=out/target/product/emu64xa/system.img
system_dlkm_image=out/target/product/emu64xa/system_dlkm.img
system_ext_image=out/target/product/emu64xa/system_ext.img
product_image=out/target/product/emu64xa/product.img
vendor_image=out/target/product/emu64xa/vendor.img
EOF
PATH="out/host/linux-x86/bin/:$PATH" \
  out/host/linux-x86/bin/build_super_image -v \
  "$OUT/obj/PACKAGING/superimage_debug_intermediates/misc_info.txt" \
  "$OUT/super.img"

SGDISK=out/host/linux-x86/bin/sgdisk SIMG2IMG=out/host/linux-x86/bin/simg2img \
  out/host/linux-x86/bin/mk_combined_img \
  -i "$OUT/system-qemu-config.txt" \
  -o "$OUT/system-qemu.img"

echo "=== 8. Final ABI sanity check of all .ko vermagic in staged partitions ==="
ALL_OK=0
for d in "$OUT/vendor_ramdisk/lib/modules" "$OUT/system_dlkm/lib/modules" "$OUT/vendor/lib/modules"; do
  c=$(ls "$d"/*.ko 2>/dev/null | wc -l)
  bad=$(for f in "$d"/*.ko; do vm=$(modinfo -F vermagic "$f" 2>/dev/null); [[ "$vm" == 6.12.38-android16-aetheros+* ]] || echo "$f:$vm"; done | wc -l)
  echo "  $d: $c .ko modules, mismatched_vermagic=$bad"
  [ "$bad" -eq 0 ]
  ALL_OK=$((ALL_OK+c))
done
echo "SUCCESS! Repacked AetherOS 16 from closed-set verified build output 6.12.38-android16-aetheros+ ($UNIQUE_KO_COUNT unique .ko -> $ALL_OK staged partition placements, incl. 6 GKI modules placed in both vendor_ramdisk and system_dlkm) with Berberis IR checks ON!"
ls -lh "$OUT/kernel-ranchu" "$OUT/ramdisk-qemu.img" "$OUT/system-qemu.img" "$OUT/vbmeta.img" "$OUT/super.img"

# Regenerate VerifiedBootParams.textproto for newly signed vbmeta.img + system.img
AVBTOOL=out/host/linux-x86/bin/avbtool device/generic/goldfish/build/tools/mk_vbmeta_boot_params.sh \
  "$OUT/vbmeta.img" "$OUT/system.img" "$OUT/VerifiedBootParams.textproto"
