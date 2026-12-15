#!/bin/sh
# Provide fallback Bluetooth MAC address when MediaTek NVRAM prop is unset
mkdir -p /var/lib/bluetooth
if [ ! -f /var/lib/bluetooth/board-address ]; then
    echo "B0:9C:63:72:E7:48" > /var/lib/bluetooth/board-address
    chown root:root /var/lib/bluetooth/board-address
    chmod 644 /var/lib/bluetooth/board-address
fi
