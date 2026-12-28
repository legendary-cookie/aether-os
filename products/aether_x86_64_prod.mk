# AetherOS 16 Production ("user" / "release-keys") Product Configuration (DEF-SEC-008)
#
# Keeps `userdebug` strictly separated in `aether_x86_64.mk` for Developer Edition.
# Private release signing keys MUST be supplied externally via
# `AETHEROS_RELEASE_KEY_DIR` and NEVER committed to this repository.

$(call inherit-product, $(LOCAL_PATH)/aether_x86_64.mk)

PRODUCT_NAME := aether_x86_64_prod
PRODUCT_BRAND := AetherOS
PRODUCT_MODEL := AetherOS 16 Gaming (Release)

# Enforce production user-build security properties
PRODUCT_SYSTEM_DEFAULT_PROPERTIES += \
    ro.debuggable=0 \
    ro.adb.secure=1 \
    ro.secure=1 \
    ro.build.tags=release-keys \
    ro.boot.flash.locked=1

# SELinux enforcing mode
BOARD_KERNEL_CMDLINE += androidboot.selinux=enforcing
