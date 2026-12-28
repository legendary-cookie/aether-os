#!/usr/bin/env bash
# Reproducible GPLv2 §3 source build for AetherOS 16's Linux 6.12.38 kernel (`kernel-ranchu`)
# and all in-tree GKI + out-of-tree Goldfish/virtual-device `.ko` modules (including `virtio_balloon.ko`).
#
# Pinned upstream sources (exact 40-character commits; dirty trees are rejected):
#   - https://github.com/kuloPo/Kemu-kernel (branch kemu-6.12.38, commit 3f901503b7d4751d87915b5566e84ff1bb6b167c)
#   - https://github.com/kuloPo/Kemu-kernel_common-modules_virtual-device (branch android16-6.12, commit 739a8e562144e8d44d4c4ca1b7ff9cb25fd6bcee)
#
# Toolchain: LLVM/Clang 19+ + LLD + libelf-dev + libssl-dev + flex + bison + bc + perl + openssl.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
MODULE_INVENTORY_FILE="${AETHER_MODULE_INVENTORY:-$REPO_ROOT/provenance/local-6.12.38-module-inventory.txt}"

KERNEL_SRC_RAW="${1:-/root/aether-kernel-src}"
KERNEL_OUT_RAW="${2:-/root/aether-kernel-out}"
STAGE_DIR_RAW="${3:-/root/aether-kernel-dist}"
JOBS="${AETHER_KERNEL_JOBS:-$(nproc)}"

if [ -z "$KERNEL_SRC_RAW" ] || [ -z "$KERNEL_OUT_RAW" ] || [ -z "$STAGE_DIR_RAW" ]; then
  echo "ERROR: KERNEL_SRC, KERNEL_OUT, and STAGE_DIR must all be non-empty paths." >&2
  exit 1
fi

# Reject symlinked KERNEL_OUT or STAGE_DIR BEFORE dereferencing with `realpath -m` (R3-P1-01 / R5-P1-02).
reject_symlink_path() {
  local label="$1"
  local raw="$2"
  local logical phys
  logical="$(realpath -s -m "$raw")"
  phys="$(realpath -m "$raw")"
  if [ -L "$raw" ] || [ -L "$logical" ] || [ "$logical" != "$phys" ]; then
    echo "ERROR: ${label}='$raw' resolves through a symlink ('$logical' -> '$phys'); refusing destructive operations." >&2
    exit 1
  fi
}

reject_symlink_path "KERNEL_OUT" "$KERNEL_OUT_RAW"
reject_symlink_path "STAGE_DIR" "$STAGE_DIR_RAW"

# Canonicalize all three directories up front BEFORE any `cd` so relative caller arguments
# never resolve against a different working directory later in the script (R3-P1-01).
KERNEL_SRC="$(realpath -m "$KERNEL_SRC_RAW")"
KERNEL_OUT="$(realpath -m "$KERNEL_OUT_RAW")"
STAGE_DIR="$(realpath -m "$STAGE_DIR_RAW")"

COMMON_REPO="https://github.com/kuloPo/Kemu-kernel.git"
COMMON_BRANCH="kemu-6.12.38"
COMMON_REV="3f901503b7d4751d87915b5566e84ff1bb6b167c"

VDEV_REPO="https://github.com/kuloPo/Kemu-kernel_common-modules_virtual-device.git"
VDEV_BRANCH="android16-6.12"
VDEV_REV="739a8e562144e8d44d4c4ca1b7ff9cb25fd6bcee"

