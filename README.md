# Ubuntu Touch for Xiaomi Redmi Note 13 5G (`gold`)

Ubuntu Touch `24.04-2.x` (Halium 16) device adaptation for the Xiaomi Redmi Note 13 5G / Redmi Note 13R Pro / POCO X6 Neo 5G (`gold`).

## Device Specifications

| Component | Details |
| --- | --- |
| Codename | `gold` |
| SoC | MediaTek Dimensity 6080 (`mt6833`) |
| GPU | ARM Mali-G57 MC2 (`mali_kbase_mt6833_r49`) |
| Display | 6.67" AMOLED, 1080x2400, 120Hz |
| Kernel | Linux 6.6 (`android15-6.6`, GKI + `mgk_64_k66` modules) |
| Partition Layout | Virtual A/B, Dynamic Partitions (`super`), Boot Header v4 |
| Halium / UT | Halium 16 / Ubuntu Touch `24.04-2.x` |

## Bringup Status

| Feature | Status | Notes |
| --- | --- | --- |
| Kernel / Initrd | Working | Bootconfig `slot_suffix` fallback in `scripts/halium` |
| UBports Recovery / `fastbootd` | Working | Wrapped `/ramdisk-recovery.img` + `mmqos` DRM bind |
| Display / GPU | In Progress | `HYBRIS_LD_LIBRARY_PATH` + `vendor_dlkm` loader (`mali_kbase`) |
| USB (MTP / ADB) | In Progress | `usb-moded` configured for `ffs.mtp` + `ffs.adb` |
| Wi-Fi / Bluetooth | Untested | `wlan_drv_gen4m_6833.ko`, `bt_drv_connac1x.ko`, `hci_vhci.ko` |
| RIL / Cellular Data | Untested | `ofono` dual-SIM binder config staged |
| Audio / Sensors / Camera | Untested | `udev` rules & `vendor_dlkm` modules staged |

## Repository Layout

- `deviceinfo` — UBports device metadata, boot image offsets, cmdline, and dynamic partition sizes.
- `build.sh` / `build-gold.sh` — Full build script (stages modules, builds `boot.img`, `vendor_boot.img`, `dtbo.img`, `vbmeta.img`, `vendor_dlkm.img`, `system_dlkm.img`, device tarball, and `system.img`). Supports `ONLY_BOOT_DLKM=1` for fast boot/module rebuilds.
- `halium.config` — Kernel config fragment enabling AppArmor, namespaces, cgroups, overlayfs, and container networking.
- `patches/` — Kernel defconfig and driver patches applied on top of `android15-6.6`.
- `overlay/system/` — Ubuntu Touch rootfs overlays (`systemd` `vendor-dlkm-modules.service`, `libhybris` paths, `usb-moded`, `NetworkManager`, `ofono`, `udev`).
- `vendor-ramdisk-overlay/` — Early-boot `modules.load` list for `vendor_boot`.
- `ramdisk-recovery-overlay/` — `init.recovery.gold.rc` and `recovery.fstab` for unified UBports Recovery.
- `vendor-dlkm/` — Module lists for `vendor_dlkm.img`.

## Building

1. Build the kernel and `mgk_64_k66` modules from [`ayusc/android_kernel_xiaomi_gold`](https://github.com/ayusc/android_kernel_xiaomi_gold/tree/ubuntu-touch) (`ubuntu-touch` branch).
2. Run the full image build:
   ```bash
   ./build.sh
   ```
   Or rebuild only boot/recovery/dlkm partitions without regenerating `system.img`:
   ```bash
   ONLY_BOOT_DLKM=1 ./build.sh
   ```

## Flashing

1. **Bootloader (`fastboot`):**
   ```bash
   fastboot --disable-verity --disable-verification flash vbmeta vbmeta.img
   fastboot flash boot boot.img
   fastboot flash vendor_boot vendor_boot.img
   fastboot flash dtbo dtbo.img
   fastboot reboot fastboot
   ```
2. **Userspace fastboot (`fastbootd`):**
   ```bash
   fastboot flash system system.img
   fastboot flash vendor_dlkm vendor_dlkm.img
   fastboot flash system_dlkm system_dlkm.img
   fastboot erase userdata
   fastboot reboot
   ```

## References

- Device tree: [`ayusc/android_device_xiaomi_gold`](https://github.com/ayusc/android_device_xiaomi_gold)
- Kernel source: [`ayusc/android_kernel_xiaomi_gold`](https://github.com/ayusc/android_kernel_xiaomi_gold/tree/ubuntu-touch)
- Build tools: [`halium-generic-adaptation-build-tools`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools)
