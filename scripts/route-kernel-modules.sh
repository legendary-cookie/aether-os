#!/usr/bin/env bash
# Authoritative closed-set kernel module router and placement verifier (R7-P1-09 / R8-P2-05).
#
# Routes in-tree `.ko` outputs from `KERNEL_OUT` (excluding `oot-*`) into `STAGE_DIR/gki_modules`
# and `STAGE_DIR/goldfish_modules` using `MODULE_INVENTORY_FILE`, then verifies exact 1:1 closed-set
# parity between staged `.ko` files (including already-copied OOT modules) and `MODULE_INVENTORY_FILE`.
#
# Usage:
#   bash scripts/route-kernel-modules.sh <KERNEL_OUT> <STAGE_DIR> <MODULE_INVENTORY_FILE>
set -euo pipefail

KERNEL_OUT="${1:?KERNEL_OUT required}"
STAGE_DIR="${2:?STAGE_DIR required}"
MODULE_INVENTORY_FILE="${3:?MODULE_INVENTORY_FILE required}"

if [ ! -d "$KERNEL_OUT" ]; then
  echo "ERROR: KERNEL_OUT directory not found: $KERNEL_OUT" >&2
  exit 1
fi
if [ ! -f "$MODULE_INVENTORY_FILE" ]; then
  echo "ERROR: module inventory file not found: $MODULE_INVENTORY_FILE" >&2
  exit 1
fi

mkdir -p "$STAGE_DIR/gki_modules" "$STAGE_DIR/goldfish_modules"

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
      # Route unexpected module into gki_modules so the strict diff below reports the exact drift.
      cp -f "$ko" "$STAGE_DIR/gki_modules/$bn"
      ;;
  esac
done < <(find "$KERNEL_OUT" -path "$KERNEL_OUT/oot-*" -prune -o -name '*.ko' -print0)

ACTUAL_LIST="$(mktemp)"
EXPECTED_LIST="$(mktemp)"
trap 'rm -f "$ACTUAL_LIST" "$EXPECTED_LIST"' EXIT

(cd "$STAGE_DIR" && find gki_modules goldfish_modules -type f -name '*.ko' | sort) > "$ACTUAL_LIST"
awk '!/^#/ && NF>=2 { gsub(/\r$/, "", $2); print $2 }' "$MODULE_INVENTORY_FILE" | sort > "$EXPECTED_LIST"

if ! diff -u "$EXPECTED_LIST" "$ACTUAL_LIST"; then
  echo "ERROR: staged module placement diverges from $MODULE_INVENTORY_FILE" >&2
  exit 1
fi