checkout_pinned_clean() {
  local repo_url="$1"
  local branch="$2"
  local expected_rev="$3"
  local dest="$4"

  if [ ! -d "$dest/.git" ]; then
    mkdir -p "$dest"
    git init "$dest"
    git -C "$dest" remote add origin "$repo_url"
    if ! git -C "$dest" fetch --depth=1 origin "$expected_rev"; then
      git -C "$dest" fetch origin "$branch"
    fi
    git -C "$dest" checkout --detach "$expected_rev"
  else
    # Fail closed on local modifications or untracked build contamination (P0-01).
    if [ -n "$(git -C "$dest" status --porcelain)" ]; then
      echo "ERROR: source repository at $dest is dirty; refusing non-reproducible kernel build." >&2
      git -C "$dest" status --short >&2
      exit 1
    fi
    local cur_rev
    cur_rev="$(git -C "$dest" rev-parse HEAD)"
    if [ "$cur_rev" != "$expected_rev" ]; then
      if ! git -C "$dest" cat-file -e "${expected_rev}^{commit}" 2>/dev/null; then
        git -C "$dest" fetch --depth=1 origin "$expected_rev" || git -C "$dest" fetch origin "$branch"
      fi
      git -C "$dest" checkout --detach "$expected_rev"
    fi
  fi

  local actual_rev
  actual_rev="$(git -C "$dest" rev-parse HEAD)"
  if [ "$actual_rev" != "$expected_rev" ]; then
    echo "ERROR: expected pinned commit $expected_rev in $dest, got $actual_rev" >&2
    exit 1
  fi
  if [ -n "$(git -C "$dest" status --porcelain)" ]; then
    echo "ERROR: repository $dest became dirty after checkout" >&2
    exit 1
  fi
}

# Refuse destructive rm -rf on unsafe, overlapping, symlinked, non-directory, nested-git,
# or unmarked non-empty dedicated output/staging directories (R3-P1-01 / R5-P1-02).
validate_safe_dedicated_dir() {
  local label="$1"
  local target="$2"
  local marker="$3"
  local other_a="$4"
  local other_b="$5"
  local home_abs
  home_abs="$(realpath -m "${HOME:-/root}")"

  if [ -z "$target" ] || [ "$target" = "/" ] || [ "$target" = "$home_abs" ] || [ "$target" = "$other_a" ] || [ "$target" = "$other_b" ]; then
    echo "ERROR: refusing unsafe/overlapping ${label}='$target'." >&2
    exit 1
  fi
  for peer in "$other_a" "$other_b"; do
    case "$peer/" in
      "$target/"*) echo "ERROR: ${label}='$target' is a parent of '$peer'." >&2; exit 1 ;;
    esac
    case "$target/" in
      "$peer/"*) echo "ERROR: ${label}='$target' is inside '$peer'." >&2; exit 1 ;;
    esac
  done
  if [ -L "$target" ]; then
    echo "ERROR: ${label}='$target' is a symlink; refusing destructive cleanup." >&2
    exit 1
  fi
  if [ -e "$target" ] && [ ! -d "$target" ]; then
    echo "ERROR: ${label}='$target' exists and is not a directory; refusing destructive cleanup." >&2
    exit 1
  fi
  if [ -d "$target" ]; then
    # Fail closed on unreadable directories or any direct/nested .git checkout (never suppress find errors!).
    local nested_git first_entry
    nested_git="$(find "$target" -name .git -print -quit)"
    if [ -n "$nested_git" ]; then
      echo "ERROR: ${label}='$target' contains a Git repository ($nested_git); refusing destructive cleanup." >&2
      exit 1
    fi
    if [ -L "$target/$marker" ]; then
      echo "ERROR: ${label} marker '$target/$marker' is a symlink; refusing destructive cleanup." >&2
      exit 1
    fi
    if [ -e "$target/$marker" ] && [ ! -f "$target/$marker" ]; then
      echo "ERROR: ${label} marker '$target/$marker' is not a regular file; refusing destructive cleanup." >&2
      exit 1
    fi
    first_entry="$(find "$target" -mindepth 1 -maxdepth 1 -print -quit)"
    if [ -n "$first_entry" ] && [ ! -f "$target/$marker" ]; then
      echo "ERROR: existing non-empty ${label}='$target' lacks $marker; refusing wipe of unknown directory." >&2
      exit 1
    fi
  fi
}

