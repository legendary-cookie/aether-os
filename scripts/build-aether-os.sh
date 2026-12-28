#!/usr/bin/env bash
# Reproducible source build for AetherOS 16 (AOSP 16 QPR2 + Digitalis ARM64 NativeBridge + virtio_balloon).
# Runs inside WSL Debian / Linux. Zero proprietary Google GMS binaries are bundled.
# Hardened fail-closed staging, fresh prebuilt cleanup, required host tests, and verified notices (P1-10).
set -euo pipefail

AOSP_SRC="${1:-/root/aether-os-src}"
OUT_STAGE="${2:-/mnt/c/Users/Zhen Li/.gemini/antigravity/scratch/aetherdroid/runtime/aether-os/aetheros-16}"
AETHER_OS_REPO="${3:-/mnt/c/Users/Zhen Li/.gemini/antigravity/scratch/aether-os}"
AETHER_HOME_APK="${4:-}"
JOBS="${AETHER_OS_JOBS:-6}"
BUILD_VARIANT="${AETHER_OS_VARIANT:-userdebug}"

if [[ "$BUILD_VARIANT" != "user" && "$BUILD_VARIANT" != "userdebug" ]]; then
  echo "[aether-os] ERROR: AETHER_OS_VARIANT must be 'user' or 'userdebug' (got '$BUILD_VARIANT')" >&2
  exit 1
fi

NOTICE_SCRIPT="$AETHER_OS_REPO/scripts/export-android-notices.py"
if [ ! -f "$NOTICE_SCRIPT" ]; then
  echo "[aether-os] ERROR: Required Android notice exporter not found at $NOTICE_SCRIPT" >&2
  exit 1
fi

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

# Always clear stale prebuilt AetherHome artifacts before conditionally staging fresh APK (P1-10)
rm -rf "$AOSP_SRC/vendor/aether/AetherHome" \
       "$AOSP_SRC/device/generic/goldfish/64bitonly/product/aether_home_prebuilt.mk"

if [ -n "$AETHER_HOME_APK" ]; then
  if [ ! -f "$AETHER_HOME_APK" ]; then
    echo "[aether-os] ERROR: Requested AETHER_HOME_APK does not exist: $AETHER_HOME_APK" >&2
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
lunch "aether_x86_64-trunk_staging-${BUILD_VARIANT}"
set -u

echo "[aether-os] Step 1: Building & running Digitalis ARM64 Berberis host unit tests (fail-closed)..."
m -j"$JOBS" berberis_arm64_host_tests berberis_native_bridge_load_error_tests
TEST_BIN="$AOSP_SRC/out/host/linux-x86/nativetest64/berberis_arm64_host_tests/berberis_arm64_host_tests"
if [ ! -x "$TEST_BIN" ]; then
  echo "[aether-os] ERROR: Expected Digitalis host test binary not found at $TEST_BIN" >&2
  exit 1
fi
"$TEST_BIN" --gtest_brief=1 | tee "$AOSP_SRC/out/digitalis_host_tests.log"

echo "[aether-os] Step 2: Building full AetherOS 16 system image (m -j$JOBS, variant=$BUILD_VARIANT)..."
m -j"$JOBS"

PROD_OUT="$AOSP_SRC/out/target/product/emu64xa"
STAGE_PARENT="$(dirname "$OUT_STAGE")"
STAGE_TMP="${OUT_STAGE}.staging.$$"
STAGE_OLD="${OUT_STAGE}.old.$$"
mkdir -p "$STAGE_PARENT"
rm -rf "$STAGE_TMP"
trap 'rm -rf "$STAGE_TMP"' EXIT

echo "[aether-os] Step 3: Staging verified bootable artifacts & Android notices into $STAGE_TMP"
mkdir -p "$STAGE_TMP" "$STAGE_TMP/legal/android"

REQUIRED_FILES=(
  "system-qemu.img:system.img"
  "ramdisk-qemu.img:ramdisk.img"
  "userdata.img:userdata.img"
  "encryptionkey.img:encryptionkey.img"
  "advancedFeatures.ini:advancedFeatures.ini"
  "system/build.prop:build.prop"
  "kernel_cmdline.txt:kernel_cmdline.txt"
  "kernel-ranchu:kernel-ranchu"
  "VerifiedBootParams.textproto:VerifiedBootParams.textproto"
)

for pair in "${REQUIRED_FILES[@]}"; do
  src_rel="${pair%%:*}"
  dst_name="${pair##*:}"
  if [ ! -f "$PROD_OUT/$src_rel" ]; then
    echo "[aether-os] ERROR: Required build artifact missing: $PROD_OUT/$src_rel" >&2
    exit 1
  fi
  cp "$PROD_OUT/$src_rel" "$STAGE_TMP/$dst_name"
done

# Export & verify Android partition license notices (fail-closed!)
python3 "$NOTICE_SCRIPT" "$PROD_OUT" "$STAGE_TMP/legal/android"
if [ ! -f "$STAGE_TMP/legal/android/index.html" ] || [ ! -f "$STAGE_TMP/legal/android/system.txt" ]; then
  echo "[aether-os] ERROR: Notice export did not produce required legal/android/system.txt and index.html" >&2
  exit 1
fi

cp "$AOSP_SRC/out/digitalis_host_tests.log" "$STAGE_TMP/digitalis_host_tests.log"

# Generate comprehensive SHA256SUMS across images + exported notices
(
  cd "$STAGE_TMP"
  find . -maxdepth 3 -type f ! -name 'SHA256SUMS.txt' | sort | sed 's|^\./||' | xargs sha256sum > SHA256SUMS.txt
)

# Atomic directory swap into $OUT_STAGE with automatic rollback if second move fails (P1-08)
rm -rf "$STAGE_OLD"
MOVED_OLD=0
if [ -e "$OUT_STAGE" ]; then
  mv "$OUT_STAGE" "$STAGE_OLD"
  MOVED_OLD=1
fi
if ! mv "$STAGE_TMP" "$OUT_STAGE"; then
  echo "[aether-os] ERROR: Failed to move staged build into $OUT_STAGE; rolling back..." >&2
  if [ "$MOVED_OLD" -eq 1 ] && [ -e "$STAGE_OLD" ] && [ ! -e "$OUT_STAGE" ]; then
    if ! mv "$STAGE_OLD" "$OUT_STAGE"; then
      echo "[aether-os] CRITICAL: Rollback restore from $STAGE_OLD to $OUT_STAGE FAILED; previous stage preserved at $STAGE_OLD" >&2
    fi
  fi
  exit 1
fi
rm -rf "$STAGE_OLD"
trap - EXIT

echo "=== AETHER_OS_BUILD_SUCCESS: $OUT_STAGE ==="
ls -lh "$OUT_STAGE"
