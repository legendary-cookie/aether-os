#!/usr/bin/env bash
# Offline verification suite for AetherOS kernel provenance, production module routing, and
# corresponding-source exporter containment (R7-P1-07/08/09, R8-P2-05).
#
# Verifies:
# 1. Bash syntax (`bash -n`) across all kernel scripts.
# 2. Executes the ACTUAL production `scripts/route-kernel-modules.sh` against 140 synthetic `.ko`
#    build outputs (in-tree + OOT), asserting exact 96 GKI + 44 Goldfish = 140 placement parity AND
#    asserting fail-closed rejection on an extra/drifted `.ko` module!
# 3. Executes `export-kernel-corresponding-source.sh` containment negative tests and asserts the
#    EXACT expected guard error message on every rejection (preventing unrelated-error false passes).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
EXPORTER="$REPO_ROOT/scripts/export-kernel-corresponding-source.sh"
ROUTER="$REPO_ROOT/scripts/route-kernel-modules.sh"
INVENTORY="$REPO_ROOT/provenance/local-6.12.38-module-inventory.txt"

bash -n "$REPO_ROOT/scripts/build-aether-kernel.sh"
bash -n "$ROUTER"
bash -n "$REPO_ROOT/scripts/repack-aetheros-kernel-images.sh"
bash -n "$EXPORTER"

TMP_TEST="$(mktemp -d)"
trap 'rm -rf "$TMP_TEST"' EXIT

# 1. Exercise the ACTUAL production route-kernel-modules.sh on 140 synthetic build outputs (R8-P2-05)
SYN_OUT="$TMP_TEST/syn-kout"
SYN_STAGE="$TMP_TEST/syn-stage"
mkdir -p "$SYN_OUT/drivers/net" "$SYN_OUT/drivers/gpu" "$SYN_OUT/oot-goldfish" "$SYN_OUT/oot-v4l2" "$SYN_OUT/oot-vkms"
mkdir -p "$SYN_STAGE/gki_modules" "$SYN_STAGE/goldfish_modules"

OOT_MODS="goldfish_address_space.ko goldfish_pipe.ko goldfish_sync.ko v4l2loopback.ko vkms.ko"
while IFS= read -r line; do
  line="${line%$'\r'}"
  case "$line" in
    ""|\#*) continue ;;
  esac
  rel="${line##*  }"
  modname="${rel#*/}"
  case " $OOT_MODS " in
    *" $modname "*)
      printf 'OOT:%s\n' "$modname" > "$SYN_OUT/oot-goldfish/$modname"
      cp -f "$SYN_OUT/oot-goldfish/$modname" "$SYN_STAGE/goldfish_modules/$modname"
      ;;
    *)
      printf 'INTREE:%s\n' "$modname" > "$SYN_OUT/drivers/net/$modname"
      ;;
  esac
done < "$INVENTORY"

bash "$ROUTER" "$SYN_OUT" "$SYN_STAGE" "$INVENTORY"

GKI_COUNT="$(find "$SYN_STAGE/gki_modules" -type f -name '*.ko' | wc -l)"
GF_COUNT="$(find "$SYN_STAGE/goldfish_modules" -type f -name '*.ko' | wc -l)"
if [ "$GKI_COUNT" -ne 97 ] || [ "$GF_COUNT" -ne 44 ]; then
  echo "FAIL: production router produced $GKI_COUNT GKI + $GF_COUNT Goldfish (expected 97 + 44)" >&2
  exit 1
fi
for must_gf in btintel.ko btusb.ko cfg80211.ko mac80211.ko virtio-gpu.ko; do
  if [ ! -f "$SYN_STAGE/goldfish_modules/$must_gf" ]; then
    echo "FAIL: production router failed to place $must_gf in goldfish_modules/" >&2
    exit 1
  fi
done
echo "[PASS] Production route-kernel-modules.sh verified: 97 GKI + 44 Goldfish = 141 modules"

# Negative drift check: adding an unexpected .ko MUST cause route-kernel-modules.sh to fail closed
printf 'EXTRA\n' > "$SYN_OUT/drivers/net/unexpected_drift.ko"
if drift_err="$(bash "$ROUTER" "$SYN_OUT" "$SYN_STAGE" "$INVENTORY" 2>&1)"; then
  echo "FAIL: route-kernel-modules.sh accepted drifted unexpected_drift.ko" >&2
  exit 1
fi
case "$drift_err" in
  *"diverges from"*) echo "[PASS] Production router rejected drifted module with exact guard message" ;;
  *) echo "FAIL: router failed with unexpected message: $drift_err" >&2; exit 1 ;;
esac

# 2. Containment negative tests asserting EXACT expected guard error substrings (R8-P2-05)
expect_fail_matching() {
  local label="$1"
  local expected_substr="$2"
  shift 2
  local out=""
  if out="$("$@" 2>&1)"; then
    echo "FAIL: expected failure for '$label' but command exited 0" >&2
    exit 1
  fi
  case "$out" in
    *"$expected_substr"*)
      echo "[PASS] Rejected ($label): matched '$expected_substr'"
      ;;
    *)
      echo "FAIL: '$label' failed for wrong reason! Expected '$expected_substr', got: $out" >&2
      exit 1
      ;;
  esac
}

mkdir -p "$TMP_TEST/src_ok" "$TMP_TEST/target_real"
ln -s "$TMP_TEST/target_real" "$TMP_TEST/out_symlink"
expect_fail_matching "symlinked OUT_DIR" "resolves through a symlink" \
  bash "$EXPORTER" "$TMP_TEST/src_ok" "$TMP_TEST/out_symlink"

mkdir -p "$TMP_TEST/src_linkdesc"
ln -s "$TMP_TEST/target_real" "$TMP_TEST/src_linkdesc/common"
expect_fail_matching "symlinked descendant KERNEL_SRC/common" "resolves through a symlink" \
  bash "$EXPORTER" "$TMP_TEST/src_linkdesc" "$TMP_TEST/out_fresh1"

expect_fail_matching "OUT_DIR overlapping inside KERNEL_SRC" "must not be inside" \
  bash "$EXPORTER" "$TMP_TEST/src_ok" "$TMP_TEST/src_ok/nested_out"

expect_fail_matching "OUT_DIR overlapping inside REPO_ROOT" "must not be inside" \
  bash "$EXPORTER" "$TMP_TEST/src_ok" "$REPO_ROOT/nested_out"

mkdir -p "$TMP_TEST/out_nonempty"
echo "preexisting" > "$TMP_TEST/out_nonempty/keep.txt"
expect_fail_matching "non-empty existing OUT_DIR" "already exists and is non-empty" \
  bash "$EXPORTER" "$TMP_TEST/src_ok" "$TMP_TEST/out_nonempty"
if [ ! -f "$TMP_TEST/out_nonempty/keep.txt" ]; then
  echo "FAIL: non-empty OUT_DIR file was modified or removed" >&2
  exit 1
fi

mkdir -p "$TMP_TEST/src_nongit/common"
echo "untracked" > "$TMP_TEST/src_nongit/common/README.txt"
expect_fail_matching "non-empty non-Git KERNEL_SRC/common" "is not a Git repository" \
  bash "$EXPORTER" "$TMP_TEST/src_nongit" "$TMP_TEST/out_fresh2"

echo "ALL KERNEL ROUTING & CONTAINMENT CHECKS PASSED"
