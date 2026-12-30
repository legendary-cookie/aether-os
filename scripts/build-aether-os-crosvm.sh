#!/usr/bin/env bash
# Reproducible source build for AetherOS 16 Crosvm-Native (AOSP 16 QPR2 + Cuttlefish VirtIO HALs).
# Runs inside WSL Debian / Linux. Zero proprietary Google GMS binaries are bundled.
set -euo pipefail

AOSP_SRC="${1:-/root/aether-os-src}"
OUT_STAGE="${2:-/mnt/c/Users/Zhen Li/.gemini/antigravity/scratch/aetherdroid/runtime/aether-os/aetheros-16-crosvm}"
AETHER_OS_REPO="${3:-/mnt/c/Users/Zhen Li/.gemini/antigravity/scratch/aether-os}"
AETHER_HOME_APK="${4:-}"
AETHER_TARGET="${AETHER_OS_TARGET:-aether_crosvm_x86_64}"
JOBS="${AETHER_OS_JOBS:-6}"
BUILD_VARIANT="${AETHER_OS_VARIANT:-userdebug}"

case "$AETHER_TARGET" in
  aether_crosvm_x86_64|aether_12l_light_x86_64|aether_11_x86_64) ;;
  *)
    echo "[aether-os-crosvm] ERROR: Unsupported AETHER_OS_TARGET '$AETHER_TARGET'" >&2
    exit 1
    ;;
esac

if [[ "$BUILD_VARIANT" != "user" && "$BUILD_VARIANT" != "userdebug" ]]; then
  echo "[aether-os-crosvm] ERROR: AETHER_OS_VARIANT must be 'user' or 'userdebug' (got '$BUILD_VARIANT')" >&2
  exit 1
fi

NOTICE_SCRIPT="$AETHER_OS_REPO/scripts/export-android-notices.py"
if [ ! -f "$NOTICE_SCRIPT" ]; then
  echo "[aether-os-crosvm] ERROR: Required Android notice exporter not found at $NOTICE_SCRIPT" >&2
  exit 1
fi

echo "[aether-os-crosvm] Staging ${AETHER_TARGET}.mk and vendor sepolicy into $AOSP_SRC/device/google/cuttlefish/vsoc_x86_64_only/phone/"
cp "$AETHER_OS_REPO/products/${AETHER_TARGET}.mk" \
   "$AOSP_SRC/device/google/cuttlefish/vsoc_x86_64_only/phone/${AETHER_TARGET}.mk"
if [ -d "$AETHER_OS_REPO/sepolicy/vendor" ]; then
  rm -rf "$AOSP_SRC/device/google/cuttlefish/vsoc_x86_64_only/phone/sepolicy/vendor"
  mkdir -p "$AOSP_SRC/device/google/cuttlefish/vsoc_x86_64_only/phone/sepolicy/vendor"
  cp -r "$AETHER_OS_REPO/sepolicy/vendor/." \
        "$AOSP_SRC/device/google/cuttlefish/vsoc_x86_64_only/phone/sepolicy/vendor/"
fi

AP_MK="$AOSP_SRC/device/google/cuttlefish/AndroidProducts.mk"
if ! grep -q "$AETHER_TARGET" "$AP_MK"; then
  python3 - "$AP_MK" "$AETHER_TARGET" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
target = sys.argv[2]
txt = p.read_text(encoding="utf-8")
anchor = "aosp_cf_x86_64_only_phone:$(LOCAL_DIR)/vsoc_x86_64_only/phone/aosp_cf.mk \\"
assert anchor in txt, "Anchor not found in cuttlefish AndroidProducts.mk"
txt = txt.replace(anchor, anchor + f"\n\t{target}:$(LOCAL_DIR)/vsoc_x86_64_only/phone/{target}.mk \\", 1)
p.write_text(txt, encoding="utf-8")
PY
fi

rm -rf "$AOSP_SRC/vendor/aether/AetherHome" \
       "$AOSP_SRC/device/google/cuttlefish/vsoc_x86_64_only/phone/aether_home_prebuilt.mk"

if [ -n "$AETHER_HOME_APK" ]; then
  if [ ! -f "$AETHER_HOME_APK" ]; then
    echo "[aether-os-crosvm] ERROR: Requested AETHER_HOME_APK does not exist: $AETHER_HOME_APK" >&2
    exit 1
  fi
  mkdir -p "$AOSP_SRC/vendor/aether/AetherHome"
  cp "$AETHER_HOME_APK" "$AOSP_SRC/vendor/aether/AetherHome/AetherHome.apk"
  cat > "$AOSP_SRC/vendor/aether/AetherHome/Android.bp" <<'BP'
android_app_import {
    name: "AetherHome",
    apk: "AetherHome.apk",
    presigned: true,
    preprocessed: true,
    product_specific: true,
    dex_preopt: {
        enabled: false,
    },
}
BP
  cat > "$AOSP_SRC/device/google/cuttlefish/vsoc_x86_64_only/phone/aether_home_prebuilt.mk" <<'MK'
PRODUCT_PACKAGES += AetherHome
MK
fi

