#!/bin/bash
set -euo pipefail

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
cd "$HERE"

UBUNTU_DIR="${UBUNTU_DIR:-/data/ayus/ubuntu}"
KERNEL_ROOT="${KERNEL_ROOT:-$UBUNTU_DIR/kernel}"
KERNEL_DIST="${KERNEL_DIST:-$KERNEL_ROOT/out/mgk_64_k66/dist}"
KERNEL_AARCH64_DIR="${KERNEL_AARCH64_DIR:-$KERNEL_ROOT/out/dist/kernel_device_modules-6.6/mgk_64_k66_kernel_aarch64.user}"
DOWNLOADS="${DOWNLOADS:-$UBUNTU_DIR/downloads}"
BUILD_TOOLS="${BUILD_TOOLS:-$UBUNTU_DIR/halium-build-tools}"

MKBOOTIMG="${MKBOOTIMG:-$KERNEL_ROOT/tools/mkbootimg/mkbootimg.py}"
AVBTOOL="${AVBTOOL:-$KERNEL_ROOT/prebuilts/kernel-build-tools/linux-x86/bin/avbtool}"

export PATH="$UBUNTU_DIR/bin:$PATH:/sbin:/usr/sbin"

source "$HERE/deviceinfo"

WORK="$HERE/workdir"
TMP="$WORK/tmp"
OTA_DIR="$WORK/ota"
OUT="$HERE/out"

rm -rf "$TMP"
if [ "${ONLY_BOOT_DLKM:-0}" != "1" ]; then
    rm -rf "$OUT" "$OTA_DIR"
fi
mkdir -p "$TMP/system" "$TMP/partitions" "$TMP/modstage" "$OTA_DIR" "$OUT"

