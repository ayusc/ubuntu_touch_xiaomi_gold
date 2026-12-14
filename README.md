# Ubuntu Touch Port for Xiaomi Redmi Note 13 5G / POCO X6 Neo 5G (`gold`)

Halium 16 / Ubuntu Touch 24.04 (`24.04-2.x`) device adaptation for `xiaomi/gold` (MediaTek Dimensity 6080 / `mt6833`, GKI 6.6, Virtual A/B).

## Architecture Notes

- **SoC / Platform:** MediaTek Dimensity 6080 (`mt6833`)
- **Kernel:** Linux 6.6 (`android15-6.6`) + MediaTek `mgk_64_k66` out-of-tree modules built via Kleaf with [`halium.config`](halium.config) and [`patches/0001-arm64-gki_defconfig-enable-Halium-and-AppArmor-optio.patch`](patches/0001-arm64-gki_defconfig-enable-Halium-and-AppArmor-optio.patch)
- **Boot Layout (Header v4):**
  - `boot.img`: Kernel (`Image.gz`) only — `gold`'s bootloader ignores `boot.img`'s ramdisk
  - `vendor_boot.img`: `mt6833.dtb`, vendor ramdisk modules (`182` `.ko`s), Halium `init_boot` ramdisk fragment, and unified UBports recovery ramdisk fragment
  - `dtbo.img`: Device tree overlay
  - `system.img` / `rootfs.img`: Ubuntu Touch 24.04 (`24.04-2.x`) + Halium 16 GSI (`android-rootfs.img`)
  - `vendor_dlkm.img` & `system_dlkm.img`: Rebuilt ext4 module partitions matching the Halium-patched GKI 6.6 kernel (`fstab.mt6833` mounts both `erofs` and `ext4`)

## Flashing (from Bootloader + `fastbootd`)

> **Important:** Back up your current `boot`, `vendor_boot`, `dtbo`, `vbmeta`, `vendor_dlkm`, `system_dlkm`, and data before testing. Halium expects `userdata` to be `ext4` (not `f2fs`).

1. **In bootloader fastboot:**
   ```bash
   fastboot --disable-verity --disable-verification flash vbmeta vbmeta.img
   fastboot flash boot boot.img
   fastboot flash vendor_boot vendor_boot.img
   fastboot flash dtbo dtbo.img
   fastboot reboot fastboot
   ```
2. **In `fastbootd`:**
   ```bash
   fastboot flash system system.img
   fastboot flash vendor_dlkm vendor_dlkm.img
   fastboot flash system_dlkm system_dlkm.img
   ```
3. **Erase `userdata` so Halium initrd formats it as `ext4` on first boot:**
   ```bash
   fastboot erase userdata
   fastboot reboot
   ```

## Bring-Up & Debugging Notes

- **USB / SSH access:** `devel-flashable` rootfs enables SSH + USB tethering (`10.15.19.82`) and unsecure `adbd` for early boot debugging.
- **Wi-Fi & Bluetooth (MediaTek WMT):** On `gold`, `wmt_loader` / `wmt_launcher` bring up `/dev/stpwmt` and trigger `vendor.connsys.driver.ready=yes` to load `bt_drv_connac1x.ko`, `wmt_chrdev_wifi.ko`, and `wlan_drv_gen4m_6833.ko` (see `device_xiaomi_gold/init/init.connectivity.common.rc`).

## Credits & Base Trees

- Device tree reference: [`ayusc/android_device_xiaomi_gold`](https://github.com/ayusc/android_device_xiaomi_gold)
- Kernel & module sources: [`ayusc/android_kernel_xiaomi_gold`](https://github.com/ayusc/android_kernel_xiaomi_gold/tree/ubuntu-touch) (based on [`Star-caorui/android_kernel_xiaomi_gold`](https://github.com/Star-caorui/android_kernel_xiaomi_gold)) and [`android_kernel_xiaomi_gold_manifest`](https://github.com/Star-caorui/android_kernel_xiaomi_gold_manifest)
- Build tooling: [`halium-generic-adaptation-build-tools`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools)
