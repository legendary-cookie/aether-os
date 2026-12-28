#!/usr/bin/env bash
# Hardened GPLv2 §3 Corresponding Source Archive Builder for AetherOS 16's Linux 6.12.38 Kernel.
#
# Hardened against Codex Round 7 findings (R7-P1-07, R7-P1-08):
# - Rejects symlinks on top-level inputs, checkout descendants, and destination paths.
# - Rejects overlapping ancestry between KERNEL_SRC, OUT_DIR, and REPO_ROOT.
# - Refuses initializing into existing non-empty non-Git directories and re-verifies clean trees
#   after checkout (`git status --porcelain` empty + exact 40-char HEAD match).
# - Verifies `aether-os` REPO_ROOT itself is a clean Git checkout and records its exact commit SHA.
# - Stages and checksum-verifies the complete bundle inside a fresh private `mktemp -d` directory,
#   then publishes strictly into a non-symlink, non-overlapping destination without following links.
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
    echo "ERROR: ${label}='$raw' resolves through a symlink ('$logical' -> '$phys'); refusing operation." >&2
    exit 1
  fi
}

reject_overlap() {
  local label_a="$1"
  local path_a="$2"
  local label_b="$3"
  local path_b="$4"
  if [ "$path_a" = "$path_b" ]; then
    echo "ERROR: ${label_a} and ${label_b} must not be identical ('$path_a')." >&2
    exit 1
  fi
  case "$path_b/" in
    "$path_a/"*) echo "ERROR: ${label_b}='$path_b' must not be inside ${label_a}='$path_a'." >&2; exit 1 ;;
  esac
  case "$path_a/" in
    "$path_b/"*) echo "ERROR: ${label_a}='$path_a' must not be inside ${label_b}='$path_b'." >&2; exit 1 ;;
  esac
}

if [ -z "$KERNEL_SRC_RAW" ] || [ -z "$OUT_DIR_RAW" ]; then
  echo "ERROR: KERNEL_SRC and OUT_DIR must both be non-empty." >&2
  exit 1
fi

reject_symlink_path "REPO_ROOT" "$REPO_ROOT"
reject_symlink_path "KERNEL_SRC" "$KERNEL_SRC_RAW"
reject_symlink_path "OUT_DIR" "$OUT_DIR_RAW"

REPO_ABS="$(realpath -m "$REPO_ROOT")"
KERNEL_SRC="$(realpath -m "$KERNEL_SRC_RAW")"
OUT_DIR="$(realpath -m "$OUT_DIR_RAW")"

reject_overlap "KERNEL_SRC" "$KERNEL_SRC" "OUT_DIR" "$OUT_DIR"
reject_overlap "REPO_ROOT" "$REPO_ABS" "OUT_DIR" "$OUT_DIR"
reject_overlap "REPO_ROOT" "$REPO_ABS" "KERNEL_SRC" "$KERNEL_SRC"

# Validate REPO_ROOT is a clean Git checkout so copied scripts/provenance are revision-pinned (R7-P1-08 / R8-P2-05).
if [ ! -d "$REPO_ABS/.git" ]; then
  echo "ERROR: aether-os repository root '$REPO_ABS' is not a Git checkout." >&2
  exit 1
fi
REPO_STATUS="$(git -C "$REPO_ABS" status --porcelain)"
if [ -n "$REPO_STATUS" ]; then
  echo "ERROR: aether-os repository '$REPO_ABS' has uncommitted changes; refusing non-reproducible export." >&2
  printf '%s\n' "$REPO_STATUS" >&2
  exit 1
fi
AETHER_OS_REV="$(git -C "$REPO_ABS" rev-parse HEAD)"

# Reject existing non-empty destination or existing symlinked files in OUT_DIR (R7-P1-07).
if [ -e "$OUT_DIR" ] && [ ! -d "$OUT_DIR" ]; then
  echo "ERROR: OUT_DIR='$OUT_DIR' exists and is not a directory." >&2
  exit 1
