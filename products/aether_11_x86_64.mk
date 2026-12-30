# Copyright (C) 2026 AetherDroid Project
# SPDX-License-Identifier: Apache-2.0
#
# AetherOS 11 ("AetherOS 11 Lite") Product Configuration
#
# Target: Android 11 (API 30, R) Cuttlefish-native / x86_64 lightweight profile.
# Zero proprietary Google GMS/Play binaries are bundled or redistributed.

$(call inherit-product, $(SRC_TARGET_DIR)/product/aosp_x86_64.mk)

# Enable open-source Digitalis ARM64-to-x86_64 Berberis binary translation if present
$(call inherit-product-if-exists, frameworks/libs/binary_translation/enable_arm64_to_x86_64.mk)

# Include AetherHome modern tablet launcher if staged under vendor/aether/AetherHome
$(call inherit-product-if-exists, device/google/cuttlefish/vsoc_x86_64_only/phone/aether_home_prebuilt.mk)

PRODUCT_NAME := aether_11_x86_64
PRODUCT_DEVICE := generic_x86_64
PRODUCT_BRAND := AetherOS
PRODUCT_MODEL := AetherOS 11 Lite
PRODUCT_MANUFACTURER := AetherDroid

PRODUCT_PRODUCT_PROPERTIES += \
    ro.aetheros.version=1.0.0-11 \
    ro.aetheros.edition=lite

# Keep essential runtime, VirtIO, and AetherHome
PRODUCT_PACKAGES += \
    AetherHome \
    DocumentsUI \
    PackageInstaller \
    Settings

# Strip unnecessary phone/telecom/bloat packages
PRODUCT_PACKAGES_EXCLUDE += \
    Dialer \
    Messaging \
    Telecom \
    CarrierDefaultApp \
    CellBroadcastReceiver \
    EmergencyInfo \
    QuickSearchBox \
    LiveWallpapersPicker \
    PrintSpooler \
    BluetoothMidiService \
    SimAppDialog
