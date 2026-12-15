#!/bin/bash
# Load MediaTek vendor_dlkm kernel modules in dependency order after mount-android-partitions.
MODDIR="/android/vendor_dlkm/lib/modules"
[ -d "$MODDIR" ] || exit 0
[ -f "$MODDIR/modules.load" ] || exit 0

if [ ! -e /vendor_dlkm ] && [ -d /android/vendor_dlkm ]; then
    ln -s /android/vendor_dlkm /vendor_dlkm 2>/dev/null || true
fi

# Track loaded modules by basename to avoid redundant insmod calls
LOADED_CACHE=""

load_mod() {
    local ko="$1"
    local base deps d path
    base=$(basename "$ko")
    case " $LOADED_CACHE " in
        *" $base "*) return 0 ;;
    esac
    LOADED_CACHE="$LOADED_CACHE $base"

    # Load dependencies first from modules.dep
    if [ -f "$MODDIR/modules.dep" ]; then
        deps=$(grep -m1 "^/vendor_dlkm/lib/modules/$base:" "$MODDIR/modules.dep" | cut -d: -f2-)
        for d in $deps; do
            load_mod "$d"
        done
    fi

    path="$MODDIR/$base"
    [ -f "$path" ] && insmod "$path" 2>/dev/null || true
}

while IFS= read -r line; do
    case "$line" in
        ""|\#*) continue ;;
    esac
    load_mod "$line"
done < "$MODDIR/modules.load"

# Shim libselinux for /vendor/bin/vndservicemanager so it does not abort when SELinux is disabled
SHIM="/usr/lib/aarch64-linux-gnu/libvndselinux_shim.so"
if [ -f "$SHIM" ] && [ -x /android/vendor/bin/vndservicemanager ] && [ ! -f /android/vendor/bin/vndservicemanager.real ]; then
    mkdir -p /run/vndbin_upper /run/vndbin_work /run/vndlib_upper /run/vndlib_work
    mount -t overlay overlay -o lowerdir=/android/vendor/lib64,upperdir=/run/vndlib_upper,workdir=/run/vndlib_work /android/vendor/lib64 2>/dev/null || true
    cp -f "$SHIM" /android/vendor/lib64/libvndselinux_shim.so 2>/dev/null || true

    mount -t overlay overlay -o lowerdir=/android/vendor/bin,upperdir=/run/vndbin_upper,workdir=/run/vndbin_work /android/vendor/bin 2>/dev/null || true
    cp -a /android/vendor/bin/vndservicemanager /android/vendor/bin/vndservicemanager.real 2>/dev/null || true
    cat > /android/vendor/bin/vndservicemanager <<'WRAP'
#!/system/bin/sh
export LD_PRELOAD=/vendor/lib64/libvndselinux_shim.so
exec /vendor/bin/vndservicemanager.real "$@"
WRAP
    chmod 755 /android/vendor/bin/vndservicemanager 2>/dev/null || true
fi

# Ensure Bluetooth VHCI transport is available for bluebinder
modprobe bluetooth 2>/dev/null || true
modprobe hci_vhci 2>/dev/null || true

exit 0