fi
if [ -d "$OUT_DIR" ]; then
  if [ -n "$(find "$OUT_DIR" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
    echo "ERROR: OUT_DIR='$OUT_DIR' already exists and is non-empty; supply a fresh empty destination." >&2
    exit 1
  fi
fi

# Validate all checkout descendants against symlinks before touching them (R7-P1-07).
reject_symlink_path "KERNEL_SRC/common" "$KERNEL_SRC/common"
reject_symlink_path "KERNEL_SRC/common-modules" "$KERNEL_SRC/common-modules"
reject_symlink_path "KERNEL_SRC/common-modules/virtual-device" "$KERNEL_SRC/common-modules/virtual-device"

ensure_pinned_clean_repo() {
  local repo_url="$1"
  local branch="$2"
  local rev="$3"
  local dest="$4"

  reject_symlink_path "checkout_dest" "$dest"
  if [ -e "$dest" ] && [ ! -d "$dest" ]; then
    echo "ERROR: checkout destination '$dest' exists and is not a directory." >&2
    exit 1
  fi

  if [ ! -d "$dest/.git" ]; then
    # Refuse initializing Git inside an existing non-empty non-Git directory (R7-P1-08).
    if [ -d "$dest" ] && [ -n "$(find "$dest" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
      echo "ERROR: existing non-empty directory '$dest' is not a Git repository; refusing checkout." >&2
      exit 1
    fi
    mkdir -p "$dest"
    git init "$dest"
    git -C "$dest" remote add origin "$repo_url"
    if ! git -C "$dest" fetch --depth=1 origin "$rev"; then
      git -C "$dest" fetch origin "$branch"
    fi
    git -C "$dest" checkout --detach "$rev"
  else
    local pre_status
    pre_status="$(git -C "$dest" status --porcelain)"
    if [ -n "$pre_status" ]; then
      echo "ERROR: $dest is dirty; refusing non-clean corresponding-source export." >&2
      exit 1
    fi
    local cur_rev
    cur_rev="$(git -C "$dest" rev-parse HEAD)"
    if [ "$cur_rev" != "$rev" ]; then
      git -C "$dest" fetch --depth=1 origin "$rev" || git -C "$dest" fetch origin "$branch"
      git -C "$dest" checkout --detach "$rev"
    fi
  fi

  local actual post_status
  actual="$(git -C "$dest" rev-parse HEAD)"
  if [ "$actual" != "$rev" ]; then
    echo "ERROR: expected $rev in $dest, got $actual" >&2
    exit 1
  fi
  # Re-verify clean working tree AFTER checkout (R7-P1-08 / R8-P2-05).
  post_status="$(git -C "$dest" status --porcelain)"
  if [ -n "$post_status" ]; then
    echo "ERROR: $dest became dirty after checkout; refusing export." >&2
    exit 1
  fi
}

mkdir -p "$KERNEL_SRC/common-modules"

ensure_pinned_clean_repo "$COMMON_REPO" "$COMMON_BRANCH" "$COMMON_REV" "$KERNEL_SRC/common"
ensure_pinned_clean_repo "$VDEV_REPO" "$VDEV_BRANCH" "$VDEV_REV" "$KERNEL_SRC/common-modules/virtual-device"

# Stage everything into a fresh private temporary directory before atomic publication (R7-P1-07).
OUT_PARENT="$(dirname "$OUT_DIR")"
reject_symlink_path "OUT_PARENT" "$OUT_PARENT"
mkdir -p "$OUT_PARENT"
STAGE_TMP="$(mktemp -d "${OUT_PARENT}/.aether-src-stage.XXXXXX")"
cleanup_stage() {
  if [ -n "${STAGE_TMP:-}" ] && [ -d "$STAGE_TMP" ]; then
    rm -rf "$STAGE_TMP"
  fi
}
trap cleanup_stage EXIT

echo "[gplv2-source] Archiving pinned Kemu-kernel ($COMMON_REV)..."
git -C "$KERNEL_SRC/common" archive --format=tar.gz --prefix="Kemu-kernel-${COMMON_REV:0:12}/" -o "$STAGE_TMP/Kemu-kernel-${COMMON_REV:0:12}.tar.gz" "$COMMON_REV"

echo "[gplv2-source] Archiving pinned Kemu-kernel_common-modules_virtual-device ($VDEV_REV)..."
git -C "$KERNEL_SRC/common-modules/virtual-device" archive --format=tar.gz --prefix="Kemu-virtual-device-${VDEV_REV:0:12}/" -o "$STAGE_TMP/Kemu-virtual-device-${VDEV_REV:0:12}.tar.gz" "$VDEV_REV"

cp --no-dereference "$KERNEL_SRC/common/COPYING" "$STAGE_TMP/LICENSE.GPL2"
cp --no-dereference "$REPO_ABS/provenance/aetheros-6.12.38.config" "$STAGE_TMP/aetheros-6.12.38.config"
cp --no-dereference "$REPO_ABS/provenance/local-6.12.38-module-inventory.txt" "$STAGE_TMP/local-6.12.38-module-inventory.txt"
cp --no-dereference "$REPO_ABS/provenance/KERNEL_SHA256SUMS.txt" "$STAGE_TMP/KERNEL_SHA256SUMS.txt"
cp --no-dereference "$REPO_ABS/provenance/CORRESPONDING_SOURCE.md" "$STAGE_TMP/CORRESPONDING_SOURCE.md"
cp --no-dereference "$REPO_ABS/scripts/build-aether-kernel.sh" "$STAGE_TMP/build-aether-kernel.sh"
cp --no-dereference "$REPO_ABS/scripts/route-kernel-modules.sh" "$STAGE_TMP/route-kernel-modules.sh"
cp --no-dereference "$REPO_ABS/scripts/repack-aetheros-kernel-images.sh" "$STAGE_TMP/repack-aetheros-kernel-images.sh"

cat > "$STAGE_TMP/BUNDLE_PROVENANCE.json" <<EOF
{
  "aether_os_rev": "$AETHER_OS_REV",
  "common_repo": "$COMMON_REPO",
  "common_rev": "$COMMON_REV",
  "virtual_device_repo": "$VDEV_REPO",
  "virtual_device_rev": "$VDEV_REV",
  "exported_utc": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
}
EOF

(
  cd "$STAGE_TMP"
  sha256sum \
    "Kemu-kernel-${COMMON_REV:0:12}.tar.gz" \
    "Kemu-virtual-device-${VDEV_REV:0:12}.tar.gz" \
    "LICENSE.GPL2" \
    "aetheros-6.12.38.config" \
    "local-6.12.38-module-inventory.txt" \
    "KERNEL_SHA256SUMS.txt" \
    "CORRESPONDING_SOURCE.md" \
    "BUNDLE_PROVENANCE.json" \
    "build-aether-kernel.sh" \
    "route-kernel-modules.sh" \
    "repack-aetheros-kernel-images.sh" \
    > CORRESPONDING_SOURCE_SHA256SUMS.txt
  sha256sum -c --quiet CORRESPONDING_SOURCE_SHA256SUMS.txt
)

# Publish verified staging bundle into OUT_DIR safely (refuse pre-existing links).
reject_symlink_path "OUT_DIR_publish" "$OUT_DIR"
if [ -d "$OUT_DIR" ]; then
  rmdir "$OUT_DIR"
fi
mv "$STAGE_TMP" "$OUT_DIR"
STAGE_TMP=""

echo "[gplv2-source] Complete verified corresponding-source bundle published to: $OUT_DIR"
echo "[gplv2-source] Verify with: (cd \"$OUT_DIR\" && sha256sum -c CORRESPONDING_SOURCE_SHA256SUMS.txt)"
