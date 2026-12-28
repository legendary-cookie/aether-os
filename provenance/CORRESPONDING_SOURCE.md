# AetherOS 16 Guest Kernel (`6.12.38-android16-aetheros+`) — GPLv2 §3 Corresponding Source Manifest

**Redistribution Policy Status:** **PUBLIC BINARY REDISTRIBUTION HOLD RETAINED (SOURCE-BUILD ONLY).**  
Clean-checkout end-to-end kernel compilation and corresponding-source tarball archival have **not yet been executed** on a fresh clean checkout; public binary distribution of `kernel-ranchu` and guest `.ko` modules remains strictly prohibited until clean-checkout build reproduction, hosted GPLv2 §3 archival verification, and independent legal review complete.

## 1. Exact Pinned Upstream Sources

| Component | Upstream Repository | Branch | Exact Pinned Commit (40-char SHA-1) | License |
| :--- | :--- | :--- | :--- | :--- |
| **Linux 6.12.38 GKI Common Kernel** | `https://github.com/kuloPo/Kemu-kernel.git` | `kemu-6.12.38` | `3f901503b7d4751d87915b5566e84ff1bb6b167c` | `GPL-2.0-only` |
| **Android 16 Virtual-Device / Goldfish Out-of-Tree Modules** | `https://github.com/kuloPo/Kemu-kernel_common-modules_virtual-device.git` | `android16-6.12` | `739a8e562144e8d44d4c4ca1b7ff9cb25fd6bcee` | `GPL-2.0-only` |

## 2. Committed Build Configuration & Provenance Scripts

- Local reference merged `.config`: `provenance/aetheros-6.12.38.config`
- Closed-set 96 GKI + 44 Goldfish = 140 unique `.ko` / 146 staged placement reference inventory: `provenance/local-6.12.38-module-inventory.txt`
- Local reference build SHA-256 manifest: `provenance/KERNEL_SHA256SUMS.txt` (`kernel-6.12`: `e702bf55c5ce3debb60e5430d5d52ac8c61fe497ebc4147a3212ffe8d96a8822`)
- Inventory-driven kernel build script: `scripts/build-aether-kernel.sh` (routes in-tree `.ko` modules authoritatively from `provenance/local-6.12.38-module-inventory.txt` and enforces exact 1:1 placement parity)
- Clean image repack script: `scripts/repack-aetheros-kernel-images.sh`
- Containment-hardened GPLv2 §3 corresponding-source archival script: `scripts/export-kernel-corresponding-source.sh`
- Offline containment & inventory verification test: `scripts/test-kernel-scripts.sh`

## 3. Clean-Checkout Reproduction & Archival Commands (Pending Fresh Execution Before Any Binary Release)

```bash
# 1. Verify script syntax, inventory routing (96 GKI + 44 Goldfish), and exporter containment guards:
bash scripts/test-kernel-scripts.sh

# 2. Build kernel-ranchu + all 140 GKI/Goldfish .ko modules from clean pinned commits:
bash scripts/build-aether-kernel.sh /tmp/aether-kernel-src /tmp/aether-kernel-out /tmp/aether-kernel-dist

# 3. Export & verify the GPLv2 §3 corresponding-source tarball bundle + SHA-256 manifest:
bash scripts/export-kernel-corresponding-source.sh /tmp/aether-kernel-src /tmp/aether-kernel-corresponding-source
```