# Create a missing regular marker file without following symlinks or truncating existing files (R5-P1-02).
ensure_regular_marker() {
  local m="$1"
  if [ -L "$m" ]; then
    echo "ERROR: refusing symlinked marker '$m'." >&2
    exit 1
  fi
  if [ -e "$m" ] && [ ! -f "$m" ]; then
    echo "ERROR: marker path '$m' exists and is not a regular file." >&2
    exit 1
  fi
  if [ ! -e "$m" ]; then
    ( set -C; : > "$m" )
  fi
}

validate_safe_dedicated_dir "KERNEL_OUT" "$KERNEL_OUT" ".aether-kernel-out-marker" "$KERNEL_SRC" "$STAGE_DIR"
validate_safe_dedicated_dir "STAGE_DIR" "$STAGE_DIR" ".aether-kernel-stage-marker" "$KERNEL_SRC" "$KERNEL_OUT"
mkdir -p "$KERNEL_SRC/common-modules" "$STAGE_DIR"
ensure_regular_marker "$STAGE_DIR/.aether-kernel-stage-marker"

# Start from a fresh controlled build output directory so stale in-tree .ko files from
# prior builds can NEVER leak into the new build or manifest (P0-01).
rm -rf "$KERNEL_OUT"
mkdir -p "$KERNEL_OUT"
ensure_regular_marker "$KERNEL_OUT/.aether-kernel-out-marker"

checkout_pinned_clean "$COMMON_REPO" "$COMMON_BRANCH" "$COMMON_REV" "$KERNEL_SRC/common"
checkout_pinned_clean "$VDEV_REPO" "$VDEV_BRANCH" "$VDEV_REV" "$KERNEL_SRC/common-modules/virtual-device"

echo "[aether-kernel] Verified clean pinned common HEAD: $(git -C "$KERNEL_SRC/common" rev-parse HEAD)"
echo "[aether-kernel] Verified clean pinned virtual-device HEAD: $(git -C "$KERNEL_SRC/common-modules/virtual-device" rev-parse HEAD)"

cd "$KERNEL_SRC/common"
# Default to in-tree gki_defconfig from pinned Kemu-kernel; if an external base config is explicitly
# requested via AETHER_BASE_CONFIG, enforce its expected SHA-256 via AETHER_BASE_CONFIG_SHA256 (P0-01).
if [ -n "${AETHER_BASE_CONFIG:-}" ]; then
  if [ -z "${AETHER_BASE_CONFIG_SHA256:-}" ]; then
    echo "ERROR: AETHER_BASE_CONFIG requires AETHER_BASE_CONFIG_SHA256 for verifiable config identity." >&2
    exit 1
  fi
  echo "${AETHER_BASE_CONFIG_SHA256}  ${AETHER_BASE_CONFIG}" | sha256sum -c --quiet
  cp "$AETHER_BASE_CONFIG" "$KERNEL_OUT/.config"
else
  make O="$KERNEL_OUT" ARCH=x86_64 LLVM=1 gki_defconfig
fi

./scripts/kconfig/merge_config.sh -m -O "$KERNEL_OUT" \
  "$KERNEL_OUT/.config" \
  "$KERNEL_SRC/common-modules/virtual-device/virtual_device_core.fragment" \
  "$KERNEL_SRC/common-modules/virtual-device/virtual_device.fragment"

./scripts/config --file "$KERNEL_OUT/.config" \
  --set-str LOCALVERSION "-android16-aetheros" \
  --disable LOCALVERSION_AUTO \
  --disable WERROR \
  --disable DEBUG_INFO_BTF \
  --disable DEBUG_INFO_BTF_MODULES \
  --disable DEBUG_INFO_DWARF5 \
  --disable DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT \
  --enable DEBUG_INFO_NONE \
  --disable MODULE_SIG_ALL \
  --disable MODULE_SIG_FORCE \
  --module VIRTIO_BALLOON \
  --module DRM_VIRTIO_GPU \
  --module VIRTIO_NET \
  --module VIRTIO_INPUT \
  --module SND_VIRTIO \
  --module HW_RANDOM_VIRTIO \
  --module BATTERY_GOLDFISH \
  --module VIRTIO_PMEM \
  --module DMABUF_HEAPS_SYSTEM \
  --module VIRT_WIFI \
  --module CPUFREQ_DUMMY \
  --module MAC80211_HWSIM \
  --module SND_ALOOP

