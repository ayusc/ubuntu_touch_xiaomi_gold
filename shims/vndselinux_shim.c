/*
 * Minimal libselinux shim for /vendor/bin/vndservicemanager on Halium kernels
 * where SELinux is disabled (AppArmor active) and /sys/fs/selinux/status
 * does not exist.
 */

int selinux_status_open(int fallback) {
    (void)fallback;
    return 0;
}

int selinux_status_updated(void) {
    return 0;
}

int is_selinux_enabled(void) {
    return 0;
}
