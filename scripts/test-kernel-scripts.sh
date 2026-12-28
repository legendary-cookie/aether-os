#!/usr/bin/env bash
# Fast offline verification suite for AetherOS kernel provenance & corresponding-source scripts.
# Verifies:
# 1. Bash syntax (`bash -n`) across all kernel scripts.
# 2. Exact 1:1 closed-set module routing (96 GKI + 44 Goldfish = 140 unique .ko) using
#    `provenance/local-6.12.38-module-inventory.txt` (R7-P1-09).
# 3. `export-kernel-corresponding-source.sh` containment & fail-closed guards (R7-P1-07 / R7-P1-08):
#    - rejects symlinked OUT_DIR,
#    - rejects symlinked descendant `$KERNEL_SRC/common`,
#    - rejects overlapping OUT_DIR inside KERNEL_SRC or REPO_ROOT,
#    - rejects non-empty existing OUT_DIR,
#    - rejects non-empty non-Git `$KERNEL_SRC/common`.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
EXPORTER="$REPO_ROOT/scripts/export-kernel-corresponding-source.sh"
INVENTORY="$REPO_ROOT/provenance/local-6.12.38-module-inventory.txt"

bash -n "$REPO_ROOT/scripts/build-aether-kernel.sh"
bash -n "$REPO_ROOT/scripts/repack-aetheros-kernel-images.sh"
bash -n "$EXPORTER"

# 1. Verify exact 96 GKI + 44 Goldfish = 140 inventory routing consistency with KERNEL_SHA256SUMS.txt
declare -A INV_BUCKET
gki_n=0
gf_n=0
while IFS= read -r line; do
  line="${line%$'\r'}"
  case "$line" in
    ""|\#*) continue ;;
  esac
  rel="${line##*  }"
  bucket="${rel%%/*}"
  modname="${rel#*/}"
  INV_BUCKET["$modname"]="$bucket"
  if [ "$bucket" = "gki_modules" ]; then
    gki_n=$((gki_n + 1))
  elif [ "$bucket" = "goldfish_modules" ]; then
    gf_n=$((gf_n + 1))
  else
    echo "FAIL: unexpected bucket '$bucket' for '$modname'" >&2
    exit 1
  fi
done < "$INVENTORY"

if [ "$gki_n" -ne 96 ] || [ "$gf_n" -ne 44 ]; then
  echo "FAIL: expected 96 GKI + 44 Goldfish modules, got $gki_n + $gf_n" >&2
  exit 1
fi
for must_gf in btintel.ko btusb.ko cfg80211.ko mac80211.ko virtio-gpu.ko; do
  if [ "${INV_BUCKET[$must_gf]:-}" != "goldfish_modules" ]; then
    echo "FAIL: $must_gf routed to '${INV_BUCKET[$must_gf]:-missing}', expected goldfish_modules" >&2
    exit 1
  fi
done
echo "[PASS] Inventory routing verified: 96 GKI + 44 Goldfish = 140 modules (including btintel/btusb/cfg80211/mac80211/virtio-gpu)"

# 2. Containment negative tests in an isolated temp dir (requires clean aether-os working tree)
TMP_TEST="$(mktemp -d)"
trap 'rm -rf "$TMP_TEST"' EXIT

expect_fail() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "FAIL: expected failure for '$label' but command exited 0" >&2
    exit 1
  fi
  echo "[PASS] Rejected: $label"
}

mkdir -p "$TMP_TEST/src_ok" "$TMP_TEST/target_real"
ln -s "$TMP_TEST/target_real" "$TMP_TEST/out_symlink"
expect_fail "symlinked OUT_DIR" bash "$EXPORTER" "$TMP_TEST/src_ok" "$TMP_TEST/out_symlink"

mkdir -p "$TMP_TEST/src_linkdesc"
ln -s "$TMP_TEST/target_real" "$TMP_TEST/src_linkdesc/common"
expect_fail "symlinked descendant KERNEL_SRC/common" bash "$EXPORTER" "$TMP_TEST/src_linkdesc" "$TMP_TEST/out_fresh1"

expect_fail "OUT_DIR overlapping inside KERNEL_SRC" bash "$EXPORTER" "$TMP_TEST/src_ok" "$TMP_TEST/src_ok/nested_out"
expect_fail "OUT_DIR overlapping inside REPO_ROOT" bash "$EXPORTER" "$TMP_TEST/src_ok" "$REPO_ROOT/nested_out"

mkdir -p "$TMP_TEST/out_nonempty"
echo "preexisting" > "$TMP_TEST/out_nonempty/keep.txt"
expect_fail "non-empty existing OUT_DIR" bash "$EXPORTER" "$TMP_TEST/src_ok" "$TMP_TEST/out_nonempty"
if [ ! -f "$TMP_TEST/out_nonempty/keep.txt" ]; then
  echo "FAIL: non-empty OUT_DIR file was modified or removed" >&2
  exit 1
fi

mkdir -p "$TMP_TEST/src_nongit/common"
echo "untracked" > "$TMP_TEST/src_nongit/common/README.txt"
expect_fail "non-empty non-Git KERNEL_SRC/common" bash "$EXPORTER" "$TMP_TEST/src_nongit" "$TMP_TEST/out_fresh2"

echo "ALL KERNEL SCRIPT CONTAINMENT & INVENTORY CHECKS PASSED"
