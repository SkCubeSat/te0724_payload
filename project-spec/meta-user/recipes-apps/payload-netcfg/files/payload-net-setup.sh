#!/bin/sh

IFACE=""

for path in /sys/class/net/*; do
    name="${path##*/}"

    [ "$name" = "lo" ] && continue

    driver="$(basename "$(readlink -f "$path/device/driver")" 2>/dev/null)"

    if [ "$driver" = "macb" ]; then
        IFACE="$name"
        break
    fi
done

if [ -z "$IFACE" ]; then
    echo "No Zynq GEM Ethernet interface found" >&2
    exit 1
fi

echo "Using Ethernet interface: $IFACE"

ip link set "$IFACE" up

# Avoid adding the same address repeatedly.
if ! ip addr show dev "$IFACE" | grep -q '192\.168\.1\.50/24'; then
    ip addr add 192.168.1.50/24 dev "$IFACE"
fi