cd "$AOSP_SRC"
export USE_CCACHE=1
export CCACHE_DIR="/root/.ccache-aetheros"
mkdir -p "$CCACHE_DIR"
export BUILD_USERNAME="aetherdroid"
export BUILD_HOSTNAME="aether-build"
export GOGC=20
export GOMAXPROCS=4
unset GOMEMLIMIT
swapon /swapfile_aosp 2>/dev/null || true

set +u
source build/envsetup.sh
lunch "${AETHER_TARGET}-trunk_staging-${BUILD_VARIANT}"
set -u

echo "[aether-os-crosvm] Building AetherOS 16 Crosvm-Native (m -j$JOBS, variant=$BUILD_VARIANT)..."
m -j"$JOBS"

PROD_OUT="$AOSP_SRC/out/target/product/vsoc_x86_64_only"
HOST_BIN="$AOSP_SRC/out/host/linux-x86/bin"
STAGE_PARENT="$(dirname "$OUT_STAGE")"
STAGE_TMP="${OUT_STAGE}.staging.$$"
STAGE_OLD="${OUT_STAGE}.old.$$"
mkdir -p "$STAGE_PARENT"
rm -rf "$STAGE_TMP"
trap 'rm -rf "$STAGE_TMP"' EXIT

echo "[aether-os-crosvm] Staging boot artifacts & assembling Cuttlefish GPT os_disk.img into $STAGE_TMP"
mkdir -p "$STAGE_TMP" "$STAGE_TMP/legal/android" "$STAGE_TMP/unpacked"

for f in boot.img vendor_boot.img super.img userdata.img vbmeta.img vbmeta_system.img; do
  if [ ! -f "$PROD_OUT/$f" ]; then
    echo "[aether-os-crosvm] ERROR: Required image missing: $PROD_OUT/$f" >&2
    exit 1
  fi
done

# Copy U-Boot bootloader for crosvm_x86_64
UBOOT_SRC="$AOSP_SRC/device/google/cuttlefish_prebuilts/bootloader/crosvm_x86_64/u-boot.rom"
if [ -f "$UBOOT_SRC" ]; then
  cp "$UBOOT_SRC" "$STAGE_TMP/u-boot.rom"
fi

# Extract kernel + ramdisks for direct-boot fallback
UNPACK_BOOTIMG="$HOST_BIN/unpack_bootimg"
if [ ! -x "$UNPACK_BOOTIMG" ]; then
  UNPACK_BOOTIMG="$AOSP_SRC/system/tools/mkbootimg/unpack_bootimg.py"
fi
python3 "$AOSP_SRC/system/tools/mkbootimg/unpack_bootimg.py" --boot_img "$PROD_OUT/boot.img" --out "$STAGE_TMP/unpacked/boot" > "$STAGE_TMP/boot_info.txt"
python3 "$AOSP_SRC/system/tools/mkbootimg/unpack_bootimg.py" --boot_img "$PROD_OUT/vendor_boot.img" --out "$STAGE_TMP/unpacked/vendor_boot" > "$STAGE_TMP/vendor_boot_info.txt"
cp "$STAGE_TMP/unpacked/boot/kernel" "$STAGE_TMP/kernel"

RAMDISK_PARTS=()
for r in "$STAGE_TMP/unpacked/vendor_boot"/vendor_ramdisk*; do
  [ -f "$r" ] && RAMDISK_PARTS+=("$r")
done
if [ -f "$PROD_OUT/init_boot.img" ]; then
  python3 "$AOSP_SRC/system/tools/mkbootimg/unpack_bootimg.py" --boot_img "$PROD_OUT/init_boot.img" --out "$STAGE_TMP/unpacked/init_boot" > "$STAGE_TMP/init_boot_info.txt"
  [ -f "$STAGE_TMP/unpacked/init_boot/ramdisk" ] && RAMDISK_PARTS+=("$STAGE_TMP/unpacked/init_boot/ramdisk")
fi
[ -f "$STAGE_TMP/unpacked/boot/ramdisk" ] && RAMDISK_PARTS+=("$STAGE_TMP/unpacked/boot/ramdisk")
cat "${RAMDISK_PARTS[@]}" > "$STAGE_TMP/ramdisk-combined.img"
rm -rf "$STAGE_TMP/unpacked"

# Convert sparse images to raw for GPT assembly
SIMG2IMG="$HOST_BIN/simg2img"
to_raw() {
  local src="$1"
  local dst="$2"
  if python3 -c "import sys; d=open(sys.argv[1],'rb').read(4); sys.exit(0 if d==b'\x3a\xff\x26\xed' else 1)" "$src"; then
    "$SIMG2IMG" "$src" "$dst"
  else
    cp "$src" "$dst"
  fi
}

