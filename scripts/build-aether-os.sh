#!/usr/bin/env bash
# Reproducible source build for AetherOS 16 (AOSP 16 QPR2 + Digitalis ARM64 NativeBridge + virtio_balloon).
# Runs inside WSL Debian / Linux. Zero proprietary Google GMS binaries are bundled.
set -euo pipefail

AOSP_SRC="${1:-/root/aether-os-src}"
OUT_STAGE="${2:-/mnt/c/Users/Zhen Li/.gemini/antigravity/scratch/aetherdroid/runtime/aether-os/aetheros-16}"
AETHER_OS_REPO="${3:-/mnt/c/Users/Zhen Li/.gemini/antigravity/scratch/aether-os}"
AETHER_HOME_APK="${4:-/mnt/c/Users/Zhen Li/.gemini/antigravity/scratch/aetherdroid/dist/AetherHome-0.8.0.apk}"
JOBS="${AETHER_OS_JOBS:-6}"

echo "[aether-os] Staging AetherOS product makefiles into $AOSP_SRC/device/generic/goldfish/"
cp "$AETHER_OS_REPO/products/aether_x86_64.mk" \
   "$AOSP_SRC/device/generic/goldfish/64bitonly/product/aether_x86_64.mk"

# Register aether_x86_64.mk in AndroidProducts.mk idempotently
AP_MK="$AOSP_SRC/device/generic/goldfish/AndroidProducts.mk"
if ! grep -q "aether_x86_64.mk" "$AP_MK"; then
  python3 - "$AP_MK" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
anchor = "$(LOCAL_DIR)/64bitonly/product/sdk_phone64_x86_64_digitalis.mk \\"
assert anchor in txt, "Anchor not found in AndroidProducts.mk"
txt = txt.replace(anchor, anchor + "\n    $(LOCAL_DIR)/64bitonly/product/aether_x86_64.mk \\", 1)
p.write_text(txt, encoding="utf-8")
PY
fi

# Optionally stage AetherHome APK as a clean prebuilt app (keeping Launcher3 fallback intact)
if [ -f "$AETHER_HOME_APK" ]; then
  mkdir -p "$AOSP_SRC/vendor/aether/AetherHome"
  cp "$AETHER_HOME_APK" "$AOSP_SRC/vendor/aether/AetherHome/AetherHome.apk"
  cat > "$AOSP_SRC/vendor/aether/AetherHome/Android.bp" <<'BP'
android_app_import {
    name: "AetherHome",
    apk: "AetherHome.apk",
    presigned: true,
    product_specific: true,
    dex_preopt: {
        enabled: false,
    },
}
BP
  cat > "$AOSP_SRC/device/generic/goldfish/64bitonly/product/aether_home_prebuilt.mk" <<'MK'
PRODUCT_PACKAGES += AetherHome
MK
fi

cd "$AOSP_SRC"
export USE_CCACHE=1
export CCACHE_DIR="/root/.ccache-aetheros"
mkdir -p "$CCACHE_DIR"
export BUILD_USERNAME="aetherdroid"
export BUILD_HOSTNAME="aether-build"

set +u
source build/envsetup.sh
lunch aether_x86_64-trunk_staging-userdebug
set -u

echo "[aether-os] Step 1: Building & running Digitalis ARM64 Berberis host unit tests..."
m -j"$JOBS" berberis_arm64_host_tests berberis_native_bridge_load_error_tests
if [ -x "$AOSP_SRC/out/host/linux-x86/nativetest64/berberis_arm64_host_tests/berberis_arm64_host_tests" ]; then
  "$AOSP_SRC/out/host/linux-x86/nativetest64/berberis_arm64_host_tests/berberis_arm64_host_tests" \
    --gtest_brief=1 | tee "$AOSP_SRC/out/digitalis_host_tests.log"
fi

echo "[aether-os] Step 2: Building full AetherOS 16 system image (m -j$JOBS)..."
m -j"$JOBS"

PROD_OUT="$AOSP_SRC/out/target/product/emu64xa"
echo "[aether-os] Step 3: Exporting bootable image artifacts & Android notices to $OUT_STAGE"
mkdir -p "$OUT_STAGE" "$OUT_STAGE/legal/android"

cp "$PROD_OUT/system-qemu.img" "$OUT_STAGE/system.img"
cp "$PROD_OUT/ramdisk-qemu.img" "$OUT_STAGE/ramdisk.img"
cp "$PROD_OUT/userdata.img" "$OUT_STAGE/userdata.img"
cp "$PROD_OUT/encryptionkey.img" "$OUT_STAGE/encryptionkey.img"
cp "$PROD_OUT/advancedFeatures.ini" "$OUT_STAGE/advancedFeatures.ini"
cp "$PROD_OUT/system/build.prop" "$OUT_STAGE/build.prop"
cp "$PROD_OUT/kernel_cmdline.txt" "$OUT_STAGE/kernel_cmdline.txt"
cp "$PROD_OUT/kernel-ranchu" "$OUT_STAGE/kernel-ranchu"
cp "$PROD_OUT/VerifiedBootParams.textproto" "$OUT_STAGE/VerifiedBootParams.textproto"

# Export Android partition license notices from build output
NOTICE_SCRIPT="$AETHER_OS_REPO/scripts/export-android-notices.py"
if [ -f "$NOTICE_SCRIPT" ]; then
  python3 "$NOTICE_SCRIPT" "$PROD_OUT" "$OUT_STAGE/legal/android"
fi

# Generate SHA256SUMS for build provenance
(cd "$OUT_STAGE" && sha256sum system.img ramdisk.img userdata.img encryptionkey.img advancedFeatures.ini build.prop kernel_cmdline.txt kernel-ranchu VerifiedBootParams.textproto > SHA256SUMS.txt)

echo "=== AETHER_OS_BUILD_SUCCESS: $OUT_STAGE ==="
ls -lh "$OUT_STAGE"
