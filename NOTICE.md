# AetherOS 16 — License & Attribution Notice

`aether-os` product definitions (`products/aether_x86_64.mk`), notice exporter (`scripts/export-android-notices.py`), and build scripts are licensed under the **Apache License, Version 2.0**.

## Upstream Components (1,011 Pinned Repos in `aether-os-manifest/default.xml`)

- **Android Open Source Project (AOSP 16 QPR2)**: Primarily **Apache-2.0**, with per-partition module licenses exported verbatim into `legal/android/` (`NOTICE.xml.gz`, rendered `.txt`, and `index.html`) during every build.
- **Digitalis ARM64 NativeBridge (`frameworks/libs/binary_translation` / Berberis)**: **Apache-2.0**.
- **Linux Goldfish Kernel (`kernel-ranchu`, Linux `6.12.38-android16-aetheros+`)**: **GPL-2.0-only**. Locally compiled from pinned `Kemu-kernel` (`3f901503b7d4751d87915b5566e84ff1bb6b167c`) and `Kemu-kernel_common-modules_virtual-device` (`739a8e562144e8d44d4c4ca1b7ff9cb25fd6bcee`) via `scripts/build-aether-kernel.sh` and repacked via `scripts/repack-aetheros-kernel-images.sh`. **Public binary redistribution gate (OPEN):** Binary distribution of `kernel-ranchu` and `.ko` modules remains gated until a clean-checkout end-to-end reproduction + complete GPLv2 §3 corresponding-source archive and checksum manifest are published alongside any release artifact.
- **AetherHome**: Original AetherDroid tablet launcher (**Apache-2.0**).

## Google Mobile Services (GMS) Policy

AetherOS 16 contains **zero** proprietary Google Mobile Services (GMS), Play Store, or `libndk_translation.so` binaries. Android is a trademark of Google LLC.