WORK_PARTS="$STAGE_TMP/parts"
mkdir -p "$WORK_PARTS"
dd if=/dev/zero of="$WORK_PARTS/misc.img" bs=1M count=1 status=none
dd if=/dev/zero of="$WORK_PARTS/frp.img" bs=1M count=1 status=none
cp "$PROD_OUT/boot.img" "$WORK_PARTS/boot_a.img"
[ -f "$PROD_OUT/init_boot.img" ] && cp "$PROD_OUT/init_boot.img" "$WORK_PARTS/init_boot_a.img"
cp "$PROD_OUT/vendor_boot.img" "$WORK_PARTS/vendor_boot_a.img"
cp "$PROD_OUT/vbmeta.img" "$WORK_PARTS/vbmeta_a.img"
cp "$PROD_OUT/vbmeta_system.img" "$WORK_PARTS/vbmeta_system_a.img"
[ -f "$PROD_OUT/vbmeta_vendor_dlkm.img" ] && cp "$PROD_OUT/vbmeta_vendor_dlkm.img" "$WORK_PARTS/vbmeta_vendor_dlkm_a.img"
[ -f "$PROD_OUT/vbmeta_system_dlkm.img" ] && cp "$PROD_OUT/vbmeta_system_dlkm.img" "$WORK_PARTS/vbmeta_system_dlkm_a.img"
to_raw "$PROD_OUT/super.img" "$WORK_PARTS/super.img"

# Fresh 64 MiB ext4 metadata
truncate -s 64M "$WORK_PARTS/metadata.img"
/sbin/mkfs.ext4 -F -q -L metadata "$WORK_PARTS/metadata.img"

# Unsparsed userdata (or 4 GiB ext4)
if [ -f "$PROD_OUT/userdata.img" ]; then
  to_raw "$PROD_OUT/userdata.img" "$WORK_PARTS/userdata.img"
else
  truncate -s 4G "$WORK_PARTS/userdata.img"
  /sbin/mkfs.ext4 -F -q -L userdata "$WORK_PARTS/userdata.img"
fi

# Assemble GPT os_disk.img (1 MiB aligned partitions)
python3 - "$WORK_PARTS" "$STAGE_TMP/os_disk.img" <<'PY'
import os, subprocess, sys
from pathlib import Path

parts_dir = Path(sys.argv[1])
out_disk = Path(sys.argv[2])

order = [
    ("misc", "misc.img"),
    ("frp", "frp.img"),
    ("boot_a", "boot_a.img"),
    ("init_boot_a", "init_boot_a.img"),
    ("vendor_boot_a", "vendor_boot_a.img"),
    ("vbmeta_a", "vbmeta_a.img"),
    ("vbmeta_system_a", "vbmeta_system_a.img"),
    ("vbmeta_vendor_dlkm_a", "vbmeta_vendor_dlkm_a.img"),
    ("vbmeta_system_dlkm_a", "vbmeta_system_dlkm_a.img"),
    ("super", "super.img"),
    ("metadata", "metadata.img"),
    ("userdata", "userdata.img"),
]

ALIGN = 1024 * 1024  # 1 MiB (2048 sectors of 512B)
SECTOR = 512
entries = []
offset = ALIGN  # Leave 1 MiB for protective MBR + primary GPT

for label, fname in order:
    p = parts_dir / fname
    if not p.exists():
        continue
    size = p.stat().st_size
    aligned_size = ((size + ALIGN - 1) // ALIGN) * ALIGN
    entries.append((label, p, offset, aligned_size))
    offset += aligned_size

total_size = offset + ALIGN  # 1 MiB trailing backup GPT
with open(out_disk, "wb") as f:
    f.truncate(total_size)

sgdisk_cmd = ["sgdisk", "--clear"]
for idx, (label, _, start_b, size_b) in enumerate(entries, start=1):
    start_sec = start_b // SECTOR
    end_sec = (start_b + size_b) // SECTOR - 1
    sgdisk_cmd.extend([
        f"--new={idx}:{start_sec}:{end_sec}",
        f"--change-name={idx}:{label}",
    ])
sgdisk_cmd.append(str(out_disk))
subprocess.run(sgdisk_cmd, check=True)

with open(out_disk, "r+b") as dst:
    for label, p, start_b, _ in entries:
        dst.seek(start_b)
        with open(p, "rb") as src:
            while True:
                buf = src.read(4 * 1024 * 1024)
                if not buf:
                    break
                dst.write(buf)

print(f"Assembled {out_disk} ({total_size // (1024*1024)} MiB, {len(entries)} partitions)")
PY

rm -rf "$WORK_PARTS"
[ -f "$PROD_OUT/system/build.prop" ] && cp "$PROD_OUT/system/build.prop" "$STAGE_TMP/build.prop"

# Export Android partition license notices
python3 "$NOTICE_SCRIPT" "$PROD_OUT" "$STAGE_TMP/legal/android"

(
  cd "$STAGE_TMP"
  find . -maxdepth 3 -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS
)

rm -rf "$STAGE_OLD"
if [ -d "$OUT_STAGE" ]; then
  mv "$OUT_STAGE" "$STAGE_OLD"
fi
mv "$STAGE_TMP" "$OUT_STAGE"
rm -rf "$STAGE_OLD"
echo "[aether-os-crosvm] SUCCESS: Staged to $OUT_STAGE"
