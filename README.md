# aether-os — Reproducible Custom Android 16 (AOSP QPR2 + Digitalis ARM64)

`aether-os` defines AetherDroid's independently configured **AetherOS 16** (`aether_x86_64`) system image overlay built on top of 1,011 pinned AOSP `android16-qpr2-release` and Digitalis ARM64 repositories (`legendary-cookie/aether-os-manifest`).

## Key Capabilities

- **Open-Source Digitalis ARM64 Translation (`Apache-2.0`):** Integrates `DigitalisX64` Berberis ARM64→x86_64 (`libberberis_arm64.so` + 21 proxy libraries) — zero proprietary Google `libndk_translation.so`. *(Honest disclosure: upstream `frameworks/libs/binary_translation/enable_arm64_to_x86_64.mk` currently sets `ro.berberis.flags=disable-ir-check` in staged `build.prop`; tracked for override cleanup.)*
  - Verified host unit tests on Ryzen 7 9700X (`digitalis_host_tests.log`): **3,802 passed / 3,806 run (0 failed, 4 skipped)**; **16,237.0 MIPS** integer, **10,520.9 MIPS** NEON, 104,832 AdvSIMD differential pairs all match.
- **ANGLE-on-Vulkan Default (`ro.hardware.egl=angle`, OpenGL ES 3.2):** Routes guest GLES through ANGLE into guest Vulkan → host `gfxstream` VkDecoder for conformance across AMD, NVIDIA, and Intel GPUs.
- **Guest Free-Page Memory Reclamation (`virtio_balloon`):** Automatically loads `virtio_balloon.ko` at boot completion (`init.ranchu.rc`) so Windows `aether-vm-x86_64.exe` reclaims idle guest memory back to the host OS.
- **Modern Tablet Launcher (`AetherHome`):** Optional clean prebuilt staging while preserving stock AOSP Launcher3 fallback.
- **Zero Unauthorized GMS Redistribution:** Ships clean, GMS-free editions. Users needing Google Play certification can opt into AetherDroid's explicitly labeled `SDK Compatibility` backend locally under Google's Android SDK license.

## Reproducible Build (WSL Debian / Linux)

```bash
# 1. Sync all 1,011 pinned repositories from legendary-cookie/aether-os-manifest
repo init -u https://github.com/legendary-cookie/aether-os-manifest.git -b main --depth=1 --git-lfs
repo sync -c -j4 --no-tags --no-clone-bundle --retry-fetches=8

# 2. Build & run Digitalis host tests + full AetherOS 16 image + verified notices + atomic stage
AETHER_OS_JOBS=6 ./scripts/build-aether-os.sh /path/to/aether-os-src /path/to/output/aetheros-16
```

## Outputs & Compliance Gates

- `system.img`, `ramdisk.img`, `userdata.img`, `encryptionkey.img`
- `kernel-ranchu` (Linux 6.12.38, GPL-2.0-only — see note below), `kernel_cmdline.txt`
- `build.prop`, `advancedFeatures.ini`, `VerifiedBootParams.textproto`
- `legal/android/` (fail-closed exported partition notices with 64 MiB gzip decompression cap and empty-license rejection)
- `digitalis_host_tests.log` & complete `SHA256SUMS.txt`

> **GPLv2 §3 Corresponding-Source Disclosure:** `aether-os-manifest/default.xml` currently pins upstream `prebuilts/qemu-kernel` (`cac18308c7611f690707184835c2c34a87505a74`). Reproducible source builds and saved `.config` verification from `Kemu-kernel` (`kemu-6.12.38`) are required before public binary redistribution of `kernel-ranchu`.