echo "=== [1/7] Staging kernel modules & running depmod ==="
shopt -s nullglob
KOS=("$KERNEL_DIST"/*.ko)
FIRST_KO="${KOS[0]}"
KVER="$(modinfo -F vermagic "$FIRST_KO" | awk '{print $1}')"
echo "Detected kernel version: $KVER"

MOD_DIR="$TMP/system/lib/modules/$KVER"
mkdir -p "$MOD_DIR/kernel"
cp -a "$KERNEL_DIST"/*.ko "$MOD_DIR/kernel/"
# Remove dummy/duplicate modules that hijack depmod symbol resolution (e.g. init_scp)
rm -f "$MOD_DIR/kernel/scpsys-dummy.ko" "$MOD_DIR/kernel/mdp_drv_dummy.ko" "$MOD_DIR/kernel/mt6379-battery.ko"
STRIPS=("$KERNEL_ROOT"/prebuilts/clang/host/linux-x86/clang-r*/bin/llvm-strip)
LLVM_STRIP="${STRIPS[-1]:-}"
if [ -n "$LLVM_STRIP" ] && [ -x "$LLVM_STRIP" ]; then
    echo "Stripping debug symbols from modules with $LLVM_STRIP..."
    "$LLVM_STRIP" --strip-debug "$MOD_DIR/kernel"/*.ko
else
    echo "ERROR: llvm-strip not found!" >&2
    exit 1
fi
cp -f "$KERNEL_AARCH64_DIR"/modules.builtin* "$MOD_DIR/" 2>/dev/null || true
depmod -b "$TMP/system" "$KVER"
touch "$TMP/system/lib/modules/.halium-override-dir"

echo "=== [2/7] Building vendor_boot platform ramdisk (vendor_ramdisk modules) ==="
VR_DIR="$WORK/vendor_ramdisk"
rm -rf "$VR_DIR"
mkdir -p "$VR_DIR/lib/modules"

cp "$HERE/vendor-ramdisk-overlay/lib/modules/modules.load" "$VR_DIR/lib/modules/modules.load"
# Also include recovery touch modules so init.recovery.gold.rc can insmod them
TOUCH_MODS="mt6359p-accdet.ko hq_notifier.ko xiaomi_touch.ko focaltech_tp.ko gt9916r.ko"

python3 - "$MOD_DIR" "$VR_DIR/lib/modules" "$VR_DIR/lib/modules/modules.load" $TOUCH_MODS <<'PY'
import os, shutil, sys

mod_dir, out_dir, load_file, *extra_mods = sys.argv[1:]
ko_map = {}
for root, _, files in os.walk(mod_dir):
    for f in files:
        if f.endswith(".ko"):
            ko_map[f] = os.path.join(root, f)

wanted = []
with open(load_file) as fh:
    for line in fh:
        m = line.strip()
        if m and not m.startswith("#"):
            wanted.append(os.path.basename(m))
for m in extra_mods:
    wanted.append(m)

deps_map = {}
with open(os.path.join(mod_dir, "modules.dep")) as fh:
    for line in fh:
        line = line.strip()
        if not line or ":" not in line:
            continue
        left, right = line.split(":", 1)
        k = os.path.basename(left.strip())
        deps_map[k] = [os.path.basename(x) for x in right.strip().split() if x]

selected = set()
stack = list(wanted)
while stack:
    m = stack.pop()
    if m in selected:
        continue
    if m not in ko_map:
        print(f"WARN: missing module {m}", file=sys.stderr)
        continue
    selected.add(m)
    for d in deps_map.get(m, []):
        if d not in selected:
            stack.append(d)

for m in sorted(selected):
    shutil.copy2(ko_map[m], os.path.join(out_dir, m))

for meta in ("modules.alias", "modules.softdep", "modules.builtin", "modules.builtin.modinfo"):
    src = os.path.join(mod_dir, meta)
    if os.path.exists(src):
        shutil.copy2(src, os.path.join(out_dir, meta))

with open(os.path.join(out_dir, "modules.dep"), "w") as out_dep:
    for m in sorted(selected):
        dlist = " ".join(f"/lib/modules/{d}" for d in deps_map.get(m, []) if d in selected)
        out_dep.write(f"/lib/modules/{m}:{' ' + dlist if dlist else ''}\n")

print(f"Staged {len(selected)} vendor_ramdisk modules")
PY

(cd "$VR_DIR" && find . | cpio -o -H newc --quiet | lz4 -l -9 > "$WORK/ramdisk-vendor_boot.lz4")

echo "=== [3/7] Repacking Halium initrd (lz4) & unified UBports recovery ramdisk ==="
cat > "$WORK/patch_halium.py" <<'PY'
p = 'scripts/halium'
with open(p, 'r') as f:
    s = f.read()
old = 'ab_slot_suffix=$(grep -o \'androidboot\\.slot_suffix=..\' /proc/cmdline | tail -1 | cut -d "=" -f2)'
new = old + '\n\t[ -z "$ab_slot_suffix" ] && [ -f /proc/bootconfig ] && ab_slot_suffix=$(sed -n \'s/^androidboot\\.slot_suffix = "\\(.*\\)"/\\1/p\' /proc/bootconfig | tail -1)'
assert old in s, 'slot_suffix pattern not found in scripts/halium'
s = s.replace(old, new)
with open(p, 'w') as f:
    f.write(s)
PY

INITRD_DIR="$WORK/initrd_root"
rm -rf "$INITRD_DIR"
mkdir -p "$INITRD_DIR"
fakeroot -- bash -c "
set -e
cd '$INITRD_DIR'
gzip -dc '$DOWNLOADS/initrd.img-touch-arm64' | cpio -i --quiet
python3 '$WORK/patch_halium.py'
find . | cpio -o -H newc --quiet | lz4 -l -9 > '$WORK/ramdisk-init_boot.lz4'
"

REC_DIR="$WORK/ramdisk_recovery"
rm -rf "$REC_DIR"
mkdir -p "$REC_DIR"
fakeroot -- bash -c "
set -e
cd '$REC_DIR'
gzip -dc '$DOWNLOADS/ramdisk-recovery.img' | cpio -i --quiet
cp -r '$HERE/ramdisk-recovery-overlay'/* '$REC_DIR/'
cat >> '$REC_DIR/prop.default' <<PROP
# added for xiaomi/gold
ro.product.brand=$deviceinfo_manufacturer
ro.product.device=$deviceinfo_codename
ro.product.manufacturer=$deviceinfo_manufacturer
ro.product.model=$deviceinfo_name
ro.product.name=halium_$deviceinfo_codename
ro.boot.dynamic_partitions=true
ro.build.version.release=$deviceinfo_halium_version
ro.recovery.usb.vid=18D1
ro.recovery.usb.adb.pid=D001
ro.recovery.usb.fastboot.pid=4EE0
service.adb.root=1
ro.build.ab_update=true
PROP
find . | cpio -o -H newc --quiet | gzip -9 > '$WORK/ramdisk-recovery.gz'
"

# Wrap ramdisk-recovery.img inside an lz4-compressed cpio fragment so Halium initrd
# finds /ramdisk-recovery.img when booting without androidboot.force_normal_boot=1
REC_FRAG_DIR="$WORK/recovery_fragment"
rm -rf "$REC_FRAG_DIR"
mkdir -p "$REC_FRAG_DIR"
cp "$WORK/ramdisk-recovery.gz" "$REC_FRAG_DIR/ramdisk-recovery.img"
(cd "$REC_FRAG_DIR" && find . | cpio -o -H newc --quiet | lz4 -l -9 > "$WORK/ramdisk-recovery-fragment.lz4")

echo "=== [4/7] Building boot.img, vendor_boot.img, dtbo.img, vbmeta.img ==="
# boot.img: Kernel only (gold bootloader ignores boot.img ramdisk)
"$MKBOOTIMG" \
    --kernel "$KERNEL_DIST/Image.gz" \
    --header_version "$deviceinfo_bootimg_header_version" \
    --os_version "$deviceinfo_bootimg_os_version" \
    --os_patch_level "$deviceinfo_bootimg_os_patch_level" \
    --output "$TMP/partitions/boot.img"

"$AVBTOOL" add_hash_footer \
    --image "$TMP/partitions/boot.img" \
    --partition_name boot \
    --partition_size "$deviceinfo_bootimg_partition_size"

# vendor_boot.img: DTB + platform vendor_ramdisk + platform init_boot (Halium initrd) + recovery
"$MKBOOTIMG" \
    --header_version "$deviceinfo_bootimg_header_version" \
    --pagesize "$deviceinfo_flash_pagesize" \
    --base "$deviceinfo_flash_offset_base" \
    --kernel_offset "$deviceinfo_flash_offset_kernel" \
    --ramdisk_offset "$deviceinfo_flash_offset_ramdisk" \
    --tags_offset "$deviceinfo_flash_offset_tags" \
    --dtb_offset "$deviceinfo_flash_offset_dtb" \
    --dtb "$KERNEL_DIST/mt6833.dtb" \
    --vendor_cmdline "$deviceinfo_kernel_vendor_cmdline" \
    --ramdisk_type platform --ramdisk_name '' --vendor_ramdisk_fragment "$WORK/ramdisk-vendor_boot.lz4" \
    --ramdisk_type platform --ramdisk_name init_boot --vendor_ramdisk_fragment "$WORK/ramdisk-init_boot.lz4" \
    --ramdisk_type recovery --ramdisk_name recovery --vendor_ramdisk_fragment "$WORK/ramdisk-recovery-fragment.lz4" \
    --vendor_boot "$TMP/partitions/vendor_boot.img"

"$AVBTOOL" add_hash_footer \
    --image "$TMP/partitions/vendor_boot.img" \
    --partition_name vendor_boot \
    --partition_size "$deviceinfo_vendor_boot_partition_size"

# dtbo.img
cp "$KERNEL_DIST/dtbo.img" "$TMP/partitions/dtbo.img"
"$AVBTOOL" add_hash_footer \
    --image "$TMP/partitions/dtbo.img" \
    --partition_name dtbo \
    --partition_size 8388608

# vbmeta.img (verification disabled for custom flashing)
"$AVBTOOL" make_vbmeta_image \
    --flags 3 \
    --padding_size 4096 \
    --output "$OUT/vbmeta.img"

echo "=== [5/7] Building vendor_dlkm.img & system_dlkm.img (ext4) ==="
VDLKM_DIR="$WORK/vendor_dlkm_root"
rm -rf "$VDLKM_DIR"
mkdir -p "$VDLKM_DIR/lib/modules"
cp "$HERE/vendor-dlkm/modules.load.vendor" "$VDLKM_DIR/lib/modules/modules.load"

python3 - "$MOD_DIR" "$VDLKM_DIR/lib/modules" "$HERE/vendor-dlkm/modules.list.vendor_dlkm" <<'PY'
import os, shutil, sys

mod_dir, out_dir, list_file = sys.argv[1:]
ko_map = {}
for root, _, files in os.walk(mod_dir):
    for f in files:
        if f.endswith(".ko"):
            ko_map[f] = os.path.join(root, f)

wanted = []
with open(list_file) as fh:
    for line in fh:
        m = line.strip()
        if m and not m.startswith("#"):
            wanted.append(os.path.basename(m))

deps_map = {}
with open(os.path.join(mod_dir, "modules.dep")) as fh:
    for line in fh:
        line = line.strip()
        if not line or ":" not in line:
            continue
        left, right = line.split(":", 1)
        k = os.path.basename(left.strip())
        deps_map[k] = [os.path.basename(x) for x in right.strip().split() if x]

selected = set()
stack = list(wanted)
while stack:
    m = stack.pop()
    if m in selected:
        continue
    if m not in ko_map:
        print(f"WARN: missing vendor_dlkm module {m}", file=sys.stderr)
        continue
    selected.add(m)
    for d in deps_map.get(m, []):
        if d not in selected:
            stack.append(d)

for m in sorted(selected):
    shutil.copy2(ko_map[m], os.path.join(out_dir, m))

for meta in ("modules.alias", "modules.softdep"):
    src = os.path.join(mod_dir, meta)
    if os.path.exists(src):
        shutil.copy2(src, os.path.join(out_dir, meta))

with open(os.path.join(out_dir, "modules.dep"), "w") as out_dep:
    for m in sorted(selected):
        dlist = " ".join(f"/vendor_dlkm/lib/modules/{d}" for d in deps_map.get(m, []) if d in selected)
        out_dep.write(f"/vendor_dlkm/lib/modules/{m}:{' ' + dlist if dlist else ''}\n")

print(f"Staged {len(selected)} vendor_dlkm modules")
PY

VDLKM_SIZE=$(du -sb "$VDLKM_DIR" | awk '{print int($1 * 1.35 + 16*1024*1024)}')
mke2fs -t ext4 -O ^metadata_csum -b 4096 "$WORK/vendor_dlkm.raw.img" "$((VDLKM_SIZE / 4096))" -d "$VDLKM_DIR"
img2simg "$WORK/vendor_dlkm.raw.img" "$OUT/vendor_dlkm.img"

SDLKM_DIR="$WORK/system_dlkm_root"
rm -rf "$SDLKM_DIR"
mkdir -p "$SDLKM_DIR/lib/modules"
find "$KERNEL_AARCH64_DIR" -name "*.ko" -exec cp -t "$SDLKM_DIR/lib/modules/" {} +
(cd "$SDLKM_DIR/lib/modules" && ls -1 *.ko 2>/dev/null > modules.load || true)
SDLKM_SIZE=$(du -sb "$SDLKM_DIR" | awk '{print int($1 * 1.35 + 8*1024*1024)}')
mke2fs -t ext4 -O ^metadata_csum -b 4096 "$WORK/system_dlkm.raw.img" "$((SDLKM_SIZE / 4096))" -d "$SDLKM_DIR"
img2simg "$WORK/system_dlkm.raw.img" "$OUT/system_dlkm.img"

cp -f "$TMP/partitions/boot.img" "$OUT/boot.img"
cp -f "$TMP/partitions/vendor_boot.img" "$OUT/vendor_boot.img"
cp -f "$TMP/partitions/dtbo.img" "$OUT/dtbo.img"

if [ "${ONLY_BOOT_DLKM:-0}" = "1" ]; then
    echo "=== FAST BUILD COMPLETE (boot, vendor_boot, dtbo, vendor_dlkm, system_dlkm) ==="
    ls -lh "$OUT"
    exit 0
fi

echo "=== [6/7] Building device tarball ==="
"$BUILD_TOOLS/build-tarball-mainline.sh" "$deviceinfo_codename" "$OUT" "$TMP" "overlaystore"

echo "=== [7/7] Preparing OTA & building Ubuntu Touch 24.04 system.img ==="
cp -f "$DOWNLOADS/ubuntu-touch-android9plus-rootfs-arm64.tar.gz" "$OTA_DIR/"
cp -f "$DOWNLOADS/halium_halium_arm64.tar.xz" "$OTA_DIR/"

# Copy UBports gpg keyrings from downloads so prepare-fake-ota.sh doesn't need network
for k in image-signing.tar.xz image-signing.tar.xz.asc image-master.tar.xz image-master.tar.xz.asc; do
    if [ -f "$DOWNLOADS/$k" ]; then
        cp -f "$DOWNLOADS/$k" "$OTA_DIR/$k"
    fi
done

"$BUILD_TOOLS/prepare-fake-ota.sh" "$OUT/device_${deviceinfo_codename}.tar.xz" "$OTA_DIR"
fakeroot -- "$BUILD_TOOLS/system-image-from-ota.sh" "$OTA_DIR/ubuntu_command" "$OUT"

cp -f "$TMP/partitions/boot.img" "$OUT/boot.img"
cp -f "$TMP/partitions/vendor_boot.img" "$OUT/vendor_boot.img"
cp -f "$TMP/partitions/dtbo.img" "$OUT/dtbo.img"

echo "=== BUILD COMPLETE ==="
ls -lh "$OUT"
