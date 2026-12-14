#!/bin/sh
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
    local base
    base=$(basename "$ko")
    case " $LOADED_CACHE " in
        *" $base "*) return 0 ;;
    esac
    LOADED_CACHE="$LOADED_CACHE $base"

    # Load dependencies first from modules.dep
    if [ -f "$MODDIR/modules.dep" ]; then
        local deps
        deps=$(grep -m1 "^/vendor_dlkm/lib/modules/$base:" "$MODDIR/modules.dep" | cut -d: -f2-)
        for d in $deps; do
            load_mod "$d"
        done
    fi

    local path="$MODDIR/$base"
    [ -f "$path" ] && insmod "$path" 2>/dev/null || true
}

while IFS= read -r line; do
    case "$line" in
        ""|\#*) continue ;;
    esac
    load_mod "$line"
done < "$MODDIR/modules.load"

exit 0
