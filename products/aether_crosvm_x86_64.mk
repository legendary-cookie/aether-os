# Copyright (C) 2026 AetherDroid Project
# SPDX-License-Identifier: Apache-2.0
#
# AetherOS 16 Crosvm-Native (AOSP 16 QPR2 + Cuttlefish VirtIO HALs + Digitalis ARM64 NativeBridge)
# Dedicated crosvm-native Android 16 system image product for AetherDroid Windows WHPX.
# Zero proprietary Google GMS/Play binaries are bundled or redistributed.

# Disable Cuttlefish host-daemon hvc10/vsock HALs that block system_server on Windows crosvm
LOCAL_ENABLE_OEMLOCK := false
LOCAL_ENABLE_LIGHT := false

$(call inherit-product, device/google/cuttlefish/vsoc_x86_64_only/phone/aosp_cf.mk)

# Enable open-source Digitalis ARM64-to-x86_64 Berberis binary translation (Apache-2.0)
$(call inherit-product-if-exists, frameworks/libs/binary_translation/enable_arm64_to_x86_64.mk)

# Enforcing vendor SELinux overlay for AetherOS Crosvm-Native
BOARD_VENDOR_SEPOLICY_DIRS += device/google/cuttlefish/vsoc_x86_64_only/phone/sepolicy/vendor

# Keep Berberis IR validation enabled by default for release translator safety.
ifeq ($(AETHER_BERBERIS_DISABLE_IR_CHECK),true)
PRODUCT_PRODUCT_PROPERTIES += \
    ro.berberis.flags=disable-ir-check
endif

PRODUCT_PRODUCT_PROPERTIES += \
    ro.aetheros.version=1.0.0-crosvm \
    ro.aetheros.edition=gaming

# Keep eth0 as eth0 so crosvm slirp DHCP (10.0.2.4) + ADB hostfwd work out of the box
PRODUCT_VENDOR_PROPERTIES += \
    ro.vendor.disable_rename_eth0=1

# Include AetherHome modern tablet launcher if staged under vendor/aether/AetherHome
$(call inherit-product-if-exists, device/google/cuttlefish/vsoc_x86_64_only/phone/aether_home_prebuilt.mk)

# Clean independent AetherOS identity
PRODUCT_BRAND := AetherOS
PRODUCT_NAME := aether_crosvm_x86_64
PRODUCT_DEVICE := vsoc_x86_64_only
PRODUCT_MODEL := AetherPad Pro
PRODUCT_MANUFACTURER := AetherDroid

ifeq ($(TARGET_PRODUCT),aether_crosvm_x86_64)
PRODUCT_SOONG_ONLY := $(RELEASE_SOONG_ONLY_CUTTLEFISH)
endif
