# AetherOS 16 — License & Attribution Notice

`aether-os` product definitions (`products/aether_x86_64.mk`), notice exporter (`scripts/export-android-notices.py`), and build scripts are licensed under the **Apache License, Version 2.0**.

## Upstream Components (1,011 Pinned Repos in `aether-os-manifest/default.xml`)

- **Android Open Source Project (AOSP 16 QPR2)**: Primarily **Apache-2.0**, with per-partition module licenses exported verbatim into `legal/android/` (`NOTICE.xml.gz`, rendered `.txt`, and `index.html`) during every build.
- **Digitalis ARM64 NativeBridge (`frameworks/libs/binary_translation` / Berberis)**: **Apache-2.0**.
- **Linux Goldfish Kernel (`kernel-ranchu`, Linux 6.12.38)**: **GPL-2.0-only**. *(Note: `aether-os-manifest/default.xml` currently pins upstream `prebuilts/qemu-kernel` `cac18308`; exact source-built kernel + `.config` verification from `Kemu-kernel` `kemu-6.12.38` is required before public binary redistribution of `kernel-ranchu` under GPLv2 §3.)*
- **AetherHome**: Original AetherDroid tablet launcher (**Apache-2.0**).

## Google Mobile Services (GMS) Policy

AetherOS 16 contains **zero** proprietary Google Mobile Services (GMS), Play Store, or `libndk_translation.so` binaries. Android is a trademark of Google LLC.