make O="$KERNEL_OUT" ARCH=x86_64 LLVM=1 olddefconfig
make O="$KERNEL_OUT" ARCH=x86_64 LLVM=1 -j"$JOBS" bzImage modules

# Out-of-tree Goldfish & virtual-device drivers
rm -rf "$KERNEL_OUT/oot-goldfish" "$KERNEL_OUT/oot-v4l2" "$KERNEL_OUT/oot-vkms"
mkdir -p "$KERNEL_OUT/oot-goldfish" "$KERNEL_OUT/oot-v4l2" "$KERNEL_OUT/oot-vkms"
cp "$KERNEL_SRC/common-modules/virtual-device/goldfish_drivers/"* "$KERNEL_OUT/oot-goldfish/"
cat > "$KERNEL_OUT/oot-goldfish/Kbuild" <<EOF
obj-m += goldfish_address_space.o goldfish_pipe.o goldfish_sync.o
ccflags-y += -I$KERNEL_SRC/common-modules/virtual-device/uapi
EOF
make -C "$KERNEL_OUT" M="$KERNEL_OUT/oot-goldfish" ARCH=x86_64 LLVM=1 -j"$JOBS" modules

cp "$KERNEL_SRC/common-modules/virtual-device/v4l2loopback/"* "$KERNEL_OUT/oot-v4l2/"
cat > "$KERNEL_OUT/oot-v4l2/Kbuild" <<'EOF'
obj-m += v4l2loopback.o
EOF
make -C "$KERNEL_OUT" M="$KERNEL_OUT/oot-v4l2" ARCH=x86_64 LLVM=1 -j"$JOBS" modules

cp -r "$KERNEL_SRC/common-modules/virtual-device/vkms/"* "$KERNEL_OUT/oot-vkms/"
cat > "$KERNEL_OUT/oot-vkms/Kbuild" <<'EOF'
vkms-y := vkms_drv.o vkms_plane.o vkms_output.o vkms_crtc.o vkms_composer.o vkms_writeback.o vkms_formats.o vkms_connector.o vkms_config.o vkms_configfs.o
obj-m += vkms.o
EOF
make -C "$KERNEL_OUT" M="$KERNEL_OUT/oot-vkms" ARCH=x86_64 LLVM=1 -j"$JOBS" modules

# Stage controlled build outputs cleanly (kernel image, config, license, ALL in-tree & out-of-tree .ko modules)
rm -rf "$STAGE_DIR/gki_modules" "$STAGE_DIR/goldfish_modules"
mkdir -p "$STAGE_DIR/gki_modules" "$STAGE_DIR/goldfish_modules"

cp -f "$KERNEL_OUT/arch/x86/boot/bzImage" "$STAGE_DIR/kernel-ranchu"
cp -f "$KERNEL_OUT/.config" "$STAGE_DIR/aetheros-6.12.38.config"
cp -f "$KERNEL_SRC/common/COPYING" "$STAGE_DIR/LICENSE.GPL2"

# Separate virtual-device/goldfish modules from GKI modules directly from the controlled build output
OOT_DIRS=("$KERNEL_OUT/oot-goldfish" "$KERNEL_OUT/oot-v4l2" "$KERNEL_OUT/oot-vkms")
for d in "${OOT_DIRS[@]}"; do
  find "$d" -maxdepth 2 -name '*.ko' -exec cp -f {} "$STAGE_DIR/goldfish_modules/" \;
done

