# Prebuilt Kernel & DTB Artifacts

Prebuilt binaries (`Image.gz`, `mt6833.dtb`, `dtbo.img`) are not tracked in git.
They are produced by building the `ubuntu-touch` branch of
[`ayusc/android_kernel_xiaomi_gold`](https://github.com/ayusc/android_kernel_xiaomi_gold/tree/ubuntu-touch)
via Kleaf (`./build_kernel_device_modules.sh`) and staged into `KERNEL_DIST`
before running `./build.sh`.
