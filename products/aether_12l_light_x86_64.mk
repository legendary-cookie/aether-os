# AetherOS 12L Lightweight ("AetherOS 12 Lite") Product Configuration
#
# Target: Android 12L (API 32, Sv2) lightweight AFK & multi-instance profile
# (Phase 1 of ANDROID_11_12_LIGHTWEIGHT_IMAGE_PLAN.md).
# Status: SourceBuildRequired / Unbuilt template (NOT yet booted).

$(call inherit-product, $(SRC_TARGET_DIR)/product/aosp_x86_64.mk)

# Enable open-source Digitalis ARM64-to-x86_64 Berberis binary translation if present
$(call inherit-product-if-exists, frameworks/libs/binary_translation/enable_arm64_to_x86_64.mk)

# Include AetherHome modern tablet launcher if staged under vendor/aether/AetherHome
$(call inherit-product-if-exists, device/google/cuttlefish/vsoc_x86_64_only/phone/aether_home_prebuilt.mk)

PRODUCT_NAME := aether_12l_light_x86_64
PRODUCT_DEVICE := generic_x86_64
PRODUCT_BRAND := AetherOS
PRODUCT_MODEL := AetherOS 12L Lite
PRODUCT_MANUFACTURER := AetherDroid

PRODUCT_PRODUCT_PROPERTIES += \
    ro.aetheros.version=1.0.0-12l \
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
