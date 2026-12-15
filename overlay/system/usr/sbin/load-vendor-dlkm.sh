#!/bin/bash
# Load MediaTek vendor_dlkm kernel modules in dependency order after mount-android-partitions.
MODDIR="/android/vendor_dlkm/lib/modules"
[ -d "$MODDIR" ] || exit 0
[ -f "$MODDIR/modules.load" ] || exit 0

if [ ! -e /vendor_dlkm ] && [ -d /android/vendor_dlkm ]; then
    ln -s /android/vendor_dlkm /vendor_dlkm 2>/dev/null || true
fi

# Resolve all module dependencies in a single awk pass instead of per-module grep
if [ -f "$MODDIR/modules.dep" ]; then
    ORDERED_MODS=$(awk -v moddir="$MODDIR" '
    NR == FNR {
        sub(/^\/vendor_dlkm\/lib\/modules\//, "", $1)
        sub(/:$/, "", $1)
        m = $1
        deps = ""
        for (i = 2; i <= NF; i++) {
            d = $i
            sub(/^.*\//, "", d)
            deps = (deps == "" ? d : deps " " d)
        }
        dep_map[m] = deps
        next
    }
    /^[[:space:]]*($|#)/ { next }
    {
        sub(/^.*\//, "", $0)
        visit($0)
    }
    function visit(mod,   arr, n, i) {
        if (seen[mod]) return
        seen[mod] = 1
        if (mod in dep_map && dep_map[mod] != "") {
            n = split(dep_map[mod], arr, " ")
            for (i = 1; i <= n; i++) visit(arr[i])
        }
        print moddir "/" mod
    }' "$MODDIR/modules.dep" "$MODDIR/modules.load")
else
    ORDERED_MODS=$(awk -v moddir="$MODDIR" '!/^[[:space:]]*($|#)/ { sub(/^.*\//, ""); print moddir "/" $0 }' "$MODDIR/modules.load")
fi

for path in $ORDERED_MODS; do
    [ -f "$path" ] && insmod "$path" 2>/dev/null || true
done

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
