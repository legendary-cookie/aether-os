#!/usr/bin/env bash
set -euo pipefail

PROD_MK="$(dirname "$0")/../products/aether_x86_64_prod.mk"
grep -q "ro.debuggable=0" "$PROD_MK"
grep -q "ro.adb.secure=1" "$PROD_MK"
grep -q "ro.build.tags=release-keys" "$PROD_MK"
grep -q "androidboot.selinux=enforcing" "$PROD_MK"

if find "$(dirname "$0")/.." -maxdepth 4 \( -name "*.pk8" -o -name "*.pem" -o -name "*.jks" -o -name "*.keystore" \) | grep -q .; then
  echo "ERROR: Private signing key detected inside aether-os repository!" >&2
  exit 1
fi
echo "PROD_PROFILE_VALIDATION: PASS"
