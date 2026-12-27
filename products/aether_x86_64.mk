# Copyright (C) 2026 AetherDroid Project
# SPDX-License-Identifier: Apache-2.0
#
# AetherOS 16 (AOSP 16 QPR2 + Digitalis ARM64 NativeBridge + ANGLE-on-Vulkan + virtio_balloon)
# Standalone independent Android 16 system image product for AetherDroid.
# Zero proprietary Google GMS/Play binaries are bundled or redistributed.

# Ship larger userdata default (40G) for modern ARM64 gaming assets before inheriting base goldfish.
PRODUCT_COPY_FILES += \
    device/generic/goldfish/data/etc/config.ini.digitalis:config.ini

$(call inherit-product, device/generic/goldfish/64bitonly/product/sdk_phone64_x86_64.mk)

# Enable open-source Digitalis ARM64-to-x86_64 Berberis binary translation (Apache-2.0)
$(call inherit-product, frameworks/libs/binary_translation/enable_arm64_to_x86_64.mk)

# Default GLES to ANGLE-on-Vulkan so only Vulkan crosses to the host gfxstream VkDecoder,
# giving full OpenGL ES 3.2 conformance + MSAA across AMD, NVIDIA, and Intel GPUs.
PRODUCT_VENDOR_PROPERTIES += \
    ro.hardware.egl=angle \
    ro.opengles.version=196610

# Advertise arm64-v8a in legacy ro.product.cpu.abi alongside x86_64,arm64-v8a abilist.
PRODUCT_PRODUCT_PROPERTIES += \
    ro.product.cpu.abi=arm64-v8a

# Keep Berberis IR validation enabled by default for release translator safety (P1-08).
# Opt-in profiling builds may set AETHER_BERBERIS_DISABLE_IR_CHECK=true.
ifeq ($(AETHER_BERBERIS_DISABLE_IR_CHECK),true)
PRODUCT_SYSTEM_PROPERTIES += \
    ro.berberis.flags=disable-ir-check
endif

PRODUCT_SYSTEM_PROPERTIES += \
    ro.aetheros.version=0.9.0 \
    ro.aetheros.edition=gaming

# Include AetherHome modern tablet launcher if staged under vendor/aether/AetherHome
$(call inherit-product-if-exists, device/generic/goldfish/64bitonly/product/aether_home_prebuilt.mk)

# Clean independent AetherOS identity (zero Google/Kemu/MuMu/LDPlayer trademarks)
PRODUCT_BRAND := AetherOS
PRODUCT_NAME := aether_x86_64
PRODUCT_DEVICE := emu64xa
PRODUCT_MODEL := AetherPad Pro
PRODUCT_MANUFACTURER := AetherDroid