# Route in-tree modules authoritatively against provenance/local-6.12.38-module-inventory.txt
# so GKI (96) vs Goldfish (44) placements match the closed-set reference inventory 1:1 (R7-P1-09).
if [ ! -f "$MODULE_INVENTORY_FILE" ]; then
  echo "ERROR: module inventory file not found at $MODULE_INVENTORY_FILE" >&2
  exit 1
fi
declare -A INV_BUCKET
while IFS= read -r line; do
  line="${line%$'\r'}"
  case "$line" in
    ""|\#*) continue ;;
  esac
  rel="${line##*  }"
  bucket="${rel%%/*}"
  modname="${rel#*/}"
  INV_BUCKET["$modname"]="$bucket"
done < "$MODULE_INVENTORY_FILE"

while IFS= read -r -d '' ko; do
  bn="$(basename "$ko")"
  bucket="${INV_BUCKET[$bn]:-}"
  case "$bucket" in
    goldfish_modules)
      cp -f "$ko" "$STAGE_DIR/goldfish_modules/$bn"
      ;;
    gki_modules)
      cp -f "$ko" "$STAGE_DIR/gki_modules/$bn"
      ;;
    "")
      # Fallback only for unlisted debug/experimental modules; strict closed-set check below flags drift.
      cp -f "$ko" "$STAGE_DIR/gki_modules/$bn"
      ;;
  esac
done < <(find "$KERNEL_OUT" -path "$KERNEL_OUT/oot-*" -prune -o -name '*.ko' -print0)

# Enforce exact 1:1 closed-set placement match against MODULE_INVENTORY_FILE (R7-P1-09).
ACTUAL_LIST="$(mktemp)"
EXPECTED_LIST="$(mktemp)"
trap 'rm -f "$ACTUAL_LIST" "$EXPECTED_LIST"' EXIT
(cd "$STAGE_DIR" && find gki_modules goldfish_modules -type f -name '*.ko' | sort) > "$ACTUAL_LIST"
awk '!/^#/ && NF>=2 { gsub(/\r$/, "", $2); print $2 }' "$MODULE_INVENTORY_FILE" | sort > "$EXPECTED_LIST"
if ! diff -u "$EXPECTED_LIST" "$ACTUAL_LIST"; then
  echo "ERROR: staged module placement diverges from $MODULE_INVENTORY_FILE" >&2
  exit 1
fi

# Generate deterministic provenance SHA-256 manifest from controlled build outputs (P0-01)
(
  cd "$STAGE_DIR"
  {
    sha256sum kernel-ranchu aetheros-6.12.38.config LICENSE.GPL2
    find gki_modules goldfish_modules -type f -name '*.ko' | sort | xargs sha256sum
  } > KERNEL_SHA256SUMS.txt
)

KREL="$(cat "$KERNEL_OUT/include/config/kernel.release")"
CLANG_VER="$(clang --version | head -n 1)"
GKI_COUNT="$(find "$STAGE_DIR/gki_modules" -name '*.ko' | wc -l)"
GF_COUNT="$(find "$STAGE_DIR/goldfish_modules" -name '*.ko' | wc -l)"
cat > "$STAGE_DIR/KERNEL_PROVENANCE.json" <<EOF
{
  "kernel_release": "$KREL",
  "common_repo": "$COMMON_REPO",
  "common_rev": "$COMMON_REV",
  "virtual_device_repo": "$VDEV_REPO",
  "virtual_device_rev": "$VDEV_REV",
  "clean_tree_verified": true,
  "compiler": "$CLANG_VER",
  "gki_module_count": $GKI_COUNT,
  "goldfish_module_count": $GF_COUNT,
  "sha256_manifest": "KERNEL_SHA256SUMS.txt",
  "built_utc": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
}
EOF

echo "[aether-kernel] Built $KREL -> $STAGE_DIR/kernel-ranchu (gki_ko=$GKI_COUNT, goldfish_ko=$GF_COUNT)"
echo "[aether-kernel] Wrote provenance manifest: $STAGE_DIR/KERNEL_SHA256SUMS.txt"
