CC ?= clang
CFLAGS ?= --target=aarch64-linux-gnu -fuse-ld=lld -nostdlib -shared -fPIC -O2 -Wall -Wextra

TARGET = ../overlay/system/usr/lib/aarch64-linux-gnu/libvndselinux_shim.so

all: $(TARGET)

$(TARGET): vndselinux_shim.c
	@mkdir -p $(dir $(TARGET))
	$(CC) $(CFLAGS) $< -o $@

clean:
	rm -f $(TARGET)

.PHONY: all clean
