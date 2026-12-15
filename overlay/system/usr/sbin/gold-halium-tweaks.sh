#!/bin/sh
# Stop crash-looping Android HALs inside lxc@android to prevent CPU/battery drain
# and uinput_nav churn, and ensure AppArmor profiles are loaded.
for i in $(seq 1 30); do
    if lxc-info -n android -s 2>/dev/null | grep -q RUNNING; then
        break
    fi
    sleep 1
done

sleep 3
for svc in mediaextractor media.transcoding vendor.fps_hal vendor.gpuserv-default vendor.mbrain-default vendor.usb_gadget_default wpa_supplicant citsensor-hal-1-1; do
    lxc-attach -n android -- /system/bin/setprop ctl.stop "$svc" 2>/dev/null || true
done

# Ensure urfkill sees wlan0/phy0 after wmt_launcher/wmt-wifi brings up CONNSYS
systemctl restart urfkill.service 2>/dev/null || true

# Allocate isolated binderfs devices for Waydroid (anbox-*) if binder-control exists
if [ -e /dev/binderfs/binder-control ] && [ ! -e /dev/anbox-binder ]; then
    python3 - <<'PY' 2>/dev/null || true
import fcntl, os, struct
with open("/dev/binderfs/binder-control", "rb") as f:
    for node in ("anbox-binder", "anbox-vndbinder", "anbox-hwbinder"):
        try:
            fcntl.ioctl(f.fileno(), 0xc1086201, struct.pack("256sII", node.encode(), 0, 0))
        except FileExistsError:
            pass
        src = "/dev/binderfs/" + node
        dst = "/dev/" + node
        os.chmod(src, 0o666)
        if not os.path.lexists(dst):
            os.symlink(src, dst)
PY
fi

# Ensure AppArmor profiles are loaded if early boot raced with lxc-android-config
if ! systemctl is-active --quiet apparmor.service; then
    /lib/apparmor/apparmor.systemd reload 2>/dev/null || true
fi

exit 0
