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

# Ensure AppArmor profiles are loaded if early boot raced with lxc-android-config
if ! systemctl is-active --quiet apparmor.service; then
    /lib/apparmor/apparmor.systemd reload 2>/dev/null || true
fi

exit 0
