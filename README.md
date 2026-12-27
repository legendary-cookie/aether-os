# aether-os — Reproducible Custom Android 16 (AOSP QPR2 + Digitalis ARM64)

`aether-os` defines AetherDroid's independently built **AetherOS 16** (`aether_x86_64`) system image overlay on top of pinned AOSP `android16-qpr2-release`.

## Key Features

- **Open-Source Digitalis ARM64 Translation (`Apache-2.0`):** Integrates `DigitalisX64` Berberis ARM64→x86_64 (`libberberis_arm64.so` + 21 NDK/Vulkan/EGL/Audio proxy libraries) with `ro.berberis.flags=disable-ir-check` for full gaming speed — zero closed Google `libndk_translation.so`.
- **ANGLE-on-Vulkan Default (`ro.hardware.egl=angle`, OpenGL ES 3.2):** Routes guest GLES through ANGLE into guest Vulkan → host `gfxstream` VkDecoder for clean conformance and MSAA across AMD, NVIDIA, and Intel GPUs.
- **Guest Free-Page Memory Reclamation (`virtio_balloon`):** Automatically loads `virtio_balloon` at boot completion so our Windows `aether-vm-x86_64.exe` reclaims idle guest RAM directly back to Windows.
- **Modern Tablet Experience (`AetherHome`):** Bundles AetherDroid's original tablet launcher while keeping stock AOSP Launcher3 as an optional fallback.
- **Zero Unauthorized GMS Redistribution:** Ships clean, redistributable, GMS-free editions (`Gaming`, `Lite`, `Developer`). Users needing Google Play certification can opt into AetherDroid's explicitly labeled `SDK Compatibility` backend under Google's Android SDK license.

## Reproducible Build (WSL Debian / Linux)

```bash
# 1. Sync pinned manifest (from legendary-cookie/aether-os-manifest)
repo init -u https://github.com/legendary-cookie/aether-os-manifest.git -b main --depth=1 --git-lfs
repo sync -c -j8 --no-tags

# 2. Build Digitalis host tests (3,731+ tests) + full AetherOS 16 image + notices + SHA256SUMS
./scripts/build-aether-os.sh /path/to/aether-os-src /path/to/output/aetheros-16
```

## Outputs

- `system.img`, `ramdisk.img`, `userdata.img`, `encryptionkey.img`
- `kernel-ranchu` (Linux 6.12.38, GPL-2.0-only), `kernel_cmdline.txt`
- `build.prop`, `advancedFeatures.ini`, `VerifiedBootParams.textproto`
- `legal/android/` (exported AOSP partition license notices) & `SHA256SUMS.txt`
