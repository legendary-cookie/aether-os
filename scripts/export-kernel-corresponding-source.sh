#!/usr/bin/env bash
# Deterministic GPLv2 §3 Corresponding Source Archive Builder for AetherOS 16's Linux 6.12.38 Kernel.
#
# Packages the complete, clean, pinned corresponding source required to reproduce `kernel-ranchu`
# (`6.12.38-android16-aetheros+`) and all 140 unique `.ko` modules from scratch:
#   1. `Kemu-kernel` @ 3f901503b7d4751d87915b5566e84ff1bb6b167c (tar.gz)
#   2. `Kemu-kernel_common-modules_virtual-device` @ 739a8e562144e8d44d4c4ca1b7ff9cb25fd6bcee (tar.gz)
#   3. Exact kernel `.config` (`provenance/aetheros-6.12.38.config`)
#   4. Closed-set module inventory (`provenance/local-6.12.38-module-inventory.txt`)
#   5. Expected binary manifest (`provenance/KERNEL_SHA256SUMS.txt`)
#   6. Build & repack scripts (`scripts/build-aether-kernel.sh`, `scripts/repack-aetheros-kernel-images.sh`)
#   7. Upstream `COPYING` (`LICENSE.GPL2`) + `CORRESPONDING_SOURCE_SHA256SUMS.txt`
#
# Usage:
#   bash scripts/export-kernel-corresponding-source.sh <KERNEL_SRC_DIR> <OUT_BUNDLE_DIR>
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

KERNEL_SRC_RAW="${1:-/root/aether-kernel-src}"
OUT_DIR_RAW="${2:-/root/aether-kernel-corresponding-source}"

COMMON_REPO="https://github.com/kuloPo/Kemu-kernel.git"
COMMON_BRANCH="kemu-6.12.38"
COMMON_REV="3f901503b7d4751d87915b5566e84ff1bb6b167c"

VDEV_REPO="https://github.com/kuloPo/Kemu-kernel_common-modules_virtual-device.git"
VDEV_BRANCH="android16-6.12"
VDEV_REV="739a8e562144e8d44d4c4ca1b7ff9cb25fd6bcee"

reject_symlink_path() {
  local label="$1"
  local raw="$2"
  local logical phys
  logical="$(realpath -s -m "$raw")"
  phys="$(realpath -m "$raw")"
  if [ -L "$raw" ] || [ -L "$logical" ] || [ "$logical" != "$phys" ]; then
    echo "ERROR: ${label}='$raw' resolves through a symlink; refusing operation." >&2
    exit 1
  fi
}

reject_symlink_path "KERNEL_SRC" "$KERNEL_SRC_RAW"
reject_symlink_path "OUT_DIR" "$OUT_DIR_RAW"

KERNEL_SRC="$(realpath -m "$KERNEL_SRC_RAW")"
OUT_DIR="$(realpath -m "$OUT_DIR_RAW")"

ensure_pinned_clean_repo() {
  local repo_url="$1"
  local branch="$2"
  local rev="$3"
  local dest="$4"

  if [ ! -d "$dest/.git" ]; then
    mkdir -p "$dest"
    git init "$dest"
    git -C "$dest" remote add origin "$repo_url"
    if ! git -C "$dest" fetch --depth=1 origin "$rev"; then
      git -C "$dest" fetch origin "$branch"
    fi
    git -C "$dest" checkout --detach "$rev"
  else
    if [ -n "$(git -C "$dest" status --porcelain)" ]; then
      echo "ERROR: $dest is dirty; refusing non-clean corresponding-source export." >&2
      exit 1
    fi
    if [ "$(git -C "$dest" rev-parse HEAD)" != "$rev" ]; then
      git -C "$dest" fetch --depth=1 origin "$rev" || git -C "$dest" fetch origin "$branch"
      git -C "$dest" checkout --detach "$rev"
    fi
  fi

  local actual
  actual="$(git -C "$dest" rev-parse HEAD)"
  if [ "$actual" != "$rev" ]; then
    echo "ERROR: expected $rev in $dest, got $actual" >&2
    exit 1
  fi
}

mkdir -p "$KERNEL_SRC/common-modules" "$OUT_DIR"

ensure_pinned_clean_repo "$COMMON_REPO" "$COMMON_BRANCH" "$COMMON_REV" "$KERNEL_SRC/common"
ensure_pinned_clean_repo "$VDEV_REPO" "$VDEV_BRANCH" "$VDEV_REV" "$KERNEL_SRC/common-modules/virtual-device"

echo "[gplv2-source] Archiving pinned Kemu-kernel ($COMMON_REV)..."
git -C "$KERNEL_SRC/common" archive --format=tar.gz --prefix="Kemu-kernel-${COMMON_REV:0:12}/" -o "$OUT_DIR/Kemu-kernel-${COMMON_REV:0:12}.tar.gz" "$COMMON_REV"

echo "[gplv2-source] Archiving pinned Kemu-kernel_common-modules_virtual-device ($VDEV_REV)..."
git -C "$KERNEL_SRC/common-modules/virtual-device" archive --format=tar.gz --prefix="Kemu-virtual-device-${VDEV_REV:0:12}/" -o "$OUT_DIR/Kemu-virtual-device-${VDEV_REV:0:12}.tar.gz" "$VDEV_REV"

cp -f "$KERNEL_SRC/common/COPYING" "$OUT_DIR/LICENSE.GPL2"
cp -f "$REPO_ROOT/provenance/aetheros-6.12.38.config" "$OUT_DIR/aetheros-6.12.38.config"
cp -f "$REPO_ROOT/provenance/local-6.12.38-module-inventory.txt" "$OUT_DIR/local-6.12.38-module-inventory.txt"
cp -f "$REPO_ROOT/provenance/KERNEL_SHA256SUMS.txt" "$OUT_DIR/KERNEL_SHA256SUMS.txt"
cp -f "$REPO_ROOT/provenance/CORRESPONDING_SOURCE.md" "$OUT_DIR/CORRESPONDING_SOURCE.md"
cp -f "$REPO_ROOT/scripts/build-aether-kernel.sh" "$OUT_DIR/build-aether-kernel.sh"
cp -f "$REPO_ROOT/scripts/repack-aetheros-kernel-images.sh" "$OUT_DIR/repack-aetheros-kernel-images.sh"

(
  cd "$OUT_DIR"
  sha256sum \
    "Kemu-kernel-${COMMON_REV:0:12}.tar.gz" \
    "Kemu-virtual-device-${VDEV_REV:0:12}.tar.gz" \
    "LICENSE.GPL2" \
    "aetheros-6.12.38.config" \
    "local-6.12.38-module-inventory.txt" \
    "KERNEL_SHA256SUMS.txt" \
    "CORRESPONDING_SOURCE.md" \
    "build-aether-kernel.sh" \
    "repack-aetheros-kernel-images.sh" \
    > CORRESPONDING_SOURCE_SHA256SUMS.txt
)

echo "[gplv2-source] Complete corresponding-source bundle written to: $OUT_DIR"
echo "[gplv2-source] Verify with: (cd \"$OUT_DIR\" && sha256sum -c CORRESPONDING_SOURCE_SHA256SUMS.txt)"
